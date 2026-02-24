import { S3Client, PutObjectCommand } from "@aws-sdk/client-s3";
import { Readable } from "stream";

const s3 = new S3Client({});

export const handler = async (event) => {
  const { sourceUrl, bucketName, sourceKey, modelId, outputPrefix } = event;
  if (!sourceUrl || !bucketName || !sourceKey) {
    throw new Error("sourceUrl, bucketName, and sourceKey are required");
  }

  const response = await fetch(sourceUrl);
  if (!response.ok) {
    throw new Error(`download failed ${response.status} ${response.statusText}`);
  }

  const bodyStream = response.body
    ? Readable.fromWeb(response.body)
    : Readable.from(Buffer.from(await response.arrayBuffer()));

  await s3.send(
    new PutObjectCommand({
      Bucket: bucketName,
      Key: sourceKey,
      Body: bodyStream
    })
  );

  return {
    ...event,
    modelId,
    outputPrefix,
    sourceKey
  };
};
