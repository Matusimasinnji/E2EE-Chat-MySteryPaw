import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    required this.currentIndex,
    required this.emailModeEnabled,
    this.onDestinationSelected,
    super.key,
  });

  final int currentIndex;
  final bool emailModeEnabled;
  final ValueChanged<int>? onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final destinations = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.chat_bubble_outline),
        selectedIcon: Icon(Icons.chat_bubble),
        label: '聊天',
      ),
      const NavigationDestination(
        icon: Icon(Icons.contacts_outlined),
        selectedIcon: Icon(Icons.contacts),
        label: '联系人',
      ),
      if (emailModeEnabled)
        const NavigationDestination(
          icon: Icon(Icons.alternate_email_outlined),
          selectedIcon: Icon(Icons.alternate_email),
          label: '邮箱',
        ),
      const NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: '我的',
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
    if (emailModeEnabled && index == 2) {
      context.go('/email');
      return;
    }
    context.go('/me');
  }
}
