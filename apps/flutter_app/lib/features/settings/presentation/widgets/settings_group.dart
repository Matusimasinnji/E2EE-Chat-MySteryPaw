import 'package:flutter/material.dart';

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    required this.title,
    required this.children,
    this.destructive = false,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleColor = destructive ? theme.colorScheme.error : null;
    final isDark = theme.brightness == Brightness.dark;
    final groupColor = isDark ? const Color(0xFF1C1C1E) : Colors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(color: titleColor),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: groupColor,
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(children: _withDividers(context, children)),
          ),
        ],
      ),
    );
  }

  List<Widget> _withDividers(BuildContext context, List<Widget> children) {
    final result = <Widget>[];
    for (var index = 0; index < children.length; index += 1) {
      if (index > 0) {
        result.add(
          Divider(
            height: 1,
            indent: 62,
            endIndent: 16,
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF38383A)
                : const Color(0xFFD1D1D6),
          ),
        );
      }
      result.add(children[index]);
    }
    return result;
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.destructive = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = destructive ? theme.colorScheme.error : null;
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: color,
    );
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 13,
      color: destructive ? color : theme.colorScheme.onSurfaceVariant,
    );

    return ListTile(
      minTileHeight: 68,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: leading == null
          ? null
          : SizedBox(
              width: 28,
              child: Center(child: leading),
            ),
      title: Text(
        title,
        style: titleStyle,
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: subtitle!.isEmpty ? null : subtitleStyle,
            ),
      trailing:
          trailing ?? (onTap != null ? const Icon(Icons.chevron_right) : null),
      onTap: onTap,
    );
  }
}
