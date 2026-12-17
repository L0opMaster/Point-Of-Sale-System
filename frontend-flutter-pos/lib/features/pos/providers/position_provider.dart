import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/position_model.dart';
import '../services/position_service.dart';

/// The position pick list for the employee form. Invalidate it after adding one.
final FutureProvider<List<Position>> positionsProvider =
    FutureProvider<List<Position>>((final Ref ref) => ref.watch(positionServiceProvider).listPositions());
