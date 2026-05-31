import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/language_controller.dart';

Future<void> showAppLanguagePicker(BuildContext context, WidgetRef ref) async {
  final current = ref.read(appLanguageProvider);
  final next = await showModalBottomSheet<AppLanguage>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '选择语言',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ),
          for (final language in AppLanguage.values)
            ListTile(
              leading: const Icon(Icons.language_outlined),
              title: Text(language.nativeName),
              subtitle: Text(language.description),
              trailing: language == current
                  ? Icon(
                      Icons.check,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
              onTap: () => Navigator.of(context).pop(language),
            ),
        ],
      ),
    ),
  );

  if (next == null || !context.mounted) {
    return;
  }
  await ref.read(appLanguageProvider.notifier).setLanguage(next);
}

class AppLanguageSelectorButton extends ConsumerWidget {
  const AppLanguageSelectorButton({
    this.fullWidth = false,
    this.compact = false,
    super.key,
  });

  final bool fullWidth;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(appLanguageProvider);
    final button = OutlinedButton.icon(
      style: compact
          ? OutlinedButton.styleFrom(visualDensity: VisualDensity.compact)
          : null,
      onPressed: () => showAppLanguagePicker(context, ref),
      icon: const Icon(Icons.language_outlined),
      label: Text(compact ? language.nativeName : '语言：${language.nativeName}'),
    );

    if (!fullWidth) {
      return button;
    }
    return SizedBox(width: double.infinity, child: button);
  }
}
