import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session_controller.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/register_page.dart';
import '../features/contacts/presentation/contacts_page.dart';
import '../features/conversations/presentation/conversation_detail_page.dart';
import '../features/conversations/presentation/conversation_list_page.dart';
import '../features/keys/presentation/device_keys_page.dart';
import '../features/profile/presentation/my_page.dart';
import '../features/settings/presentation/settings_page.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(sessionControllerProvider);

  return GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      final location = state.uri.path;
      final isAuthRoute = location == '/login' || location == '/register';
      final protectedRoute = location.startsWith('/chats') ||
          location == '/contacts' ||
          location == '/me' ||
          location == '/settings' ||
          location == '/device-keys';

      if (!session.isAuthenticated && protectedRoute) {
        return '/login';
      }
      if (session.isAuthenticated && isAuthRoute) {
        return '/chats';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterPage(),
      ),
      GoRoute(
        path: '/chats',
        builder: (context, state) => const ConversationListPage(),
      ),
      GoRoute(
        path: '/contacts',
        builder: (context, state) => const ContactsPage(),
      ),
      GoRoute(
        path: '/me',
        builder: (context, state) => const MyPage(),
      ),
      GoRoute(
        path: '/chats/:conversationId',
        builder: (context, state) => ConversationDetailPage(
          conversationId: state.pathParameters['conversationId']!,
        ),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsPage(),
      ),
      GoRoute(
        path: '/device-keys',
        builder: (context, state) => const DeviceKeysPage(),
      ),
    ],
  );
});
