import 'package:flutter_riverpod/flutter_riverpod.dart';

final serviceConnectivityProvider =
    StateNotifierProvider<ServiceConnectivityController, ServiceConnectivity>(
  (ref) => ServiceConnectivityController(),
);

class ServiceConnectivity {
  const ServiceConnectivity({
    required this.reachable,
    this.message,
  });

  const ServiceConnectivity.online()
      : reachable = true,
        message = null;

  const ServiceConnectivity.offline(this.message) : reachable = false;

  final bool reachable;
  final String? message;
}

class ServiceConnectivityController extends StateNotifier<ServiceConnectivity> {
  ServiceConnectivityController() : super(const ServiceConnectivity.online());

  void markOnline() {
    if (!state.reachable) {
      state = const ServiceConnectivity.online();
    }
  }

  void markOffline(String message) {
    state = ServiceConnectivity.offline(message);
  }
}
