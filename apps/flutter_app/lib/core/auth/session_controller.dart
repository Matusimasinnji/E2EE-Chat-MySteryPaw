import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session_state.dart';
import 'session_store.dart';

final sessionStoreProvider = Provider<SessionStore>((ref) {
  return SecureSessionStore();
});

final sessionControllerProvider =
    StateNotifierProvider<SessionController, SessionState>((ref) {
  return SessionController(ref);
});

class SessionController extends StateNotifier<SessionState> {
  SessionController(this._ref) : super(const SessionState.guest());

  final Ref _ref;

  Future<void> setAuthenticated(SessionUser user) async {
    await _ref.read(sessionStoreProvider).writeSessionMarker(user.id);
    state = SessionState(isAuthenticated: true, user: user);
  }

  Future<void> clear() async {
    await _ref.read(sessionStoreProvider).clear();
    state = const SessionState.guest();
  }
}
