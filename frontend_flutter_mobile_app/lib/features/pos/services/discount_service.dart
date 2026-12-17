import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/api_service.dart';
import '../models/discount_models.dart';

abstract class DiscountService {
  Future<List<Discount>> listDiscounts();

  /// [request] shape matches the backend's DiscountDtos.DiscountRequest:
  /// nameEn, nameKm, discountType ('FIXED'|'PERCENT'), discountValue, active.
  Future<Discount> createDiscount(Map<String, dynamic> request);
  Future<Discount> updateDiscount(int id, Map<String, dynamic> request);
  Future<void> deleteDiscount(int id);
}

class ApiDiscountService extends DiscountService {
  ApiDiscountService(this._api);

  final ApiService _api;

  @override
  Future<List<Discount>> listDiscounts() async {
    final response = await _api.get<List<dynamic>>('/api/discounts');
    return response
        .cast<Map<String, dynamic>>()
        .map(Discount.fromJson)
        .toList();
  }

  @override
  Future<Discount> createDiscount(Map<String, dynamic> request) async {
    final response = await _api.post<Map<String, dynamic>>(
      '/api/discounts',
      data: request,
    );
    return Discount.fromJson(response);
  }

  @override
  Future<Discount> updateDiscount(int id, Map<String, dynamic> request) async {
    final response = await _api.put<Map<String, dynamic>>(
      '/api/discounts/$id',
      data: request,
    );
    return Discount.fromJson(response);
  }

  @override
  Future<void> deleteDiscount(int id) async {
    await _api.delete<void>('/api/discounts/$id');
  }
}

/// Provider for DiscountService using ApiDiscountService.
final Provider<DiscountService> discountServiceProvider =
    Provider<DiscountService>((final ref) {
      return ApiDiscountService(ref.read(apiServiceProvider));
    });

/// The discount catalog — small and rarely-changing, so a plain
/// FutureProvider (re-fetched per screen visit) is enough; no need for the
/// StateNotifier ceremony customer search uses for live query-as-you-type.
final discountsProvider = FutureProvider<List<Discount>>((ref) {
  return ref.watch(discountServiceProvider).listDiscounts();
});
