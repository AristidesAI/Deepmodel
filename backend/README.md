# Deepmodel AWS Backend (artifact pipeline)

Purpose: download upstream model weights, quantize/convert to CoreML, store artifacts in S3, and let the iOS app fetch ready-to-run binaries. No server-side inference.

## Components
- API Gateway HTTP API (CORS open for dev).
- Lambda (Node.js 20):
  - `POST /ingest` – register a model source URL and kick off conversion (auth required).
  - `GET /models` – list metadata; when authorized, includes presigned download URLs for ready artifacts.
- Step Functions state machine: Download -> Convert (ECS Fargate) -> Finalize.
- ECS Fargate task: runs your converter image to quantize + export CoreML.
- S3 bucket: `ArtifactsBucket` stores source, GGUF, and CoreML outputs.
- DynamoDB table: `ModelsTable` tracks status and metadata.

## Prerequisites
- AWS CLI configured (`aws configure`).
- AWS SAM CLI (`brew install aws-sam-cli`).
- Node.js 20+.
- ECR image for conversion (parameter `ConverterImage`). The container must read from S3 and write outputs; see **Converter contract** below.
- Subnet + security group IDs for Fargate (`VpcSubnets`, `VpcSecurityGroups`).

## Deploy
From `backend/`:
```
npm install
sam deploy --guided
```
Suggested answers:
- Stack Name: `deepmodel-backend`
- Region: any with Fargate and your ECR image
- `ApiSecret`: a strong shared secret (you will give this to the iOS app)
- `ConverterImage`: your ECR image URI
- `VpcSubnets` / `VpcSecurityGroups`: supply at least two private subnets for Fargate

Outputs include `ApiEndpoint` (e.g., `https://abc123.execute-api.us-east-1.amazonaws.com`).

## API usage

### 1) Ingest a model (auth required)
```
API=https://abc123.execute-api.us-east-1.amazonaws.com
SECRET=your-shared-secret
curl -X POST "$API/ingest" \
  -H "Authorization: Bearer $SECRET" \
  -H "Content-Type: application/json" \
  -d '{
        "sourceUrl": "https://huggingface.co/.../model.bin",
        "name": "Llama 3.1 8B",
        "license": "Llama 3 license",
        "quantization": "4-bit",
        "contextLength": 4096
      }'
```
Returns `202 { id, status: "pending" }` and starts the state machine.

### 2) List models
```
curl "$API/models"
```
Without auth you see metadata only. With auth you also receive presigned URLs (15 min) for ready artifacts:
```
curl -H "Authorization: Bearer $SECRET" "$API/models"
```

### Response shape (example)
```
{
  "models": [
    {
      "id": "...",
      "name": "Llama 3.1 8B",
      "license": "Llama 3 license",
      "quantization": "4-bit",
      "contextLength": 4096,
      "sizeBytes": 4800000000,
      "status": "ready",
      "output": {
        "coreml": { "key": "artifacts/<id>/model.mlpackage.tar", "url": "https://..." },
        "gguf": { "key": "artifacts/<id>/model.gguf", "url": "https://..." }
      }
    }
  ]
}
```

## Converter contract (your ECR image)
- Environment vars provided:
  - `BUCKET_NAME` (also baked into task definition)
  - `MODEL_ID`, `SOURCE_KEY`, `OUTPUT_PREFIX` (per-task overrides)
- Expected behavior:
  1) Download `s3://$BUCKET_NAME/$SOURCE_KEY` (placed by the downloader Lambda).
  2) Quantize to GGUF and export CoreML.
  3) Upload outputs to:
     - `s3://$BUCKET_NAME/$OUTPUT_PREFIX/model.gguf`
     - `s3://$BUCKET_NAME/$OUTPUT_PREFIX/model.mlpackage.tar`
  4) Exit 0 on success; non-zero will fail the state machine.

The provided Step Functions definition runs the ECS task synchronously and then finalizes metadata.

### Sample converter image (real pipeline: HF safetensors → GGUF Q6_K → CoreML)
- Location: `backend/converter/`
- `Dockerfile` builds `llama.cpp` and installs `mlc-llm-nightly`, `torch`, `huggingface_hub`.
- `entrypoint.sh` steps:
  1) Download HF safetensors tarball from S3 (from `SOURCE_KEY`).
  2) Extract to `/workspace/model`.
  3) Run `convert-hf-to-gguf.py` → FP16 GGUF, then `quantize` → Q6_K GGUF.
  4) Run `python -m mlc_llm.build --model /workspace/model --target ios --quantization q4f16_1 --max-seq-len 4096 --output /workspace/coreml`.
  5) Tar the resulting `.mlpackage` to `model.mlpackage.tar`.
  6) Upload `model.gguf` and `model.mlpackage.tar` to `s3://${BUCKET_NAME}/${OUTPUT_PREFIX}/`.

Build and push to ECR (example):
```
cd backend/converter
AWS_REGION=us-east-1
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REPO=deepmodel-converter

aws ecr create-repository --repository-name $REPO --region $AWS_REGION || true
docker build -t $REPO .
docker tag $REPO:latest $ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$REPO:latest
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com
docker push $ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$REPO:latest
```

Use the pushed image URI as the `ConverterImage` parameter when deploying SAM.

## iOS integration
- Call `GET {ApiEndpoint}/models` at app start; if you supply `Authorization: Bearer <ApiSecret>`, you receive presigned download URLs for ready artifacts.
- Download the CoreML package (or GGUF if you have a local runtime) and cache locally; mark `ModelDownloadState` as downloaded.
- No server inference: everything runs on-device with your CoreML runtime.

## Local testing
```
sam build
sam local start-api --warm-containers EAGER
# List models (empty):
curl http://127.0.0.1:3000/models
```

## Teardown
```
sam delete --stack-name deepmodel-backend
```

## Notes
- CORS is open for development; narrow `AllowOrigins` before production.
- S3 bucket is non-public and retained on stack delete to avoid accidental data loss.
- DynamoDB uses on-demand billing. Adjust if you expect sustained throughput.
