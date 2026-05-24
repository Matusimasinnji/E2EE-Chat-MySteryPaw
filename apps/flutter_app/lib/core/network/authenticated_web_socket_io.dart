import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel connectAuthenticatedWebSocket({
  required Uri uri,
  required String? sessionToken,
}) {
  return IOWebSocketChannel.connect(
    uri,
    headers: sessionToken == null
        ? null
        : <String, String>{
            'Authorization': 'Bearer $sessionToken',
          },
  );
}
