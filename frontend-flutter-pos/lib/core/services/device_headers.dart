/// The device identity headers the POS adds to the requests that move money or
/// touch a shift - and only those. Everything else (catalog, reports,
/// settings ...) is left alone.
///
/// * `X-Terminal-Id` always accompanies such a request. When the session's JWT
///   already carries the terminal id (`tid`, set at login) the backend ignores
///   the header; it only identifies the device for a session issued before the
///   POS sent a terminal id.
/// * `X-Register-Id` is sent only while the device is bound, and repeats the
///   backend's own binding. If a manager rebinds the device meanwhile, the
///   backend rejects the stale value (400) rather than posting to the wrong
///   drawer. An unbound device sends none: nothing is guessed.
class DeviceHeaders {
  DeviceHeaders._();

  static const String terminalHeader = 'X-Terminal-Id';
  static const String registerHeader = 'X-Register-Id';

  static final RegExp _customerCash =
      RegExp(r'^/api/customers/\d+/(collections|repayments)');

  /// Shift, payment, sale/ticket and customer-collection endpoints.
  static bool carriesDeviceContext(String path) {
    final p = path.split('?').first;
    // /api/devices/current: lets a session issued before the POS sent a terminal id
    // (no `tid` claim) still identify its device.
    return p == '/api/devices/current' ||
        p.startsWith('/api/shifts') ||
        p.startsWith('/api/payments') ||
        p.startsWith('/api/pos/') ||
        _customerCash.hasMatch(p);
  }

  static Map<String, String> build(
    String path, {
    String? terminalId,
    int? registerId,
  }) {
    if (!carriesDeviceContext(path)) return const <String, String>{};
    return <String, String>{
      if (terminalId != null && terminalId.isNotEmpty)
        terminalHeader: terminalId,
      if (registerId != null) registerHeader: registerId.toString(),
    };
  }

  /// Rewrites the two backend messages that only make sense to a developer
  /// into plain instructions for the cashier; every other message is untouched.
  /// True for the backend's "header conflicts with the device's register" rejection.
  static bool isRegisterMismatch(String message) =>
      message.toLowerCase().contains('bound to a different register');

  static String friendlyMessage(String message) {
    final m = message.toLowerCase();
    if (m.contains('send the register') ||
        m.contains('more than one of your shifts is open')) {
      return 'Register selection is required. '
          'This POS device is not assigned to a register.';
    }
    if (m.contains('bound to a different register')) {
      return 'The POS Register assignment has changed. '
          'The current Register information has been refreshed. Please try again.';
    }
    return message;
  }
}
