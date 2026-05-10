import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

const registerBody = {
  email: "user@example.com",
  displayName: "User",
  deviceName: "Primary device",
  password: "password-123"
};

const hasCookieAttribute = (cookie: string, attribute: string) =>
  cookie
    .split(";")
    .map((part) => part.trim().toLowerCase())
    .includes(attribute.toLowerCase());

describe("session handling", () => {
  it("revokes the current session on logout", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      env
    );
    const cookie = register.headers.get("Set-Cookie") ?? "";

    const logout = await app.request(
      "/auth/logout",
      {
        method: "POST",
        headers: { Cookie: cookie }
      },
      env
    );

    expect(logout.status).toBe(200);
    expect(db.sessions[0]?.revoked_at).toEqual(expect.any(Number));
  });

  it("clears local session cookies with matching SameSite=Lax settings", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      env
    );

    const logout = await app.request(
      "/auth/logout",
      {
        method: "POST",
        headers: { Cookie: register.headers.get("Set-Cookie") ?? "" }
      },
      env
    );
    const cookie = logout.headers.get("Set-Cookie") ?? "";

    expect(logout.status).toBe(200);
    expect(cookie).toContain("e2ee_session=");
    expect(cookie).toContain("SameSite=Lax");
    expect(cookie).toContain("Path=/");
    expect(hasCookieAttribute(cookie, "Secure")).toBe(false);
  });

  it("clears production session cookies with matching SameSite=None and Secure settings", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = { ...createTestEnv(db), COOKIE_SECURE: "true" };

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      env
    );

    const logout = await app.request(
      "/auth/logout",
      {
        method: "POST",
        headers: { Cookie: register.headers.get("Set-Cookie") ?? "" }
      },
      env
    );
    const cookie = logout.headers.get("Set-Cookie") ?? "";

    expect(logout.status).toBe(200);
    expect(cookie).toContain("e2ee_session=");
    expect(cookie).toContain("SameSite=None");
    expect(cookie).toContain("Path=/");
    expect(hasCookieAttribute(cookie, "Secure")).toBe(true);
  });
});
