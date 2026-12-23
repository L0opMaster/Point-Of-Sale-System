import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/waiter_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/waiter_cart_item.dart';
import '../models/waiter_product.dart';
import '../providers/waiter_cart_provider.dart';

/// Bottom sheet for choosing modifiers/quantity/note before adding a
/// product to the cart. Enforces the same rules the backend does (see
/// `QrOrderService#resolveModifiers`, reused for waiter orders): a
/// required group must have a selection, a non-multi-select group allows
/// at most one — client-side here only to give immediate feedback; the
/// backend re-validates regardless.
///
/// "Apply to all" / "Customize each" (quantity > 1, this product has
/// modifier groups): same behavior as `frontend-flutter-pos`'s
/// `ProductModifierSheet`, ported here as its own copy rather than a
/// shared import (this app has no shared package with POS — see
/// `WaiterTheme`'s doc comment for the same convention). Default is
/// "Apply to all" (today's/the existing behavior, unchanged) — one shared
/// modifier combination applied to the whole quantity, popped as a single
/// [WaiterCartItem]. Switching to "Customize each" instead applies the
/// cart mutation itself, directly through
/// [WaiterCartNotifier.addItemsWithPerUnitModifiers] (there's no single
/// [WaiterCartItem] to hand back once units can differ), then pops with
/// no value — callers already treat a null result as "nothing to add"
/// (see `product_selection_screen.dart`), so no call-site changes are
/// needed for this path to work.
///
/// Returns the built [WaiterCartItem] via `Navigator.pop` in "Apply to
/// all" mode, or null either when "Customize each" already applied the
/// cart mutation itself, or when the sheet was dismissed (scrim tap, drag,
/// back button) without adding anything.
Future<WaiterCartItem?> showProductModifierSheet(
  final BuildContext context, {
  required final WaiterProduct product,
  required final String lineId,
}) {
  return showModalBottomSheet<WaiterCartItem>(
    context: context,
    isScrollControlled: true,
    builder: (final context) =>
        _ProductModifierSheet(product: product, lineId: lineId),
  );
}

class _ProductModifierSheet extends ConsumerStatefulWidget {
  const _ProductModifierSheet({required this.product, required this.lineId});

  final WaiterProduct product;
  final String lineId;

  @override
  ConsumerState<_ProductModifierSheet> createState() =>
      _ProductModifierSheetState();
}

class _ProductModifierSheetState extends ConsumerState<_ProductModifierSheet> {
  /// groupId -> set of selected optionIds. The "apply to all" selection —
  /// one shared combination for the whole [_quantity] (default behavior,
  /// unchanged).
  final Map<int, Set<int>> _selectedOptionIdsByGroup = {};
  final TextEditingController _noteController = TextEditingController();
  int _quantity = 1;

  /// Whether the waiter has switched to "Customize each" — only
  /// meaningful (and only shown) when [_canCustomizeEachUnit] is true; see
  /// [_isCustomizingEachUnit]. Left as-is (not reset) when quantity drops
  /// to 1 and the toggle disappears, so bumping quantity back up restores
  /// whatever the waiter already picked instead of discarding it.
  bool _customizeEachUnit = false;

  /// One selections map per unit, index-aligned 0.._quantity-1 — only
  /// read/written while [_isCustomizingEachUnit] is true. Kept in sync
  /// with [_quantity] by [_ensurePerUnitSelectionsSize], called whenever
  /// quantity or the toggle changes.
  final List<Map<int, Set<int>>> _perUnitSelections = [];
  int _activeUnitIndex = 0;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  /// "Customize each" only makes sense for more than one unit of a
  /// product that actually has modifier groups to vary.
  bool get _canCustomizeEachUnit =>
      _quantity > 1 && widget.product.modifierGroups.isNotEmpty;

  /// The effective mode: the toggle's own flag, gated by whether it's
  /// currently applicable at all — see [_canCustomizeEachUnit]'s doc
  /// comment for why this can be false even while [_customizeEachUnit] is
  /// still `true` underneath (quantity dropped to 1).
  bool get _isCustomizingEachUnit =>
      _customizeEachUnit && _canCustomizeEachUnit;

