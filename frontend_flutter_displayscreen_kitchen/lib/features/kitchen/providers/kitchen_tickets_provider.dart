import 'dart:async';
import 'dart:collection';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/device_status_provider.dart';
import '../models/kitchen_ticket.dart';
import '../models/kitchen_ticket_event.dart';
import '../services/kitchen_ticket_service.dart';
import '../services/kitchen_ticket_events_client.dart';
import 'kitchen_ticket_events_provider.dart';

final StateProvider<bool> kitchenSoundMutedProvider =
    StateProvider<bool>((final Ref ref) => false);

final StateProvider<String?> kitchenSyncErrorProvider =
    StateProvider<String?>((final Ref ref) => null);

/// Holds kitchen tickets for this display's board, and lets it move one
/// from WAITING to COOKING, or COOKING to FINISHED.
///
/// A ticket is added either live, on `KITCHEN_TICKET_CREATED` (status
/// WAITING at that point — see `QrOrderBroadcastService#broadcastKitchenEvent`),
/// or via [_fetchMissedTickets]'s catch-up fetch (`GET
/// /api/pos/kitchen-tickets?status=WAITING&status=COOKING`) run every time
/// the socket (re)connects — without that, a ticket created while this
/// display was closed or disconnected would never fire that event for it
/// and would simply never appear, full stop, since there was previously no
/// other way for this app to learn about it. Printing is manual only (the
/// "Print Ticket" button on each card, see `kitchen_display_screen.dart`) —
/// no ticket is ever printed automatically just by arriving here. FINISHED
/// tickets are deliberately never backfilled this way — once done, an old
/// one reappearing on a freshly (re)started display would just be clutter,
/// not something still needing attention. Once tracked, a ticket's status
/// is kept in sync two ways: locally, right after this display's own
/// [startCooking]/[finish] call succeeds, and via `KITCHEN_STATUS_CHANGED`
/// events (which also covers another kitchen display terminal, or a future
/// POS/Waiter action, moving the same ticket). CANCELLED handling is a
/// later task — a ticket that reaches it is simply left wherever it was.
class KitchenTicketsNotifier extends StateNotifier<List<KitchenTicket>> {
  KitchenTicketsNotifier(this._ref) : super(const []) {
    _eventsSubscription = _ref
        .read(kitchenTicketEventsProvider.notifier)
        .events
        .listen(_handleEvent);
    _ref.listen<KitchenTicketEventsConnectionState>(kitchenTicketEventsProvider,
        (final previous, final next) {
      if (next == KitchenTicketEventsConnectionState.connected) {
        unawaited(_fetchMissedTickets());
      }
    }, fireImmediately: true);
    _ref.listen<bool>(isAuthenticatedProvider, (final previous, final isAuth) {
      if (!isAuth) {
        _resetLocalBoard();
      }
    });
    _ref.listen<bool>(
      currentUserProvider.select((u) => u?.hasModule(ModuleKeys.kitchenDisplay) ?? true),
      (final previous, final enabled) {
        if (!enabled) {
          _resetLocalBoard();
        }
      },
    );
    _ref.listen<int?>(
      deviceAssignmentProvider.select((v) => v.valueOrNull?.storeId),
      (final previous, final next) {
        if (previous != null && next != previous) {
          _resetLocalBoard();
          unawaited(_fetchMissedTickets());
        }
      },
    );
  }

  final Ref _ref;
  StreamSubscription<KitchenTicketEvent>? _eventsSubscription;
  AudioPlayer? _audioPlayer;
  int _fetchGeneration = 0;

  void _resetLocalBoard() {
    _fetchGeneration++;
    _seenKeys.clear();
    _ref.read(kitchenSyncErrorProvider.notifier).state = null;
    _ref.read(lastCancelledTicketProvider.notifier).state = null;
    state = const [];
  }

