import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/device_enrollment_service.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Is [error] the server refusing this device's terminal id alone (an enrolled device without its secret, or enrollment is required)?
bool needsEnrollment(Object? error) =>
    error is ApiException &&
    (error.code == DeviceSecretHeader.secretInvalid || error.code == DeviceSecretHeader.notEnrolled);

/// Asks for a system administrator's enrollment code and exchanges it for this device's secret. True once the device is enrolled.
Future<bool?> showEnrollmentDialog(BuildContext context, {required bool notEnrolled}) => showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EnrollmentDialog(notEnrolled: notEnrolled),
    );

/// The one-time enrollment code a system administrator issued on the POS (Register & POS Device, "Code for another device"): exchanged for this
/// device's secret (see DeviceEnrollmentService). Pops true once the device is enrolled.
class EnrollmentDialog extends ConsumerStatefulWidget {
  const EnrollmentDialog({super.key, required this.notEnrolled});

  final bool notEnrolled;

  @override
  ConsumerState<EnrollmentDialog> createState() => _EnrollmentDialogState();
}

class _EnrollmentDialogState extends ConsumerState<EnrollmentDialog> {
  final TextEditingController _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    if (_code.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(deviceEnrollmentServiceProvider).enrollThisDevice(_code.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException && e.code == 'ENROLLMENT_CODE_INVALID'
            ? l10n.enrollCodeInvalid
            : (e is ApiException ? e.message : '$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('enrollment-dialog'),
      title: Text(l10n.enrollPromptTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.notEnrolled ? l10n.enrollPromptNotEnrolled : l10n.enrollPromptSecretInvalid),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('enrollment-code-field'),
                controller: _code,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: l10n.enrollCodeLabel,
                  hintText: 'ABCDE-FGHJK',
                  errorText: _error,
                  errorMaxLines: 3,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _busy ? null : _submit(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          key: const ValueKey('enrollment-submit'),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n.enrollSubmit),
        ),
      ],
    );
  }
}