  /// Grows/shrinks [_perUnitSelections] to match [_quantity]. New units
  /// are seeded with a copy of the current "apply to all"
  /// [_selectedOptionIdsByGroup] (not a blank slate) so switching to
  /// "Customize each" starts from whatever was already picked, and clamps
  /// [_activeUnitIndex] into range. Must be called inside the same
  /// `setState` that changes [_quantity] or [_customizeEachUnit].
  void _ensurePerUnitSelectionsSize() {
    while (_perUnitSelections.length < _quantity) {
      _perUnitSelections.add({
        for (final entry in _selectedOptionIdsByGroup.entries)
          entry.key: {...entry.value},
      });
    }
    while (_perUnitSelections.length > _quantity) {
      _perUnitSelections.removeLast();
    }
    if (_activeUnitIndex >= _perUnitSelections.length) {
      _activeUnitIndex = _perUnitSelections.isEmpty
          ? 0
          : _perUnitSelections.length - 1;
    }
  }

  /// The selections map the modifier-group checkboxes/radios currently
  /// read from and write to — [_selectedOptionIdsByGroup] in the default
  /// "apply to all" mode, or the active unit's own map in "Customize
  /// each" mode. Returns the actual mutable map (not a copy), so toggling
  /// an option through this reference updates the right place either way.
  Map<int, Set<int>> get _activeSelectionsForEditing => _isCustomizingEachUnit
      ? _perUnitSelections[_activeUnitIndex]
      : _selectedOptionIdsByGroup;

  bool _isValidFor(final Map<int, Set<int>> selections) => widget
      .product
      .modifierGroups
      .where((final g) => g.required)
      .every((final g) => (selections[g.id] ?? {}).isNotEmpty);

  /// While [_isCustomizingEachUnit], every unit must independently
  /// satisfy the same required-group rule — one unit missing a required
  /// choice is still invalid even if the others are complete.
  bool get _isValid {
    if (_isCustomizingEachUnit) {
      return _perUnitSelections.every(_isValidFor);
    }
    return _isValidFor(_selectedOptionIdsByGroup);
  }

  void _toggleOption(final WaiterModifierGroup group, final int optionId) {
    setState(() {
      final selected = _activeSelectionsForEditing.putIfAbsent(
        group.id,
        () => {},
      );
      if (group.multiSelect) {
        selected.contains(optionId)
            ? selected.remove(optionId)
            : selected.add(optionId);
      } else {
        selected
          ..clear()
          ..add(optionId);
      }
    });
  }

  List<WaiterModifierSelection> _resolveSelectedModifiers(
    final Map<int, Set<int>> selections,
  ) => [
    for (final group in widget.product.modifierGroups)
      for (final option in group.options)
        if ((selections[group.id] ?? {}).contains(option.id))
          WaiterModifierSelection(
            groupId: group.id,
            groupNameEn: group.nameEn,
            groupNameKm: group.nameKm,
            option: option,
          ),
  ];

  double _deltaFor(final Map<int, Set<int>> selections) {
    double total = 0;
    for (final group in widget.product.modifierGroups) {
      final selectedIds = selections[group.id] ?? const <int>{};
      for (final option in group.options) {
        if (selectedIds.contains(option.id)) {
          total += option.priceDelta;
        }
      }
    }
    return total;
  }

  /// Sum of every unit's own price (base + that unit's own modifier
  /// delta) — used for the line-total preview while
  /// [_isCustomizingEachUnit], since units can now have different deltas
  /// and a flat `(price + delta) * quantity` no longer applies.
  double get _customizeEachTotal {
    double total = 0;
    for (final unitSelections in _perUnitSelections) {
      total += widget.product.price + _deltaFor(unitSelections);
    }
    return total;
  }

