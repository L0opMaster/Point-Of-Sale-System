import 'package:flutter/material.dart';

import '../config/pos_theme.dart';
import '../navigation/app_navigation_keys.dart';
import '../services/api_service.dart';
import '../services/approval_coordinator.dart';
import '../utils/l10n_extensions.dart';

/// The shared manager-approval dialog. It collects an approver's e-mail and password, sends them to the server
/// (`POST /api/approvals`) and returns the one-time token the server answers with. **The app never decides whether the
/// approval is valid**: a wrong password or an approver without the right comes back from the server and is shown here, and
/// the dialog stays open for another try.
Future<String?> showApprovalDialog(
  final BuildContext context,
  final ApprovalRequest request, {
  final ApprovalIssuer? issuer,
  final String Function(ApprovalRequest request)? amountFormatter,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (final BuildContext ctx) => ApprovalDialog(
      request: request,
      issuer: issuer ?? ApprovalCoordinator.issuer,
      amountFormatter: amountFormatter,
    ),
  );
}

/// [ApprovalCoordinator.prompt] for the real app: opens the dialog on the root navigator.
Future<String?> showApprovalDialogOnRoot(final ApprovalRequest request) {
  final BuildContext? context = appNavigatorKey.currentContext;
  if (context == null) return Future<String?>.value();
  return showApprovalDialog(context, request);
}

class ApprovalDialog extends StatefulWidget {
  const ApprovalDialog({
    super.key,
    required this.request,
    required this.issuer,
    this.amountFormatter,
  });

  final ApprovalRequest request;
  final ApprovalIssuer issuer;
  final String Function(ApprovalRequest request)? amountFormatter;

  @override
  State<ApprovalDialog> createState() => _ApprovalDialogState();
}

class _ApprovalDialogState extends State<ApprovalDialog> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _reason.dispose();
    super.dispose();
  }

  String _actionLabel(final BuildContext context) {
    final l10n = context.l10n;
    switch (widget.request.actionType) {
      case 'VOID_SALE':
        return l10n.approvalActionVoidSale;
      case 'RESTORE_SALE':
        return l10n.approvalActionRestoreSale;
      case 'POS_REFUND':
        return l10n.approvalActionRefund;
      case 'DISCOUNT_OVER_LIMIT':
        return l10n.approvalActionDiscount;
      case 'PRICE_OVERRIDE':
        return l10n.approvalActionPriceOverride;
      case 'CASH_EVENT_OVERLIMIT':
        return l10n.approvalActionCashOut;
      default:
        return l10n.approvalActionUnknown;
    }
  }

  Future<void> _approve() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = context.l10n.approvalCredentialsRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String token = await widget.issuer(
        widget.request,
        _email.text.trim(),
        _password.text,
        _reason.text,
      );
      if (mounted) Navigator.of(context).pop(token);
    } catch (e) {
      // The server's own words (wrong password, approver may not approve this, own approval, ...).
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ApiException ? e.message : e.toString();
          _password.clear();
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = context.l10n;
    final String? amount = widget.request.amount == null
        ? null
        : (widget.amountFormatter?.call(widget.request) ??
            widget.request.amount!.toStringAsFixed(2));
    return AlertDialog(
      key: const ValueKey('approval-dialog'),
      title: Row(
        children: <Widget>[
          Icon(Icons.admin_panel_settings_outlined, color: PosTheme.primaryGreen),
          const SizedBox(width: 8),
          Expanded(child: Text(l10n.approvalDialogTitle)),
        ],
      ),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 320, maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(l10n.approvalDialogExplain(_actionLabel(context))),
              if (widget.request.label != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(widget.request.label!, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
              if (amount != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(l10n.approvalDialogAmount(amount),
                    key: const ValueKey('approval-amount'),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('approval-email'),
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                autofillHints: null,
                decoration: InputDecoration(labelText: l10n.approvalApproverEmail, isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('approval-password'),
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                onSubmitted: (_) => _approve(),
                decoration: InputDecoration(labelText: l10n.approvalApproverPassword, isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('approval-reason'),
                controller: _reason,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l10n.approvalReasonOptional, isDense: true),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(_error!,
                    key: const ValueKey('approval-error'),
                    style: const TextStyle(color: PosTheme.errorRed, fontSize: 13)),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey('approval-cancel'),
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          key: const ValueKey('approval-submit'),
          onPressed: _busy ? null : _approve,
          style: ElevatedButton.styleFrom(
            backgroundColor: PosTheme.primaryGreen,
            foregroundColor: Colors.white,
          ),
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(l10n.approvalApprove),
        ),
      ],
    );
  }
}
