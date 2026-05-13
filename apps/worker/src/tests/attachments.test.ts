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
    data: { user: { id: string } };
  };
  return {
    cookie: response.headers.get("Set-Cookie") ?? "",
    userId: body.data.user.id
  };
};

const createConversation = async (
  app: ReturnType<typeof createApp>,
  env: ReturnType<typeof createTestEnv>,
  cookie: string,
  memberUserId: string
) => {
  const response = await app.request(
    "/conversations",
    {
      method: "POST",
      headers: {
        Cookie: cookie,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({
        title: "Attachment chat",
        memberUserIds: [memberUserId]
      })
    },
    env
  );
  const body = (await response.json()) as {
    ok: true;
    data: { conversation: { id: string } };
  };
  return body.data.conversation.id;
};

const createUpload = async (
  app: ReturnType<typeof createApp>,
  env: ReturnType<typeof createTestEnv>,
  cookie: string,
  conversationId: string
) => {
  const response = await app.request(
    "/attachments/create-upload-url",
    {
      method: "POST",
      headers: {
        Cookie: cookie,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({
        conversationId,
        byteSize: 65536,
        mimeHint: "image/png"
      })
    },
    env
  );
  const body = (await response.json()) as {
    ok: true;
    data: {
      attachment: { id: string; byteSize: number };
      upload: { uploadUrl: string; uploadMethod: string };
    };
  };
  return { response, body };
};

describe("attachment routes", () => {
  it("lets conversation members create, complete, and download encrypted attachments", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice-attach@example.com", "Alice");
    const bob = await register(app, env, "bob-attach@example.com", "Bob");
    const conversationId = await createConversation(app, env, alice.cookie, bob.userId);

    const { response, body } = await createUpload(app, env, alice.cookie, conversationId);

    expect(response.status).toBe(201);
    expect(body.data.attachment.byteSize).toBe(65536);
    expect(body.data.upload.uploadMethod).toBe("PUT");
    expect(body.data.upload.uploadUrl).toContain("test-r2.invalid");
    expect(JSON.stringify(body)).not.toContain("r2_object_key");
    expect(JSON.stringify(body)).not.toContain("objectKey");

    const complete = await app.request(
      "/attachments/complete",
      {
        method: "POST",
        headers: {
          Cookie: alice.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          conversationId,
          attachmentId: body.data.attachment.id,
          ciphertextSha256: "a".repeat(64)
        })
      },
      env
    );

    expect(complete.status).toBe(200);

    const download = await app.request(
      `/attachments/${body.data.attachment.id}/download-url`,
      {
        headers: { Cookie: bob.cookie }
      },
      env
    );
    const downloadBody = (await download.json()) as {
      ok: true;
      data: { download: { downloadUrl: string } };
    };

    expect(download.status).toBe(200);
    expect(downloadBody.data.download.downloadUrl).toContain("test-r2.invalid");
  });

  it("rejects create-upload-url for non-members", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice-nonmember@example.com", "Alice");
    const bob = await register(app, env, "bob-nonmember@example.com", "Bob");
    const carol = await register(app, env, "carol-nonmember@example.com", "Carol");
    const conversationId = await createConversation(app, env, alice.cookie, bob.userId);

    const response = await app.request(
      "/attachments/create-upload-url",
      {
        method: "POST",
        headers: {
          Cookie: carol.cookie,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          conversationId,
          byteSize: 65536,
          mimeHint: "image/png"
        })
      },
      env
    );

    expect(response.status).toBe(404);
  });

  it("requires auth and completion before download", async () => {
    const db = new TestD1Database();
    const app = createApp();
    const env = createTestEnv(db);
    const alice = await register(app, env, "alice-auth@example.com", "Alice");
    const bob = await register(app, env, "bob-auth@example.com", "Bob");
    const conversationId = await createConversation(app, env, alice.cookie, bob.userId);
    const { body } = await createUpload(app, env, alice.cookie, conversationId);

    const unauthComplete = await app.request(
      "/attachments/complete",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          conversationId,
          attachmentId: body.data.attachment.id,
          ciphertextSha256: "b".repeat(64)
        })
      },
      env
    );
    expect(unauthComplete.status).toBe(401);

    const downloadBeforeComplete = await app.request(
      `/attachments/${body.data.attachment.id}/download-url`,
      {
        headers: { Cookie: bob.cookie }
      },
      env
    );
    expect(downloadBeforeComplete.status).toBe(404);
  });
});
