import 'package:flutter/material.dart';

import '../config/pos_theme.dart';

/// A [Card] that reacts to the mouse pointer: while hovered, its border
/// switches to [hoverBorderColor], a soft shadow lifts it off the page, and
/// its surface picks up a faint tint of that same color. Touch input never
/// produces hover events, so on phones/tablets this is just a plain card.
///
/// Used by the held-ticket cards (`held_tickets_dialog.dart`,
/// `dining_session_ticket_card.dart`). [Card]'s own `Material` animates
/// elevation, color and shape changes, so no explicit animation is needed
/// here.
class HoverCard extends StatefulWidget {
  const HoverCard({
    super.key,
    required this.child,
    required this.borderColor,
    required this.hoverBorderColor,
    this.borderWidth = 1,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;

  /// Border color at rest.
  final Color borderColor;

  /// Border color (and tint source) while the pointer is over the card.
  final Color hoverBorderColor;

  final double borderWidth;
  final EdgeInsetsGeometry margin;

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  bool _hovered = false;

  void _setHovered(bool value) {
    if (_hovered != value) setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final restingColor = theme.cardTheme.color ?? theme.colorScheme.surface;

    return MouseRegion(
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: Card(
        elevation: _hovered ? 3 : 0,
        color: _hovered
            ? Color.alphaBlend(
                widget.hoverBorderColor.withValues(alpha: 0.04),
                restingColor,
              )
            : restingColor,
        margin: widget.margin,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          side: BorderSide(
            color: _hovered ? widget.hoverBorderColor : widget.borderColor,
            width: widget.borderWidth,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}
