import { describe, expect, it } from "vitest";
import {
  apiFailureSchema,
  createUploadUrlRequestSchema,
  loginRequestSchema,
  logoutRequestSchema,
  registerRequestSchema,
  resolveUserQuerySchema,
  searchUsersQuerySchema,
  syncQuerySchema,
  uploadDeviceKeysRequestSchema
} from "../src";

describe("shared schemas", () => {
  it("allows register without turnstile token", () => {
    const parsed = registerRequestSchema.parse({
      email: "USER@example.com",
      displayName: "User",
      deviceName: "Primary device",
      password: "password-123"
    });

    expect(parsed.email).toBe("user@example.com");
    expect(parsed.turnstileToken).toBeUndefined();
  });

  it("allows login without turnstile token", () => {
    expect(
      loginRequestSchema.safeParse({
        email: "user@example.com",
        password: "password-123"
      }).success
    ).toBe(true);
  });

  it("rejects unsupported attachment mime hints", () => {
    expect(
      createUploadUrlRequestSchema.safeParse({
        conversationId: "conversation_1",
        byteSize: 1024,
        mimeHint: "text/html"
      }).success
    ).toBe(false);
  });

  it("validates API error shape", () => {
    expect(
      apiFailureSchema.safeParse({
        ok: false,
        error: {
          code: "UNAUTHORIZED",
          message: "Authentication required",
          requestId: "req_123"
        }
      }).success
    ).toBe(true);
  });

  it("rejects logout request bodies that include token fields", () => {
    expect(logoutRequestSchema.safeParse({}).success).toBe(true);
    expect(logoutRequestSchema.safeParse({ token: "raw-session-token" }).success).toBe(false);
  });

  it("validates user email search query input", () => {
    const parsed = searchUsersQuerySchema.parse({
      email: "USER@example.com",
      limit: "3"
    });

    expect(parsed.email).toBe("user@example.com");
    expect(parsed.limit).toBe(3);
    expect(searchUsersQuerySchema.safeParse({ email: "ab" }).success).toBe(false);
  });

  it("validates user resolving by email or contact code", () => {
    expect(
      resolveUserQuerySchema.parse({
        kind: "contactCode",
        value: "ab12cd34"
      })
    ).toMatchObject({ kind: "contactCode", value: "AB12CD34" });

    expect(
      resolveUserQuerySchema.safeParse({
        kind: "phone",
        value: "123"
      }).success
    ).toBe(false);
  });

  it("validates device key upload public fields only", () => {
    expect(
      uploadDeviceKeysRequestSchema.safeParse({
        keyId: "key_1",
        identityPublicKey: "ed25519:public-key",
        identityAlgorithm: "Ed25519",
        encryptionPublicKey: "x25519:public-key",
        encryptionAlgorithm: "X25519",
        publicFingerprint: "AA:BB:CC:DD",
        createdAt: 1700000000000
      }).success
    ).toBe(true);

    expect(
      uploadDeviceKeysRequestSchema.safeParse({
        keyId: "key_1",
        identityPublicKey: "ed25519:public-key",
        identityAlgorithm: "Ed25519",
        encryptionPublicKey: "x25519:public-key",
        encryptionAlgorithm: "X25519",
        publicFingerprint: "AA:BB:CC:DD",
        createdAt: 1700000000000,
        privateKey: "client-private-key"
      }).success
    ).toBe(false);
  });

  it("validates sync query input", () => {
    const parsed = syncQuerySchema.parse({ since: "1700000000000", limit: "50" });

    expect(parsed.since).toBe(1700000000000);
    expect(parsed.limit).toBe(50);
    expect(syncQuerySchema.safeParse({ since: "-1" }).success).toBe(false);
    expect(syncQuerySchema.safeParse({ limit: "101" }).success).toBe(false);
  });
});
