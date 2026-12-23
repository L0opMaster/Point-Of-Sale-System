import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/auth_provider.dart';

import '../models/qr_order_event.dart';
import '../services/qr_order_events_client.dart';
import '../services/sale_service.dart';
import 'qr_order_events_provider.dart';

/// The order-notifications bell in the Register screen AppBar — a distinct
/// consumer of the same `/ws/qr-orders` connection [QrOrderEventsNotifier]
/// already owns (via its exposed `events` stream), reacting only to
/// [QrOrderEventType.orderNotification] (backend wire type `NEW_ORDER`):
/// customer QR self-orders today, and — once that app exists — future
/// Waiter-submitted orders too, since the backend fires this same event
/// for either source (see QrOrderService/SaleService on the backend).
///
/// Deliberately separate from [QrOrderEventsNotifier]'s own banner/chime/
/// held-tickets-refresh reaction (untouched by this feature) rather than
/// folding this logic into that class — this is a different concern (an
/// accumulating, dismissible notification list) with a different lifetime
/// (unread count persists until the cashier opens the list; the banner is
/// transient).
class OrderNotificationsState {
  const OrderNotificationsState({
    this.notifications = const <QrOrderEvent>[],
    this.unreadCount = 0,
  });

  /// Newest first.
  final List<QrOrderEvent> notifications;
  final int unreadCount;

  OrderNotificationsState copyWith({
    List<QrOrderEvent>? notifications,
    int? unreadCount,
  }) => OrderNotificationsState(
    notifications: notifications ?? this.notifications,
    unreadCount: unreadCount ?? this.unreadCount,
  );
}

class OrderNotificationsNotifier extends StateNotifier<OrderNotificationsState> {
  /// [eventsOverride] is a test-only seam: production call sites never pass
  /// it, so the real notifier always listens on the live `/ws/qr-orders`
  /// connection. A widget test that renders something depending on this
  /// provider (e.g. any screen with [OrderNotificationsButton] in its
  /// AppBar) but doesn't care about live order events should override
  /// [orderNotificationsProvider] with `OrderNotificationsNotifier(ref,
  /// eventsOverride: const Stream.empty())` instead of exercising the real
  /// qrOrderEventsProvider chain (which synchronously touches
  /// isAuthenticatedProvider and, unmocked, never settles).
  OrderNotificationsNotifier(this._ref, {Stream<QrOrderEvent>? eventsOverride})
      : super(const OrderNotificationsState()) {
    final events =
        eventsOverride ?? _ref.read(qrOrderEventsProvider.notifier).events;
    _subscription = events.listen(_handleEvent);

    // Catch-up: the live feed has no queue/replay of its own (see
    // QrOrderBroadcastService's class doc comment on the backend), so an
    // order submitted while this terminal was closed or offline would
    // otherwise never produce a notification, even after it (re)opens. Runs
    // every time the socket transitions into `connected` — covers both a
    // cold app start and a later reconnect after a dropped connection, not
    // just the former.
    if (eventsOverride == null) {
      _ref.listen<QrOrderEventsConnectionState>(qrOrderEventsProvider,
          (previous, next) {
        if (next == QrOrderEventsConnectionState.connected) {
          unawaited(_fetchMissedNotifications());
        }
      });
      _ref.listen<bool>(isAuthenticatedProvider, (previous, next) {
        if (!next) {
          _seenKeys.clear();
          _resolvedSaleIds.clear();
          _fetchSeq++;
          state = const OrderNotificationsState();
        }
      });
    }
  }

  final Ref _ref;
  StreamSubscription<QrOrderEvent>? _subscription;
  int _fetchSeq = 0;

  Future<void> _fetchMissedNotifications() async {
    final user = _ref.read(currentUserProvider);
    final bool allowed = (user?.hasModule(ModuleKeys.diningWaiter) ?? true) ||
        (user?.hasModule(ModuleKeys.qrMenu) ?? true);
    if (!allowed) return;
    final int seq = ++_fetchSeq;
    try {
      final pending =
          await _ref.read(saleServiceProvider).getPendingReviewNotifications();
      if (!mounted || seq != _fetchSeq) return;

      final pendingEvents = <QrOrderEvent>[];
      final pendingSaleIds = <int>{};
      for (final json in pending) {
        final event = QrOrderEvent.fromJson(json);
        if (event.type != QrOrderEventType.orderNotification) continue;
        if (event.saleId > 0) {
          if (_resolvedSaleIds.contains(event.saleId)) continue;
          pendingSaleIds.add(event.saleId);
        }
        pendingEvents.add(event);
      }

      // Reconcile against the server's authoritative SUBMITTED list so any
      // order accepted/rejected on another terminal while this client missed
      // the live broadcast (or clicked Refresh) is removed immediately.
      final retained = <QrOrderEvent>[];
      var removedCount = 0;
      for (final existing in state.notifications) {
        if (pendingSaleIds.contains(existing.saleId)) {
          retained.add(existing);
        } else {
          removedCount++;
        }
      }
      if (removedCount > 0) {
        state = state.copyWith(
          notifications: retained,
          unreadCount:
              (state.unreadCount - removedCount).clamp(0, state.unreadCount),
        );
      }

      // Oldest first from the backend — feeding them through the same
      // per-event handler in that order leaves the newest at the front,
      // exactly as if they'd arrived live one at a time.
      for (final event in pendingEvents) {
        if (event.saleId > 0 &&
            state.notifications.any((n) => n.saleId == event.saleId)) {
          continue;
        }
        _handleEvent(event);
      }
    } catch (e) {
      debugPrint('Failed to fetch missed order notifications: $e');
    }
  }

