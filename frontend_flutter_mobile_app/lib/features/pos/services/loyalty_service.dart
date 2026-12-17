import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/api_service.dart';
import '../models/loyalty_models.dart';

/// Points-history rows per request. The customer detail screen and the
/// points history screen must agree on it: a page that comes back exactly
/// this long is how they know there may be more.
const int kPointsHistoryPageSize = 15;

abstract class LoyaltyService {
  Future<List<Reward>> listRewards();
  Future<List<PointsTransaction>> getPointsHistory(int customerId);

  /// One newest-first page of the customer's points ledger. A page shorter
  /// than [size] is the last one.
  ///
  /// The default slices [getPointsHistory]'s full list, so any
  /// implementation (fakes, demo data) pages without extra work;
  /// [ApiLoyaltyService] overrides it to ask the backend for just that
  /// slice.
  Future<List<PointsTransaction>> getPointsHistoryPage(
    int customerId, {
    int page = 0,
    int size = kPointsHistoryPageSize,
  }) async {
    final all = await getPointsHistory(customerId);
    final start = page * size;
    if (start >= all.length) return const [];
    return all.sublist(start, min(start + size, all.length));
  }

  /// [request] shape matches the backend's LoyaltyDtos.RewardRequest:
  /// nameEn, nameKm, pointsCost, discountType ('FIXED'|'PERCENT'),
  /// discountValue, active.
  Future<Reward> createReward(Map<String, dynamic> request);
  Future<Reward> updateReward(int id, Map<String, dynamic> request);
}

class ApiLoyaltyService extends LoyaltyService {
  ApiLoyaltyService(this._api);

  final ApiService _api;

  @override
  Future<List<Reward>> listRewards() async {
    final response = await _api.get<List<dynamic>>('/api/loyalty/rewards');
    return response.cast<Map<String, dynamic>>().map(Reward.fromJson).toList();
  }

  @override
  Future<List<PointsTransaction>> getPointsHistory(int customerId) async {
    final response = await _api.get<Map<String, dynamic>>(
      '/api/loyalty/customers/$customerId/points',
    );
    final history = response['history'] as List<dynamic>? ?? [];
    return history
        .cast<Map<String, dynamic>>()
        .map(PointsTransaction.fromJson)
        .toList();
  }

  @override
  Future<List<PointsTransaction>> getPointsHistoryPage(
    int customerId, {
    int page = 0,
    int size = kPointsHistoryPageSize,
  }) async {
    // Same endpoint as above; with page/size the backend slices `history`
    // (newest first) and still reports the full balance. An older backend
    // ignores them and sends everything.
    final response = await _api.get<Map<String, dynamic>>(
      '/api/loyalty/customers/$customerId/points',
      queryParameters: {'page': page, 'size': size},
    );
    final history = response['history'] as List<dynamic>? ?? [];
    return history
        .cast<Map<String, dynamic>>()
        .map(PointsTransaction.fromJson)
        .toList();
  }

  @override
  Future<Reward> createReward(Map<String, dynamic> request) async {
    final response = await _api.post<Map<String, dynamic>>(
      '/api/loyalty/rewards',
      data: request,
    );
    return Reward.fromJson(response);
  }

  @override
  Future<Reward> updateReward(int id, Map<String, dynamic> request) async {
    final response = await _api.put<Map<String, dynamic>>(
      '/api/loyalty/rewards/$id',
      data: request,
    );
    return Reward.fromJson(response);
  }
}

/// Provider for LoyaltyService using ApiLoyaltyService.
final Provider<LoyaltyService> loyaltyServiceProvider =
    Provider<LoyaltyService>((final ref) {
      return ApiLoyaltyService(ref.read(apiServiceProvider));
    });

/// The active reward catalog — small and rarely-changing, so a plain
/// FutureProvider (re-fetched per screen visit) is enough; no need for the
/// StateNotifier ceremony customer search uses for live query-as-you-type.
final rewardsProvider = FutureProvider<List<Reward>>((ref) {
  return ref.watch(loyaltyServiceProvider).listRewards();
});
