import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel connectAuthenticatedWebSocket({
  required Uri uri,
  required String? sessionToken,
}) {
  final authenticatedUri = sessionToken == null
      ? uri
      : uri.replace(
          queryParameters: <String, String>{
            ...uri.queryParameters,
            'token': sessionToken,
          },
        );
  return WebSocketChannel.connect(authenticatedUri);
}
