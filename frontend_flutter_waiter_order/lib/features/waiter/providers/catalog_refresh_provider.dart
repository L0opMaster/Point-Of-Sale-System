import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/currency_provider.dart';
import '../models/kitchen_status_event.dart';
import '../services/kitchen_status_events_client.dart';
import 'kitchen_status_events_provider.dart';
import 'products_provider.dart';

/// Silently re-fetches the product list whenever a modifier or product is
/// edited elsewhere — a distinct consumer of the same `/ws/qr-orders`
/// connection [KitchenStatusEventsNotifier] already owns, reacting only to
/// [KitchenStatusEventType.catalogUpdated] (backend wire type
/// `CATALOG_UPDATED`). Mirrors `frontend-flutter-pos`'s
/// `catalog_refresh_provider.dart`.
///
/// [state] is just a refresh counter (bumped on every applied refresh) —
/// nothing in the UI reads it; it exists so a test can assert a refresh
/// actually happened.
class CatalogRefreshNotifier extends StateNotifier<int> {
  /// [eventsOverride] is a test-only seam, same reasoning as
  /// `OrderKitchenStatusNotifier`'s.
  CatalogRefreshNotifier(this._ref, {Stream<KitchenStatusEvent>? eventsOverride})
      : super(0) {
    final events = eventsOverride ??
        _ref.read(kitchenStatusEventsProvider.notifier).events;
    _subscription = events.listen(_handleEvent);

    // Catch-up: the live feed has no queue/replay of its own, so a
    // modifier/product edit made while this app was disconnected would
    // otherwise never trigger a refresh, even after it reconnects.
    if (eventsOverride == null) {
      _ref.listen<KitchenStatusEventsConnectionState>(
          kitchenStatusEventsProvider, (previous, next) {
        if (next == KitchenStatusEventsConnectionState.connected) {
          _refresh();
        }
      });
    }
  }

  final Ref _ref;
  StreamSubscription<KitchenStatusEvent>? _subscription;

  void _handleEvent(KitchenStatusEvent event) {
    if (event.type != KitchenStatusEventType.catalogUpdated) return;
    _refresh();
  }

  void _refresh() {
    // ProductsNotifier.refresh already catches its own errors into its
    // state — nothing to catch here. It re-fetches quietly (no spinner) so
    // the waiter keeps their scroll position in the paged grid.
    unawaited(_ref.read(productsProvider.notifier).refresh());
    _ref.invalidate(currencyCodeProvider);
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
