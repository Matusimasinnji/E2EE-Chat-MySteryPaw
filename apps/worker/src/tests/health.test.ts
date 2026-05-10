import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

describe("GET /health", () => {
  it("returns a successful API envelope", async () => {
    const app = createApp();
    const response = await app.request("/health", {}, createTestEnv(new TestD1Database()));
    const body = await response.json();

    expect(response.status).toBe(200);
    expect(body).toMatchObject({
      ok: true,
      data: {
        status: "ok",
        service: "e2ee-chat-worker"
      }
    });
  });
});
