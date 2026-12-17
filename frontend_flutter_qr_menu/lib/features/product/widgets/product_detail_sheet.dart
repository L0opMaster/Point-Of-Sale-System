import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/modifier_option.dart';
import '../../../core/models/product.dart';
import '../../../core/models/selected_modifier.dart';
import '../../../core/providers/cart_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'modifier_group_selector.dart';

/// Shows the product-detail / modifier-picker bottom sheet and, on submit,
/// adds the configured line to the cart. Returns once the sheet is closed
/// (either by adding or dismissing).
Future<void> showProductDetailSheet(
  BuildContext context, {
  required Product product,
  required MoneyFormatter formatter,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) =>
        ProductDetailSheet(product: product, formatter: formatter),
  );
}

class ProductDetailSheet extends ConsumerStatefulWidget {
  const ProductDetailSheet({
    super.key,
    required this.product,
    required this.formatter,
  });

  final Product product;
  final MoneyFormatter formatter;

  @override
  ConsumerState<ProductDetailSheet> createState() => _ProductDetailSheetState();
}

class _ProductDetailSheetState extends ConsumerState<ProductDetailSheet> {
  /// The "apply to all" selection — one shared combination for the whole
  /// [_quantity] (the default behavior).
  final Map<int, Set<int>> _selectedOptionIdsByGroup = {};
  int _quantity = 1;

  /// Whether the customer has switched to "Customize each" — only
  /// meaningful (and only shown) when [_canCustomizeEachUnit] is true; see
  /// [_isCustomizingEachUnit]. Left as-is (not reset) when quantity drops to
  /// 1 and the toggle disappears, so bumping quantity back up restores
  /// whatever was already picked instead of discarding it.
  bool _customizeEachUnit = false;

  /// One selections map per unit, index-aligned 0.._quantity-1 — only read/
  /// written while [_isCustomizingEachUnit] is true. Kept in sync with
  /// [_quantity] by [_ensurePerUnitSelectionsSize], called whenever quantity
  /// or the toggle changes.
  final List<Map<int, Set<int>>> _perUnitSelections = [];
  int _activeUnitIndex = 0;

  @override
  void initState() {
    super.initState();
    for (final group in widget.product.modifierGroups) {
      _selectedOptionIdsByGroup[group.id] = <int>{};
    }
  }

  /// "Customize each" only makes sense for more than one unit of a product
  /// that actually has modifier groups to vary.
  bool get _canCustomizeEachUnit =>
      _quantity > 1 && widget.product.modifierGroups.isNotEmpty;

  /// The effective mode: the toggle's own flag, gated by whether it's
  /// currently applicable at all — see [_canCustomizeEachUnit]'s doc
  /// comment for why this can be false even while [_customizeEachUnit] is
  /// still `true` underneath (quantity dropped to 1).
  bool get _isCustomizingEachUnit =>
      _customizeEachUnit && _canCustomizeEachUnit;

  /// Grows/shrinks [_perUnitSelections] to match [_quantity]. New units are
  /// seeded with a copy of the current "apply to all" selections (not a
  /// blank slate) so switching to "Customize each" starts from whatever was
  /// already picked, and clamps [_activeUnitIndex] into range. Must be
  /// called inside the same `setState` that changes [_quantity] or
  /// [_customizeEachUnit].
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

  /// The selections map the modifier-group selector currently reads from
  /// and writes to — [_selectedOptionIdsByGroup] in the default "apply to
  /// all" mode, or the active unit's own map in "Customize each" mode.
  /// Returns the actual mutable map (not a copy), so toggling an option
  /// through this reference updates the right place either way.
  Map<int, Set<int>> get _activeSelectionsForEditing =>
      _isCustomizingEachUnit
      ? _perUnitSelections[_activeUnitIndex]
      : _selectedOptionIdsByGroup;

  bool _isValidFor(Map<int, Set<int>> selections) => widget
      .product
      .modifierGroups
      .where((g) => g.required)
      .every((g) => (selections[g.id]?.isNotEmpty ?? false));

  /// While [_isCustomizingEachUnit], every unit must independently satisfy
  /// the same required-group rule — one unit missing a required choice is
  /// still invalid even if the others are complete.
  bool get _allRequiredSatisfied {
    if (_isCustomizingEachUnit) {
      return _perUnitSelections.every(_isValidFor);
    }
    return _isValidFor(_selectedOptionIdsByGroup);
  }

