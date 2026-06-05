import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

const register = async (
  app: ReturnType<typeof createApp>,
  env: ReturnType<typeof createTestEnv>,
  email: string,
  displayName: string
) => {
  const response = await app.request(
    "/auth/register",
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email,
        displayName,
        deviceName: `${displayName} device`,
        password: "password-123"
      })
    },
    env
  );
  const body = (await response.json()) as {
    ok: true;
    data: { user: { id: string }; device: { id: string } };
  };
  return {
    cookie: response.headers.get("Set-Cookie") ?? "",
    userId: body.data.user.id,
    deviceId: body.data.device.id
  };
};

const sessionTokenFromCookie = (cookie: string) =>
  cookie.match(/e2ee_session=([^;]+)/)?.[1] ?? "";

const envelope = (userId: string, deviceId: string, version: number) => ({
  recipientUserId: userId,
  recipientDeviceId: deviceId,
  recipientKeyId: `key_${deviceId}_1`,
  encryptedGroupKey: `sealed-group-key-${userId}-${version}`,
  algorithm: "X25519+HKDF+ChaCha20Poly1305"
});

const seedActiveDeviceKey = (
  db: TestD1Database,
  account: { userId: string; deviceId: string },
  label: string
) => {
  db.deviceKeys.push({
    id: `key_${account.deviceId}_1`,
    device_id: account.deviceId,
    user_id: account.userId,
    identity_public_key: `ed25519:${label}-identity-public-key`,
    identity_algorithm: "Ed25519",
    encryption_public_key: `x25519:${label}-encryption-public-key`,
    encryption_algorithm: "X25519",
    public_fingerprint: `${label.toUpperCase()}:FINGERPRINT`,
    key_signature: "signature-placeholder",
    is_active: 1,
    created_at: 1_700_000_000_000,
    revoked_at: null
  });
};

