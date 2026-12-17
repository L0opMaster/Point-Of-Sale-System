import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/quantity_input.dart';
import '../models/inventory_models.dart';
import 'package:frontend_flutter_mobile_app/core/utils/quantity_format.dart';

/// What the cashier entered in [ReceiveGoodsDialog]: the lines to post (only
/// those with a quantity) and the optional note.
class ReceiveGoodsResult {
  final List<GoodsReceiptLineInput> lines;
  final String? notes;

  const ReceiveGoodsResult({required this.lines, this.notes});
}

Future<ReceiveGoodsResult?> showReceiveGoodsDialog(
  BuildContext context,
  PurchaseOrder order, {
  Set<int> wholeOnlyProductIds = const {},
}) {
  return showDialog<ReceiveGoodsResult>(
    context: context,
    builder: (_) => ReceiveGoodsDialog(order: order, wholeOnlyProductIds: wholeOnlyProductIds),
  );
}

/// "Receive Goods" for one purchase order, laid out for a phone: one card per
/// line with what was ordered / already received / still open, and a box for
/// what arrived now (pre-filled with the whole remainder — change it for a
/// partial delivery).
class ReceiveGoodsDialog extends StatefulWidget {
  const ReceiveGoodsDialog({super.key, required this.order, this.wholeOnlyProductIds = const {}});

  final PurchaseOrder order;

  /// Products whose stock unit takes whole numbers only (e.g. boxes): their receive-now box refuses a fraction.
  final Set<int> wholeOnlyProductIds;

  @override
  State<ReceiveGoodsDialog> createState() => _ReceiveGoodsDialogState();
}

class _ReceiveGoodsDialogState extends State<ReceiveGoodsDialog> {
  late final List<TextEditingController> _qtyCtls;
  final _notesCtl = TextEditingController();
  String? _error;

  List<PurchaseOrderLine> get _lines => widget.order.lines;

  @override
  void initState() {
    super.initState();
    _qtyCtls = [
      for (final line in _lines)
        TextEditingController(text: _fmt(line.openQuantity)),
    ];
  }

  // The controllers belong to this State, so they are disposed only when the
  // dialog is really gone (not while its closing animation is still drawing).
  @override
  void dispose() {
    for (final c in _qtyCtls) {
      c.dispose();
    }
    _notesCtl.dispose();
    super.dispose();
  }

  static String _fmt(double v) => formatQuantity(v);

  void _fillRemaining() {
    setState(() {
      _error = null;
      for (var i = 0; i < _lines.length; i++) {
        _qtyCtls[i].text = _fmt(_lines[i].openQuantity);
      }
    });
  }

  void _submit() {
    final l10n = context.l10n;
    final lines = <GoodsReceiptLineInput>[];
    for (var i = 0; i < _lines.length; i++) {
      final line = _lines[i];
      final text = _qtyCtls[i].text.trim();
      final issue = checkQuantityText(
        text,
        allowsFraction: !widget.wholeOnlyProductIds.contains(line.productId),
        required: false,
      );
      if (issue != null) {
        setState(() => _error = quantityIssueMessage(context, issue));
        return;
      }
      final qty = text.isEmpty ? 0.0 : double.tryParse(text);
      if (qty == null || qty < 0 || qty > line.openQuantity) {
        setState(() => _error = l10n.receiveGoodsTooMany);
        return;
      }
      if (qty == 0) continue;
      lines.add(
        GoodsReceiptLineInput(
          purchaseOrderLineId: line.id!,
          productId: line.productId,
          quantity: qty,
          unitCost: line.unitCost,
        ),
      );
    }
    if (lines.isEmpty) {
      setState(() => _error = l10n.receiveGoodsNothingToReceive);
      return;
    }
    Navigator.of(context).pop(
      ReceiveGoodsResult(
        lines: lines,
        notes: _notesCtl.text.trim().isEmpty ? null : _notesCtl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final small = Theme.of(context).textTheme.bodySmall;

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(
        l10n.receiveGoodsTitle(
          widget.order.referenceNumber ?? '#${widget.order.id}',
        ),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < _lines.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _lines[i].productNameEn ?? '#${_lines[i].productId}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${l10n.receiveGoodsColOrdered} ${_fmt(_lines[i].quantity)}'
                        ' · ${l10n.receiveGoodsColReceived} ${_fmt(_lines[i].receivedQuantity ?? 0)}'
                        ' · ${l10n.receiveGoodsColRemaining} ${_fmt(_lines[i].openQuantity)}',
                        style: small,
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: ValueKey('receive-qty-$i'),
                        controller: _qtyCtls[i],
                        enabled: _lines[i].openQuantity > 0,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: quantityInputFormatters(
                          allowsFraction: !widget.wholeOnlyProductIds.contains(_lines[i].productId),
                        ),
                        decoration: InputDecoration(
                          labelText: l10n.receiveGoodsColReceiveNow,
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _fillRemaining,
                  icon: const Icon(Icons.done_all, size: 18),
                  label: Text(l10n.receiveGoodsFillRemaining),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _notesCtl,
                decoration: InputDecoration(
                  labelText: l10n.receiveGoodsNotesLabel,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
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
        FilledButton(onPressed: _submit, child: Text(l10n.receiveGoodsConfirm)),
      ],
    );
  }
}