  static bool get _canPlayAudio {
    try {
      return !WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  Future<void> _playChime() async {
    if (_ref.read(kitchenSoundMutedProvider) || !_canPlayAudio) return;
    try {
      final player = _audioPlayer ??= AudioPlayer();
      await player.play(AssetSource('sounds/qr_order_chime.wav'));
    } catch (e) {
      debugPrint('Kitchen chime failed to play: $e');
    }
  }

  /// Defensive replay guard: the server never intentionally sends the same
  /// logical event twice, but a dropped/reconnected socket could in theory
  /// replay one — same bounded-queue approach as the POS app's
  /// `qr_order_events_provider.dart`. Also naturally absorbs the
  /// `KITCHEN_STATUS_CHANGED` echo of this display's own [startCooking]
  /// call (applying the same status twice is harmless, but there's no
  /// reason to do the work twice).
  static const int _maxSeenKeys = 50;
  final Queue<String> _seenKeys = Queue<String>();

  Future<void> _handleEvent(final KitchenTicketEvent event) async {
    switch (event.type) {
      case KitchenTicketEventType.created:
        await _handleCreated(event);
      case KitchenTicketEventType.statusChanged:
        _handleStatusChanged(event);
      case KitchenTicketEventType.unknown:
        break;
    }
  }

  Future<void> _handleCreated(final KitchenTicketEvent event) async {
    if (_seenKeys.contains(event.dedupeKey)) return;
    if (state.any((final ticket) => ticket.id == event.kitchenTicketId)) {
      _markSeen(event);
      return;
    }

    try {
      final ticket = await _ref
          .read(kitchenTicketServiceProvider)
          .getById(event.kitchenTicketId);
      if (!mounted) return;
      _markSeen(event);
      _ref.read(kitchenSyncErrorProvider.notifier).state = null;
      if (state.any((final existing) => existing.id == ticket.id)) {
        return;
      }
      if (ticket.status == 'CANCELLED' || ticket.status == 'CUSTOMER_RECEIVED') {
        return;
      }
      state = _sortedChronological([...state, ticket]);
      if (ticket.status == 'WAITING') {
        unawaited(_playChime());
      }
    } catch (error) {
      debugPrint('Failed to fetch kitchen ticket ${event.kitchenTicketId}: '
          '$error');
      if (mounted) {
        _ref.read(kitchenSyncErrorProvider.notifier).state = '$error';
      }
    }
  }

  /// Manual or reconnect catch-up fetch: adds missing WAITING/COOKING tickets
  /// and reconciles status changes for already-tracked tickets.
  Future<void> refresh() => _fetchMissedTickets();

  Future<void> _fetchMissedTickets() async {
    final user = _ref.read(currentUserProvider);
    if (!(user?.hasModule(ModuleKeys.kitchenDisplay) ?? true)) {
      return;
    }
    final int gen = ++_fetchGeneration;
    final List<KitchenTicket> snapshotBeforeFetch = state;
    try {
      final service = _ref.read(kitchenTicketServiceProvider);
      final activeTickets =
          await service.list(status: const ['WAITING', 'COOKING']);
      if (!mounted || gen != _fetchGeneration) return;

      final byId = <int, KitchenTicket>{
        for (final t in activeTickets) t.id: t,
      };
      // If we were already tracking tickets that vanished from WAITING/COOKING
      // (either finished, cancelled, or delivered while offline), reconcile them
      // so offline cancellations still alert and delivered tickets clear FINISHED.
      final bool hasMissingTracked = snapshotBeforeFetch.any(
        (existing) => !byId.containsKey(existing.id),
      );
      final Map<int, KitchenTicket> terminalById = {};
      if (hasMissingTracked) {
        final recentClosed = await service.list(
          status: const ['FINISHED', 'CANCELLED', 'CUSTOMER_RECEIVED'],
        );
        if (!mounted || gen != _fetchGeneration) return;
        for (final t in recentClosed) {
          terminalById[t.id] = t;
        }
      }

      // Re-read current state AFTER awaits so any live event / local transition
      // that completed while list() was in flight is preserved and not lost.
      final currentState = state;
      final Map<int, KitchenTicket> merged = {};
      final bool hadPriorState = currentState.isNotEmpty;

      for (final existing in currentState) {
        final active = byId.remove(existing.id);
        if (active != null) {
          merged[existing.id] = active;
          continue;
        }
        final closed = terminalById[existing.id];
        if (closed != null) {
          if (closed.status == 'CANCELLED') {
            if (existing.status != 'CANCELLED') {
              _ref.read(lastCancelledTicketProvider.notifier).state = existing;
              unawaited(_playChime());
            }
          } else if (closed.status == 'FINISHED') {
            merged[existing.id] = closed;
          }
          // CUSTOMER_RECEIVED drops off the kitchen board cleanly.
        } else if (!hasMissingTracked && existing.status == 'FINISHED') {
          merged[existing.id] = existing;
        }
      }

      bool discoveredNewWaiting = false;
      for (final ticket in byId.values) {
        if (hadPriorState && ticket.status == 'WAITING') {
          discoveredNewWaiting = true;
        }
        merged[ticket.id] = ticket;
      }

      _ref.read(kitchenSyncErrorProvider.notifier).state = null;
      state = _sortedChronological(merged.values.toList());
      if (discoveredNewWaiting) {
        unawaited(_playChime());
      }
    } catch (error) {
      debugPrint('Failed to fetch missed kitchen tickets: $error');
      if (mounted && gen == _fetchGeneration) {
        _ref.read(kitchenSyncErrorProvider.notifier).state = '$error';
      }
    }
  }

  List<KitchenTicket> _sortedChronological(final List<KitchenTicket> tickets) {
    final copy = List<KitchenTicket>.from(tickets);
    copy.sort((a, b) {
      final da = a.createdAt == null ? null : DateTime.tryParse(a.createdAt!);
      final db = b.createdAt == null ? null : DateTime.tryParse(b.createdAt!);
      if (da != null && db != null) {
        final cmp = da.compareTo(db);
        if (cmp != 0) return cmp;
      }
      return a.id.compareTo(b.id);
    });
    return copy;
  }

  void _handleStatusChanged(final KitchenTicketEvent event) {
    if (!_markSeen(event)) return;
    final status = event.status;
    if (status == null) return;
    _applyStatus(event.kitchenTicketId, status);
  }

  bool _markSeen(final KitchenTicketEvent event) {
    if (_seenKeys.contains(event.dedupeKey)) return false;
    _seenKeys.addLast(event.dedupeKey);
    if (_seenKeys.length > _maxSeenKeys) _seenKeys.removeFirst();
    return true;
  }

  void _applyStatus(final int kitchenTicketId, final String status) {
    if (!state.any((final ticket) => ticket.id == kitchenTicketId)) {
      return;
    }
    if (status == 'CANCELLED') {
      final cancelled = state.where((t) => t.id == kitchenTicketId).firstOrNull;
      if (cancelled != null) {
        _ref.read(lastCancelledTicketProvider.notifier).state = cancelled;
        unawaited(_playChime());
      }
    }
    if (status == 'CANCELLED' || status == 'CUSTOMER_RECEIVED') {
      state = state.where((t) => t.id != kitchenTicketId).toList();
      return;
    }
    state = [
      for (final ticket in state)
        if (ticket.id == kitchenTicketId)
          ticket.copyWith(status: status)
        else
          ticket,
    ];
  }

  /// Moves [kitchenTicketId] from WAITING to COOKING; auto-refreshes if the
  /// server rejects a stale state transition so the card self-heals.
  Future<void> startCooking(final int kitchenTicketId) async {
    try {
      final updated = await _ref
          .read(kitchenTicketServiceProvider)
          .startCooking(kitchenTicketId);
      if (!mounted) return;
      _applyStatus(updated.id, updated.status);
    } catch (_) {
      unawaited(refresh());
      rethrow;
    }
  }

  /// Moves [kitchenTicketId] from COOKING to FINISHED; auto-refreshes if the
  /// server rejects a stale state transition.
  Future<void> finish(final int kitchenTicketId) async {
    try {
      final updated =
          await _ref.read(kitchenTicketServiceProvider).finish(kitchenTicketId);
      if (!mounted) return;
      _applyStatus(updated.id, updated.status);
    } catch (_) {
      unawaited(refresh());
      rethrow;
    }
  }

  @override
  void dispose() {
    unawaited(_eventsSubscription?.cancel());
    final player = _audioPlayer;
    if (player != null) {
      unawaited(player.dispose());
    }
    super.dispose();
  }
}

final StateNotifierProvider<KitchenTicketsNotifier, List<KitchenTicket>>
    kitchenTicketsProvider =
    StateNotifierProvider<KitchenTicketsNotifier, List<KitchenTicket>>(
        (final Ref ref) => KitchenTicketsNotifier(ref));

/// Emits the most recently cancelled ticket so the board can alert kitchen staff.
final StateProvider<KitchenTicket?> lastCancelledTicketProvider =
    StateProvider<KitchenTicket?>((final Ref ref) => null);

/// Tickets currently in WAITING, oldest-received first.
final Provider<List<KitchenTicket>> waitingTicketsProvider =
    Provider<List<KitchenTicket>>((final Ref ref) => ref
        .watch(kitchenTicketsProvider)
        .where((final ticket) => ticket.status == 'WAITING')
        .toList());

/// Tickets currently in COOKING, oldest-received first.
final Provider<List<KitchenTicket>> cookingTicketsProvider =
    Provider<List<KitchenTicket>>((final Ref ref) => ref
        .watch(kitchenTicketsProvider)
        .where((final ticket) => ticket.status == 'COOKING')
        .toList());

/// Tickets currently in FINISHED, oldest-received first.
final Provider<List<KitchenTicket>> finishedTicketsProvider =
    Provider<List<KitchenTicket>>((final Ref ref) => ref
        .watch(kitchenTicketsProvider)
        .where((final ticket) => ticket.status == 'FINISHED')
        .toList());
