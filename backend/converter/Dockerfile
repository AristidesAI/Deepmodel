# Converter image for Deepmodel
# - Input: HF safetensors tarball (SOURCE_KEY in S3)
# - Output: GGUF Q6_K + CoreML mlpackage tar
# Notes: this is intentionally heavy; build in a registry with sufficient storage.

FROM public.ecr.aws/docker/library/python:3.11-bookworm

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    git build-essential cmake clang curl ca-certificates unzip \
    libssl-dev pkg-config && \
    rm -rf /var/lib/apt/lists/*

# Python deps for conversion/export
RUN pip install --no-cache-dir \
    awscli \
    torch==2.3.1 \
    sentencepiece \
    huggingface_hub \
    mlc-llm-nightly

# Fetch llama.cpp (for convert-hf-to-gguf + quantize)
WORKDIR /opt
RUN git clone --depth 1 https://github.com/ggerganov/llama.cpp.git && \
    cd llama.cpp && \
    make -j$(nproc) quantize

WORKDIR /app
COPY entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh

ENV PATH="/opt/llama.cpp:${PATH}"

ENTRYPOINT ["/app/entrypoint.sh"]
