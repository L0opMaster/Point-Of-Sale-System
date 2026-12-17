import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/daily_purchase_models.dart';

/// Day-to-day purchases with no supplier — `/api/daily-purchases`.
class DailyPurchaseService {
  final ApiService _api;

  DailyPurchaseService(this._api);

  Future<List<DailyPurchase>> list({
    required String from,
    required String to,
  }) async {
    final resp = await _api.get<List<dynamic>>(
      '/api/daily-purchases',
      queryParameters: {'from': from, 'to': to},
    );
    return resp
        .cast<Map<String, dynamic>>()
        .map(DailyPurchase.fromJson)
        .toList();
  }

  Future<DailyPurchaseSummary> summary({
    required String from,
    required String to,
  }) async {
    final resp = await _api.get<Map<String, dynamic>>(
      '/api/daily-purchases/summary',
      queryParameters: {'from': from, 'to': to},
    );
    return DailyPurchaseSummary.fromJson(resp);
  }

  Future<DailyPurchase> create(DailyPurchase purchase) async {
    final resp = await _api.post<Map<String, dynamic>>(
      '/api/daily-purchases',
      data: purchase.toJson(),
    );
    return DailyPurchase.fromJson(resp);
  }

  Future<DailyPurchase> update(DailyPurchase purchase) async {
    final resp = await _api.put<Map<String, dynamic>>(
      '/api/daily-purchases/${purchase.id}',
      data: purchase.toJson(),
    );
    return DailyPurchase.fromJson(resp);
  }

  Future<void> delete(int id) async {
    await _api.delete('/api/daily-purchases/$id');
  }
}

final dailyPurchaseServiceProvider = Provider<DailyPurchaseService>((ref) {
  return DailyPurchaseService(ref.watch(apiServiceProvider));
});
