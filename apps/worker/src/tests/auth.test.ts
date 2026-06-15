import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

type ApiBody = {
  ok: boolean;
  error?: {
    code: string;
    message: string;
    requestId: string;
  };
};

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

describe("auth routes", () => {
  it("registers without turnstileToken when TURNSTILE_ENABLED=false", async () => {
    const db = new TestD1Database();
    const response = await createApp().request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      createTestEnv(db)
    );
    const body = (await response.json()) as ApiBody;

    expect(response.status).toBe(201);
    expect(body).toMatchObject({ ok: true });
    const cookie = response.headers.get("Set-Cookie") ?? "";
    expect(cookie).toContain("e2ee_session=");
    expect(cookie).toContain("SameSite=Lax");
    expect(hasCookieAttribute(cookie, "Secure")).toBe(false);
  });

  it("sets cross-site production session cookies with SameSite=None and Secure", async () => {
    const db = new TestD1Database();
    const response = await createApp().request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      { ...createTestEnv(db), COOKIE_SECURE: "true" }
    );

    const cookie = response.headers.get("Set-Cookie") ?? "";
    expect(response.status).toBe(201);
    expect(cookie).toContain("e2ee_session=");
    expect(cookie).toContain("SameSite=None");
    expect(hasCookieAttribute(cookie, "Secure")).toBe(true);
    expect(cookie).toContain("HttpOnly");
    expect(cookie).toContain("Path=/");
  });

  it("logs in without turnstileToken when TURNSTILE_ENABLED=false", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      env
    );

    const response = await app.request(
      "/auth/login",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: registerBody.email,
          password: registerBody.password
        })
      },
      env
    );

    expect(response.status).toBe(200);
    expect(response.headers.get("Set-Cookie")).toContain("e2ee_session=");
  });

  it("creates a guest session with a server allocated contact code", async () => {
    const db = new TestD1Database();
    const response = await createApp().request(
      "/auth/guest",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ deviceName: "Guest phone" })
      },
      createTestEnv(db)
    );
    const body = (await response.json()) as {
      ok: true;
      data: { user: { contactCode: string; isGuest: boolean } };
    };

    expect(response.status).toBe(201);
    expect(response.headers.get("Set-Cookie")).toContain("e2ee_session=");
    expect(body.data.user.isGuest).toBe(true);
    expect(body.data.user.contactCode).toMatch(/^[A-Z2-9]{8}$/);
    expect(db.users[0]?.contact_code).toBe(body.data.user.contactCode);
  });

  it("allows native clients without Origin to create a guest session in production", async () => {
    const db = new TestD1Database();
    const response = await createApp().request(
      "/auth/guest",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ deviceName: "Guest phone" })
      },
      { ...createTestEnv(db), APP_ENV: "production" }
    );

    expect(response.status).toBe(201);
    expect(response.headers.get("Set-Cookie")).toContain("e2ee_session=");
  });

  it("still rejects browser cross-site auth requests from disallowed origins", async () => {
    const db = new TestD1Database();
    const response = await createApp().request(
      "/auth/guest",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: "https://evil.example",
          "Sec-Fetch-Site": "cross-site"
        },
        body: JSON.stringify({ deviceName: "Guest phone" })
      },
      { ...createTestEnv(db), APP_ENV: "production" }
    );
    const body = (await response.json()) as ApiBody;

    expect(response.status).toBe(403);
    expect(body).toMatchObject({
      ok: false,
      error: {
        code: "CSRF_ORIGIN_DENIED",
        message: "Request origin is not allowed."
      }
    });
  });

  it("rejects cookie-authenticated requests with Origin null", async () => {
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

    const cookie = register.headers.get("Set-Cookie");
    expect(cookie).toBeTruthy();

    const response = await app.request(
      "/auth/logout",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: "null",
          Cookie: cookie ?? ""
        },
        body: "{}"
      },
      env
    );
    const body = (await response.json()) as ApiBody;

    expect(response.status).toBe(403);
    expect(body).toMatchObject({
      ok: false,
      error: {
        code: "CSRF_ORIGIN_DENIED",
        message: "Request origin is not allowed."
      }
    });
  });

  it("rejects protected routes without a session", async () => {
    const response = await createApp().request("/me", {}, createTestEnv(new TestD1Database()));
    const body = (await response.json()) as ApiBody;

    expect(response.status).toBe(401);
    expect(body).toMatchObject({
      ok: false,
      error: {
        code: "UNAUTHORIZED",
        message: "Authentication required."
      }
    });
    expect(body.error?.requestId).toEqual(expect.any(String));
  });

  it("stores only token_hash, not the raw session token", async () => {
    const db = new TestD1Database();
    const response = await createApp().request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      createTestEnv(db)
    );

    const setCookie = response.headers.get("Set-Cookie") ?? "";
    const token = setCookie.match(/e2ee_session=([^;]+)/)?.[1];

    expect(token).toBeTruthy();
    expect(db.sessions).toHaveLength(1);
    expect(db.sessions[0]?.token_hash).toBeTruthy();
    expect(db.sessions[0]?.token_hash).not.toBe(token);
  });

  it("logs out with an empty schema-validated body", async () => {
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
    const response = await app.request(
      "/auth/logout",
      {
        method: "POST",
        headers: { Cookie: cookie }
      },
      env
    );

    expect(response.status).toBe(200);
    expect(db.sessions[0]?.revoked_at).toEqual(expect.any(Number));
  });

  it("rejects logout bodies that try to submit tokens", async () => {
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
    const response = await app.request(
      "/auth/logout",
      {
        method: "POST",
        headers: {
          Cookie: cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({ token: "raw-session-token" })
      },
      env
    );
    const body = (await response.json()) as ApiBody;

    expect(response.status).toBe(422);
    expect(body).toMatchObject({
      ok: false,
      error: {
        code: "VALIDATION_ERROR"
      }
    });
    expect(db.sessions[0]?.revoked_at).toBeNull();
  });

  it("does not return register debug internals when X-Debug-Register is present", async () => {
    const db = new TestD1Database();
    const response = await createApp().request(
      "/auth/register",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Debug-Register": "1"
        },
        body: JSON.stringify({ ...registerBody, turnstileToken: "test-token" })
      },
      { ...createTestEnv(db), TURNSTILE_ENABLED: "true", TURNSTILE_SECRET_KEY: undefined }
    );
    const body = (await response.json()) as ApiBody & { debug?: unknown };
    const serialized = JSON.stringify(body);

    expect(response.status).toBe(500);
    expect(body).toMatchObject({
      ok: false,
      error: {
        code: "INTERNAL_ERROR",
        message: "An unexpected error occurred."
      }
    });
    expect(body.debug).toBeUndefined();
    expect(serialized).not.toContain("register.");
    expect(serialized).not.toContain("TURNSTILE_NOT_CONFIGURED");
  });

  it("rate limits repeated login attempts from the same client IP", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody)
      },
      env
    );

    let lastResponse: Response | null = null;
    for (let attempt = 0; attempt < 13; attempt += 1) {
      lastResponse = await app.request(
        "/auth/login",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "CF-Connecting-IP": "198.51.100.10"
          },
          body: JSON.stringify({
            email: registerBody.email,
            password: "wrong-password"
          })
        },
        env
      );
    }

    const body = (await lastResponse?.json()) as ApiBody;
    expect(lastResponse?.status).toBe(429);
    expect(lastResponse?.headers.get("Retry-After")).toBeTruthy();
    expect(body).toMatchObject({
      ok: false,
      error: {
        code: "RATE_LIMITED"
      }
    });
  });
});
