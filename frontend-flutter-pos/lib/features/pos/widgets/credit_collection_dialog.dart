import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../services/credit_collection_service.dart';
import '../../../core/widgets/dialog_header.dart';

const _methods = ['CASH', 'KHQR', 'CARD', 'BANK_TRANSFER'];

/// Collect one payment from a customer against ALL their open credit sales.
/// The backend decides how the money is applied (oldest due first) and shows
/// it here before the cashier confirms. The payment is cash received and less
/// debt — it is never sales income. Returns the result, or null if cancelled.
Future<CollectionResult?> showCreditCollectionDialog(
  BuildContext context, {
  required int customerId,
  required double outstanding,
}) {
  return showDialog<CollectionResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CreditCollectionDialog(
        customerId: customerId, outstanding: outstanding),
  );
}

class CreditCollectionDialog extends ConsumerStatefulWidget {
  const CreditCollectionDialog({
    super.key,
    required this.customerId,
    required this.outstanding,
  });

  final int customerId;
  final double outstanding;

  @override
  ConsumerState<CreditCollectionDialog> createState() =>
      _CreditCollectionDialogState();
}

class _CreditCollectionDialogState
    extends ConsumerState<CreditCollectionDialog> {
  final _amountCtl = TextEditingController();
  final _noteCtl = TextEditingController();
  String _method = 'CASH';
  CollectionPreview? _preview;
  bool _previewing = false;
  bool _submitting = false;
  String? _error;

  /// One key per opened dialog: tapping Collect twice is one payment.
  final String _idempotencyKey = 'pos-${DateTime.now().microsecondsSinceEpoch}';

  /// Only the newest preview may show, so quick typing can't leave an old one.
  int _previewId = 0;

  @override
  void dispose() {
    _amountCtl.dispose();
    _noteCtl.dispose();
    super.dispose();
  }

  double? get _amount => double.tryParse(_amountCtl.text.trim());

  Future<void> _refreshPreview() async {
    final amount = _amount;
    final id = ++_previewId;
    if (amount == null || amount <= 0) {
      setState(() {
        _preview = null;
        _previewing = false;
      });
      return;
    }
    setState(() => _previewing = true);
    try {
      final preview = await ref
          .read(creditCollectionServiceProvider)
          .preview(widget.customerId, amount);
      if (!mounted || id != _previewId) return;
      setState(() {
        _preview = preview;
        _previewing = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || id != _previewId) return;
      setState(() {
        _preview = null;
        _previewing = false;
        _error = '$e';
      });
    }
  }

  Future<void> _submit() async {
    final amount = _amount;
    if (amount == null || amount <= 0 || _preview?.valid != true) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await ref.read(creditCollectionServiceProvider).collect(
            widget.customerId,
            amount: amount,
            paymentMethod: _method,
            idempotencyKey: _idempotencyKey,
            notes: _noteCtl.text,
          );
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    final preview = _preview;
    final canSubmit = !_submitting && !_previewing && preview?.valid == true;
    return HeaderedAlertDialog(
      closeEnabled: !_submitting,
      title: Text(l10n.creditCollectionTitle),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${l10n.customerManagementBalanceLabel}: ${formatAmount(widget.outstanding, cur)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.creditCollectionNote,
                style: const TextStyle(fontSize: 12, color: PosTheme.textHint),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('collection-amount'),
                controller: _amountCtl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: l10n.creditCollectionAmount,
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffix: TextButton(
                    onPressed: () {
                      _amountCtl.text = widget.outstanding.toStringAsFixed(0);
                      _refreshPreview();
                    },
                    child: Text(l10n.creditCollectionPayAll),
                  ),
                ),
                onChanged: (_) => _refreshPreview(),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('collection-method'),
                initialValue: _method,
                decoration: InputDecoration(
                  labelText: l10n.financePaymentMethod,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final m in _methods)
                    DropdownMenuItem(
                      value: m,
                      child: Text(m.replaceAll('_', ' ')),
                    ),
                ],
                onChanged: (v) => setState(() => _method = v ?? 'CASH'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtl,
                decoration: InputDecoration(
                  labelText: l10n.financeNote,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_previewing)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: LinearProgressIndicator(),
                ),
              if (preview != null) ...[
                const SizedBox(height: 12),
                Text(
                  l10n.creditCollectionAppliedTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                for (final a in preview.allocations)
                  Padding(
                    key: ValueKey('allocation-${a.invoiceNumber}'),
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            a.targetType == 'OPENING_BALANCE'
                                ? l10n.creditCollectionOpeningBalance
                                : (a.invoiceNumber ?? '—'),
                          ),
                        ),
                        Text(
                          '${formatAmount(a.allocatedAmount, cur)}  →  ${formatAmount(a.outstandingAfter, cur)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                const Divider(),
                Text(
                  '${l10n.creditCollectionAfter}: ${formatAmount(preview.outstandingAfter, cur)}',
                  key: const ValueKey('collection-after'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (!preview.valid)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      preview.amountUnallocated > 0
                          ? l10n.creditCollectionExceeds(
                              formatAmount(widget.outstanding, cur),
                            )
                          : (preview.message ?? ''),
                      key: const ValueKey('collection-invalid'),
                      style: const TextStyle(color: PosTheme.errorRed),
                    ),
                  ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: PosTheme.errorRed),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          key: const ValueKey('collection-confirm'),
          onPressed: canSubmit ? _submit : null,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.creditCollectionConfirm),
        ),
      ],
    );
  }
}
