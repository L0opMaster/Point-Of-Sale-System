import 'package:flutter/material.dart';

/// The coloured title bar of a dialog: the theme's primary colour with its onPrimary text, an optional leading icon, extra buttons, and a
/// close (X) button at the far right.
///
/// Use it as an [AlertDialog]'s `title` with `titlePadding: EdgeInsets.zero` and `clipBehavior: Clip.antiAlias`, so the bar runs edge to edge
/// across the top of the dialog and follows its rounded corners. [HeaderedAlertDialog] does all of that.
class DialogHeader extends StatelessWidget {
  const DialogHeader({
    super.key,
    this.title,
    this.child,
    this.icon,
    this.actions = const [],
    this.onClose,
    this.closeEnabled = true,
  }) : assert(title != null || child != null, 'a header needs a title');

  /// A one-line title, cut off with an ellipsis.
  final String? title;

  /// The title as a widget, in place of [title]. It takes the header's text style and wraps when it is long.
  final Widget? child;

  final IconData? icon;

  /// Extra buttons at the right, before the close button.
  final List<Widget> actions;

  /// When set, a close (X) button is added at the far right.
  final VoidCallback? onClose;

  /// False greys the close button out, while the dialog is saving for example.
  final bool closeEnabled;

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color foreground = scheme.onPrimary;
    final TextStyle titleStyle = TextStyle(color: foreground, fontSize: 19, fontWeight: FontWeight.w700);
    return Container(
      width: double.infinity,
      color: scheme.primary,
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(foregroundColor: foreground, disabledForegroundColor: foreground.withValues(alpha: 0.38)),
        ),
        child: IconTheme(
          data: IconThemeData(color: foreground),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: child != null
                    ? DefaultTextStyle.merge(style: titleStyle, child: child!)
                    : Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
              ),
              ...actions,
              if (onClose != null)
                IconButton(
                  key: const ValueKey('dialog-close'),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: closeEnabled ? onClose : null,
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

/// An [AlertDialog] with the standard [DialogHeader]: the X closes the dialog as tapping outside it would, so whoever opened it gets null. It
/// asks to pop rather than popping, so a dialog that refuses to close (a `PopScope`) stays open.
class HeaderedAlertDialog extends StatelessWidget {
  const HeaderedAlertDialog({
    super.key,
    required this.title,
    this.icon,
    this.headerActions = const [],
    this.closeEnabled = true,
    this.content,
    this.actions,
    this.contentPadding,
    this.actionsPadding,
    this.insetPadding,
    this.shape,
  });

  final Widget title;
  final IconData? icon;
  final List<Widget> headerActions;

  /// False while the dialog is busy: closing it then would leave the work running with nothing on screen to answer to.
  final bool closeEnabled;

  final Widget? content;
  final List<Widget>? actions;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsetsGeometry? actionsPadding;
  final EdgeInsets? insetPadding;
  final ShapeBorder? shape;

  @override
  Widget build(final BuildContext context) => AlertDialog(
        clipBehavior: Clip.antiAlias,
        titlePadding: EdgeInsets.zero,
        title: DialogHeader(
          icon: icon,
          actions: headerActions,
          onClose: () => Navigator.maybePop(context),
          closeEnabled: closeEnabled,
          child: title,
        ),
        content: content,
        actions: actions,
        contentPadding: contentPadding,
        actionsPadding: actionsPadding,
        insetPadding: insetPadding,
        shape: shape,
      );
}
