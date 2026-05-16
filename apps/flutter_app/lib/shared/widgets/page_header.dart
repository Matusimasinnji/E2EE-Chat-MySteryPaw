import 'package:flutter/material.dart';

class PageHeader extends StatelessWidget {
  final String? sectionLabel;
  final String title;
  final String? subtitle;

  const PageHeader(
      {super.key, this.sectionLabel, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (sectionLabel != null) ...[
          Text(
            sectionLabel!.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
                letterSpacing: 1.4,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.secondary),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w300,
                color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