  /// Short display summary for one unit's current selections, e.g. "50%"
  /// or "50%, Less Ice" — shown on that unit's chip in [_buildUnitSelector]
  /// so every unit's choice is visible without tapping through each one.
  String _shortSummaryFor(
    final Map<int, Set<int>> selections,
    final AppLanguage language,
  ) {
    final names = <String>[];
    for (final group in widget.product.modifierGroups) {
      final selectedIds = selections[group.id] ?? const <int>{};
      for (final option in group.options) {
        if (selectedIds.contains(option.id)) {
          names.add(option.localizedName(language));
        }
      }
    }
    return names.join(', ');
  }

  void _addToCart() {
    if (_isCustomizingEachUnit) {
      // Per-unit path: this sheet applies the cart mutation itself (there
      // is no single WaiterCartItem to hand back once units can differ),
      // then pops with no value — see this file's top-level doc comment.
      final perUnitModifiers = _perUnitSelections
          .map(_resolveSelectedModifiers)
          .toList();
      ref
          .read(waiterCartProvider.notifier)
          .addItemsWithPerUnitModifiers(
            product: widget.product,
            perUnitModifiers: perUnitModifiers,
            note: _noteController.text.trim(),
          );
      Navigator.of(context).pop();
      return;
    }

    Navigator.of(context).pop(
      WaiterCartItem(
        lineId: widget.lineId,
        product: widget.product,
        quantity: _quantity,
        note: _noteController.text.trim(),
        selections: _resolveSelectedModifiers(_selectedOptionIdsByGroup),
      ),
    );
  }

