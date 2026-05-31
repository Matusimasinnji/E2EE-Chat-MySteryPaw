import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'main_shell.dart';
import '../core/auth/session_controller.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/contacts/presentation/contact_detail_page.dart';
import '../features/auth/presentation/register_page.dart';
import '../features/contacts/presentation/contacts_page.dart';
import '../features/conversations/presentation/conversation_detail_page.dart';
import '../features/conversations/presentation/conversation_list_page.dart';
import '../features/email_mode/presentation/email_account_edit_page.dart';
import '../features/email_mode/presentation/email_mode_chat_cards_page.dart';
import '../features/email_mode/presentation/email_mode_page.dart';
import '../features/email_mode/presentation/email_workbench_page.dart';
import '../features/email_mode/presentation/mail_package_import_page.dart';
import '../features/keys/presentation/device_keys_page.dart';
import '../features/profile/presentation/app_lock_page.dart';
import '../features/profile/presentation/my_page.dart';
import '../features/profile/presentation/notification_settings_page.dart';
import '../features/profile/presentation/safety_code_scan_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/update/update_page.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(sessionControllerProvider);

  return GoRouter(
    initialLocation: session.isAuthenticated ? '/chats' : '/login',
    redirect: (context, state) {
      final location = state.uri.path;
      final isAuthRoute = location == '/login' || location == '/register';
      final protectedRoute = location.startsWith('/chats') ||
          location == '/contacts' ||
          location.startsWith('/contacts/') ||
          location == '/me' ||
          location == '/app-lock' ||
          location == '/notification-settings' ||
          location == '/safety-code/scan' ||
          location == '/email' ||
          location.startsWith('/email/contacts/') ||
          location.startsWith('/email-mode') ||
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
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/chats',
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: ConversationListPage(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/contacts',
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: ContactsPage(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/email',
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: EmailWorkbenchPage(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/me',
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: MyPage(),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/contacts/:contactId',
        builder: (context, state) => ContactDetailPage(
          contactId: state.pathParameters['contactId']!,
        ),
      ),
      GoRoute(
        path: '/email/contacts/:contactId',
        builder: (context, state) => ContactDetailPage(
          contactId: state.pathParameters['contactId']!,
        ),
      ),
      GoRoute(
        path: '/chats/:conversationId',
        builder: (context, state) => ConversationDetailPage(
          conversationId: state.pathParameters['conversationId']!,
          focusMessageId: state.uri.queryParameters['messageId'],
          focusKeyword: state.uri.queryParameters['q'],
        ),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsPage(),
      ),
      GoRoute(
        path: '/app-lock',
        builder: (context, state) => const AppLockPage(),
      ),
      GoRoute(
        path: '/notification-settings',
        builder: (context, state) => const NotificationSettingsPage(),
      ),
      GoRoute(
        path: '/safety-code/scan',
        builder: (context, state) => const SafetyCodeScanPage(),
      ),
      GoRoute(
        path: '/email-mode',
        builder: (context, state) => const EmailModePage(),
      ),
      GoRoute(
        path: '/email-mode/accounts/new',
        builder: (context, state) => const EmailAccountEditPage(),
      ),
      GoRoute(
        path: '/email-mode/accounts/:accountId/edit',
        builder: (context, state) => EmailAccountEditPage(
          accountId: state.pathParameters['accountId'],
        ),
      ),
      GoRoute(
        path: '/email-mode/chat-cards',
        builder: (context, state) => const EmailModeChatCardsPage(),
      ),
      GoRoute(
        path: '/email-mode/import',
        builder: (context, state) => const MailPackageImportPage(),
      ),
      GoRoute(
        path: '/update',
        builder: (context, state) => const UpdatePage(),
      ),
      GoRoute(
        path: '/device-keys',
        builder: (context, state) => const DeviceKeysPage(),
      ),
    ],
  );
});
