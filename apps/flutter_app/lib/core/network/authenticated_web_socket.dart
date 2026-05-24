export 'authenticated_web_socket_stub.dart'
    if (dart.library.io) 'authenticated_web_socket_io.dart'
    if (dart.library.html) 'authenticated_web_socket_web.dart';
