import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/dialog_header.dart';

/// Asks why a ticket or sale is being voided. A reason is required (the server keeps it with who voided and who approved).
/// Returns the trimmed reason, or null when cancelled. [message] is the explanation shown above the field.
Future<String?> askVoidReason(
  final BuildContext context, {
  required final String title,
  final String? message,
  final String confirmLabel = '',
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (final BuildContext ctx) => _VoidReasonDialog(title: title, message: message, confirmLabel: confirmLabel),
  );
}

class _VoidReasonDialog extends StatefulWidget {
  const _VoidReasonDialog({required this.title, this.message, required this.confirmLabel});

  final String title;
  final String? message;
  final String confirmLabel;

  @override
  State<_VoidReasonDialog> createState() => _VoidReasonDialogState();
}

class _VoidReasonDialogState extends State<_VoidReasonDialog> {
  final TextEditingController _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _confirm() {
    final String text = _reason.text.trim();
    if (text.isEmpty) {
      setState(() => _error = context.l10n.voidReasonRequired);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      key: const ValueKey('void-reason-dialog'),
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 320, maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (widget.message != null) ...<Widget>[Text(widget.message!), const SizedBox(height: 12)],
              TextField(
                key: const ValueKey('void-reason-field'),
                controller: _reason,
                autofocus: true,
                onSubmitted: (_) => _confirm(),
                decoration: InputDecoration(labelText: l10n.voidReasonLabel, isDense: true, errorText: _error),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey('void-reason-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          key: const ValueKey('void-reason-confirm'),
          onPressed: _confirm,
          style: ElevatedButton.styleFrom(backgroundColor: PosTheme.errorRed, foregroundColor: Colors.white),
          child: Text(widget.confirmLabel.isEmpty ? l10n.commonDelete : widget.confirmLabel),
        ),
      ],
    );
  }
}
