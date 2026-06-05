import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_language.dart';
import 'app_language_controller.dart';

Future<void> showAppLanguageDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final strings = ref.read(appStringsProvider);
  final currentLanguage = ref.read(appLanguageControllerProvider);

  final next = await showModalBottomSheet<AppLanguage>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                strings.languageSettings,
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            for (final language in AppLanguage.values)
              ListTile(
                leading: Icon(
                  currentLanguage == language
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(strings.languageOptionLabel(language)),
                onTap: () => Navigator.of(sheetContext).pop(language),
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );

  if (next == null || next == currentLanguage) {
    return;
  }
  await ref.read(appLanguageControllerProvider.notifier).setLanguage(next);
}
