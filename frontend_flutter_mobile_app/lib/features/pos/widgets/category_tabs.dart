import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/product_models.dart';

/// Loyverse-inspired horizontal scrollable category pills.
///
/// Clean pill-shaped buttons with green fill for the active category.
class CategoryTabs extends ConsumerWidget {
  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int?> onSelected;

  /// If true, render tabs in a vertical column suitable for a side panel.
  final bool vertical;

  const CategoryTabs({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.vertical = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = <Category?>[null]..addAll(categories);
    final lang = ref.watch(appLanguageProvider);

    if (vertical) {
      return SingleChildScrollView(
        scrollDirection: Axis.vertical,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        child: Column(
          children: items.map((cat) => _buildPill(context, cat, lang)).toList(),
        ),
      );
    }

    return Container(
      height: 52,
      color: PosTheme.backgroundCardOf(context),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: items.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: _buildPill(context, items[index], lang),
        ),
      ),
    );
  }

  Widget _buildPill(BuildContext context, Category? cat, AppLanguage lang) {
    final id = cat?.id;
    final name = cat?.localizedName(lang) ?? context.l10n.commonAll;
    final isSelected = id == selectedId;

    // A plain GestureDetector has no hover/press feedback of its own (no
    // ink, no theme fallback) — Material + InkWell is what picks up
    // pos_theme.dart's main-color-tinted hover/splash. An UNSELECTED pill
    // (already near-white) uses that same theme default; a SELECTED pill
    // is already a solid primaryGreen fill, so the theme's primaryGreen-
    // tinted hover would barely register on top of itself — that one gets
    // its own explicit dark overlay instead, the standard way to show
    // hover/press on top of an already-branded-colored surface (matches
    // e.g. FilledButton's own hover-on-a-filled-background treatment).
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelected(id),
        borderRadius: BorderRadius.circular(PosTheme.radiusPill),
        hoverColor: isSelected ? Colors.black.withValues(alpha: 0.08) : null,
        splashColor: isSelected ? Colors.black.withValues(alpha: 0.12) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? PosTheme.primaryGreen : PosTheme.backgroundPage,
            borderRadius: BorderRadius.circular(PosTheme.radiusPill),
            border: Border.all(
              color: isSelected ? PosTheme.primaryGreen : PosTheme.borderColor,
            ),
          ),
          child: Center(
            // Top padding nudges the label down (Center splits it, so 9 → 4.5px
            // below the true centre, ~7px lower than the old bottom: 5 lift).
            child: Padding(
              padding: const EdgeInsets.only(top: 0),
              child: Text(
                name,
                // Khmer glyphs have lopsided ascent/descent, so with default
                // metrics the label sits off-centre in an evenly padded pill.
                // Fixed line height + even leading re-centres it.
                textHeightBehavior: const TextHeightBehavior(
                  applyHeightToFirstAscent: true,
                  applyHeightToLastDescent: true,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
                style: TextStyle(
                  color: isSelected ? Colors.white : PosTheme.textSecondary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  fontSize: 13,
                  height: 0.5,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
