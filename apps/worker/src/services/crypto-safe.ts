const encoder = new TextEncoder();

const DISALLOWED_HEADER_KEY_PARTS = ["privatekey", "secretkey", "seedphrase"] as const;
const DISALLOWED_HEADER_KEYS = new Set(["plaintext", "mnemonic"]);

const normalizeHeaderKey = (key: string) => key.toLowerCase().replace(/[\s_-]/g, "");

const assertNoDisallowedHeaderKeys = (value: unknown) => {
  if (!value || typeof value !== "object") {
    return;
  }

  if (Array.isArray(value)) {
    for (const item of value) {
      assertNoDisallowedHeaderKeys(item);
    }
    return;
  }

  for (const [key, child] of Object.entries(value)) {
    const normalizedKey = normalizeHeaderKey(key);
    const isDisallowedKey =
      DISALLOWED_HEADER_KEYS.has(normalizedKey) ||
      DISALLOWED_HEADER_KEY_PARTS.some((part) => normalizedKey.includes(part));

    if (isDisallowedKey) {
      throw new Error("header_json contains disallowed private or plaintext metadata.");
    }

    assertNoDisallowedHeaderKeys(child);
  }
};

export const bytesToBase64Url = (bytes: Uint8Array): string => {
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
};

export const base64UrlToBytes = (value: string): Uint8Array => {
  const padded = value.replaceAll("-", "+").replaceAll("_", "/").padEnd(
    Math.ceil(value.length / 4) * 4,
    "="
  );
  const binary = atob(padded);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
};

export const randomBase64Url = (bytes = 32): string => {
  const random = new Uint8Array(bytes);
  crypto.getRandomValues(random);
  return bytesToBase64Url(random);
};

export const hmacSha256Base64Url = async (secret: string, value: string): Promise<string> => {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(value));
  return bytesToBase64Url(new Uint8Array(signature));
};

export const constantTimeEqual = (left: Uint8Array, right: Uint8Array): boolean => {
  if (left.length !== right.length) {
    return false;
  }

  let diff = 0;
  for (let index = 0; index < left.length; index += 1) {
    diff |= (left[index] ?? 0) ^ (right[index] ?? 0);
  }
  return diff === 0;
};

export const assertSafeEncryptedHeader = (headerJson: string) => {
  const parsed = JSON.parse(headerJson) as unknown;
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new Error("header_json must be a JSON object.");
  }

  assertNoDisallowedHeaderKeys(parsed);
};
