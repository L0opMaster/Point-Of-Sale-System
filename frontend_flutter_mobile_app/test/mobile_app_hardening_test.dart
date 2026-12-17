import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_mobile_app/core/config/app_config.dart';
import 'package:frontend_flutter_mobile_app/core/models/permitted_store.dart';
import 'package:frontend_flutter_mobile_app/core/services/auth_token_store.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('PermittedStore parses storeType (RESTAURANT / CAFE / MINIMART) and features', () {
    final store = PermittedStore.fromJson({
      'id': 3,
      'name': 'Express Mart',
      'address': 'St 271',
      'storeType': 'minimart',
    });
    expect(store.id, 3);
    expect(store.name, 'Express Mart');
    expect(store.storeType, 'MINIMART');
    expect(store.effectiveFeatures.diningTables, isFalse);
    expect(store.effectiveFeatures.openTickets, isFalse);
    expect(store.effectiveFeatures.waitingNumber, isFalse);
    expect(store.effectiveFeatures.barcodeFirst, isTrue);
    expect(store.effectiveFeatures.allowsRoute('tables'), isFalse);
    expect(store.effectiveFeatures.allowsRoute('open-tickets'), isFalse);
    expect(store.effectiveFeatures.allowsRoute('receipts'), isTrue);
  });

  test('AuthTokenStore falls back cleanly in test environment and clears token', () async {
    await AuthTokenStore.write('jwt-123');
    expect(await AuthTokenStore.read(), 'jwt-123');

    await AuthTokenStore.clear();
    expect(await AuthTokenStore.read(), isNull);
  });

  test('AppConfig default baseUrl does not contain hardcoded private LAN IP', () {
    expect(AppConfig.baseUrl, isNot(contains('192.168.18.234')));
  });
}
