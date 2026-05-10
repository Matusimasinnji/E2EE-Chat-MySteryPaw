import { describe, expect, it } from "vitest";
import { createMessageRequestSchema, loginRequestSchema, registerRequestSchema } from "@e2ee-chat/shared";

describe("Worker API schemas", () => {
  it("allows register without turnstileToken", () => {
    expect(
      registerRequestSchema.safeParse({
        email: "user@example.com",
        displayName: "User",
        deviceName: "Primary device",
        password: "password-123"
      }).success
    ).toBe(true);
  });

  it("allows login without turnstileToken", () => {
    expect(
      loginRequestSchema.safeParse({
        email: "user@example.com",
        password: "password-123"
      }).success
    ).toBe(true);
  });

  it("rejects plaintext fields in message requests", () => {
    expect(
      createMessageRequestSchema.safeParse({
        conversationId: "conv_1",
        senderDeviceId: "dev_1",
        ciphertext: "ciphertext",
        nonce: "nonce",
        headerJson: "{}",
        plaintext: "hello"
      }).success
    ).toBe(false);
  });
});
