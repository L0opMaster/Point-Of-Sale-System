import 'package:pos_core_commons/pos_core_commons.dart';

import '../config/app_config.dart';

/// The stable identity of THIS Kitchen Display app installation: its terminal id.
///
/// The logic is shared by every staff app ([TerminalIdStore] in `packages/pos_core_commons`): created the first time it is asked for,
/// persisted under [AppConfig.terminalIdKey], and reused on every later launch, login and request. It belongs to the device, not to the
/// session: logout and token expiry never touch it. Only the [prefix] is this app's own.
class TerminalIdService {
  TerminalIdService._();

  /// Tells the device apart from the other terminals (POS/Waiter) in the backend's device list.
  static const String prefix = 'KITCHEN-';

  static final TerminalIdStore _store = TerminalIdStore(prefix: prefix, storageKey: AppConfig.terminalIdKey);

  /// The persisted terminal id, generating and saving one on first use.
  static Future<String> getOrCreate() => _store.getOrCreate();

  /// Test hook: forget the in-memory copy, as a fresh app launch would.
  static void resetMemoryForTesting() => _store.resetMemoryForTesting();
}
