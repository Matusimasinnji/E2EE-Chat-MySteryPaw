import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/app_language_controller.dart';

class AppBottomNav extends ConsumerWidget {
  const AppBottomNav({
    required this.currentIndex,
    required this.mailModeEnabled,
    this.onDestinationSelected,
    super.key,
  });

  final int currentIndex;
  final bool mailModeEnabled;
  final ValueChanged<int>? onDestinationSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    final destinations = <NavigationDestination>[
      NavigationDestination(
        icon: const Icon(Icons.chat_bubble_outline),
        selectedIcon: const Icon(Icons.chat_bubble),
        label: strings.navChats,
      ),
      NavigationDestination(
        icon: const Icon(Icons.contacts_outlined),
        selectedIcon: const Icon(Icons.contacts),
        label: strings.navContacts,
      ),
      if (mailModeEnabled)
        NavigationDestination(
          icon: const Icon(Icons.alternate_email_outlined),
          selectedIcon: const Icon(Icons.alternate_email),
          label: strings.navMail,
        ),
      NavigationDestination(
        icon: const Icon(Icons.person_outline),
        selectedIcon: const Icon(Icons.person),
        label: strings.navProfile,
      ),
    ];
    final selectedIndex =
        currentIndex.clamp(0, destinations.length - 1).toInt();

    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: onDestinationSelected ??
          (index) => _defaultNavigation(context, index),
      destinations: destinations,
    );
  }

  void _defaultNavigation(BuildContext context, int index) {
    if (index == 0) {
      context.go('/chats');
      return;
    }
    if (index == 1) {
      context.go('/contacts');
      return;
    }
    if (mailModeEnabled && index == 2) {
      context.go('/email');
      return;
    }
    context.go('/me');
  }
}
