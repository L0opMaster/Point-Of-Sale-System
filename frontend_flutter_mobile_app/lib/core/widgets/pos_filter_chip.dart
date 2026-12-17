import 'package:flutter/material.dart';

import '../config/pos_theme.dart';
import 'hover_builder.dart';

/// A pill-shaped on/off chip for list filters and sort switches.
///
/// On, it is a solid main-color fill (fully opaque) with white text; off, it
/// is a plain outlined pill. Hovering tints an off chip with the main color
/// and darkens an on one — the hover is driven by state rather than an
/// `InkWell` tint, which would be painted underneath the chip's own fill.
class PosFilterChip extends StatelessWidget {
  const PosFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) {
        final Color fill;
        final Color border;
        final Color textColor;
        if (selected) {
          // Already the solid main color, so a main-color hover tint would be
          // invisible on itself — darken it instead.
          fill = hovered
              ? Color.alphaBlend(
                  Colors.black.withValues(alpha: 0.08),
                  PosTheme.primaryGreen,
                )
              : PosTheme.primaryGreen;
          border = fill;
          textColor = Colors.white;
        } else {
          final base = PosTheme.backgroundPageOf(context);
          fill = hovered
              ? Color.alphaBlend(
                  PosTheme.primaryGreen.withValues(alpha: 0.10),
                  base,
                )
              : base;
          border = hovered
              ? PosTheme.primaryGreen
              : PosTheme.borderColorOf(context);
          textColor = hovered
              ? PosTheme.primaryGreen
              : PosTheme.textSecondaryOf(context);
        }

        return Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(PosTheme.radiusPill),
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(PosTheme.radiusPill),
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
