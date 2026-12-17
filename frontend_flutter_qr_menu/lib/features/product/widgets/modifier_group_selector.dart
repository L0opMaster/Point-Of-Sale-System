import 'package:flutter/material.dart';

import '../../../core/models/modifier_group.dart';
import '../../../core/models/modifier_option.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Renders one modifier group as a radio group (single-select) or checkbox
/// list (multi-select), with required groups visually marked. Selection
/// state is owned by the parent (the product detail sheet) and passed in —
/// this widget is purely presentational + reports taps via [onToggle].
class ModifierGroupSelector extends StatelessWidget {
  const ModifierGroupSelector({
    super.key,
    required this.group,
    required this.name,
    required this.selectedOptionIds,
    required this.formatter,
    required this.optionName,
    required this.onToggle,
  });

  final ModifierGroup group;
  final String name;
  final Set<int> selectedOptionIds;
  final MoneyFormatter formatter;
  final String Function(ModifierOption) optionName;
  final void Function(ModifierOption option) onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isSatisfied = !group.required || selectedOptionIds.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              name,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: group.required
                    ? (isSatisfied
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.errorContainer)
                    : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                group.required ? l10n.commonRequired : l10n.commonOptional,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: group.required
                      ? (isSatisfied
                            ? theme.colorScheme.onPrimaryContainer
                            : theme.colorScheme.onErrorContainer)
                      : theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          group.multiSelect
              ? l10n.productSelectMultiple
              : l10n.productSelectOne,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        ...group.options.map((option) {
          final selected = selectedOptionIds.contains(option.id);
          final priceLabel = option.priceDelta == 0
              ? null
              : '+${formatter.format(option.priceDelta)}';
          return InkWell(
            onTap: () => onToggle(option),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: group.multiSelect
                        ? Checkbox(
                            value: selected,
                            onChanged: (_) => onToggle(option),
                          )
                        : Center(child: _RadioDot(selected: selected)),
                  ),
                  Expanded(
                    child: Text(
                      optionName(option),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  if (priceLabel != null)
                    Text(
                      priceLabel,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

/// Minimal single-select indicator — avoids `Radio`'s `groupValue`/
/// `onChanged` (deprecated in favor of `RadioGroup`, which would be
/// overkill for this simple per-option tap-to-select list).
class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.outline;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
            )
          : null,
    );
  }
}
