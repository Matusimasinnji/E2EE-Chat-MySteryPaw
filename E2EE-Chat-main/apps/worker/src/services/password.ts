import {
  base64UrlToBytes,
  bytesToBase64Url,
  constantTimeEqual,
  randomBase64Url
} from "./crypto-safe";

const encoder = new TextEncoder();

const PASSWORD_ALGORITHM = "PBKDF2-SHA256";
const PASSWORD_PARAMS = {
  iterations: 100000,
  hash: "SHA-256",
  keyLengthBytes: 32
};

const derivePasswordHash = async (
  password: string,
  salt: Uint8Array,
  iterations: number
): Promise<Uint8Array> => {
  const passwordKey = await crypto.subtle.importKey(
    "raw",
    encoder.encode(password),
    { name: "PBKDF2" },
    false,
    ["deriveBits", "deriveKey"]
  );
  const algorithm = {
    name: "PBKDF2",
    salt,
    iterations,
    hash: "SHA-256"
  };

  try {
    const bits = await crypto.subtle.deriveBits(
      algorithm,
      passwordKey,
      PASSWORD_PARAMS.keyLengthBytes * 8
    );
    return new Uint8Array(bits);
  } catch (error) {
    if (!(error instanceof DOMException) || error.name !== "NotSupportedError") {
      throw error;
    }

    const derivedKey = await crypto.subtle.deriveKey(
      algorithm,
      passwordKey,
      { name: "HMAC", hash: "SHA-256", length: PASSWORD_PARAMS.keyLengthBytes * 8 },
      true,
      ["sign"]
    );
    const rawKey = await crypto.subtle.exportKey("raw", derivedKey);
    return new Uint8Array(rawKey as ArrayBuffer);
  }
};

export type PasswordRecord = {
  passwordHash: string;
  passwordSalt: string;
  passwordAlgorithm: string;
  passwordParamsJson: string;
};

export const hashPassword = async (password: string): Promise<PasswordRecord> => {
  const passwordSalt = randomBase64Url(16);
  const hash = await derivePasswordHash(
    password,
    base64UrlToBytes(passwordSalt),
    PASSWORD_PARAMS.iterations
  );

  return {
    passwordHash: bytesToBase64Url(hash),
    passwordSalt,
    passwordAlgorithm: PASSWORD_ALGORITHM,
    passwordParamsJson: JSON.stringify(PASSWORD_PARAMS)
  };
};

export const verifyPassword = async (
  password: string,
  record: PasswordRecord
): Promise<boolean> => {
  if (record.passwordAlgorithm !== PASSWORD_ALGORITHM) {
    return false;
  }

  const params = JSON.parse(record.passwordParamsJson) as { iterations?: number };
  const iterations = params.iterations;
  if (typeof iterations !== "number" || !Number.isInteger(iterations) || iterations <= 0) {
    return false;
  }
  const iterationCount = iterations;

  const candidate = await derivePasswordHash(
    password,
    base64UrlToBytes(record.passwordSalt),
    iterationCount
  );

  return constantTimeEqual(candidate, base64UrlToBytes(record.passwordHash));
};
