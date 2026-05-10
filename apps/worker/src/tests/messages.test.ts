import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

describe("message routes", () => {
  it("rejects plaintext fields in POST /messages", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "alice@example.com",
          displayName: "Alice",
          deviceName: "Alice device",
          password: "password-123"
        })
      },
      env
    );

    const response = await app.request(
      "/messages",
      {
        method: "POST",
        headers: {
          Cookie: register.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          conversationId: "conv_1",
          senderDeviceId: "dev_1",
          ciphertext: "ciphertext",
          nonce: "nonce",
          headerJson: "{}",
          plaintext: "hello"
        })
      },
      env
    );

    expect(response.status).toBe(422);
  });
});
