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

const envelope = (userId: string, deviceId: string, version: number) => ({
  recipientUserId: userId,
  recipientDeviceId: deviceId,
  recipientKeyId: `key_${deviceId}_${version}`,
  encryptedGroupKey: `sealed-group-key-${userId}-${version}`,
  algorithm: "X25519+HKDF+ChaCha20Poly1305"
});

describe("group conversation routes", () => {
  it("allows group creation before the client writes the first key version", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");

    const response = await app.request(
      "/conversations",
      {
        method: "POST",
        headers: {
          Cookie: alice.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          kind: "group",
          title: "Two-step group",
          memberUserIds: [bob.userId]
        })
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: { conversation: { id: string; currentKeyVersion: number | null } };
    };

    expect(response.status).toBe(201);
    expect(body.data.conversation.id).toBeTruthy();
    expect(body.data.conversation.currentKeyVersion).toBeNull();
  });

  it("stores encrypted group key envelopes and hides pre-join messages from new members", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    const carol = await register(app, env, "carol@example.com", "Carol");

    const createGroup = await app.request(
      "/conversations",
      {
        method: "POST",
        headers: {
          Cookie: alice.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          kind: "group",
          title: "Project group",
          memberUserIds: [bob.userId],
          initialKeyVersion: 1,
          keyEnvelopes: [
            envelope(alice.userId, alice.deviceId, 1),
            envelope(bob.userId, bob.deviceId, 1)
          ]
        })
      },
      env
    );
    const createBody = (await createGroup.json()) as {
      ok: true;
      data: { conversation: { id: string; currentKeyVersion: number } };
    };
    const conversationId = createBody.data.conversation.id;

    expect(createGroup.status).toBe(201);
    expect(createBody.data.conversation.currentKeyVersion).toBe(1);

    const aliceEnvelopes = await app.request(
      `/conversations/${conversationId}/key-envelopes?recipientDeviceId=${alice.deviceId}`,
      {
        headers: { Cookie: alice.cookie }
      },
      env
    );
    const aliceEnvelopeBody = (await aliceEnvelopes.json()) as {
      ok: true;
      data: { keyEnvelopes: Array<{ encryptedGroupKey: string; keyVersion: number }> };
    };

    expect(aliceEnvelopeBody.data.keyEnvelopes).toEqual([
      expect.objectContaining({
        encryptedGroupKey: `sealed-group-key-${alice.userId}-1`,
        keyVersion: 1
      })
    ]);

    await app.request(
      "/messages",
      {
        method: "POST",
        headers: {
          Cookie: alice.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          conversationId,
          senderDeviceId: alice.deviceId,
          ciphertext: "ciphertext-before-carol",
          nonce: "nonce-before-carol",
          headerJson: JSON.stringify({ version: "group-dev-v1", keyVersion: 1 }),
          keyVersion: 1
        })
      },
      env
    );

    const addCarol = await app.request(
      `/conversations/${conversationId}/members`,
      {
        method: "POST",
        headers: {
          Cookie: alice.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          memberUserId: carol.userId,
          keyVersion: 2,
          keyEnvelopes: [
            envelope(alice.userId, alice.deviceId, 2),
            envelope(bob.userId, bob.deviceId, 2),
            envelope(carol.userId, carol.deviceId, 2)
          ]
        })
      },
      env
    );

    expect(addCarol.status).toBe(201);

    const carolMessages = await app.request(
      `/messages/${conversationId}`,
      {
        headers: { Cookie: carol.cookie }
      },
      env
    );
    const carolMessagesBody = (await carolMessages.json()) as {
      ok: true;
      data: { messages: Array<{ ciphertext: string }> };
    };

    expect(carolMessages.status).toBe(200);
    expect(carolMessagesBody.data.messages).toHaveLength(0);
  });

  it("creates temporary rooms with hashed room codes and enforces max members", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice@example.com", "Alice");
    const bob = await register(app, env, "bob@example.com", "Bob");
    const carol = await register(app, env, "carol@example.com", "Carol");

    const createRoom = await app.request(
      "/conversations/temporary-rooms",
      {
        method: "POST",
        headers: {
          Cookie: alice.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          title: "Temporary",
          maxMembers: 2
        })
      },
      env
    );
    const createRoomBody = (await createRoom.json()) as {
      ok: true;
      data: { roomCode: string; conversation: { tempAlias: number } };
    };

    expect(createRoom.status).toBe(201);
    expect(createRoomBody.data.conversation.tempAlias).toBe(1);
    expect(db.temporaryRooms[0]?.room_code_hash).toBeTruthy();
    expect(db.temporaryRooms[0]?.room_code_hash).not.toBe(createRoomBody.data.roomCode);

    const bobJoin = await app.request(
      "/conversations/temporary-rooms/join",
      {
        method: "POST",
        headers: {
          Cookie: bob.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          roomCode: createRoomBody.data.roomCode
        })
      },
      env
    );
    const bobJoinBody = (await bobJoin.json()) as {
      ok: true;
      data: { tempAlias: number };
    };

    expect(bobJoin.status).toBe(200);
    expect(bobJoinBody.data.tempAlias).toBe(2);

    const carolJoin = await app.request(
      "/conversations/temporary-rooms/join",
      {
        method: "POST",
        headers: {
          Cookie: carol.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          roomCode: createRoomBody.data.roomCode
        })
      },
      env
    );

    expect(carolJoin.status).toBe(409);
  });
});
