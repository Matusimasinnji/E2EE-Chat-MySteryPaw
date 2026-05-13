import { describe, expect, it } from "vitest";
import { createApp } from "../app";
import { createTestEnv, TestD1Database } from "./test-db";

const registerAlice = async (
  app: ReturnType<typeof createApp>,
  env: ReturnType<typeof createTestEnv>
) => {
  const response = await app.request(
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
  const body = (await response.json()) as { ok: true; data: { user: { id: string } } };
  return {
    cookie: response.headers.get("Set-Cookie") ?? "",
    userId: body.data.user.id
  };
};

const addConversationWithMessage = (
  db: TestD1Database,
  userId: string,
  options?: { conversationId?: string; messageId?: string; createdAt?: number }
) => {
  const createdAt = options?.createdAt ?? 1_700_000_000_000;
  const conversationId = options?.conversationId ?? "conv_sync_alice";
  db.conversations.push({
    id: conversationId,
    title: "Sync conversation",
    avatar_url: null,
    kind: "direct",
    current_key_version: null,
    created_by_user_id: userId,
    created_at: createdAt,
    updated_at: createdAt,
    deleted_at: null
  });
  db.conversationMembers.push({
    conversation_id: conversationId,
    user_id: userId,
    role: "owner",
    temp_alias: null,
    created_at: createdAt,
    removed_at: null
  });
  db.messages.push({
    id: options?.messageId ?? "msg_sync_alice",
    conversation_id: conversationId,
    client_message_id: null,
    sender_user_id: userId,
    sender_device_id: "dev_alice",
    ciphertext: "encrypted-ciphertext",
    nonce: "encrypted-nonce",
    header_json: JSON.stringify({ version: "dev-e2ee-v1" }),
    key_version: null,
    created_at: createdAt,
    deleted_at: null
  });
};

describe("sync routes", () => {
  it("returns 401 without a session", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);

    const response = await app.request("/sync", {}, env);

    expect(response.status).toBe(401);
  });

  it("returns the current user's conversations and ciphertext messages", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await registerAlice(app, env);
    addConversationWithMessage(db, alice.userId);
    addConversationWithMessage(db, "user_not_alice", {
      conversationId: "conv_other",
      messageId: "msg_other"
    });

    const response = await app.request(
      "/sync",
      {
        headers: { Cookie: alice.cookie }
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: {
        conversations: Array<{ id: string }>;
        messages: Array<{ id: string; ciphertext: string }>;
      };
    };
    const raw = JSON.stringify(body);

    expect(response.status).toBe(200);
    expect(body.data.conversations).toHaveLength(1);
    expect(body.data.conversations[0]?.id).toBe("conv_sync_alice");
    expect(body.data.messages).toHaveLength(1);
    expect(body.data.messages[0]).toMatchObject({
      id: "msg_sync_alice",
      ciphertext: "encrypted-ciphertext"
    });
    expect(raw).not.toContain("plaintext");
    expect(raw).not.toContain("privateKey");
  });

  it("validates the since query parameter", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await registerAlice(app, env);

    const response = await app.request(
      "/sync?since=-1",
      {
        headers: { Cookie: alice.cookie }
      },
      env
    );

    expect(response.status).toBe(422);
  });

  it("limits returned messages and sets hasMore", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await registerAlice(app, env);
    addConversationWithMessage(db, alice.userId, {
      conversationId: "conv_limit",
      messageId: "msg_limit_0",
      createdAt: 1_700_000_000_000
    });
    for (let index = 1; index <= 101; index += 1) {
      db.messages.push({
        id: `msg_limit_${index}`,
        conversation_id: "conv_limit",
        client_message_id: null,
        sender_user_id: alice.userId,
        sender_device_id: "dev_alice",
        ciphertext: `ciphertext_${index}`,
        nonce: `nonce_${index}`,
        header_json: "{}",
        key_version: null,
        created_at: 1_700_000_000_000 + index,
        deleted_at: null
      });
    }

    const response = await app.request(
      "/sync?limit=100",
      {
        headers: { Cookie: alice.cookie }
      },
      env
    );
    const body = (await response.json()) as {
      ok: true;
      data: { messages: Array<{ id: string }>; hasMore: boolean };
    };

    expect(response.status).toBe(200);
    expect(body.data.messages).toHaveLength(100);
    expect(body.data.hasMore).toBe(true);
  });
});
