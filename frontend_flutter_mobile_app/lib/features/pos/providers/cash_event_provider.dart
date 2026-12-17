import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/cash_event_model.dart';
import '../services/cash_event_service.dart';

/// State for cash event list screen.
class CashEventState {
  final bool loading;
  final String? error;
  final List<CashEvent> events;

  /// Whether another page may follow [events] — see
  /// [CashEventNotifier.loadMore].
  final bool hasMore;

  /// A next page is being fetched (the first page is [loading] instead).
  final bool isLoadingMore;

  CashEventState({
    required this.loading,
    this.error,
    required this.events,
    this.hasMore = false,
    this.isLoadingMore = false,
  });

  factory CashEventState.initial() =>
      CashEventState(loading: false, events: [], error: null);

  CashEventState copyWith({
    bool? loading,
    String? error,
    List<CashEvent>? events,
    bool? hasMore,
    bool? isLoadingMore,
    bool clearError = false,
  }) {
    return CashEventState(
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      events: events ?? this.events,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

/// Notifier that manages cash events.
///
/// Pages the way the POS product grid pages the catalog: a first page on
/// [loadByShift], then [loadMore] as the list is scrolled.
class CashEventNotifier extends StateNotifier<CashEventState> {
  final CashEventService service;

  /// Events per request.
  static const int pageSize = 20;

  CashEventNotifier(this.service) : super(CashEventState.initial());

  int? _shiftId;
  int _currentPage = 0;

  // Bumped on every loadByShift(). loadByShift and loadMore capture it
  // before their network await and discard their result if it no longer
  // matches when the response arrives — otherwise a loadMore still in
  // flight when the list is reloaded (e.g. right after recording a Cash
  // In) would append an old page onto the fresh one. Same guard as
  // ProductNotifier's `_requestId`.
  int _requestId = 0;

  /// Whether another page may follow a fetch that asked for [pageSize]
  /// events and got [returned]: exactly [pageSize] is a full page, so there
  /// may be more; FEWER is the last page; MORE means the server ignored
  /// page/size (an older backend) and already sent everything.
  bool _moreAfter(int returned) => returned == pageSize;

  /// Loads the first page of [shiftId]'s events and resets pagination.
  Future<void> loadByShift(int shiftId) async {
    final requestId = ++_requestId;
    _shiftId = shiftId;
    _currentPage = 0;
    state = state.copyWith(
      loading: true,
      isLoadingMore: false,
      hasMore: false,
      clearError: true,
    );
    try {
      final events = await service.fetchPageByShift(
        shiftId,
        page: 0,
        size: pageSize,
      );
      if (requestId != _requestId) return;
      state = state.copyWith(
        loading: false,
        events: events,
        hasMore: _moreAfter(events.length),
        clearError: true,
      );
    } catch (e) {
      if (requestId != _requestId) return;
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  /// Loads the next page and appends it. Called on scroll-to-bottom; a no-op
  /// while a page is already loading or once the last page has arrived.
  Future<void> loadMore() async {
    final shiftId = _shiftId;
    if (shiftId == null ||
        state.loading ||
        state.isLoadingMore ||
        !state.hasMore) {
      return;
    }

    final requestId = _requestId;
    state = state.copyWith(isLoadingMore: true);
    final nextPage = _currentPage + 1;

    try {
      final list = await service.fetchPageByShift(
        shiftId,
        page: nextPage,
        size: pageSize,
      );
      if (requestId != _requestId) return;
      // A new event landing while the list is being scrolled shifts every
      // later page by one, so a page can repeat the previous page's last row.
      final existingIds = state.events.map((e) => e.id).toSet();
      _currentPage = nextPage;
      state = state.copyWith(
        events: [
          ...state.events,
          ...list.where((e) => !existingIds.contains(e.id)),
        ],
        isLoadingMore: false,
        hasMore: _moreAfter(list.length),
      );
    } catch (e) {
      if (requestId != _requestId) return;
      state = state.copyWith(isLoadingMore: false, error: e.toString());
    }
  }

  Future<void> createForShift({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
    String? approvalToken,
  }) async {
    await service.createForShiftApproved(
      shiftId: shiftId,
      type: type,
      amount: amount,
      reason: reason,
      approvalToken: approvalToken,
    );
    await loadByShift(shiftId);
  }
}

/// Provider for the cash event state notifier.
final cashEventProvider =
    StateNotifierProvider<CashEventNotifier, CashEventState>((ref) {
  final CashEventService service = ref.read(cashEventServiceProvider);
  return CashEventNotifier(service);
});
