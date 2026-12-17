import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/daily_close_model.dart';
import '../../../core/services/api_service.dart';

/// `GET /api/shifts/daily-close`: the store daily close of a business day (see [DailyClose]).
class DailyCloseService {
  DailyCloseService(this._api);

  final ApiService _api;

  /// [storeId] null = the server decides (the caller's own store; an all-stores caller gets every store and the total).
  Future<DailyClose> dailyClose(String date, {int? storeId}) async {
    final response = await _api.get<Map<String, dynamic>>(
      '/api/shifts/daily-close',
      queryParameters: {'date': date, if (storeId != null) 'storeId': storeId},
    );
    return DailyClose.fromJson(response);
  }
}

final dailyCloseServiceProvider = Provider<DailyCloseService>((ref) => DailyCloseService(ref.watch(apiServiceProvider)));
