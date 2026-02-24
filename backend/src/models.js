import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, ScanCommand } from "@aws-sdk/lib-dynamodb";
import { S3Client, GetObjectCommand } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Content-Type,Authorization,x-api-key",
  "Access-Control-Allow-Methods": "GET,POST,OPTIONS"
};

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const s3 = new S3Client({});

const tableName = process.env.TABLE_NAME;
const bucketName = process.env.BUCKET_NAME;
const apiSecret = process.env.API_SECRET;

const requireAuth = (event) => {
  if (!apiSecret) return false;
  const auth = event.headers?.authorization || event.headers?.Authorization;
  const apiKey = event.headers?.["x-api-key"];
  const token = auth?.startsWith("Bearer ") ? auth.substring(7) : auth;
  return token === apiSecret || apiKey === apiSecret;
};

const presignIfReady = async (item, authed) => {
  if (!authed || item.status !== "ready") return {};
  const urls = {};
  if (item.coremlKey) {
    urls.coremlUrl = await getSignedUrl(
      s3,
      new GetObjectCommand({ Bucket: bucketName, Key: item.coremlKey }),
      { expiresIn: 900 }
    );
  }
  if (item.ggufKey) {
    urls.ggufUrl = await getSignedUrl(
      s3,
      new GetObjectCommand({ Bucket: bucketName, Key: item.ggufKey }),
      { expiresIn: 900 }
    );
  }
  return urls;
};

export const handler = async (event) => {
  if (event.requestContext?.http?.method === "OPTIONS") {
    return { statusCode: 200, headers, body: "" };
  }

  try {
    const authed = requireAuth(event);
    const scan = await ddb.send(
      new ScanCommand({ TableName: tableName, Limit: 100 })
    );

    const models = await Promise.all(
      (scan.Items || []).map(async (item) => {
        const urls = await presignIfReady(item, authed);
        return {
          id: item.id,
          name: item.name,
          license: item.license,
          quantization: item.quantization,
          contextLength: item.contextLength,
          sizeBytes: item.sizeBytes,
          status: item.status,
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
          output: {
            coreml: item.coremlKey ? { key: item.coremlKey, url: urls.coremlUrl } : undefined,
            gguf: item.ggufKey ? { key: item.ggufKey, url: urls.ggufUrl } : undefined
          }
        };
      })
    );

    return {
      statusCode: 200,
      headers,
      body: JSON.stringify({ models })
    };
  } catch (error) {
    console.error("list models error", error);
    return {
      statusCode: 500,
      headers,
      body: JSON.stringify({ error: "internal error" })
    };
  }
};
