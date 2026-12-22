/// Standard ESC/POS cash drawer kick pulse on Pin 2 (`ESC p 0 25 250`):
/// 50ms ON (`25 * 2ms`), 500ms OFF (`250 * 2ms`).
const List<int> kCashDrawerKickBytes = <int>[0x1B, 0x70, 0x00, 0x19, 0xFA];

/// When the connected cash drawer opens for a cash transaction.
enum CashDrawerOpenMode {
  /// Open immediately when confirming payment via Charge Cash, Split Payment,
  /// or Pay Full Amount (when Cash is selected). Default mode.
  onPayment('ON_PAYMENT'),

  /// Open only when clicking Print on the post-payment receipt screen (for
  /// transactions that used Cash).
  onPrint('ON_PRINT');

  const CashDrawerOpenMode(this.wireValue);

  final String wireValue;

  static CashDrawerOpenMode fromWire(final Object? raw) {
    final String normalized = raw?.toString().trim().toUpperCase() ?? '';
    return normalized == 'ON_PRINT'
        ? CashDrawerOpenMode.onPrint
        : CashDrawerOpenMode.onPayment;
  }
}

/// Snapshot of business POS settings controlling cash drawer behavior.
///
/// Defaults match backend V226 migration:
/// - disabled (`enabled == false`)
/// - open on payment button (`openMode == CashDrawerOpenMode.onPayment`)
class CashDrawerSettings {
  const CashDrawerSettings({
    this.enabled = false,
    this.openMode = CashDrawerOpenMode.onPayment,
  });

  static const CashDrawerSettings defaults = CashDrawerSettings();

  final bool enabled;
  final CashDrawerOpenMode openMode;

  factory CashDrawerSettings.fromMap(final Map<String, dynamic>? map) {
    if (map == null) return defaults;
    return CashDrawerSettings(
      enabled: map['cashDrawerEnabled'] as bool? ?? false,
      openMode: CashDrawerOpenMode.fromWire(map['cashDrawerOpenMode']),
    );
  }

  bool get isOnPayment => enabled && openMode == CashDrawerOpenMode.onPayment;
  bool get isOnPrint => enabled && openMode == CashDrawerOpenMode.onPrint;

  bool shouldTriggerOnPayment({required final bool usedCash}) =>
      usedCash && isOnPayment;

  bool shouldTriggerOnPrint({required final bool usedCash}) =>
      usedCash && isOnPrint;
}
