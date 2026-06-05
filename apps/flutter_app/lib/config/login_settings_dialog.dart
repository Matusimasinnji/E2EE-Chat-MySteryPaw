import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_base_url_controller.dart';
import '../i18n/app_language_controller.dart';
import '../i18n/language_settings_dialog.dart';
import 'api_settings_dialog.dart';

Future<void> showLoginSettingsDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final strings = ref.read(appStringsProvider);

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final apiBaseUrl = ref.read(apiBaseUrlControllerProvider);
      final currentLanguage = ref.read(appLanguageControllerProvider);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                strings.settingsTitle,
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: Text(strings.backendApiSettings),
              subtitle: Text(apiBaseUrl),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await showApiBaseUrlDialog(context, ref);
              },
            ),
            ListTile(
              leading: const Icon(Icons.language_outlined),
              title: Text(strings.languageSettings),
              subtitle: Text(strings.languageOptionLabel(currentLanguage)),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await showAppLanguageDialog(context, ref);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
