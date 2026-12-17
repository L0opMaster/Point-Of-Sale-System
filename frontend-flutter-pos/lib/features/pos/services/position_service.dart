import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/position_model.dart';

abstract class PositionService {
  /// The active positions, A-Z (`GET /api/positions`).
  Future<List<Position>> listPositions();

  /// Adds a position (`POST /api/positions`; needs settings or user management). A title that already exists is refused.
  Future<Position> createPosition(PositionRequest request);
}

class ApiPositionService extends PositionService {
  ApiPositionService(this._api);

  final ApiService _api;

  @override
  Future<List<Position>> listPositions() async {
    final response = await _api.get<List<dynamic>>('/api/positions');
    return response.cast<Map<String, dynamic>>().map(Position.fromJson).toList();
  }

  @override
  Future<Position> createPosition(PositionRequest request) async {
    final response = await _api.post<Map<String, dynamic>>('/api/positions', data: request.toJson());
    return Position.fromJson(response);
  }
}

final Provider<PositionService> positionServiceProvider =
    Provider<PositionService>((final Ref ref) => ApiPositionService(ref.read(apiServiceProvider)));
