import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

const registerBody = (email: string, displayName: string) => ({
  email,
  displayName,
  deviceName: `${displayName} device`,
  password: "password-123"
});

const keyBody = (label: string) => ({
  keyId: `key_${label}_v1`,
  identityPublicKey: `ed25519:${label}-identity-public-key`,
  identityAlgorithm: "Ed25519",
  encryptionPublicKey: `x25519:${label}-encryption-public-key`,
  encryptionAlgorithm: "X25519",
  publicFingerprint: `${label.toUpperCase()}:FINGERPRINT`,
  createdAt: 1_700_000_000_000
});

describe("conversation member key routes", () => {
  it("returns member device public keys for conversation members", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const alice = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );
    const bob = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("bob@example.com", "Bob"))
      },
      env
    );

    await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: alice.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify(keyBody("alice"))
      },
      env
    );
    await app.request(
      "/me/device-keys",
      {
        method: "POST",
        headers: {
          Cookie: bob.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify(keyBody("bob"))
      },
      env
    );

    const bobUserId = db.users.find((user) => user.email === "bob@example.com")?.id;
    const conversation = await app.request(
      "/conversations",
      {
        method: "POST",
        headers: {
          Cookie: alice.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          title: "Alice and Bob",
          memberUserIds: [bobUserId]
        })
      },
      env
    );
    const conversationBody = (await conversation.json()) as {
      ok: true;
      data: { conversation: { id: string } };
    };

    const response = await app.request(
      `/conversations/${conversationBody.data.conversation.id}/member-keys`,
      {
        headers: { Cookie: alice.headers.get("Set-Cookie") ?? "" }
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: {
        members: Array<{
          userId: string;
          devices: Array<{
            keyId: string;
            encryptionPublicKey: string;
            publicFingerprint: string;
            isActive: boolean;
          }>;
        }>;
      };
    };

    expect(response.status).toBe(200);
    expect(body.data.members).toHaveLength(2);
    expect(body.data.members.flatMap((member) => member.devices)).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ encryptionPublicKey: keyBody("alice").encryptionPublicKey }),
        expect.objectContaining({ encryptionPublicKey: keyBody("bob").encryptionPublicKey })
      ])
    );
    expect(body.data.members.flatMap((member) => member.devices)).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ keyId: "key_alice_v1", isActive: true }),
        expect.objectContaining({ keyId: "key_bob_v1", isActive: true })
      ])
    );
  });

  it("returns 403 when a non-member requests conversation member keys", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const alice = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("alice@example.com", "Alice"))
      },
      env
    );
    await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("bob@example.com", "Bob"))
      },
      env
    );
    const carol = await app.request(
      "/auth/register",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(registerBody("carol@example.com", "Carol"))
      },
      env
    );

    const bobUserId = db.users.find((user) => user.email === "bob@example.com")?.id;
    const conversation = await app.request(
      "/conversations",
      {
        method: "POST",
        headers: {
          Cookie: alice.headers.get("Set-Cookie") ?? "",
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          title: "Alice and Bob",
          memberUserIds: [bobUserId]
        })
      },
      env
    );
    const conversationBody = (await conversation.json()) as {
      ok: true;
      data: { conversation: { id: string } };
    };

    const response = await app.request(
      `/conversations/${conversationBody.data.conversation.id}/member-keys`,
      {
        headers: { Cookie: carol.headers.get("Set-Cookie") ?? "" }
      },
      env
    );

    expect(response.status).toBe(403);
  });
});
