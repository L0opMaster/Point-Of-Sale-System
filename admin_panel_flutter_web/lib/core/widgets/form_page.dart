import 'package:flutter/material.dart';

/// The frame of a desktop form page (the pattern every ported form follows): a header - back to the list, the title, Cancel and Save - over
/// a body that uses the width: a main pane and a side pane next to each other on a wide screen, stacked in a narrow window.
class FormPage extends StatelessWidget {
  const FormPage({
    super.key,
    required this.title,
    required this.backLabel,
    required this.onBack,
    required this.main,
    this.side = const [],
    this.onSave,
    this.saving = false,
    this.saveLabel = 'Save',
    this.cancelLabel = 'Cancel',
    this.showBackButton = true,
    this.error,
  });

  final String title;
  final String backLabel;
  final VoidCallback onBack;

  /// The cards of the main (left) pane and of the side (right) pane.
  final List<Widget> main;
  final List<Widget> side;

  /// Null: nothing to save (a read-only form shows no Save button).
  final VoidCallback? onSave;
  final bool saving;
  final String saveLabel;
  final String cancelLabel;
  final bool showBackButton;

  /// The server's refusal, shown above the body.
  final String? error;

  /// Side by side from this content width; stacked below it.
  static const double twoPaneFrom = 1000;

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 20, 8),
          child: Row(
            children: [
              if (showBackButton) ...[
                TextButton.icon(key: const ValueKey('form-back'), onPressed: onBack, icon: const Icon(Icons.arrow_back), label: Text(backLabel)),
                const SizedBox(width: 12),
              ] else
                const SizedBox(width: 8),
              Expanded(child: Text(title, key: const ValueKey('form-title'), style: Theme.of(context).textTheme.titleLarge)),
              OutlinedButton(key: const ValueKey('form-cancel'), onPressed: saving ? null : onBack, child: Text(cancelLabel)),
              if (onSave != null) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const ValueKey('form-save'),
                  onPressed: saving ? null : onSave,
                  icon: saving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_outlined),
                  label: Text(saveLabel),
                ),
              ],
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Container(
              key: const ValueKey('form-error'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Icon(Icons.error_outline, color: scheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(child: Text(error!, style: TextStyle(color: scheme.onErrorContainer))),
              ]),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const double gap = 16;
              Widget pane(final List<Widget> cards) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final Widget c in cards) ...[c, const SizedBox(height: gap)],
                    ],
                  );
              final bool twoPane = side.isNotEmpty && constraints.maxWidth >= twoPaneFrom;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: twoPane
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: pane(main)),
                          const SizedBox(width: gap),
                          Expanded(flex: 2, child: pane(side)),
                        ],
                      )
                    : pane([...main, ...side]),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A titled card of a form.
class FormSection extends StatelessWidget {
  const FormSection({super.key, required this.title, this.icon, required this.child, this.trailing});

  final String title;
  final IconData? icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(final BuildContext context) => Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                  Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      );
}

/// Form fields laid out in [columns] columns (one in a narrow card), row by row.
class FieldGrid extends StatelessWidget {
  const FieldGrid({super.key, required this.children, this.columns = 2});

  final List<Widget> children;
  final int columns;

  @override
  Widget build(final BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          const double gap = 16;
          final int cols = constraints.maxWidth < 520 ? 1 : columns;
          final double width = (constraints.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (final Widget c in children) SizedBox(width: width, child: c)],
          );
        },
      );
}