const createGroup = async (
  app: ReturnType<typeof createApp>,
  env: ReturnType<typeof createTestEnv>,
  owner: { cookie: string; userId: string; deviceId: string },
  member: { userId: string; deviceId: string }
) => {
  type CreateGroupBody = {
    ok: true;
    data: { conversation: { id: string; currentKeyVersion: number } };
  };
  const response = await app.request(
    "/conversations",
    {
      method: "POST",
      headers: {
        Cookie: owner.cookie,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({
        kind: "group",
        title: "Security group",
        memberUserIds: [member.userId],
        initialKeyVersion: 1,
        keyEnvelopes: [
          envelope(owner.userId, owner.deviceId, 1),
          envelope(member.userId, member.deviceId, 1)
        ]
      })
    },
    env
  );
  const body = (await response.json()) as {
    ok: boolean;
    data?: { conversation: { id: string; currentKeyVersion: number } };
    error?: { code?: string; message?: string };
  };
  if (response.status !== 201 || !body.data?.conversation) {
    throw new Error(
      `createGroup failed: status=${response.status} code=${body.error?.code ?? "unknown"} message=${body.error?.message ?? "unknown"}`
    );
  }
  return { response, body: body as CreateGroupBody };
};

describe("group membership and key-rotation security", () => {
  it("does not persist member row when add-member keyVersion is stale", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    const carol = await register(app, env, "carol@example.com", "Carol");
    seedActiveDeviceKey(db, alice, "alice");
    seedActiveDeviceKey(db, bob, "bob");
    seedActiveDeviceKey(db, carol, "carol");
    const { body } = await createGroup(app, env, alice, bob);
    const conversationId = body.data.conversation.id;

    const addCarol = await app.request(
      `/conversations/${conversationId}/members`,
      {
        method: "POST",
        headers: { Cookie: alice.cookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          memberUserId: carol.userId,
          keyVersion: 1,
          keyEnvelopes: [
            envelope(alice.userId, alice.deviceId, 1),
            envelope(bob.userId, bob.deviceId, 1),
            envelope(carol.userId, carol.deviceId, 1)
          ]
        })
      },
      env
    );

    expect(addCarol.status).toBe(409);
    expect(
      db.conversationMembers.find(
        (m) => m.conversation_id === conversationId && m.user_id === carol.userId
      )
    ).toBeUndefined();
    expect(
      db.conversations.find((c) => c.id === conversationId)?.current_key_version
    ).toBe(1);
  });

  it("does not update current_key_version when add-member keyEnvelopes are incomplete", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    const carol = await register(app, env, "carol@example.com", "Carol");
    seedActiveDeviceKey(db, alice, "alice");
    seedActiveDeviceKey(db, bob, "bob");
    seedActiveDeviceKey(db, carol, "carol");
    const { body } = await createGroup(app, env, alice, bob);
    const conversationId = body.data.conversation.id;

    const addCarol = await app.request(
      `/conversations/${conversationId}/members`,
      {
        method: "POST",
        headers: { Cookie: alice.cookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          memberUserId: carol.userId,
          keyVersion: 2,
          keyEnvelopes: [
            envelope(alice.userId, alice.deviceId, 2),
            envelope(bob.userId, bob.deviceId, 2)
          ]
        })
      },
      env
    );

    expect(addCarol.status).toBe(422);
    expect(
      db.conversations.find((c) => c.id === conversationId)?.current_key_version
    ).toBe(1);
  });

  it("does not set removed_at when remove-member keyVersion is stale", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    seedActiveDeviceKey(db, alice, "alice");
    seedActiveDeviceKey(db, bob, "bob");
    const { body } = await createGroup(app, env, alice, bob);
    const conversationId = body.data.conversation.id;

    const removeBob = await app.request(
      `/conversations/${conversationId}/members/${bob.userId}`,
      {
        method: "DELETE",
        headers: { Cookie: alice.cookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          keyVersion: 1,
          keyEnvelopes: [envelope(alice.userId, alice.deviceId, 1)]
        })
      },
      env
    );

    expect(removeBob.status).toBe(409);
    expect(
      db.conversationMembers.find(
        (m) => m.conversation_id === conversationId && m.user_id === bob.userId
      )?.removed_at
    ).toBeNull();
  });

  it("blocks retained-history members from websocket, member-keys and key-envelopes", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    seedActiveDeviceKey(db, alice, "alice");
    seedActiveDeviceKey(db, bob, "bob");
    const { body } = await createGroup(app, env, alice, bob);
    const conversationId = body.data.conversation.id;

    const leaveWithHistory = await app.request(
      `/conversations/${conversationId}/members/${bob.userId}`,
      {
        method: "DELETE",
        headers: { Cookie: bob.cookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          keyVersion: 2,
          keepHistory: true,
          keyEnvelopes: [envelope(alice.userId, alice.deviceId, 2)]
        })
      },
      env
    );
    expect(leaveWithHistory.status).toBe(200);

    const ws = await app.request(
      `/ws/rooms/${conversationId}`,
      {
        headers: {
          Cookie: bob.cookie,
          Upgrade: "websocket",
          Origin: "http://localhost"
        }
      },
      env
    );
    const memberKeys = await app.request(
      `/conversations/${conversationId}/member-keys`,
      { headers: { Cookie: bob.cookie } },
      env
    );
    const keyEnvelopes = await app.request(
      `/conversations/${conversationId}/key-envelopes?recipientDeviceId=${bob.deviceId}&sinceVersion=0`,
      { headers: { Cookie: bob.cookie } },
      env
    );

    expect(ws.status).toBe(404);
    expect(memberKeys.status).toBe(403);
    expect(keyEnvelopes.status).toBe(403);
  });

  it("authenticates websocket rooms with bearer tokens and rejects query-token fallback", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    const carol = await register(app, env, "carol@example.com", "Carol");
    seedActiveDeviceKey(db, alice, "alice");
    seedActiveDeviceKey(db, bob, "bob");
    const { body } = await createGroup(app, env, alice, bob);
    const conversationId = body.data.conversation.id;
    const aliceToken = sessionTokenFromCookie(alice.cookie);
    const carolToken = sessionTokenFromCookie(carol.cookie);

    const unauthenticated = await app.request(
      `/ws/rooms/${conversationId}`,
      { headers: { Upgrade: "websocket" } },
      env
    );
    const bearerAuthenticated = await app.request(
      `/ws/rooms/${conversationId}`,
      { headers: { Authorization: `Bearer ${aliceToken}`, Upgrade: "websocket" } },
      env
    );
    const queryAuthenticated = await app.request(
      `/ws/rooms/${conversationId}?token=${encodeURIComponent(aliceToken)}`,
      { headers: { Upgrade: "websocket" } },
      env
    );
    const cookieAuthenticated = await app.request(
      `/ws/rooms/${conversationId}`,
      {
        headers: {
          Cookie: alice.cookie,
          Upgrade: "websocket",
          Origin: "http://localhost"
        }
      },
      env
    );
    const nonMember = await app.request(
      `/ws/rooms/${conversationId}`,
      { headers: { Authorization: `Bearer ${carolToken}`, Upgrade: "websocket" } },
      env
    );

    expect(aliceToken).toBeTruthy();
    expect(carolToken).toBeTruthy();
    expect(unauthenticated.status).toBe(401);
    expect(bearerAuthenticated.status).toBe(204);
    expect(queryAuthenticated.status).toBe(401);
    expect(cookieAuthenticated.status).toBe(204);
    expect(nonMember.status).toBe(404);
  });

  it("rejects websocket cookie upgrades from disallowed origins", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    seedActiveDeviceKey(db, alice, "alice");
    seedActiveDeviceKey(db, bob, "bob");
    const { body } = await createGroup(app, env, alice, bob);

    const response = await app.request(
      `/ws/rooms/${body.data.conversation.id}`,
      {
        headers: {
          Cookie: alice.cookie,
          Upgrade: "websocket",
          Origin: "https://evil.example"
        }
      },
      env
    );

    expect(response.status).toBe(403);
  });

  it("retained-history members can only read messages/events at or before removed_at", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    seedActiveDeviceKey(db, alice, "alice");
    seedActiveDeviceKey(db, bob, "bob");
    const { body } = await createGroup(app, env, alice, bob);
    const conversationId = body.data.conversation.id;

    const sendBeforeLeave = await app.request(
      "/messages",
      {
        method: "POST",
        headers: { Cookie: alice.cookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          conversationId,
          senderDeviceId: alice.deviceId,
          ciphertext: "ciphertext-before-leave",
          nonce: "nonce-before-leave",
          headerJson: JSON.stringify({ version: "group-dev-v1", keyVersion: 1 }),
          keyVersion: 1
        })
      },
      env
    );
    expect(sendBeforeLeave.status).toBe(201);

    const leaveWithHistory = await app.request(
      `/conversations/${conversationId}/members/${bob.userId}`,
      {
        method: "DELETE",
        headers: { Cookie: bob.cookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          keyVersion: 2,
          keepHistory: true,
          keyEnvelopes: [envelope(alice.userId, alice.deviceId, 2)]
        })
      },
      env
    );
    expect(leaveWithHistory.status).toBe(200);

    const sendAfterLeave = await app.request(
      "/messages",
      {
        method: "POST",
        headers: { Cookie: alice.cookie, "Content-Type": "application/json" },
        body: JSON.stringify({
          conversationId,
          senderDeviceId: alice.deviceId,
          ciphertext: "ciphertext-after-leave",
          nonce: "nonce-after-leave",
          headerJson: JSON.stringify({ version: "group-dev-v1", keyVersion: 2 }),
          keyVersion: 2
        })
      },
      env
    );
    expect(sendAfterLeave.status).toBe(201);

    const bobMessages = await app.request(
      `/messages/${conversationId}`,
      { headers: { Cookie: bob.cookie } },
      env
    );
    const bobEvents = await app.request(
      `/conversations/${conversationId}/events`,
      { headers: { Cookie: bob.cookie } },
      env
    );
    const messagesBody = (await bobMessages.json()) as {
      ok: true;
      data: { messages: Array<{ ciphertext: string }> };
    };
    const eventsBody = (await bobEvents.json()) as {
      ok: true;
      data: { events: Array<{ eventType: string }> };
    };

    expect(bobMessages.status).toBe(200);
    expect(messagesBody.data.messages.map((m) => m.ciphertext)).toContain(
      "ciphertext-before-leave"
    );
    expect(messagesBody.data.messages.map((m) => m.ciphertext)).not.toContain(
      "ciphertext-after-leave"
    );
    expect(bobEvents.status).toBe(200);
    expect(eventsBody.data.events.map((e) => e.eventType)).toContain("member_left");
    expect(eventsBody.data.events.map((e) => e.eventType)).not.toContain("key_rotated");
  });
});
