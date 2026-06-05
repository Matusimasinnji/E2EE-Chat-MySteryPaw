import { DurableObject } from "cloudflare:workers";
import type { Bindings } from "../env";

const MAX_WS_MESSAGE_BYTES = 16 * 1024;
const INTERNAL_BROADCAST_PATH = "/internal/broadcast";
const INTERNAL_DISCONNECT_USER_PATH = "/internal/disconnect-user";
const INTERNAL_DISCONNECT_ALL_PATH = "/internal/disconnect-all";

export class ChatRoom extends DurableObject<Bindings> {
  private readonly socketsByUserId = new Map<string, Set<WebSocket>>();

  private closeSocketsForUser(userId: string, code: number, reason: string) {
    const sockets = this.socketsByUserId.get(userId);
    if (!sockets) {
      return;
    }
    for (const socket of sockets) {
      try {
        socket.close(code, reason);
      } catch {
        // Ignore already-closed sockets.
      }
    }
    this.socketsByUserId.delete(userId);
  }

  private closeAllSockets(code: number, reason: string) {
    for (const userId of this.socketsByUserId.keys()) {
      this.closeSocketsForUser(userId, code, reason);
    }
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    if (request.method === "POST" && url.pathname === INTERNAL_BROADCAST_PATH) {
      const payload = await request.json<Record<string, unknown>>();
      const message = JSON.stringify(payload);
      for (const sockets of this.socketsByUserId.values()) {
        for (const socket of sockets) {
          try {
            socket.send(message);
          } catch {
            sockets.delete(socket);
          }
        }
      }
      return new Response(null, { status: 204 });
    }
    if (request.method === "POST" && url.pathname === INTERNAL_DISCONNECT_USER_PATH) {
      const payload = await request.json<{ userId?: string }>();
      if (!payload.userId) {
        return new Response("Missing userId", { status: 400 });
      }
      this.closeSocketsForUser(payload.userId, 1008, "Membership revoked");
      return new Response(null, { status: 204 });
    }
    if (request.method === "POST" && url.pathname === INTERNAL_DISCONNECT_ALL_PATH) {
      this.closeAllSockets(1008, "Conversation closed");
      return new Response(null, { status: 204 });
    }

    if (request.headers.get("Upgrade") !== "websocket") {
      return new Response("Expected WebSocket upgrade", { status: 426 });
    }
    const userId = new URL(request.url).searchParams.get("userId");
    if (!userId) {
      return new Response("Missing userId", { status: 400 });
    }

    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

    const sockets = this.socketsByUserId.get(userId) ?? new Set<WebSocket>();
    sockets.add(server);
    this.socketsByUserId.set(userId, sockets);

    server.accept();
    server.addEventListener("message", (event) => {
      const size =
        typeof event.data === "string"
          ? new TextEncoder().encode(event.data).byteLength
          : event.data.byteLength;

      if (size > MAX_WS_MESSAGE_BYTES) {
        server.close(1009, "Message too large");
        return;
      }

      if (typeof event.data === "string" && event.data.toLowerCase() === "ping") {
        server.send(JSON.stringify({ type: "pong", timestamp: Date.now() }));
      }
    });
    server.addEventListener("close", () => {
      const active = this.socketsByUserId.get(userId);
      active?.delete(server);
      if (active && active.size === 0) {
        this.socketsByUserId.delete(userId);
      }
    });
    server.addEventListener("error", () => {
      const active = this.socketsByUserId.get(userId);
      active?.delete(server);
      if (active && active.size === 0) {
        this.socketsByUserId.delete(userId);
      }
    });

    return new Response(null, {
      status: 101,
      webSocket: client
    });
  }
}
