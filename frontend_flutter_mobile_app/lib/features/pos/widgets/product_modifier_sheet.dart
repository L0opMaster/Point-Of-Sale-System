import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/cart_models.dart';
import '../models/modifier_models.dart';
import '../models/product_models.dart';
import '../providers/cart_provider.dart';

/// Loyverse-style bottom sheet for customizing a product before adding to cart.
/// Shows product details, modifier group selection, quantity stepper, and
/// note field.
///
/// Pass [initialItem] (an existing cart line for this same product) to open
/// the sheet in "edit" mode instead: fields are pre-filled from it, the
/// returned [CartItem] carries over its `id`/`addedAt`, and the caller should
/// apply the result back onto that same line instead of adding a new one.
/// Exception: switching on "Customize each" (see [_canCustomizeEachUnit])
/// while editing replaces that one line with several per-unit lines
/// directly, bypassing the pop-a-value contract — see the per-unit branch
/// in the Add/Update button's `onPressed`.
class ProductModifierSheet extends ConsumerStatefulWidget {
  final Product product;
  final CartItem? initialItem;

  const ProductModifierSheet({
    super.key,
    required this.product,
    this.initialItem,
  });

  @override
  ConsumerState<ProductModifierSheet> createState() =>
      _ProductModifierSheetState();
}

class _ProductModifierSheetState extends ConsumerState<ProductModifierSheet> {
  int _qty = 1;
  final TextEditingController _noteCtl = TextEditingController();

  /// groupId -> set of selected optionIds. The "apply to all" selection —
  /// one shared combination for the whole [_qty] (today's/the default
  /// behavior, unchanged).
  final Map<int, Set<int>> _selections = {};
  bool _showValidation = false;

  /// Whether the cashier has switched to "Customize each" — only
  /// meaningful (and only shown) when [_canCustomizeEachUnit] is true;
  /// see [_isCustomizingEachUnit]. Left as-is (not reset) when quantity
  /// drops to 1 and the toggle disappears, so bumping quantity back up
  /// restores whatever the cashier already picked instead of discarding it.
  bool _customizeEachUnit = false;

  /// One selections map per unit, index-aligned 0.._qty-1 — only read/
  /// written while [_isCustomizingEachUnit] is true. Kept in sync with
  /// [_qty] by [_ensurePerUnitSelectionsSize], called whenever quantity or
  /// the toggle changes.
  final List<Map<int, Set<int>>> _perUnitSelections = [];
  int _activeUnitIndex = 0;

  /// "Customize each" makes sense for more than one unit of a product that
  /// actually has modifier groups to vary — whether adding a fresh line or
  /// editing an existing one (see [ProductModifierSheet.initialItem]).
  /// Editing works the same way underneath: the original shared-modifier
  /// line is replaced with the new per-unit lines (see the per-unit branch
  /// in the Add/Update button's `onPressed`), rather than updated in place
  /// — a single [CartItem] has one modifier selection, so once units
  /// differ it can no longer be that one line.
  bool get _canCustomizeEachUnit =>
      _qty > 1 && widget.product.modifierGroups.isNotEmpty;

  /// The effective mode: the toggle's own flag, gated by whether it's
  /// currently applicable at all — see [_canCustomizeEachUnit]'s doc
  /// comment for why this can be false even while [_customizeEachUnit] is
  /// still `true` underneath (quantity dropped to 1).
  bool get _isCustomizingEachUnit =>
      _customizeEachUnit && _canCustomizeEachUnit;

  /// Grows/shrinks [_perUnitSelections] to match [_qty]. New units are
  /// seeded with a copy of the current "apply to all" [_selections] (not a
  /// blank slate) so switching to "Customize each" starts from whatever
  /// was already picked, and clamps [_activeUnitIndex] into range. Must be
  /// called inside the same `setState` that changes [_qty] or
  /// [_customizeEachUnit].
  void _ensurePerUnitSelectionsSize() {
    while (_perUnitSelections.length < _qty) {
      _perUnitSelections.add({
        for (final entry in _selections.entries) entry.key: {...entry.value},
      });
    }
    while (_perUnitSelections.length > _qty) {
      _perUnitSelections.removeLast();
    }
    if (_activeUnitIndex >= _perUnitSelections.length) {
      _activeUnitIndex = _perUnitSelections.isEmpty
          ? 0
          : _perUnitSelections.length - 1;
    }
  }

