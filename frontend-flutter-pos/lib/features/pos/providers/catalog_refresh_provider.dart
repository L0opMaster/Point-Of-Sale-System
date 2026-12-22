import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../../core/sync/bootstrap_sync_service.dart';
import '../models/qr_order_event.dart';
import '../services/qr_order_events_client.dart';
import 'product_provider.dart';
import 'qr_order_events_provider.dart';

/// Silently re-fetches the product grid (including its embedded
/// `modifierGroups`) whenever a modifier or product is edited elsewhere —
/// a distinct consumer of the same `/ws/qr-orders` connection
/// [QrOrderEventsNotifier] already owns, reacting only to
/// [QrOrderEventType.catalogUpdated] (backend wire type `CATALOG_UPDATED`),
/// same pattern as `order_notifications_provider.dart`. No visible
/// banner/toast — see that event type's case in
/// `qr_order_events_provider.dart`'s `_showBanner`.
///
/// [state] is just a refresh counter (bumped on every applied refresh) —
/// nothing in the UI reads it; it exists so a test can assert a refresh
/// actually happened.
class CatalogRefreshNotifier extends StateNotifier<int> {
  /// [eventsOverride] is a test-only seam, same reasoning as
  /// `OrderNotificationsNotifier`'s.
  CatalogRefreshNotifier(this._ref, {Stream<QrOrderEvent>? eventsOverride})
      : super(0) {
    final events =
        eventsOverride ?? _ref.read(qrOrderEventsProvider.notifier).events;
    _subscription = events.listen(_handleEvent);

    // Catch-up: the live feed has no queue/replay of its own, so a
    // modifier/product edit made while this terminal was disconnected
    // would otherwise never trigger a refresh, even after it reconnects.
    if (eventsOverride == null) {
      _ref.listen<QrOrderEventsConnectionState>(qrOrderEventsProvider,
          (previous, next) {
        if (next == QrOrderEventsConnectionState.connected) {
          _refresh();
        }
      });
    }
  }

  final Ref _ref;
  StreamSubscription<QrOrderEvent>? _subscription;

  void _handleEvent(QrOrderEvent event) {
    if (event.type != QrOrderEventType.catalogUpdated) return;
    _refresh();
  }

  void _refresh() {
    // ProductNotifier.loadProducts (which refresh() calls) already catches
    // its own errors into ProductState.error — nothing to catch here.
    _ref.read(apiServiceProvider).clearReferenceCache();
    unawaited(_ref.read(productsProvider.notifier).refresh());
    unawaited(_ref.read(bootstrapSyncServiceProvider).syncNow(force: true));
    state = state + 1;
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

final catalogRefreshProvider =
    StateNotifierProvider<CatalogRefreshNotifier, int>(
        (ref) => CatalogRefreshNotifier(ref));
