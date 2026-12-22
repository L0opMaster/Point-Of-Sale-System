import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/table_info.dart';
import '../../../core/providers/language_provider.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Persistent header shown across every screen once a table is resolved —
/// "Table T05 — First Floor" — so the customer never loses context while
/// browsing. Also carries a small EN/KM language toggle.
class TableHeader extends ConsumerWidget implements PreferredSizeWidget {
  const TableHeader({
    super.key,
    required this.info,
    this.showBack = false,
    this.onBack,
  });

  final TableInfo info;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final language = ref.watch(appLanguageProvider);
    final theme = Theme.of(context);
    final subtitleParts = <String>[
      if (info.businessName?.isNotEmpty == true) info.businessName!,
      if (info.section?.isNotEmpty == true) info.section!,
    ];

    final Widget? leading = showBack
        ? IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: onBack ??
                () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
          )
        : null;

    return AppBar(
      automaticallyImplyLeading: false,
      leading: leading,
      titleSpacing: showBack ? 0 : 16,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipOval(
            child: Image.asset(
              'assets/icons/brand_logo.png',
              width: 28,
              height: 28,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(Icons.table_bar, size: 20),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${l10n.tableHeaderFallback} ${info.label}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitleParts.isNotEmpty)
                  Text(
                    subtitleParts.join(' · '),
                    style: theme.textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => ref.read(appLanguageProvider.notifier).toggle(),
          child: Text(language.isKhmer ? 'EN' : 'ខ្មែរ'),
        ),
      ],
    );
  }
}
