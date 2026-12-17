import 'package:flutter/material.dart';

import '../config/pos_theme.dart';
import '../utils/l10n_extensions.dart';

/// A "back to top" button for any long scrollable screen.
///
/// Hidden until the list has been scrolled well past the first screenful —
/// [showAfterViewports] times the visible height (2 by default, so on a
/// 700px-tall list it appears after ~1400px) — then fades in; it fades out
/// again once you're back above that. Tapping it scrolls smoothly to the top.
///
/// Give it the same [ScrollController] as the list, and drop it in the
/// Scaffold's `floatingActionButton` slot (bottom-right), or into a `Stack`:
///
/// ```dart
/// final _scroll = ScrollController();
/// ...
/// Scaffold(
///   body: ListView(controller: _scroll, ...),
///   floatingActionButton: ScrollToTopButton(controller: _scroll),
/// )
/// ```
///
/// While hidden it ignores pointer input, so it never blocks taps on the
/// content underneath.
class ScrollToTopButton extends StatefulWidget {
  const ScrollToTopButton({
    super.key,
    required this.controller,
    this.showAfterViewports = 2,
  });

  final ScrollController controller;

  /// How far the list must be scrolled before the button appears, in
  /// multiples of the list's visible height.
  final double showAfterViewports;

  @override
  State<ScrollToTopButton> createState() => _ScrollToTopButtonState();
}

class _ScrollToTopButtonState extends State<ScrollToTopButton> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant ScrollToTopButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
      _onScroll();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    // No list attached yet (or more than one, which `position` can't
    // resolve): nothing to measure, so stay hidden.
    final controller = widget.controller;
    if (!controller.hasClients || controller.positions.length != 1) {
      if (_visible) setState(() => _visible = false);
      return;
    }
    final position = controller.position;
    final show =
        position.pixels >=
        position.viewportDimension * widget.showAfterViewports;
    if (show != _visible) setState(() => _visible = show);
  }

  void _scrollToTop() {
    if (!widget.controller.hasClients) return;
    widget.controller.animateTo(
      0,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 200),
        offset: _visible ? Offset.zero : const Offset(0, 0.5),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: _visible ? 1 : 0,
          child: FloatingActionButton.small(
            // Several screens may show one of these in the same route stack.
            heroTag: null,
            tooltip: context.l10n.commonBackToTop,
            backgroundColor: PosTheme.primaryGreen,
            foregroundColor: Colors.white,
            // Solid main-color fill: hover darkens it (a main-color tint
            // would be invisible on itself).
            hoverColor: Color.alphaBlend(
              Colors.black.withValues(alpha: 0.12),
              PosTheme.primaryGreen,
            ),
            onPressed: _scrollToTop,
            child: const Icon(Icons.keyboard_arrow_up),
          ),
        ),
      ),
    );
  }
}
