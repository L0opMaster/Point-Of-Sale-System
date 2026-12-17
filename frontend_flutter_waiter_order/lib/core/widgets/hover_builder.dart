// Ported from `frontend-flutter-pos/lib/core/widgets/hover_builder.dart`
// — COPY/ADAPT NEARLY EXACTLY (no PosTheme dependency, so a verbatim copy).
import 'package:flutter/material.dart';

/// Tells [builder] whether a mouse pointer is currently over this widget, so
/// a custom-painted control (one whose fill is its own opaque decoration,
/// where `InkWell`'s hover tint would be painted underneath and hidden) can
/// recolor itself. The state lives here, so a hover only rebuilds [builder]'s
/// subtree, not whatever screen the control sits in.
///
/// Touch input never produces hover events, so [builder] always sees `false`
/// on phones/tablets.
class HoverBuilder extends StatefulWidget {
  const HoverBuilder({
    super.key,
    required this.builder,
    this.cursor = SystemMouseCursors.click,
  });

  final Widget Function(BuildContext context, bool hovered) builder;

  /// Pointer shown while hovering. Defaults to the "clickable" hand, since
  /// this is meant for tappable controls.
  final MouseCursor cursor;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hovered = false;

  void _setHovered(bool value) {
    if (_hovered != value) setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: widget.builder(context, _hovered),
    );
  }
}
