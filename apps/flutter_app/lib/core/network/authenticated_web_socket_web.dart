import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel connectAuthenticatedWebSocket({
  required Uri uri,
  required String? sessionToken,
}) {
  // Browser WebSocket auth relies on cookies; never copy the session token into the URL.
  final _ = sessionToken;
  return WebSocketChannel.connect(uri);
}