  /// A long-running POS session shouldn't accumulate an unbounded list —
  /// oldest notifications simply drop off once the cashier has plenty of
  /// more recent ones to review. Doesn't affect [unreadCount], which counts
  /// every arrival regardless of whether it's still in the capped list.
  static const int _maxNotifications = 50;

  /// Same defensive replay guard as [QrOrderEventsNotifier] — a
  /// dropped/reconnected socket could in theory replay an event; this is a
  /// second, independent listener on the same stream, so it needs its own
  /// dedupe rather than assuming that notifier's guard already covered it.
  static const int _maxSeenKeys = 50;
  final Queue<String> _seenKeys = Queue<String>();

  /// Sale ids recently resolved via Accept/Reject (either locally or via
  /// live WS broadcast) so an in-flight catch-up fetch that was read before
  /// the accept committed cannot re-add an already-handled notification.
  static const int _maxResolvedSaleIds = 100;
  final Queue<int> _resolvedSaleIds = Queue<int>();

  void _markResolved(int saleId) {
    if (saleId <= 0 || _resolvedSaleIds.contains(saleId)) return;
    _resolvedSaleIds.addLast(saleId);
    if (_resolvedSaleIds.length > _maxResolvedSaleIds) {
      _resolvedSaleIds.removeFirst();
    }
  }

  void _handleEvent(QrOrderEvent event) {
    if (event.type == QrOrderEventType.orderAccepted ||
        event.type == QrOrderEventType.orderRejected) {
      if (event.saleId > 0) {
        removeBySaleId(event.saleId);
      }
      return;
    }
    if (event.type != QrOrderEventType.orderNotification) return;
    if (event.saleId > 0 && _resolvedSaleIds.contains(event.saleId)) return;
    if (_seenKeys.contains(event.dedupeKey)) return;
    _seenKeys.addLast(event.dedupeKey);
    if (_seenKeys.length > _maxSeenKeys) _seenKeys.removeFirst();

    final updated = <QrOrderEvent>[event, ...state.notifications];
    state = state.copyWith(
      notifications: updated.length > _maxNotifications
          ? updated.sublist(0, _maxNotifications)
          : updated,
      unreadCount: state.unreadCount + 1,
    );
  }

  /// Manual refresh for the notification dialog's refresh button — covers
  /// the case where the live socket was silently dropped (backgrounded app,
  /// flaky network) and hasn't reconnected yet on its own: nudges
  /// [QrOrderEventsNotifier] to reconnect if needed, then re-runs the same
  /// catch-up fetch used on a fresh connect, so any orders missed while
  /// disconnected show up without the cashier having to log out/in.
  Future<void> refresh() async {
    await _ref.read(qrOrderEventsProvider.notifier).reconnectIfNeeded();
    await _fetchMissedNotifications();
  }

  /// Called when the cashier opens the notification list — the list itself
  /// stays (so they can still scroll back through recent orders), only the
  /// badge count clears.
  void markAllRead() {
    if (state.unreadCount == 0) return;
    state = state.copyWith(unreadCount: 0);
  }

  /// Drops every notification for [saleId] from the list — called once an
  /// order has been accepted or rejected (either on this terminal or via a
  /// live ORDER_ACCEPTED/ORDER_REJECTED event from another terminal), so it
  /// stops showing up as something still needing review. Removes *every*
  /// matching entry (not just the tapped one) in case the same sale ever
  /// produced more than one notification (e.g. a later round added before
  /// the first was reviewed).
  void removeBySaleId(int saleId) {
    _markResolved(saleId);
    final remaining =
        state.notifications.where((n) => n.saleId != saleId).toList();
    final removedCount = state.notifications.length - remaining.length;
    if (removedCount == 0) return;
    state = state.copyWith(
      notifications: remaining,
      unreadCount:
          (state.unreadCount - removedCount).clamp(0, state.unreadCount),
    );
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

final orderNotificationsProvider =
    StateNotifierProvider<OrderNotificationsNotifier, OrderNotificationsState>(
        (ref) => OrderNotificationsNotifier(ref));
