import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, UpdateCommand } from "@aws-sdk/lib-dynamodb";
import { S3Client, HeadObjectCommand } from "@aws-sdk/client-s3";

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const s3 = new S3Client({});

const tableName = process.env.TABLE_NAME;
const bucketName = process.env.BUCKET_NAME;

const headSize = async (key) => {
  if (!key) return undefined;
  try {
    const res = await s3.send(new HeadObjectCommand({ Bucket: bucketName, Key: key }));
    return res.ContentLength;
  } catch (error) {
    console.warn("head object failed", key, error?.message);
    return undefined;
  }
};

export const handler = async (event) => {
  const { modelId, outputPrefix } = event;
  if (!modelId || !outputPrefix) throw new Error("modelId and outputPrefix are required");

  const ggufKey = `${outputPrefix}/model.gguf`;
  const coremlKey = `${outputPrefix}/model.mlpackage.tar`;

  const [ggufSize, coremlSize] = await Promise.all([
    headSize(ggufKey),
    headSize(coremlKey)
  ]);

  const now = new Date().toISOString();

  await ddb.send(
    new UpdateCommand({
      TableName: tableName,
      Key: { id: modelId },
      UpdateExpression:
        "SET #status = :ready, updatedAt = :updatedAt, ggufKey = :ggufKey, coremlKey = :coremlKey, sizeBytes = :size",
      ExpressionAttributeNames: {
        "#status": "status"
      },
      ExpressionAttributeValues: {
        ":ready": "ready",
        ":updatedAt": now,
        ":ggufKey": ggufKey,
        ":coremlKey": coremlKey,
        ":size": coremlSize || ggufSize || null
      }
    })
  );

  return {
    ...event,
    ggufKey,
    coremlKey,
    status: "ready"
  };
};
