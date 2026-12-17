import 'package:flutter/material.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../widgets/void_reason_dialog.dart';
import '../../../core/services/approval_coordinator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/receipt_models.dart';
import '../providers/receipt_provider.dart';
import 'package:printing/printing.dart';

import '../services/print_actions.dart';
import '../services/print_service.dart';
import '../services/printing/receipt_layout_spec.dart';
import '../services/printing/thermal_printer_service.dart';
import '../services/printing/receipt_view_model.dart';
import '../services/sale_service.dart';
import '../utils/receipt_status.dart';
import '../widgets/receipt_paper_view.dart';

/// One receipt, drawn as the paper receipt, with its status and the actions
/// that fit it (Print, Save PDF, Refund, Restore).
class ReceiptDetailPage extends ConsumerStatefulWidget {
  const ReceiptDetailPage({super.key, required this.saleId});

  final int saleId;

  @override
  ConsumerState<ReceiptDetailPage> createState() => _ReceiptDetailPageState();
}

class _ReceiptDetailPageState extends ConsumerState<ReceiptDetailPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(receiptProvider.notifier).loadReceipt(widget.saleId),
    );
  }

  bool _printing = false;

  Future<void> _print(ReceiptViewModel vm, int saleId) async {
    if (_printing) return;
    setState(() => _printing = true);
    final result = await ref
        .read(printActionsProvider)
        .printViewModel(context, vm, jobName: 'receipt_$saleId');
    if (!mounted) return;
    setState(() => _printing = false);
    showPrintResult(context, result);
  }

  /// A PDF of the receipt at the saved printer's paper width, to save or share.
  Future<void> _savePdf(ReceiptViewModel vm, int saleId) async {
    try {
      final config = await ref.read(thermalPrinterServiceProvider).loadConfig();
      if (!mounted) return;
      final bytes = await ref
          .read(printServiceProvider)
          .buildReceiptPdf(
            vm,
            config.paperSize,
            context: context,
            scaleOffset: ref.read(printFontScaleOffsetProvider),
          );
      await Printing.sharePdf(bytes: bytes, filename: 'receipt_$saleId.pdf');
    } catch (e) {
      if (!mounted) return;
      showPrintResult(context, PrintResult.failed(PrintFailure.other, '$e'));
    }
  }

  Future<void> _afterChange() async {
    await ref.read(receiptProvider.notifier).loadReceipt(widget.saleId);
    await ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(receiptProvider);
    final receipt = state.selectedReceipt;
    final ready = receipt != null && receipt.saleId == widget.saleId;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          ready
              ? (receipt.saleNumber ??
                    l10n.receiptsScreenSaleFallback(widget.saleId.toString()))
              : l10n.navReceipts,
        ),
      ),
      body: !ready
          ? Center(
              child: state.error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(state.error!, textAlign: TextAlign.center),
                    )
                  : const CircularProgressIndicator(),
            )
          : _body(context, receipt),
    );
  }

  Widget _body(BuildContext context, ReceiptResponse receipt) {
    final l10n = context.l10n;
    final language = ref.watch(appLanguageProvider);
    final vm = ReceiptViewModel.fromReceiptResponse(
      receipt,
      language,
      l10n,
      localKhrUsdRate: ref.watch(khrUsdExchangeRateProvider),
    );
    final status = receipt.status;

    return LayoutBuilder(
      builder: (context, c) {
        // The paper is drawn at its 80mm design width, never wider than the
        // phone allows (16 px gutter each side).
        final paperWidth = (c.maxWidth - 32).clamp(240.0, 380.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ReceiptPaperView(
                    receipt: vm,
                    width: paperWidth,
                    typography: ReceiptTypography.from(
                      ReceiptFontSizes.mm80.scaled(
                        ref.watch(printFontScaleOffsetProvider),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (status != null)
                    Center(
                      child: Text(
                        receiptStatusLabel(
                          context,
                          status,
                          creditStatus: receipt.creditStatus,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          color: receiptStatusColor(
                            status,
                            creditStatus: receipt.creditStatus,
                          ),
                        ),
                      ),
                    ),
                  if (receipt.voided) ...[
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        context.l10n.receiptVoidedLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          color: Colors.red,
                        ),
                      ),
                    ),
                    Text(
                      context.l10n.receiptVoidedDetail(
                        formatReceiptDate(parseBackendTimestamp(receipt.voidedAt) ?? DateTime.now()),
                        receipt.voidReason ?? '-',
                      ),
                      textAlign: TextAlign.center,
                    ),
                    Text(
                      context.l10n.receiptVoidedBy(
                        receipt.voidedBy ?? '-',
                        receipt.voidApprover ?? '-',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _printing
                            ? null
                            : () => _print(vm, receipt.saleId),
                        icon: const Icon(Icons.print_outlined, size: 18),
                        label: Text(l10n.receiptsScreenPrintReceipt),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _savePdf(vm, receipt.saleId),
                        icon: const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 18,
                        ),
                        label: Text(l10n.receiptsScreenSavePdf),
                      ),
                      if (receipt.saleId > 0 &&
                          ref.watch(connectivityStatusProvider).online &&
                          (status == 'PAID' ||
                              status == 'CREDIT' ||
                              status == 'PARTIALLY_REFUNDED'))
                        TextButton.icon(
                          onPressed: () => _refund(receipt),
                          icon: const Icon(Icons.replay, size: 18),
                          label: Text(l10n.receiptsScreenRefund),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                          ),
                        ),
                      // Void of a completed sale = a full refund of everything paid, with a reason and VOID_SALE or a manager's approval.
                      if (receipt.saleId > 0 &&
                          ref.watch(connectivityStatusProvider).online &&
                          status == 'PAID')
                        TextButton.icon(
                          key: const ValueKey('receipt-void'),
                          onPressed: () => _voidSale(receipt),
                          icon: const Icon(Icons.block, size: 18),
                          label: Text(l10n.receiptsScreenVoidAction),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                          ),
                        ),
                      if (receipt.saleId > 0 &&
                          ref.watch(connectivityStatusProvider).online &&
                          status == 'VOID')
                        TextButton.icon(
                          onPressed: () => _restore(receipt),
                          icon: const Icon(Icons.restore, size: 18),
                          label: Text(l10n.receiptsScreenRestoreAction),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Voids a completed sale: a reason is required, a user without VOID_SALE gets the shared manager approval dialog first (even in
  /// AUDIT mode), and the server gives everything paid back and records who voided it, why and who approved.
  Future<void> _voidSale(ReceiptResponse receipt) async {
    final l10n = context.l10n;
    final label = receipt.saleNumber ?? l10n.receiptsScreenRefundReceiptFallback(receipt.saleId.toString());
    final reason = await askVoidReason(
      context,
      title: l10n.receiptsScreenVoidTitle,
      message: l10n.receiptsScreenVoidConfirm(label),
      confirmLabel: l10n.receiptsScreenVoidConfirmButton,
    );
    if (reason == null || !mounted) return;
    try {
      await ApprovalCoordinator.run<SaleResponse>(
        (tokens) => ref.read(saleServiceProvider).voidSale(
              receipt.saleId,
              reason: reason,
              approvalToken: tokens.isEmpty ? null : tokens.first,
            ),
        upfront: ApprovalRules.voidNeedsApproval(ref.read(currentUserProvider))
            ? [
                ApprovalRequest(
                  actionType: 'VOID_SALE',
                  targetId: receipt.saleId,
                  amount: ApprovalRules.round2(receipt.total),
                  label: label,
                ),
              ]
            : const [],
      );
      await _afterChange();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.receiptsScreenVoidDone), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(apiErrorText(context, e)), backgroundColor: PosTheme.errorRed),
        );
      }
    }
  }

  /// Refund the remaining amount in cash (see the approval rules in the dialog below).
  Future<void> _refund(ReceiptResponse receipt) async {
    final l10n = context.l10n;
    final remaining = receipt.total - receipt.refundedAmount;
    final cur = readCurrency(ref);
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ManagerActionDialog(
        title: l10n.receiptsScreenRefund,
        confirmLabel: l10n.receiptsScreenConfirmRefundButton,
        confirmColor: PosTheme.errorRed,
        canConfirm: remaining > 0,
        askReason: true,
        message:
            '${l10n.receiptsScreenRefundConfirmPrefix(receipt.saleNumber ?? l10n.receiptsScreenRefundReceiptFallback(receipt.saleId.toString()))}\n\n'
            '${l10n.receiptsScreenRefundTotalLine(formatAmount(receipt.total, cur))}'
            '${receipt.refundedAmount > 0 ? '\n${l10n.receiptsScreenRefundAlreadyRefundedLine(formatAmount(receipt.refundedAmount, cur))}' : ''}'
            '\n${l10n.receiptsScreenRefundAmountLine(formatAmount(remaining, cur))}'
            '\n\n${l10n.receiptsScreenRefundAmountOnlyNotice}',
        // No credentials are typed here. Who must approve: a user WITHOUT the refund right always needs a manager; a holder of
        // POS_REFUND refunds alone up to the store's refund limit (the OWNER always) and, above it, another user who may refund
        // approves through the shared dialog (a one-time token from POST /api/approvals).
        showCredentials: false,
        submit: (reason, email, password) async {
          final needsApproval = ApprovalRules.refundNeedsApproval(
              ref.read(currentUserProvider), ref.read(storePolicyProvider), ApprovalRules.round2(remaining));
          await ApprovalCoordinator.run<SaleResponse>(
            (tokens) => ref.read(saleServiceProvider).refundSale(
                  receipt.saleId,
                  amount: remaining,
                  method: 'CASH',
                  reason: reason,
                  approvalToken: tokens.isEmpty ? null : tokens.first,
                ),
            upfront: needsApproval
                ? [
                    ApprovalRequest(
                      actionType: 'POS_REFUND',
                      targetId: receipt.saleId,
                      amount: ApprovalRules.round2(remaining),
                      label: receipt.saleNumber,
                    ),
                  ]
                : const [],
          );
        },
      ),
    );
    if (done != true || !mounted) return;
    await _afterChange();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.receiptsScreenRefundSubmitted),
        backgroundColor: Colors.green,
      ),
    );
  }

  Future<void> _restore(ReceiptResponse receipt) async {
    final l10n = context.l10n;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ManagerActionDialog(
        title: l10n.receiptsScreenRestoreAction,
        confirmLabel: l10n.receiptsScreenConfirmRestoreButton,
        confirmColor: PosTheme.primaryGreen,
        message: l10n.receiptsScreenRestoreConfirmPrefix(
          receipt.saleNumber ??
              l10n.receiptsScreenRefundReceiptFallback(
                receipt.saleId.toString(),
              ),
        ),
        submit: (reason, email, password) async {
          final needsToken = ApprovalRules.voidNeedsApproval(ref.read(currentUserProvider));
          final token = needsToken
              ? await ApprovalCoordinator.issuer(
                  ApprovalRequest(
                    actionType: 'RESTORE_SALE',
                    targetId: receipt.saleId,
                    amount: ApprovalRules.round2(receipt.total),
                  ),
                  email,
                  password,
                  reason,
                )
              : null;
          await ref.read(saleServiceProvider).restoreSale(
                receipt.saleId,
                managerEmail: needsToken ? null : email,
                managerPassword: needsToken ? null : password,
                approvalToken: token,
              );
        },
      ),
    );
    if (done != true || !mounted) return;
    await _afterChange();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.receiptsScreenRestoreSubmitted),
        backgroundColor: Colors.green,
      ),
    );
  }
}

