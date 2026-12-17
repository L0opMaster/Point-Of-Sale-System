import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/active_table_session.dart';

/// Read-only access to a table's active dining session — `GET
/// /api/pos/dining-sessions/active?tableId=X` (see
/// `DiningSessionController`/`DiningSessionService` on the backend). This
/// app only ever reads this to warn a waiter their order will join an
/// already-open ticket (see `table_selection_screen.dart`); it never opens,
/// closes, or pays a session — that stays exclusively a POS action.
class DiningSessionService {
  DiningSessionService(this._apiService);
  final ApiService _apiService;

  /// [tableId]'s currently OPEN session, or null if it has none right now
  /// (the backend writes no body for that case).
  Future<ActiveTableSession?> getActive(int tableId) async {
    return _apiService.get<ActiveTableSession?>(
      '/api/pos/dining-sessions/active',
      queryParameters: {'tableId': tableId},
      fromJson: (data) {
        if (data == null) return null;
        if (data is String && data.isEmpty) return null;
        return ActiveTableSession.fromJson(data as Map<String, dynamic>);
      },
    );
  }
}

final Provider<DiningSessionService> diningSessionServiceProvider =
    Provider<DiningSessionService>(
      (final Ref ref) => DiningSessionService(ref.watch(apiServiceProvider)),
    );