  void _toggle(int groupId, bool multiSelect, ModifierOption option) {
    setState(() {
      final selections = _activeSelectionsForEditing;
      final current = selections[groupId] ?? <int>{};
      if (multiSelect) {
        if (current.contains(option.id)) {
          current.remove(option.id);
        } else {
          current.add(option.id);
        }
      } else {
        current
          ..clear()
          ..add(option.id);
      }
      selections[groupId] = current;
    });
  }

  double _deltaFor(Map<int, Set<int>> selections) {
    var total = 0.0;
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

  double get _unitPrice =>
      widget.product.price + _deltaFor(_selectedOptionIdsByGroup);

  /// Sum of every unit's own price (base + that unit's own modifier delta)
  /// — used for the line-total preview while [_isCustomizingEachUnit],
  /// since units can now have different deltas and a flat
  /// `(price + delta) * quantity` no longer applies.
  double get _customizeEachTotal {
    var total = 0.0;
    for (final unitSelections in _perUnitSelections) {
      total += widget.product.price + _deltaFor(unitSelections);
    }
    return total;
  }

  double get _lineTotal =>
      _isCustomizingEachUnit ? _customizeEachTotal : _unitPrice * _quantity;

  List<SelectedModifier> _resolveSelectedModifiers(
    Map<int, Set<int>> selections,
  ) {
    final result = <SelectedModifier>[];
    for (final group in widget.product.modifierGroups) {
      final selectedIds = selections[group.id] ?? const <int>{};
      for (final option in group.options) {
        if (selectedIds.contains(option.id)) {
          result.add(
            SelectedModifier.from(
              groupId: group.id,
              groupNameEn: group.nameEn,
              groupNameKm: group.nameKm,
              option: option,
            ),
          );
        }
      }
    }
    return result;
  }

  /// Short display summary for one unit's current selections, e.g. "Large"
  /// or "Large, Extra Shot" — shown on that unit's chip in
  /// [_buildUnitSelector] so every unit's choice is visible without tapping
  /// through each one.
  String _shortSummaryFor(Map<int, Set<int>> selections, bool isKhmer) {
    final names = <String>[];
    for (final group in widget.product.modifierGroups) {
      final selectedIds = selections[group.id] ?? const <int>{};
      for (final option in group.options) {
        if (selectedIds.contains(option.id)) {
          names.add(option.nameFor(isKhmer: isKhmer));
        }
      }
    }
    return names.join(', ');
  }

  void _showStockCapBlocked(int? availableQty) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.cartOnlyStockAvailable(availableQty ?? 0)),
        ),
      );
  }

  void _addToCart() {
    if (!_allRequiredSatisfied) return;
    if (_isCustomizingEachUnit) {
      final perUnitModifiers = _perUnitSelections
          .map(_resolveSelectedModifiers)
          .toList();
      final result = ref
          .read(cartProvider.notifier)
          .addItemsWithPerUnitModifiers(
            product: widget.product,
            perUnitModifiers: perUnitModifiers,
          );
      if (!result.ok) {
        _showStockCapBlocked(result.stockCapAvailableQty);
        return;
      }
      Navigator.of(context).pop();
      return;
    }
    final result = ref
        .read(cartProvider.notifier)
        .addItem(
          product: widget.product,
          quantity: _quantity,
          modifiers: _resolveSelectedModifiers(_selectedOptionIdsByGroup),
        );
    if (!result.ok) {
      _showStockCapBlocked(result.stockCapAvailableQty);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isKhmer = ref.watch(appLanguageProvider).isKhmer;
    final product = widget.product;
    final name = product.nameFor(isKhmer: isKhmer);

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                children: [
                  AspectRatio(
                    aspectRatio: 1.8,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child:
                          (product.imageUrl == null ||
                              product.imageUrl!.isEmpty)
                          ? Container(
                              color: theme.colorScheme.surfaceContainerHighest,
                              child: Icon(
                                Icons.restaurant_menu,
                                size: 48,
                                color: theme.colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.6),
                              ),
                            )
                          : Image.network(
                              product.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  Container(
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    child: Icon(
                                      Icons.restaurant_menu,
                                      size: 48,
                                      color: theme.colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    name,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.formatter.format(product.price),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (product.description?.isNotEmpty == true) ...[
                    const SizedBox(height: 10),
                    Text(
                      product.description!,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                  if (product.modifierGroups.isNotEmpty) ...[
                    if (_canCustomizeEachUnit) ...[
                      const SizedBox(height: 20),
                      _buildCustomizeEachToggle(l10n),
                    ],
                    if (_isCustomizingEachUnit) ...[
                      const SizedBox(height: 12),
                      _buildUnitSelector(l10n, isKhmer),
                    ],
                  ],
                  for (final group in product.modifierGroups) ...[
                    const SizedBox(height: 20),
                    ModifierGroupSelector(
                      group: group,
                      name: group.nameFor(isKhmer: isKhmer),
                      selectedOptionIds:
                          _activeSelectionsForEditing[group.id] ??
                          const <int>{},
                      formatter: widget.formatter,
                      optionName: (o) => o.nameFor(isKhmer: isKhmer),
                      onToggle: (option) =>
                          _toggle(group.id, group.multiSelect, option),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l10n.productQuantity,
                        style: theme.textTheme.titleSmall,
                      ),
                      _QuantityStepper(
                        quantity: _quantity,
                        onChanged: (q) => setState(() {
                          final wasCustomizing = _isCustomizingEachUnit;
                          _quantity = q;
                          if (_customizeEachUnit) {
                            _ensurePerUnitSelectionsSize();
                            // Dropping to a single unit exits "Customize
                            // each" (see _canCustomizeEachUnit) and falls
                            // back to the shared _selectedOptionIdsByGroup
                            // map — carry over whatever unit 1 already had
                            // instead of reverting to whatever that map
                            // last held (likely nothing), which would
                            // otherwise silently discard a choice already
                            // made and immediately fail required-modifier
                            // validation on the very next "Add" tap.
                            if (wasCustomizing &&
                                _quantity == 1 &&
                                _perUnitSelections.isNotEmpty) {
                              _selectedOptionIdsByGroup
                                ..clear()
                                ..addAll({
                                  for (final entry
                                      in _perUnitSelections.first.entries)
                                    entry.key: {...entry.value},
                                });
                            }
                          }
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 90),
                ],
              ),
            ),
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _allRequiredSatisfied ? _addToCart : null,
                  child: Text(
                    '${l10n.productAddToOrder} · ${widget.formatter.format(_lineTotal)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// "Apply to all" / "Customize each" — only rendered when
  /// [_canCustomizeEachUnit] is true (quantity > 1 and this product has
  /// modifier groups).
  Widget _buildCustomizeEachToggle(AppLocalizations l10n) {
    return SegmentedButton<bool>(
      segments: [
        ButtonSegment(
          value: false,
          label: Text(l10n.modifierSheetApplyToAll),
        ),
        ButtonSegment(
          value: true,
          label: Text(l10n.modifierSheetCustomizeEach),
        ),
      ],
      selected: {_customizeEachUnit},
      onSelectionChanged: (selection) {
        setState(() {
          _customizeEachUnit = selection.first;
          if (_customizeEachUnit) _ensurePerUnitSelectionsSize();
        });
      },
    );
  }

  /// One chip per unit ("Unit 1", "Unit 2", ...) while
  /// [_isCustomizingEachUnit] — tapping switches which unit's modifier
  /// groups are shown/edited below. Each chip's label includes that unit's
  /// current selection summary (via [_shortSummaryFor]) once it has one, so
  /// every unit's choice stays visible without tapping through all of them.
  Widget _buildUnitSelector(AppLocalizations l10n, bool isKhmer) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: List.generate(_perUnitSelections.length, (index) {
        final summary = _shortSummaryFor(
          _perUnitSelections[index],
          isKhmer,
        );
        final unitLabel = l10n.modifierSheetUnitNumber(index + 1);
        final selected = _activeUnitIndex == index;
        final theme = Theme.of(context);
        return ChoiceChip(
          label: Text(summary.isEmpty ? unitLabel : '$unitLabel · $summary'),
          selected: selected,
          onSelected: (_) => setState(() => _activeUnitIndex = index),
          showCheckmark: false,
          // Same explicit primary-color styling as CategoryChips'
          // _CategoryChip, so every chip in this app looks consistent
          // instead of this one falling back to the plain M3 default.
          labelStyle: TextStyle(
            color: selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
          selectedColor: theme.colorScheme.primary,
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
        );
      }),
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({required this.quantity, required this.onChanged});

  final int quantity;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepperButton(
          icon: Icons.remove,
          onTap: quantity > 1 ? () => onChanged(quantity - 1) : null,
        ),
        SizedBox(
          width: 36,
          child: Text(
            '$quantity',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        _StepperButton(icon: Icons.add, onTap: () => onChanged(quantity + 1)),
      ],
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    return Material(
      color: enabled
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.surfaceContainerHighest,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(
            icon,
            size: 20,
            color: enabled
                ? theme.colorScheme.onPrimaryContainer
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
