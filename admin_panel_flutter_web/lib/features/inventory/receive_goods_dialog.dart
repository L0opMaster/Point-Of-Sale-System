import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/session_provider.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_api.dart';

/// Receive Goods for one purchase order (INV_PURCHASES_RECEIVE), ported from the POS's `ReceiveGoodsDialog` as a wide desktop table: every
/// line with what was ordered, already received and still open, and a box for what arrived now - pre-filled with the whole remainder (change
/// it for a partial delivery). Posting it is the goods receipt: the stock goes into the ORDER's store, which the server authorizes again.
///
/// Answers the receipt's reference (or '' when the server sent none) once it is posted, null when cancelled.
Future<String?> showReceiveGoodsDialog(final BuildContext context, final PurchaseOrder po) =>
    showDialog<String>(context: context, builder: (_) => ReceiveGoodsDialog(order: po));

class ReceiveGoodsDialog extends ConsumerStatefulWidget {
  const ReceiveGoodsDialog({super.key, required this.order});

  final PurchaseOrder order;

  @override
  ConsumerState<ReceiveGoodsDialog> createState() => _ReceiveGoodsDialogState();
}

class _ReceiveGoodsDialogState extends ConsumerState<ReceiveGoodsDialog> {
  late final List<TextEditingController> _now = [for (final l in widget.order.lines) TextEditingController(text: _fmt(l.open))];
  final TextEditingController _notes = TextEditingController();
  bool _busy = false;
  String? _error;

  List<PurchaseOrderLine> get _lines => widget.order.lines;

  static String _fmt(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  @override
  void dispose() {
    for (final c in _now) {
      c.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  void _fillRemaining() => setState(() {
        _error = null;
        for (var i = 0; i < _lines.length; i++) {
          _now[i].text = _fmt(_lines[i].open);
        }
      });

  Future<void> _post() async {
    final Map<int, double> received = {};
    for (var i = 0; i < _lines.length; i++) {
      final PurchaseOrderLine l = _lines[i];
      final String text = _now[i].text.trim();
      final double? qty = text.isEmpty ? 0 : double.tryParse(text);
      if (qty == null || qty < 0) {
        setState(() => _error = '${l.productName ?? '#${l.productId}'}: enter a quantity of zero or more.');
        return;
      }
      if (qty > l.open) {
        setState(() => _error = '${l.productName ?? '#${l.productId}'}: only ${_fmt(l.open)} still to arrive.');
        return;
      }
      if (qty > 0 && l.id != null) received[l.id!] = qty;
    }
    if (received.isEmpty) {
      setState(() => _error = 'Nothing to receive: enter what arrived on at least one line.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String? reference = await receiveGoods(ref.read(authServiceProvider), widget.order, received, notes: _notes.text);
      if (mounted) Navigator.of(context).pop(reference ?? '');
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final PurchaseOrder po = widget.order;
    return HeaderedAlertDialog(
      closeEnabled: !_busy,
      key: const ValueKey('receive-dialog'),
      title: Text('Receive goods · ${po.reference ?? '#${po.id}'}'),
      content: SizedBox(
        width: 820,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [po.supplierName ?? 'No supplier', if (po.storeName != null) 'into ${po.storeName}'].join(' · '),
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              DataTable(
                key: const ValueKey('receive-table'),
                columnSpacing: 24,
                horizontalMargin: 8,
                columns: const [
                  DataColumn(label: Text('Product')),
                  DataColumn(label: Text('Ordered'), numeric: true),
                  DataColumn(label: Text('Received'), numeric: true),
                  DataColumn(label: Text('Still open'), numeric: true),
                  DataColumn(label: Text('Receive now'), numeric: true),
                ],
                rows: [
                  for (var i = 0; i < _lines.length; i++)
                    DataRow(cells: [
                      DataCell(Text(_lines[i].productName ?? '#${_lines[i].productId}')),
                      DataCell(Text(_fmt(_lines[i].quantity))),
                      DataCell(Text(_fmt(_lines[i].received ?? 0))),
                      DataCell(Text(_fmt(_lines[i].open))),
                      DataCell(SizedBox(
                        width: 110,
                        child: TextField(
                          key: ValueKey('receive-qty-${_lines[i].id ?? i}'),
                          controller: _now[i],
                          enabled: _lines[i].open > 0 && !_busy,
                          textAlign: TextAlign.end,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(isDense: true),
                          onChanged: (_) {
                            if (_error != null) setState(() => _error = null);
                          },
                        ),
                      )),
                    ]),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('receive-fill'),
                  onPressed: _busy ? null : _fillRemaining,
                  icon: const Icon(Icons.done_all, size: 18),
                  label: const Text('Fill what is still open'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('receive-notes'),
                controller: _notes,
                decoration: const InputDecoration(labelText: 'Notes (delivery note, driver...)', border: OutlineInputBorder()),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, key: const ValueKey('receive-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          key: const ValueKey('receive-post'),
          onPressed: _busy ? null : _post,
          icon: const Icon(Icons.move_to_inbox_outlined),
          label: const Text('Post goods receipt'),
        ),
      ],
    );
  }
}