  /// The selections map the modifier-group checkboxes/radios currently
  /// read from and write to — [_selections] in the default "apply to all"
  /// mode, or the active unit's own map in "Customize each" mode. Returns
  /// the actual mutable map (not a copy), so toggling an option through
  /// this reference updates the right place either way.
  Map<int, Set<int>> get _activeSelectionsForEditing => _isCustomizingEachUnit
      ? _perUnitSelections[_activeUnitIndex]
      : _selections;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialItem;
    if (initial != null) {
      _qty = initial.qty;
      _noteCtl.text = initial.note ?? '';
      for (final m in initial.selectedModifiers) {
        _selections.putIfAbsent(m.groupId, () => <int>{}).add(m.optionId);
      }
    }
  }

  @override
  void dispose() {
    _noteCtl.dispose();
    super.dispose();
  }

  double _deltaFor(Map<int, Set<int>> selections) {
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

  double get _selectedDelta => _deltaFor(_selections);

  /// Sum of every unit's own price (base + that unit's own modifier delta)
  /// — used for the line-total preview while [_isCustomizingEachUnit],
  /// since units can now have different deltas and a flat
  /// `(price + delta) * qty` no longer applies.
  double get _customizeEachTotal {
    double total = 0;
    for (final unitSelections in _perUnitSelections) {
      total += widget.product.price + _deltaFor(unitSelections);
    }
    return total;
  }

  bool _isValidFor(Map<int, Set<int>> selections) {
    for (final group in widget.product.modifierGroups) {
      if (group.isRequired) {
        final selectedIds = selections[group.id] ?? const <int>{};
        if (selectedIds.isEmpty) return false;
      }
    }
    return true;
  }

  /// While [_isCustomizingEachUnit], every unit must independently satisfy
  /// the same required-group rule — one unit missing a required choice is
  /// still invalid even if the others are complete.
  bool get _isValid {
    if (_isCustomizingEachUnit) {
      return _perUnitSelections.every(_isValidFor);
    }
    return _isValidFor(_selections);
  }

  List<SelectedModifier> _resolveSelectedModifiers(
    Map<int, Set<int>> selections,
  ) {
    final lang = ref.read(appLanguageProvider);
    final List<SelectedModifier> result = [];
    for (final group in widget.product.modifierGroups) {
      final selectedIds = selections[group.id] ?? const <int>{};
      for (final option in group.options) {
        if (selectedIds.contains(option.id)) {
          result.add(
            SelectedModifier(
              groupId: group.id,
              groupName: group.localizedName(lang),
              optionId: option.id,
              optionName: option.localizedName(lang),
              priceDelta: option.priceDelta,
            ),
          );
        }
      }
    }
    return result;
  }

  List<SelectedModifier> get _selectedModifiers =>
      _resolveSelectedModifiers(_selections);

  /// Short display summary for one unit's current selections, e.g.
  /// "50%" or "50%, Less Ice" — shown on that unit's chip in
  /// [_buildUnitSelector] so every unit's choice is visible without
  /// tapping through each one.
  String _shortSummaryFor(Map<int, Set<int>> selections) {
    final lang = ref.read(appLanguageProvider);
    final names = <String>[];
    for (final group in widget.product.modifierGroups) {
      final selectedIds = selections[group.id] ?? const <int>{};
      for (final option in group.options) {
        if (selectedIds.contains(option.id)) {
          names.add(option.localizedName(lang));
        }
      }
    }
    return names.join(', ');
  }

  void _toggleSingleSelect(int groupId, int optionId) {
    setState(() {
      _activeSelectionsForEditing[groupId] = {optionId};
    });
  }

  void _toggleMultiSelect(int groupId, int optionId, bool selected) {
    setState(() {
      final set = _activeSelectionsForEditing.putIfAbsent(
        groupId,
        () => <int>{},
      );
      if (selected) {
        set.add(optionId);
      } else {
        set.remove(optionId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final lineTotal = _isCustomizingEachUnit
        ? _customizeEachTotal
        : (product.price + _selectedDelta) * _qty;
    final lang = ref.watch(appLanguageProvider);
    final cur = watchCurrency(ref);

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header ──
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: PosTheme.primaryGreenLight,
                      borderRadius: BorderRadius.circular(
                        PosTheme.radiusMedium,
                      ),
                    ),
                    child: product.imageUrl != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(
                              PosTheme.radiusMedium,
                            ),
                            child: Image.network(
                              product.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.inventory_2,
                                color: PosTheme.primaryGreen,
                                size: 28,
                              ),
                            ),
                          )
                        : Icon(
                            Icons.inventory_2,
                            color: PosTheme.primaryGreen,
                            size: 28,
                          ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.localizedName(lang),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: PosTheme.textPrimaryOf(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatAmount(product.price, cur),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: PosTheme.primaryGreen,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // ── Modifier groups ──
              if (product.modifierGroups.isNotEmpty) ...[
                if (_canCustomizeEachUnit) ...[
                  _buildCustomizeEachToggle(),
                  const SizedBox(height: 12),
                ],
                if (_isCustomizingEachUnit) ...[
                  _buildUnitSelector(),
                  const SizedBox(height: 12),
                ],
                ...product.modifierGroups.map(
                  (g) => _buildGroupSection(g, cur),
                ),
              ],

              // ── Quantity stepper ──
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    context.l10n.modifierSheetQuantity,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: PosTheme.textPrimaryOf(context),
                    ),
                  ),
                  Row(
                    children: [
                      _qtyButton(Icons.remove, _qty > 1, () {
                        setState(() {
                          _qty--;
                          if (_customizeEachUnit) {
                            _ensurePerUnitSelectionsSize();
                            // Dropping to a single unit exits "Customize
                            // each" (see _canCustomizeEachUnit) and falls
                            // back to the shared _selections map — carry
                            // over whatever unit 1 already had instead of
                            // reverting to whatever _selections last held
                            // (likely nothing), which would otherwise
                            // silently discard a choice the cashier already
                            // made and immediately fail required-modifier
                            // validation on the very next "Add" tap.
                            if (_qty == 1 && _perUnitSelections.isNotEmpty) {
                              _selections
                                ..clear()
                                ..addAll({
                                  for (final entry
                                      in _perUnitSelections.first.entries)
                                    entry.key: {...entry.value},
                                });
                            }
                          }
                        });
                      }),
                      Container(
                        width: 48,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          '$_qty',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      _qtyButton(Icons.add, true, () {
                        setState(() {
                          _qty++;
                          if (_customizeEachUnit)
                            _ensurePerUnitSelectionsSize();
                        });
                      }),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ── Note field ──
              TextField(
                controller: _noteCtl,
                decoration: InputDecoration(
                  hintText: context.l10n.modifierSheetNoteHint,
                  prefixIcon: const Icon(Icons.notes, size: 20),
                  filled: true,
                  fillColor: PosTheme.backgroundPageOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                  isDense: true,
                ),
                style: const TextStyle(fontSize: 14),
              ),

              if (_showValidation && !_isValid) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 16,
                      color: PosTheme.errorRed,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.l10n.modifierSheetValidationError,
                        style: const TextStyle(
                          fontSize: 12,
                          color: PosTheme.errorRed,
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 20),

              // ── Line total + Add button ──
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.modifierSheetLineTotal,
                          style: TextStyle(
                            fontSize: 12,
                            color: PosTheme.textSecondaryOf(context),
                          ),
                        ),
                        Text(
                          formatAmount(lineTotal, cur),
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: PosTheme.textPrimaryOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.add_shopping_cart, size: 20),
                      label: Text(
                        widget.initialItem != null
                            ? context.l10n.modifierSheetUpdate
                            : '${context.l10n.commonAdd} $_qty',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      onPressed: () async {
                        if (!_isValid) {
                          setState(() => _showValidation = true);
                          return;
                        }
                        if (_isCustomizingEachUnit) {
                          // Per-unit path: this sheet applies the cart
                          // mutation itself (there's no single CartItem to
                          // hand back through the usual pop-a-value
                          // contract once units can differ), then pops
                          // with no value — the caller's existing
                          // `if (result != null) addItem(result)` already
                          // no-ops on a null result, so no call-site
                          // changes are needed for this path to work.
                          final perUnitModifiers = _perUnitSelections
                              .map(_resolveSelectedModifiers)
                              .toList();
                          final cartNotifier = ref.read(cartProvider.notifier);
                          final editingId = widget.initialItem?.id;
                          if (editingId != null) {
                            // Editing an existing shared-modifier line:
                            // remove it first (and wait for it to land) so
                            // it doesn't stick around — or get clobbered by
                            // — the new per-unit lines replacing it.
                            await cartNotifier.removeItem(editingId);
                          }
                          await cartNotifier.addItemsWithPerUnitModifiers(
                            product: product,
                            perUnitModifiers: perUnitModifiers,
                            note: _noteCtl.text.trim().isEmpty
                                ? null
                                : _noteCtl.text.trim(),
                          );
                          if (context.mounted) Navigator.of(context).pop();
                          return;
                        }
                        final initial = widget.initialItem;
                        final cartItem = CartItem(
                          id:
                              initial?.id ??
                              DateTime.now().microsecondsSinceEpoch.toString(),
                          product: product,
                          qty: _qty,
                          addedAt:
                              initial?.addedAt ??
                              DateTime.now().millisecondsSinceEpoch,
                          note: _noteCtl.text.trim().isEmpty
                              ? null
                              : _noteCtl.text.trim(),
                          discountAmount: initial?.discountAmount,
                          selectedModifiers: _selectedModifiers,
                        );
                        Navigator.of(context).pop(cartItem);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: PosTheme.primaryGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            PosTheme.radiusMedium,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupSection(ModifierGroupResponse group, String cur) {
    final selectedIds = _activeSelectionsForEditing[group.id] ?? const <int>{};
    final lang = ref.watch(appLanguageProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                group.localizedName(lang),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  color: PosTheme.textPrimaryOf(context),
                ),
              ),
              if (group.isRequired) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: PosTheme.errorRed.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    context.l10n.commonRequired,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: PosTheme.errorRed,
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(width: 6),
                Text(
                  context.l10n.commonOptional,
                  style: TextStyle(
                    fontSize: 11,
                    color: PosTheme.textHintOf(context),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Container(
            decoration: BoxDecoration(
              color: PosTheme.backgroundPageOf(context),
              borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
            ),
            child: Column(
              children: group.options.map((option) {
                final label = option.localizedName(lang);
                final priceLabel = option.priceDelta == 0
                    ? ''
                    : (option.priceDelta > 0
                          ? '+${formatAmount(option.priceDelta, cur)}'
                          : '-${formatAmount(option.priceDelta.abs(), cur)}');
                if (group.multiSelect) {
                  return CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: PosTheme.primaryGreen,
                    value: selectedIds.contains(option.id),
                    onChanged: (checked) => _toggleMultiSelect(
                      group.id,
                      option.id,
                      checked ?? false,
                    ),
                    title: Text(label, style: const TextStyle(fontSize: 14)),
                    secondary: priceLabel.isEmpty
                        ? null
                        : Text(
                            priceLabel,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: PosTheme.textSecondaryOf(context),
                            ),
                          ),
                  );
                }
                return RadioListTile<int>(
                  dense: true,
                  activeColor: PosTheme.primaryGreen,
                  value: option.id,
                  groupValue: selectedIds.isEmpty ? null : selectedIds.first,
                  onChanged: (value) {
                    if (value != null) {
                      _toggleSingleSelect(group.id, value);
                    }
                  },
                  title: Text(label, style: const TextStyle(fontSize: 14)),
                  secondary: priceLabel.isEmpty
                      ? null
                      : Text(
                          priceLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: PosTheme.textSecondaryOf(context),
                          ),
                        ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  /// "Apply to all" / "Customize each" — only rendered when
  /// [_canCustomizeEachUnit] is true (quantity > 1, this product has
  /// modifier groups, and this is a fresh add, not an edit).
  Widget _buildCustomizeEachToggle() {
    return SegmentedButton<bool>(
      segments: [
        ButtonSegment(
          value: false,
          label: Text(context.l10n.modifierSheetApplyToAll),
        ),
        ButtonSegment(
          value: true,
          label: Text(context.l10n.modifierSheetCustomizeEach),
        ),
      ],
      selected: {_customizeEachUnit},
      onSelectionChanged: (selection) {
        setState(() {
          _customizeEachUnit = selection.first;
          if (_customizeEachUnit) _ensurePerUnitSelectionsSize();
        });
      },
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: PosTheme.primaryGreenLight,
        selectedForegroundColor: PosTheme.primaryGreen,
      ),
    );
  }

  /// One chip per unit ("Unit 1", "Unit 2", ...) while [_isCustomizingEachUnit]
  /// — tapping switches which unit's modifier groups are shown/edited
  /// below. Each chip's label includes that unit's current selection
  /// summary (via [_shortSummaryFor]) once it has one, so every unit's
  /// choice stays visible without tapping through all of them.
  Widget _buildUnitSelector() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: List.generate(_perUnitSelections.length, (index) {
        final summary = _shortSummaryFor(_perUnitSelections[index]);
        final unitLabel = context.l10n.modifierSheetUnitNumber(index + 1);
        return ChoiceChip(
          label: Text(
            summary.isEmpty ? unitLabel : '$unitLabel · $summary',
            style: const TextStyle(fontSize: 13, color: Colors.black),
          ),
          selected: _activeUnitIndex == index,
          selectedColor: PosTheme.primaryGreenLight,
          onSelected: (_) => setState(() => _activeUnitIndex = index),
        );
      }),
    );
  }

  Widget _qtyButton(IconData icon, bool enabled, VoidCallback onTap) {
    return Material(
      color: enabled ? PosTheme.primaryGreenLight : Colors.black,
      borderRadius: BorderRadius.circular(PosTheme.radiusSmall),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(PosTheme.radiusSmall),
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 18,
            color: enabled
                ? PosTheme.primaryGreen
                : PosTheme.textHintOf(context),
          ),
        ),
      ),
    );
  }
}