  @override
  Widget build(final BuildContext context) {
    final language = ref.watch(appLanguageProvider);
    final l10n = AppLocalizations.of(context);
    final lineTotal = _isCustomizingEachUnit
        ? _customizeEachTotal
        : (widget.product.price + _deltaFor(_selectedOptionIdsByGroup)) *
              _quantity;

    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (final context, final scrollController) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(WaiterTheme.spacingLg),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.product.localizedName(language),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.symmetric(
                  horizontal: WaiterTheme.spacingLg,
                ),
                children: [
                  if (widget.product.modifierGroups.isNotEmpty) ...[
                    if (_canCustomizeEachUnit) ...[
                      _buildCustomizeEachToggle(l10n),
                      const SizedBox(height: WaiterTheme.spacingMd),
                    ],
                    if (_isCustomizingEachUnit) ...[
                      _buildUnitSelector(l10n, language),
                      const SizedBox(height: WaiterTheme.spacingMd),
                    ],
                  ],
                  for (final group in widget.product.modifierGroups)
                    _ModifierGroupSection(
                      group: group,
                      language: language,
                      currencyCode: watchCurrency(ref),
                      selectedOptionIds:
                          _activeSelectionsForEditing[group.id] ?? {},
                      onToggle: (final optionId) =>
                          _toggleOption(group, optionId),
                    ),
                  const SizedBox(height: WaiterTheme.spacingSm),
                  TextField(
                    controller: _noteController,
                    decoration: InputDecoration(
                      labelText: l10n.modifierNoteHint,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(WaiterTheme.spacingLg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(l10n.modifierSheetLineTotal),
                        Text(
                          formatAmount(lineTotal, watchCurrency(ref)),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: WaiterTheme.spacingSm),
                    Row(
                      children: [
                        IconButton.filledTonal(
                          onPressed: _quantity > 1
                              ? () => setState(() {
                                  _quantity--;
                                  if (_customizeEachUnit) {
                                    _ensurePerUnitSelectionsSize();
                                    // Dropping to a single unit exits
                                    // "Customize each" (see
                                    // _canCustomizeEachUnit) and falls
                                    // back to the shared
                                    // _selectedOptionIdsByGroup map —
                                    // carry over whatever unit 1 already
                                    // had instead of reverting to
                                    // whatever it last held (likely
                                    // nothing), which would otherwise
                                    // silently discard a choice the
                                    // waiter already made and
                                    // immediately fail required-modifier
                                    // validation on the very next "Add"
                                    // tap.
                                    if (_quantity == 1 &&
                                        _perUnitSelections.isNotEmpty) {
                                      _selectedOptionIdsByGroup
                                        ..clear()
                                        ..addAll({
                                          for (final entry
                                              in _perUnitSelections
                                                  .first
                                                  .entries)
                                            entry.key: {...entry.value},
                                        });
                                    }
                                  }
                                })
                              : null,
                          icon: const Icon(Icons.remove),
                        ),
                        SizedBox(
                          width: 40,
                          child: Text(
                            '$_quantity',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () => setState(() {
                            _quantity++;
                            if (_customizeEachUnit) {
                              _ensurePerUnitSelectionsSize();
                            }
                          }),
                          icon: const Icon(Icons.add),
                        ),
                        const SizedBox(width: WaiterTheme.spacingMd),
                        Expanded(
                          child: FilledButton(
                            onPressed: _isValid ? _addToCart : null,
                            child: Text(l10n.modifierAddToCart),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Apply to all" / "Customize each" — only rendered when
  /// [_canCustomizeEachUnit] is true (quantity > 1 and this product has
  /// modifier groups).
  Widget _buildCustomizeEachToggle(final AppLocalizations l10n) {
    return SegmentedButton<bool>(
      segments: [
        ButtonSegment(
          value: false,
          label: Text(
            l10n.modifierSheetApplyToAll,
            style: TextStyle(color: Colors.black),
          ),
        ),
        ButtonSegment(
          value: true,
          label: Text(
            l10n.modifierSheetCustomizeEach,
            style: TextStyle(color: Colors.black),
          ),
        ),
      ],
      selected: {_customizeEachUnit},
      onSelectionChanged: (final selection) {
        setState(() {
          _customizeEachUnit = selection.first;
          if (_customizeEachUnit) _ensurePerUnitSelectionsSize();
        });
      },
    );
  }

  /// One chip per unit ("Unit 1", "Unit 2", ...) while
  /// [_isCustomizingEachUnit] — tapping switches which unit's modifier
  /// groups are shown/edited below. Each chip's label includes that
  /// unit's current selection summary (via [_shortSummaryFor]) once it
  /// has one, so every unit's choice stays visible without tapping
  /// through all of them.
  Widget _buildUnitSelector(
    final AppLocalizations l10n,
    final AppLanguage language,
  ) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: List.generate(_perUnitSelections.length, (final index) {
        final summary = _shortSummaryFor(_perUnitSelections[index], language);
        final unitLabel = l10n.modifierSheetUnitNumber(index + 1);
        return PosFilterChip(
          label: summary.isEmpty ? unitLabel : '$unitLabel · $summary',
          selected: _activeUnitIndex == index,
          onTap: () => setState(() => _activeUnitIndex = index),
        );
      }),
    );
  }
}

class _ModifierGroupSection extends StatelessWidget {
  const _ModifierGroupSection({
    required this.group,
    required this.language,
    required this.currencyCode,
    required this.selectedOptionIds,
    required this.onToggle,
  });

  final WaiterModifierGroup group;
  final AppLanguage language;
  final String currencyCode;
  final Set<int> selectedOptionIds;
  final void Function(int optionId) onToggle;

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final groupName = group.localizedName(language);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: WaiterTheme.spacingMd),
        Text(
          group.required ? '$groupName (${l10n.commonRequired})' : groupName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        for (final option in group.options)
          if (group.multiSelect)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: selectedOptionIds.contains(option.id),
              onChanged: (final _) => onToggle(option.id),
              title: Text(option.localizedName(language)),
              secondary: option.priceDelta != 0
                  ? Text('+${formatAmount(option.priceDelta, currencyCode)}')
                  : null,
            )
          else
            RadioGroup<int>(
              groupValue: selectedOptionIds.isEmpty
                  ? null
                  : selectedOptionIds.first,
              onChanged: (final int? value) {
                if (value != null) {
                  onToggle(value);
                }
              },
              child: RadioListTile<int>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: option.id,
                title: Text(option.localizedName(language)),
                secondary: option.priceDelta != 0
                    ? Text('+${formatAmount(option.priceDelta, currencyCode)}')
                    : null,
              ),
            ),
      ],
    );
  }
}
