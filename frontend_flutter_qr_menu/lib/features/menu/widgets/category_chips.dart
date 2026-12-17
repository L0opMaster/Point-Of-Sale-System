import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/category.dart';
import '../../../core/providers/catalog_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Horizontal-scrolling category chips — never wraps, always scrolls, so it
/// stays usable at narrow (360-390px) phone widths.
class CategoryChips extends ConsumerWidget {
  const CategoryChips({super.key, required this.categories});

  final List<Category> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final selectedId = ref.watch(selectedCategoryIdProvider);
    final isKhmer = ref.watch(appLanguageProvider).isKhmer;

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: categories.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _CategoryChip(
              label: l10n.menuCategoryAll,
              selected: selectedId == null,
              onTap: () =>
                  ref.read(selectedCategoryIdProvider.notifier).state = null,
            );
          }
          final category = categories[index - 1];
          return _CategoryChip(
            label: category.nameFor(isKhmer: isKhmer),
            selected: selectedId == category.id,
            onTap: () => ref.read(selectedCategoryIdProvider.notifier).state =
                category.id,
          );
        },
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      labelStyle: TextStyle(
        color: selected
            ? theme.colorScheme.onPrimary
            : theme.colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      selectedColor: theme.colorScheme.primary,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    );
  }
}
