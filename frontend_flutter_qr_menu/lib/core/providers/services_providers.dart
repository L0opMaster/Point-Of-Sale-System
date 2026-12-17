import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_service.dart';
import '../services/qr_menu_api.dart';

final apiServiceProvider = Provider<ApiService>((ref) => ApiService());

final qrMenuApiProvider = Provider<QrMenuApi>(
  (ref) => QrMenuApi(ref.watch(apiServiceProvider)),
);