/// Confirm dialog that needs a manager's email and password (and, for a
/// refund, an optional reason). Pops `true` once [submit] succeeds; a failure
/// shows its message inside the dialog and keeps it open.
class _ManagerActionDialog extends StatefulWidget {
  const _ManagerActionDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.confirmColor,
    required this.submit,
    this.askReason = false,
    this.canConfirm = true,
    this.showCredentials = true,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final Color confirmColor;
  final bool askReason;
  final bool canConfirm;

  /// False for a refund: the approval is a separate step (the shared dialog), nothing is typed here but the reason.
  final bool showCredentials;
  final Future<void> Function(String reason, String email, String password)
  submit;

  @override
  State<_ManagerActionDialog> createState() => _ManagerActionDialogState();
}

class _ManagerActionDialogState extends State<_ManagerActionDialog> {
  final _reason = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.submit(
        _reason.text.trim(),
        _email.text.trim(),
        _password.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(context, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.message),
            const SizedBox(height: 12),
            if (widget.askReason) ...[
              TextField(
                controller: _reason,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: l10n.receiptsScreenReasonOptionalLabel,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (widget.showCredentials) ...[
              TextField(
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: l10n.receiptsScreenManagerEmailLabel,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.receiptsScreenManagerPasswordLabel,
                  isDense: true,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: _busy || !widget.canConfirm ? null : _run,
          style: ElevatedButton.styleFrom(
            backgroundColor: widget.confirmColor,
            foregroundColor: Colors.white,
          ),
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
