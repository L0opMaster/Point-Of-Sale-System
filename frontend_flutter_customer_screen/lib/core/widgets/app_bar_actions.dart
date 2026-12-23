import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_strings.dart';
import '../providers/language_provider.dart';
import '../providers/main_color_provider.dart';

/// App bar actions shared by every top-level screen: a language switcher
/// (English/Khmer), a theme-color picker, and — when [onDisconnect] is
/// given — a disconnect button. Pass `null` for [onDisconnect] on screens
/// with nothing to disconnect from yet (e.g. the pairing form).
List<Widget> buildAppBarActions({
  required BuildContext context,
  required WidgetRef ref,
  VoidCallback? onDisconnect,
}) {
  final AppLanguage language = ref.watch(appLanguageProvider);
  final AppStrings strings = AppStrings(language);

  return [
    PopupMenuButton<AppLanguage>(
      tooltip: strings.languageTooltip,
      icon: const Icon(Icons.language),
      initialValue: language,
      onSelected: (final AppLanguage selected) =>
          ref.read(appLanguageProvider.notifier).setLanguage(selected),
      itemBuilder: (final BuildContext _) => const [
        CheckedPopupMenuItem<AppLanguage>(
          value: AppLanguage.en,
          child: Text('English'),
        ),
        CheckedPopupMenuItem<AppLanguage>(
          value: AppLanguage.km,
          child: Text('ខ្មែរ'),
        ),
      ],
    ),
    IconButton(
      tooltip: strings.colorTooltip,
      icon: const Icon(Icons.palette_outlined),
      onPressed: () => _showColorPicker(context, ref, strings),
    ),
    if (onDisconnect != null)
      IconButton(
        tooltip: strings.disconnectTooltip,
        icon: const Icon(Icons.link_off),
        onPressed: onDisconnect,
      ),
  ];
}

Future<void> _showColorPicker(
  final BuildContext context,
  final WidgetRef ref,
  final AppStrings strings,
) {
  final Color current = ref.read(mainColorProvider);
  return showDialog<void>(
    context: context,
    builder: (final BuildContext dialogContext) {
      return AlertDialog(
        title: Text(strings.chooseColorTitle),
        content: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: kMainColorOptions.map((final Color color) {
            final bool selected = color.toARGB32() == current.toARGB32();
            return _ColorSwatch(
              color: color,
              selected: selected,
              activeRingColor: current,
              semanticsLabel: strings.colorOptionSemantics,
              onTap: () {
                ref.read(mainColorProvider.notifier).setMainColor(color);
                Navigator.of(dialogContext).pop();
              },
            );
          }).toList(),
        ),
      );
    },
  );
}

/// One swatch in the color picker. A plain `GestureDetector` (no feedback
/// at all) or a bare `InkWell` (the swatch's own solid fill sits as its
/// *child*, an opaque circle that paints in front of the Material's ink
/// layer rather than blending with it — the ink hover/press tint would
/// render invisible underneath it, same failure mode as
/// `report_filter_bar.dart`'s menu rows in the POS app) both fail to show
/// anything on hover, so this tracks hover explicitly instead and paints
/// the response itself.
class _ColorSwatch extends StatefulWidget {
  const _ColorSwatch({
    required this.color,
    required this.selected,
    required this.activeRingColor,
    required this.semanticsLabel,
    required this.onTap,
  });

  final Color color;
  final bool selected;

  /// The live main color — used for the selected swatch's ring (an
  /// "active mark tracks the main color" convention shared with the rest
  /// of the app) and as the hover tint's own color, so hovering any
  /// swatch always previews against the app's *current* accent, not each
  /// option's own color.
  final Color activeRingColor;

  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  State<_ColorSwatch> createState() => _ColorSwatchState();
}

class _ColorSwatchState extends State<_ColorSwatch> {
  bool _hovered = false;

  void _setHovered(bool value) {
    if (_hovered != value) setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    final Color? ringColor = widget.selected
        ? widget.activeRingColor
        : _hovered
        ? widget.activeRingColor.withValues(alpha: 0.7)
        : null;

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.semanticsLabel,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: widget.onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: _hovered ? 44 : 40,
                height: _hovered ? 44 : 40,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                  border: ringColor == null
                      ? null
                      : Border.all(color: ringColor, width: 3),
                  boxShadow: _hovered
                      ? [
                          BoxShadow(
                            color: widget.activeRingColor.withValues(alpha: 0.35),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
                child: widget.selected
                    ? const Icon(Icons.check, color: Colors.white, size: 20)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
