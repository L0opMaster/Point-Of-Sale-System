// Ported from `frontend-flutter-pos/lib/core/widgets/pos_filter_chip.dart`
// — COPY/ADAPT: `PosTheme.xxxOf(context)` (dark-mode-aware) calls become
// plain `WaiterTheme.xxx` statics (this app is light-only, see
// WaiterTheme's own doc comment), and a new optional [color] lets a caller
// override the main color for one chip — e.g. `order_ticket_list_screen
// .dart`'s status filter, where each option is color-coded by
// WaiterTicketStatus rather than all sharing the app's main color.
import 'package:flutter/material.dart';

import '../config/waiter_theme.dart';
import 'hover_builder.dart';

/// A pill-shaped on/off chip for list filters and sort switches.
///
/// On, it is a solid color fill (fully opaque, [color] or the app's main
/// color) with white text; off, it is a plain outlined pill. Hovering tints
/// an off chip with that same color and darkens an on one — the hover is
/// driven by state rather than an `InkWell` tint, which would be painted
/// underneath the chip's own fill.
class PosFilterChip extends StatelessWidget {
  const PosFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Overrides the app's main color for this one chip. Null uses
  /// [WaiterTheme.primaryGreen], same as every other filter chip.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? WaiterTheme.primaryGreen;
    return HoverBuilder(
      builder: (context, hovered) {
        final Color fill;
        final Color border;
        final Color textColor;
        if (selected) {
          // Already the solid accent color, so tinting it with itself on
          // hover would be invisible — darken it instead.
          fill = hovered
              ? Color.alphaBlend(
                  Colors.black.withValues(alpha: 0.08),
                  accent,
                )
              : accent;
          border = fill;
          textColor = Colors.white;
        } else {
          const base = WaiterTheme.backgroundPage;
          fill = hovered
              ? Color.alphaBlend(accent.withValues(alpha: 0.10), base)
              : base;
          border = hovered ? accent : WaiterTheme.borderColor;
          textColor = hovered ? accent : WaiterTheme.textSecondary;
        }

        return Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(WaiterTheme.radiusPill),
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(WaiterTheme.radiusPill),
                  border: Border.all(color: border),
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
