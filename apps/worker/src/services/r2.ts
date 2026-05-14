import type { Bindings } from "../env";

const encoder = new TextEncoder();
const presignTtlSeconds = 300;

export const buildAttachmentObjectKey = (attachmentId: string) =>
  `attachments/${attachmentId}/${randomBase64Url(24)}.bin`;

export type PresignedUrlResult = {
  uploadUrl?: string;
  downloadUrl?: string;
  uploadMethod?: "PUT";
  expiresInSeconds: number;
};

export const createPresignedUploadUrl = async (
  env: Bindings,
  objectKey: string
): Promise<PresignedUrlResult> => {
  const url = await presignR2Url(env, "PUT", objectKey, presignTtlSeconds);
  return {
    uploadUrl: url,
    uploadMethod: "PUT",
    expiresInSeconds: presignTtlSeconds
  };
};

export const createPresignedDownloadUrl = async (
  env: Bindings,
  objectKey: string
): Promise<PresignedUrlResult> => {
  const url = await presignR2Url(env, "GET", objectKey, presignTtlSeconds);
  return {
    downloadUrl: url,
    expiresInSeconds: presignTtlSeconds
  };
};

const presignR2Url = async (
  env: Bindings,
  method: "PUT" | "GET",
  objectKey: string,
  expiresInSeconds: number
) => {
  if (env.APP_ENV === "test") {
    return `https://test-r2.invalid/${encodeURIComponent(objectKey)}?method=${method}`;
  }

  const accountId = cleanEnv(env.R2_ACCOUNT_ID);
  const accessKeyId = cleanEnv(env.R2_ACCESS_KEY_ID);
  const secretAccessKey = cleanEnv(env.R2_SECRET_ACCESS_KEY);
  const bucketName = cleanEnv(env.R2_BUCKET_NAME);
  if (!accountId || !accessKeyId || !secretAccessKey || !bucketName) {
    throw new Error("R2 presign credentials are not configured.");
  }

  const now = new Date();
  const amzDate = toAmzDate(now);
  const dateStamp = amzDate.slice(0, 8);
  const region = "auto";
  const service = "s3";
  const host = `${accountId}.r2.cloudflarestorage.com`;
  const scope = `${dateStamp}/${region}/${service}/aws4_request`;
  const canonicalUri = `/${encodePathSegment(bucketName)}/${encodeObjectKey(objectKey)}`;
  const credential = `${accessKeyId}/${scope}`;
  const queryParams: Array<[string, string]> = [
    ["X-Amz-Algorithm", "AWS4-HMAC-SHA256"],
    ["X-Amz-Content-Sha256", "UNSIGNED-PAYLOAD"],
    ["X-Amz-Credential", credential],
    ["X-Amz-Date", amzDate],
    ["X-Amz-Expires", String(expiresInSeconds)],
    ["X-Amz-SignedHeaders", "host"]
  ];
  const canonicalQueryString = canonicalQuery(queryParams);
  const canonicalHeaders = `host:${host}\n`;
  const signedHeaders = "host";
  const canonicalRequest = [
    method,
    canonicalUri,
    canonicalQueryString,
    canonicalHeaders,
    signedHeaders,
    "UNSIGNED-PAYLOAD"
  ].join("\n");
  const stringToSign = [
    "AWS4-HMAC-SHA256",
    amzDate,
    scope,
    await sha256Hex(canonicalRequest)
  ].join("\n");
  const signingKey = await getSignatureKey(secretAccessKey, dateStamp, region, service);
  const signature = bytesToHex(await hmacBytes(signingKey, stringToSign));

  return `https://${host}${canonicalUri}?${canonicalQueryString}&X-Amz-Signature=${signature}`;
};

const getSignatureKey = async (
  secretAccessKey: string,
  dateStamp: string,
  region: string,
  service: string
) => {
  const kDate = await hmacBytes(encoder.encode(`AWS4${secretAccessKey}`), dateStamp);
  const kRegion = await hmacBytes(kDate, region);
  const kService = await hmacBytes(kRegion, service);
  return hmacBytes(kService, "aws4_request");
};

const hmacBytes = async (keyBytes: Uint8Array, value: string) => {
  const key = await crypto.subtle.importKey(
    "raw",
    keyBytes,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  return new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(value)));
};

const sha256Hex = async (value: string) =>
  bytesToHex(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))));

const toAmzDate = (date: Date) =>
  date.toISOString().replace(/[:-]|\.\d{3}/g, "");

const cleanEnv = (value?: string) => value?.replace(/^\uFEFF/, "").trim();

const canonicalQuery = (params: Array<[string, string]>) =>
  params
    .map(([key, value]) => [encodeRfc3986(key), encodeRfc3986(value)] as const)
    .sort(([left], [right]) => left.localeCompare(right))
    .map(([key, value]) => `${key}=${value}`)
    .join("&");

const encodeObjectKey = (key: string) => key.split("/").map(encodePathSegment).join("/");

const encodePathSegment = (value: string) => encodeRfc3986(value);

const encodeRfc3986 = (value: string) =>
  encodeURIComponent(value).replace(/[!'()*]/g, (char) =>
    `%${char.charCodeAt(0).toString(16).toUpperCase()}`
  );

const bytesToHex = (bytes: Uint8Array) =>
  [...bytes].map((byte) => byte.toString(16).padStart(2, "0")).join("");

const randomBase64Url = (length: number) => {
  const bytes = new Uint8Array(length);
  crypto.getRandomValues(bytes);
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
};
