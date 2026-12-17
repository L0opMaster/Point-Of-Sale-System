import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/quantity_input.dart';
import '../../../core/widgets/dialog_header.dart';
import '../models/daily_purchase_models.dart';

/// Opens the add / edit form. Returns the purchase to save, or null if the
/// cashier cancelled. Pass [existing] to edit one.
Future<DailyPurchase?> showDailyPurchaseDialog(
  BuildContext context, {
  DailyPurchase? existing,
  String? initialDate,
}) {
  return showDialog<DailyPurchase>(
    context: context,
    builder: (_) =>
        DailyPurchaseDialog(existing: existing, initialDate: initialDate),
  );
}

/// Add / edit a day-to-day purchase: item name, qty, unit, price and total
/// price. The total fills itself from qty × price; typing a total instead works
/// out the price (qty stays).
class DailyPurchaseDialog extends StatefulWidget {
  const DailyPurchaseDialog({super.key, this.existing, this.initialDate});

  final DailyPurchase? existing;

  /// yyyy-MM-dd for a new purchase; today when null.
  final String? initialDate;

  @override
  State<DailyPurchaseDialog> createState() => _DailyPurchaseDialogState();
}

class _DailyPurchaseDialogState extends State<DailyPurchaseDialog> {
  static const _unitSuggestions = [
    'kg',
    'g',
    'L',
    'ml',
    'pcs',
    'box',
    'bag',
    'bottle',
    'pack',
  ];

  final _nameCtl = TextEditingController();
  final _qtyCtl = TextEditingController();
  final _unitCtl = TextEditingController();
  final _priceCtl = TextEditingController();
  final _totalCtl = TextEditingController();
  final _noteCtl = TextEditingController();

  late DateTime _date;
  String? _error;

  /// True while one field is being filled in because another changed, so that
  /// does not trigger the other direction and loop.
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _date =
        DateTime.tryParse(e?.purchaseDate ?? widget.initialDate ?? '') ??
        DateTime.now();
    if (e != null) {
      _nameCtl.text = e.itemName;
      _qtyCtl.text = _num(e.quantity);
      _unitCtl.text = e.unit ?? '';
      _priceCtl.text = _num(e.unitPrice);
      _totalCtl.text = _num(e.totalPrice);
      _noteCtl.text = e.note ?? '';
    }
  }

  // The controllers belong to this State, so they are disposed only when the
  // dialog is really gone (not while its closing animation is still drawing).
  @override
  void dispose() {
    _nameCtl.dispose();
    _qtyCtl.dispose();
    _unitCtl.dispose();
    _priceCtl.dispose();
    _totalCtl.dispose();
    _noteCtl.dispose();
    super.dispose();
  }

  /// 12000 -> "12000", 33.3 -> "33.3", 0.5 -> "0.5" (no trailing zeros).
  static String _num(double v) {
    final s = v.toStringAsFixed(2);
    if (!s.contains('.')) return s;
    return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  static double? _parse(String text) => double.tryParse(text.trim());

  /// Qty or price changed -> total = qty × price.
  void _onQtyOrPriceChanged() {
    if (_syncing) return;
    final qty = _parse(_qtyCtl.text);
    final price = _parse(_priceCtl.text);
    _syncing = true;
    _totalCtl.text = (qty != null && price != null) ? _num(qty * price) : '';
    _syncing = false;
    if (_error != null) setState(() => _error = null);
  }

  /// Total typed -> price = total ÷ qty.
  void _onTotalChanged() {
    if (_syncing) return;
    final qty = _parse(_qtyCtl.text);
    final total = _parse(_totalCtl.text);
    if (qty != null && qty > 0 && total != null) {
      _syncing = true;
      _priceCtl.text = _num(total / qty);
      _syncing = false;
    }
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  String get _dateText =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  void _save() {
    final l10n = context.l10n;
    final name = _nameCtl.text.trim();
    final qty = _parse(_qtyCtl.text);
    final price = _parse(_priceCtl.text);
    final total = _parse(_totalCtl.text);

    String? error;
    if (name.isEmpty) {
      error = l10n.dailyPurchasesNameRequired;
    } else if (checkQuantityText(_qtyCtl.text, requirePositive: true) != null) {
      error = l10n.dailyPurchasesQtyInvalid;
    } else if (price == null || price < 0 || (total != null && total < 0)) {
      error = l10n.dailyPurchasesPriceInvalid;
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    Navigator.of(context).pop(
      DailyPurchase(
        id: widget.existing?.id,
        purchaseDate: _dateText,
        itemName: name,
        quantity: qty!,
        unit: _unitCtl.text.trim().isEmpty ? null : _unitCtl.text.trim(),
        unitPrice: price!,
        totalPrice: total ?? qty * price,
        note: _noteCtl.text.trim().isEmpty ? null : _noteCtl.text.trim(),
      ),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(
    labelText: label,
    isDense: true,
    border: const OutlineInputBorder(),
  );

  static const _decimal = TextInputType.numberWithOptions(decimal: true);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      // Coloured title bar (main colour, white text) running edge to edge.
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      title: DialogHeader(
        icon: Icons.shopping_basket_outlined,
        title: widget.existing == null
            ? l10n.dailyPurchasesAdd
            : l10n.dailyPurchasesEdit,
        onClose: () => Navigator.of(context).pop(),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('${l10n.dailyPurchasesDate}: $_dateText'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('dp-name'),
                controller: _nameCtl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: _dec(l10n.dailyPurchasesItemName),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('dp-qty'),
                      controller: _qtyCtl,
                      keyboardType: _decimal,
                      inputFormatters: quantityInputFormatters(),
                      decoration: _dec(l10n.dailyPurchasesQuantity),
                      onChanged: (_) => _onQtyOrPriceChanged(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('dp-unit'),
                      controller: _unitCtl,
                      decoration: _dec(l10n.dailyPurchasesUnit),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing:
                    8, // gap between the first row of units and the next
                children: [
                  for (final u in _unitSuggestions)
                    // Dark text on a light tint of the app's main color (and
                    // its border), so the units read clearly in any theme color.
                    ActionChip(
                      label: Text(
                        u,
                        style: TextStyle(
                          color: PosTheme.textPrimaryOf(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      backgroundColor: PosTheme.primaryGreen.withValues(
                        alpha: 0.15,
                      ),
                      side: BorderSide(color: PosTheme.primaryGreen),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _unitCtl.text = u),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('dp-price'),
                      controller: _priceCtl,
                      keyboardType: _decimal,
                      decoration: _dec(l10n.dailyPurchasesUnitPrice),
                      onChanged: (_) => _onQtyOrPriceChanged(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('dp-total'),
                      controller: _totalCtl,
                      keyboardType: _decimal,
                      decoration: _dec(l10n.dailyPurchasesTotalPrice),
                      onChanged: (_) => _onTotalChanged(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('dp-note'),
                controller: _noteCtl,
                decoration: _dec(l10n.dailyPurchasesNote),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: PosTheme.errorRed)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.commonSave)),
      ],
    );
  }
}
