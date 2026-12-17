import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/cash_event_model.dart';

/// Abstract service for cash event operations in POS.
/// Extend this class to provide concrete implementations.
///
/// Consider returning a Result/Either type for error handling.
abstract class CashEventService {
  /// Fetch all events for the given shift id.
  Future<List<CashEvent>> fetchByShift(int shiftId);

  /// One newest-first page of the shift's events. A page shorter than [size]
  /// is the last one.
  ///
  /// The default slices [fetchByShift]'s full list, so any implementation
  /// (fakes, demo data) pages without extra work; [ApiCashEventService]
  /// overrides it to ask the backend for just that slice.
  Future<List<CashEvent>> fetchPageByShift(
    int shiftId, {
    int page = 0,
    int size = 20,
  }) async {
    final all = await fetchByShift(shiftId);
    final start = page * size;
    if (start >= all.length) return const [];
    return all.sublist(start, min(start + size, all.length));
  }

  Future<CashEvent> createForShift({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
  });

  /// Like [createForShift], plus a manager's one-time [approvalToken] for a cash-out above the store's limit. Implementations
  /// that cannot carry a token (fakes, demo data) simply ignore it.
  Future<CashEvent> createForShiftApproved({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
    String? approvalToken,
  }) =>
      createForShift(shiftId: shiftId, type: type, amount: amount, reason: reason);
}

/// Concrete implementation of CashEventService using API calls.
class ApiCashEventService extends CashEventService {
  ApiCashEventService(this._api);

  final ApiService _api;

  @override
  Future<List<CashEvent>> fetchByShift(int shiftId) async {
    final response = await _api.get<List<dynamic>>('/api/shifts/$shiftId/cash-events');
    return response.map((e) => CashEvent.fromJson(e)).toList();
  }

  @override
  Future<List<CashEvent>> fetchPageByShift(
    int shiftId, {
    int page = 0,
    int size = 20,
  }) async {
    // Same endpoint as above; with page/size the backend returns just that
    // slice (an older backend ignores them and returns everything).
    final response = await _api.get<List<dynamic>>(
      '/api/shifts/$shiftId/cash-events',
      queryParameters: {'page': page, 'size': size},
    );
    return response.map((e) => CashEvent.fromJson(e)).toList();
  }

  @override
  Future<CashEvent> createForShift({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
  }) =>
      createForShiftApproved(shiftId: shiftId, type: type, amount: amount, reason: reason);

  @override
  Future<CashEvent> createForShiftApproved({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
    String? approvalToken,
  }) async {
    final response = await _api.post<Map<String, dynamic>>(
      '/api/shifts/$shiftId/cash-events',
      data: {
        'type': _mapType(type),
        'amount': amount,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
        if (approvalToken != null) 'approvalToken': approvalToken,
      },
    );
    return CashEvent.fromJson(response);
  }

  String _mapType(CashEventType type) {
    switch (type) {
      case CashEventType.cashIn:
        return 'CASH_IN';
      case CashEventType.cashOut:
        return 'CASH_OUT';
      case CashEventType.openDrawer:
        return 'DRAWER_OPEN';
      case CashEventType.openShift:
        return 'SHIFT_OPEN';
      case CashEventType.closeShift:
        return 'SHIFT_CLOSE';
      case CashEventType.saleCash:
        return 'SALE_CASH';
      case CashEventType.refundCash:
        return 'REFUND_CASH';
    }
  }
}

/// Provider for CashEventService using ApiCashEventService.
final Provider<CashEventService> cashEventServiceProvider =
    Provider<CashEventService>((final ref) {
  return ApiCashEventService(ref.read(apiServiceProvider));
});
