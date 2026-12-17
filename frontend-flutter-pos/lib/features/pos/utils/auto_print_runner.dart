/// What one post-payment auto-print attempt ended up doing.
enum AutoPrintOutcome {
  /// The "Auto-print after payment" setting is off (or couldn't be read), so
  /// nothing was attempted.
  skipped,

  /// The print job was submitted successfully.
  printed,

  /// The setting was on but the print didn't go through (printer missing or
  /// offline, render error, or it hung past [runAutoPrint]'s timeout).
  failed,
}

/// Decides and runs one post-payment auto-print attempt.
///
/// [isEnabled] reads the "Auto-print after payment" setting — null (or
/// throwing) means it couldn't be read, which is treated as off rather than
/// guessing. [attemptPrint] does the actual print and returns whether the job
/// was submitted; anything it throws, and anything slower than [timeout], is a
/// [AutoPrintOutcome.failed] — a hung printer connection must never leave the
/// payment screen stuck waiting on it. [onPrintStarted] fires once, only after
/// the setting is confirmed on, so the UI can show "Printing…" without
/// flickering it on every sale that has auto-print off.
Future<AutoPrintOutcome> runAutoPrint({
  required Future<bool?> Function() isEnabled,
  required Future<bool> Function() attemptPrint,
  void Function()? onPrintStarted,
  Duration timeout = const Duration(seconds: 20),
}) async {
  bool? enabled;
  try {
    enabled = await isEnabled();
  } catch (_) {
    enabled = null;
  }
  if (enabled != true) return AutoPrintOutcome.skipped;

  onPrintStarted?.call();
  try {
    final ok = await attemptPrint().timeout(timeout);
    return ok ? AutoPrintOutcome.printed : AutoPrintOutcome.failed;
  } catch (_) {
    return AutoPrintOutcome.failed;
  }
}
