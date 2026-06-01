import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session_controller.dart';
import '../features/conversations/data/conversation_local_settings.dart';
import '../features/profile/presentation/profile_navigation_state.dart';
import 'app_bottom_nav.dart';

class MainShell extends ConsumerWidget {
  const MainShell({
    required this.navigationShell,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  static const _chatBranch = 0;
  static const _contactsBranch = 1;
  static const _emailBranch = 2;
  static const _meBranch = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    final mailModeEnabled = userId == null
        ? false
        : ref.watch(mailModeEnabledProvider(userId)).valueOrNull ?? false;
    final hideBottomNav = navigationShell.currentIndex == _meBranch &&
        ref.watch(profileSubPageDepthProvider) > 0;
    if (!mailModeEnabled && navigationShell.currentIndex == _emailBranch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          navigationShell.goBranch(_chatBranch);
        }
      });
    }

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: hideBottomNav
          ? null
          : AppBottomNav(
              currentIndex: _visibleIndex(
                navigationShell.currentIndex,
                mailModeEnabled,
              ),
              mailModeEnabled: mailModeEnabled,
              onDestinationSelected: (index) {
                final branchIndex = _branchIndex(index, mailModeEnabled);
                navigationShell.goBranch(
                  branchIndex,
                  initialLocation: branchIndex == navigationShell.currentIndex,
                );
              },
            ),
    );
  }

  int _visibleIndex(int branchIndex, bool mailModeEnabled) {
    if (branchIndex == _chatBranch) return 0;
    if (branchIndex == _contactsBranch) return 1;
    if (mailModeEnabled && branchIndex == _emailBranch) return 2;
    if (branchIndex == _meBranch) return mailModeEnabled ? 3 : 2;
    return 0;
  }

  int _branchIndex(int visibleIndex, bool mailModeEnabled) {
    if (visibleIndex == 0) return _chatBranch;
    if (visibleIndex == 1) return _contactsBranch;
    if (mailModeEnabled && visibleIndex == 2) return _emailBranch;
    return _meBranch;
  }
}
