import 'package:flutter/material.dart';

import '../config/pos_theme.dart';

/// Coloured title bar for POS dialogs: the main colour as background, white
/// title text, an optional leading icon, extra action buttons and an optional
/// close button.
///
/// Use it as an [AlertDialog]'s `title` with `titlePadding: EdgeInsets.zero`
/// and `clipBehavior: Clip.antiAlias`, so the bar runs edge to edge across the
/// top of the dialog and follows its rounded corners.
class DialogHeader extends StatelessWidget {
  const DialogHeader({
    super.key,
    required this.title,
    this.icon,
    this.actions = const [],
    this.onClose,
  });

  final String title;
  final IconData? icon;

  /// Extra buttons at the right (their icons are drawn white).
  final List<Widget> actions;

  /// When set, a close (X) button is added at the far right.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: PosTheme.primaryGreen,
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(foregroundColor: Colors.white),
        ),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ...actions,
              if (onClose != null)
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.close),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
