import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { createApp } from "../app";
import { DEVICE_KEYS_REQUIRED_COLUMNS } from "../db/queries";
import { createTestEnv, TestD1Database } from "./test-db";

const registerBody = (email: string, displayName: string) => ({
  email,
  displayName,
  deviceName: `${displayName} device`,
  password: "password-123"
});

const publicKeysBody = {
  keyId: "key_alice_v1",
  identityPublicKey: "ed25519:test-identity-public-key",
  identityAlgorithm: "Ed25519",
  encryptionPublicKey: "x25519:test-encryption-public-key",
  encryptionAlgorithm: "X25519",
  publicFingerprint: "AA:BB:CC:DD",
  createdAt: 1_700_000_000_000
};

describe("device key routes", () => {
  it("stores uploaded public device keys for the current user", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );

    const response = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: register.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify(publicKeysBody)
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: { device: { id: string; keyId: string; publicFingerprint: string } };
    };

    expect(response.status).toBe(201);
    expect(body.data.device.id).toMatch(/^dev_/);
    expect(body.data.device).toMatchObject({
      keyId: publicKeysBody.keyId,
      publicFingerprint: publicKeysBody.publicFingerprint
    });
    expect(db.deviceKeys).toHaveLength(1);
    expect(db.deviceKeys[0]).toMatchObject({
      id: publicKeysBody.keyId,
      user_id: db.users[0]?.id,
      identity_public_key: publicKeysBody.identityPublicKey,
      identity_algorithm: "Ed25519",
      encryption_public_key: publicKeysBody.encryptionPublicKey,
      encryption_algorithm: "X25519",
      public_fingerprint: publicKeysBody.publicFingerprint,
      is_active: 1,
      revoked_at: null
    });
  });

  it("keeps device key history and only one active key per device", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );

    const first = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: register.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify(publicKeysBody)
      },
      env
    );
    const firstBody = (await first.json()) as { ok: true; data: { device: { id: string } } };

    const secondBody = {
      ...publicKeysBody,
      keyId: "key_alice_v2",
      deviceId: firstBody.data.device.id,
      identityPublicKey: "ed25519:test-identity-public-key-v2",
      encryptionPublicKey: "x25519:test-encryption-public-key-v2",
      publicFingerprint: "EE:FF:00:11",
      createdAt: 1_700_000_100_000
    };
    const second = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: register.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify(secondBody)
      },
      env
    );

    expect(second.status).toBe(201);
    expect(db.deviceKeys).toHaveLength(2);
    expect(db.deviceKeys.filter((key) => key.is_active === 1)).toHaveLength(1);
    expect(db.deviceKeys.find((key) => key.id === publicKeysBody.keyId)).toMatchObject({
      is_active: 0,
      revoked_at: expect.any(Number)
    });
    expect(db.deviceKeys.find((key) => key.id === secondBody.keyId)).toMatchObject({
      is_active: 1,
      revoked_at: null,
      encryption_public_key: secondBody.encryptionPublicKey
    });
  });

  it("returns only public active device keys without sensitive fields", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );
    const cookie = register.headers.get("Set-Cookie") ?? "";

    const first = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          ...publicKeysBody,
          keySignature: "signature-v1-public-test"
        })
      },
      env
    );
    const firstBody = (await first.json()) as { ok: true; data: { device: { id: string } } };
    const secondBody = {
      ...publicKeysBody,
      keyId: "key_alice_v2",
      deviceId: firstBody.data.device.id,
      identityPublicKey: "ed25519:test-identity-public-key-v2",
      encryptionPublicKey: "x25519:test-encryption-public-key-v2",
      publicFingerprint: "EE:FF:00:11",
      keySignature: "signature-v2-public-test",
      createdAt: 1_700_000_100_000
    };

    const second = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify(secondBody)
      },
      env
    );
    expect(second.status).toBe(201);

    const response = await app.request(
      `/users/${db.users[0]?.id}/device-keys/public`,
      {
        method: "GET",
        headers: { Cookie: cookie }
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: {
        userId: string;
        deviceKeys: Array<Record<string, unknown>>;
      };
    };

    expect(response.status).toBe(200);
    expect(body.data.userId).toBe(db.users[0]?.id);
    expect(body.data.deviceKeys).toHaveLength(1);
    expect(body.data.deviceKeys[0]).toMatchObject({
      userId: db.users[0]?.id,
      deviceId: firstBody.data.device.id,
      keyId: secondBody.keyId,
      identityPublicKey: secondBody.identityPublicKey,
      identityAlgorithm: secondBody.identityAlgorithm,
      encryptionPublicKey: secondBody.encryptionPublicKey,
      encryptionAlgorithm: secondBody.encryptionAlgorithm,
      publicFingerprint: secondBody.publicFingerprint,
      keySignature: secondBody.keySignature,
      createdAt: secondBody.createdAt
    });

    const publicKey = body.data.deviceKeys[0];
    for (const field of [
      "privateKey",
      "private_key",
      "secretKey",
      "secret_key",
      "session",
      "sessionId",
      "session_id",
      "email",
      "password",
      "passwordHash",
      "password_hash",
      "token"
    ]) {
      expect(publicKey).not.toHaveProperty(field);
      expect(JSON.stringify(body)).not.toContain(field);
    }
  });

  it("refreshes signature metadata when the same device key is uploaded again", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );
    const cookie = register.headers.get("Set-Cookie") ?? "";

    const first = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          ...publicKeysBody,
          keySignature: "old-signature-created-before-device-id"
        })
      },
      env
    );
    const firstBody = (await first.json()) as { ok: true; data: { device: { id: string } } };

    const second = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          ...publicKeysBody,
          deviceId: firstBody.data.device.id,
          keySignature: "signature-created-with-real-device-id"
        })
      },
      env
    );

    expect(second.status).toBe(201);
    expect(db.deviceKeys).toHaveLength(1);
    expect(db.deviceKeys[0]).toMatchObject({
      id: publicKeysBody.keyId,
      device_id: firstBody.data.device.id,
      key_signature: "signature-created-with-real-device-id",
      is_active: 1,
      revoked_at: null
    });
  });

  it("rejects private key fields in device key uploads", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );

    const response = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: register.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          ...publicKeysBody,
          privateKey: "client-private-key"
        })
      },
      env
    );

    expect(response.status).toBe(422);
    expect(db.deviceKeys).toHaveLength(0);
  });

  it("rejects secret key fields in device key uploads", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );

    const response = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: register.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          ...publicKeysBody,
          secretKey: "client-secret-key"
        })
      },
      env
    );

    expect(response.status).toBe(422);
    expect(db.deviceKeys).toHaveLength(0);
  });

  it("rejects device key uploads without publicFingerprint", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const register = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );
    const { publicFingerprint: _publicFingerprint, ...bodyWithoutFingerprint } = publicKeysBody;

    const response = await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: register.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify(bodyWithoutFingerprint)
      },
      env
    );

    expect(response.status).toBe(422);
    expect(db.deviceKeys).toHaveLength(0);
  });

  it("keeps the D1 device_keys schema aligned with worker queries", () => {
    const migrations = [
      readFileSync(
        new URL("../../../../packages/db/migrations/0001_initial.sql", import.meta.url),
        "utf8"
      ),
      readFileSync(
        new URL(
          "../../../../packages/db/migrations/0002_device_keys_schema_fix.sql",
          import.meta.url
        ),
        "utf8"
      )
    ].join("\n");

    for (const column of DEVICE_KEYS_REQUIRED_COLUMNS) {
      expect(migrations).toContain(column);
    }
    expect(migrations).toContain("idx_device_keys_one_active_per_device");
  });
});
