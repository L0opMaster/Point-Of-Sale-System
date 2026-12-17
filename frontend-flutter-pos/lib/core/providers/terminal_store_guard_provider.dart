// The paired-terminal store guard.
//
// A POS device bound to a register sells for that register's store (the backend takes the store from device -> register ->
// store, never from the screen). If top management switches the top-bar store to a DIFFERENT store on such a terminal, the
// screen would show Store B while a checkout would still be booked to Store A. So checkout is blocked until the two match
// again (switch back, or unpair the terminal) - the sale can never land in a store other than the one on screen.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'device_register_provider.dart';
import 'my_stores_provider.dart';
import 'store_context_provider.dart';

class TerminalStoreMismatch {
  const TerminalStoreMismatch({
    required this.terminalStoreId,
    required this.terminalStoreName,
    required this.activeStoreId,
    required this.activeStoreName,
  });

  final int terminalStoreId;
  final String terminalStoreName;
  final int activeStoreId;
  final String activeStoreName;
}

/// Non-null when this terminal is bound to an active register of one store while another store is selected.
final Provider<TerminalStoreMismatch?> terminalStoreMismatchProvider = Provider<TerminalStoreMismatch?>((final Ref ref) {
  final device = ref.watch(deviceRegisterProvider).valueOrNull;
  final terminalStoreId = device?.storeId;
  if (device == null || !device.deviceBound || !device.registerActive || terminalStoreId == null) return null;
  final active = ref.watch(activeStoreIdProvider);
  if (active == null || active == terminalStoreId) return null;
  final stores = ref.watch(myStoresProvider).valueOrNull ?? const [];
  String nameOf(final int id, final String? fallback) {
    for (final s in stores) {
      if (s.id == id) return s.name;
    }
    return fallback ?? '#$id';
  }

  return TerminalStoreMismatch(
    terminalStoreId: terminalStoreId,
    terminalStoreName: nameOf(terminalStoreId, device.storeName),
    activeStoreId: active,
    activeStoreName: nameOf(active, null),
  );
});
