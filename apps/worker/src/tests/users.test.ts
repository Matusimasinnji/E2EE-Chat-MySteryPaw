import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

describe("user search routes", () => {
  it("searches users by email without returning the requester", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const alice = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "alice@example.com",
          displayName: "Alice",
          deviceName: "Alice phone",
          password: "password-123"
        })
      },
      env
    );
    await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "bob@example.com",
          displayName: "Bob",
          deviceName: "Bob phone",
          password: "password-123"
        })
      },
      env
    );

    const response = await app.request(
      "/users/search?email=example&limit=5",
      {
        headers: { Cookie: alice.headers.get("Set-Cookie") ?? "" }
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: { users: Array<{ email: string; displayName: string }> };
    };

    expect(response.status).toBe(200);
    expect(body.data.users).toMatchObject([{ email: "bob@example.com", displayName: "Bob" }]);
  });

  it("rejects invalid search queries", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const session = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "alice@example.com",
          displayName: "Alice",
          deviceName: "Alice phone",
          password: "password-123"
        })
      },
      env
    );

    const response = await app.request(
      "/users/search?email=ab",
      {
        headers: { Cookie: session.headers.get("Set-Cookie") ?? "" }
      },
      env
    );

    expect(response.status).toBe(422);
  });

  it("resolves users by contact code", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const alice = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "alice@example.com",
          displayName: "Alice",
          deviceName: "Alice phone",
          password: "password-123"
        })
      },
      env
    );
    await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: "bob@example.com",
          displayName: "Bob",
          deviceName: "Bob phone",
          password: "password-123"
        })
      },
      env
    );

    const bobCode = db.users.find((user) => user.email === "bob@example.com")?.contact_code;
    const response = await app.request(
      `/users/resolve?kind=contactCode&value=${bobCode}`,
      {
        headers: { Cookie: alice.headers.get("Set-Cookie") ?? "" }
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: { user: { email: string; contactCode: string } };
    };

    expect(response.status).toBe(200);
    expect(body.data.user.email).toBe("bob@example.com");
    expect(body.data.user.contactCode).toBe(bobCode);
  });
});
