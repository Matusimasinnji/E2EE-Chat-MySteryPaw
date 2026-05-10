import { DurableObject } from "cloudflare:workers";
import type { Bindings } from "../env";

const MAX_WS_MESSAGE_BYTES = 16 * 1024;

export class ChatRoom extends DurableObject<Bindings> {
  async fetch(request: Request): Promise<Response> {
    if (request.headers.get("Upgrade") !== "websocket") {
      return new Response("Expected WebSocket upgrade", { status: 426 });
    }

    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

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

      server.send(
        JSON.stringify({
          ok: true,
          type: "room_skeleton",
          message: "Durable Object room skeleton is connected."
        })
      );
    });

    return new Response(null, {
      status: 101,
      webSocket: client
    });
  }
}
