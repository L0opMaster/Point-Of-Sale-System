import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/cart_models.dart';
import '../providers/cart_provider.dart';
import '../services/settings_service.dart';
import 'discount_catalog_picker_dialog.dart';

/// Phone sheet for the order discount: fixed amount or percent, quick presets
/// from Settings, a pick from the discount catalogue, and Remove. The reason
/// (the catalogue entry's name) is sent to the server with the sale.
Future<void> showDiscountSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _DiscountSheet(),
  );
}

class _DiscountSheet extends ConsumerStatefulWidget {
  const _DiscountSheet();

  @override
  ConsumerState<_DiscountSheet> createState() => _DiscountSheetState();
}

class _DiscountSheetState extends ConsumerState<_DiscountSheet> {
  late final TextEditingController _amount;
  late DiscountType _type;
  String? _reason;
  late final bool _hasDiscount;
  List<Map<String, dynamic>> _presets = const [
    {'label': '10% Off', 'percent': 10, 'amount': 0},
    {'label': '15% Off', 'percent': 15, 'amount': 0},
    {'label': '20% Off', 'percent': 20, 'amount': 0},
  ];

  @override
  void initState() {
    super.initState();
    final cart = ref.read(cartProvider);
    _amount = TextEditingController(
      text: cart.discount > 0 ? cart.discount.toStringAsFixed(2) : '',
    );
    _type = cart.discountType;
    _reason = cart.discountReason;
    _hasDiscount = cart.discount > 0;
    ref
        .read(settingsServiceProvider)
        .getDiscountPresets()
        .then((resp) {
          final fetched = resp['presets'];
          if (fetched is List && fetched.isNotEmpty && mounted) {
            setState(() => _presets = List<Map<String, dynamic>>.from(fetched));
          }
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String _presetLabel(Map<String, dynamic> p, String cur) {
    final label = p['label'] as String?;
    if (label != null && label.isNotEmpty) return label;
    final pct = (p['percent'] as num?)?.toDouble() ?? 0;
    final amt = (p['amount'] as num?)?.toDouble() ?? 0;
    if (pct > 0) return '${pct.toStringAsFixed(0)}% Off';
    if (amt > 0) return '${formatAmount(amt, cur)} Off';
    return '';
  }

  void _apply() {
    final value = double.tryParse(_amount.text);
    if (value != null && value > 0) {
      ref
          .read(cartProvider.notifier)
          .applyDiscount(value, type: _type, reason: _reason);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.cartDiscount,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            SegmentedButton<DiscountType>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: DiscountType.fixed,
                  label: Text(l10n.cartTotalsFixedAmount(currencySymbol(cur))),
                ),
                ButtonSegment(
                  value: DiscountType.percent,
                  label: Text(l10n.cartTotalsPercentAmount),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: InputDecoration(
                labelText: _type == DiscountType.fixed
                    ? l10n.cartTotalsAmountLabel(currencySymbol(cur))
                    : l10n.cartTotalsPercentLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDiscountCatalogPickerDialog(context);
                  if (picked == null) return;
                  setState(() {
                    _type = picked.discountType == 'PERCENT'
                        ? DiscountType.percent
                        : DiscountType.fixed;
                    _amount.text = picked.discountType == 'PERCENT'
                        ? picked.discountValue.toStringAsFixed(0)
                        : picked.discountValue.toStringAsFixed(2);
                    _reason = picked.nameEn;
                  });
                },
                icon: const Icon(Icons.local_offer_outlined, size: 18),
                label: Text(l10n.cartTotalsPickFromCatalog),
              ),
            ),
            if (_reason != null)
              Text(
                l10n.cartTotalsDiscountApplied(_reason!),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 12),
            Text(
              l10n.cartTotalsQuickSelect,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in _presets)
                  ActionChip(
                    label: Text(_presetLabel(p, cur)),
                    onPressed: () => setState(() {
                      final pct = (p['percent'] as num?)?.toDouble() ?? 0;
                      final amt = (p['amount'] as num?)?.toDouble() ?? 0;
                      if (pct > 0) {
                        _type = DiscountType.percent;
                        _amount.text = pct.toStringAsFixed(0);
                      } else if (amt > 0) {
                        _type = DiscountType.fixed;
                        _amount.text = amt.toStringAsFixed(2);
                      }
                      _reason = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (_hasDiscount)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        ref.read(cartProvider.notifier).clearDiscount();
                        Navigator.of(context).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: PosTheme.errorRed,
                      ),
                      child: Text(l10n.cartTotalsRemoveDiscount),
                    ),
                  ),
                if (_hasDiscount) const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _apply,
                    child: Text(l10n.commonApply),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
