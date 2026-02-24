import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, PutCommand } from "@aws-sdk/lib-dynamodb";
import { SFNClient, StartExecutionCommand } from "@aws-sdk/client-step-functions";
import { randomUUID } from "crypto";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Content-Type,Authorization,x-api-key",
  "Access-Control-Allow-Methods": "GET,POST,OPTIONS"
};

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const sfn = new SFNClient({});

const tableName = process.env.TABLE_NAME;
const bucketName = process.env.BUCKET_NAME;
const apiSecret = process.env.API_SECRET;
const stateMachineArn = process.env.STATE_MACHINE_ARN;

const unauthorized = { statusCode: 401, headers, body: JSON.stringify({ error: "unauthorized" }) };

const isAuthed = (event) => {
  const auth = event.headers?.authorization || event.headers?.Authorization;
  const apiKey = event.headers?.["x-api-key"];
  const token = auth?.startsWith("Bearer ") ? auth.substring(7) : auth;
  return apiSecret && (token === apiSecret || apiKey === apiSecret);
};

export const handler = async (event) => {
  if (event.requestContext?.http?.method === "OPTIONS") {
    return { statusCode: 200, headers, body: "" };
  }
  if (!isAuthed(event)) return unauthorized;

  try {
    const body = JSON.parse(event.body || "{}");
    const sourceUrl = (body.sourceUrl || "").trim();
    const name = (body.name || "").trim();
    const license = (body.license || "").trim();
    const quantization = (body.quantization || "").trim() || "unknown";
    const contextLength = Number(body.contextLength) || 4096;

    if (!sourceUrl || !name) {
      return {
        statusCode: 400,
        headers,
        body: JSON.stringify({ error: "sourceUrl and name are required" })
      };
    }

    const modelId = body.id?.trim() || randomUUID();
    const now = new Date().toISOString();
    const outputPrefix = `artifacts/${modelId}`;
    const sourceKey = `${outputPrefix}/source.bin`;

    await ddb.send(
      new PutCommand({
        TableName: tableName,
        Item: {
          id: modelId,
          name,
          license,
          quantization,
          contextLength,
          status: "pending",
          createdAt: now,
          updatedAt: now,
          sourceUrl,
          outputPrefix
        }
      })
    );

    await sfn.send(
      new StartExecutionCommand({
        stateMachineArn,
        input: JSON.stringify({
          modelId,
          sourceUrl,
          bucketName,
          outputPrefix,
          sourceKey
        })
      })
    );

    return {
      statusCode: 202,
      headers,
      body: JSON.stringify({ id: modelId, status: "pending" })
    };
  } catch (error) {
    console.error("ingest error", error);
    return {
      statusCode: 500,
      headers,
      body: JSON.stringify({ error: "internal error" })
    };
  }
};
