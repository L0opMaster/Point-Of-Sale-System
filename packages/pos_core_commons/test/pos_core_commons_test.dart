import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _jwt(Map<String, Object?> payload) {
  String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${b64({'alg': 'none'})}.${b64(payload)}.sig';
}

void main() {
  group('isJwtExpired', () {
    final now = DateTime.utc(2026, 10, 29, 12);
    final inAnHour = now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    final anHourAgo = now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;

    test('a token whose exp is still ahead is usable', () => expect(isJwtExpired(_jwt({'exp': inAnHour}), now: now), isFalse));
    test('a token with a double exp claim is parsed safely', () => expect(isJwtExpired(_jwt({'exp': inAnHour.toDouble()}), now: now), isFalse));
    test('a token at exact expiry boundary is expired', () => expect(isJwtExpired(_jwt({'exp': now.millisecondsSinceEpoch ~/ 1000}), now: now), isTrue));
    test('a token past its exp is expired', () => expect(isJwtExpired(_jwt({'exp': anHourAgo}), now: now), isTrue));
    test('anything malformed fails safe (expired)', () {
      for (final bad in ['', 'a.b', 'a.b.c.d', 'x.${base64Url.encode(utf8.encode('not json'))}.y', 'x.${base64Url.encode(utf8.encode('[]'))}.y', _jwt({'exp': 'soon'}), _jwt({})]) {
        expect(isJwtExpired(bad, now: now), isTrue, reason: bad);
      }
    });
  });

  group('PermissionNames', () {
    test('matches with or without the PERM_ prefix, on either side', () {
      expect(PermissionNames.normalize('PERM_POS_REGISTER_VIEW'), 'POS_REGISTER_VIEW');
      expect(PermissionNames.normalize('POS_REGISTER_VIEW'), 'POS_REGISTER_VIEW');
      expect(PermissionNames.holds(['PERM_POS_REGISTER_VIEW'], 'POS_REGISTER_VIEW'), isTrue);
      expect(PermissionNames.holds(['VOID_SALE'], 'PERM_VOID_SALE'), isTrue);
      expect(PermissionNames.holds(['VOID_SALE'], 'POS_REFUND'), isFalse);
      expect(PermissionNames.holds(null, 'VOID_SALE'), isFalse);
      expect(PermissionNames.holds(const [], 'VOID_SALE'), isFalse);
      expect(PermissionNames.holdsAny(['VOID_SALE'], ['POS_REFUND', 'VOID_SALE']), isTrue);
      expect(PermissionNames.holdsAny(['PERM_DINING_KITCHEN_OPERATE'], [PermissionNames.diningKitchenOperate]), isTrue);
      expect(PermissionNames.holdsAny(null, ['VOID_SALE']), isFalse);
      expect(PermissionNames.holdsAny(['VOID_SALE'], const []), isFalse);
    });
  });

  group('TerminalIdStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('creates one id with the app prefix, persists it, and returns the same one after a restart', () async {
      final store = TerminalIdStore(prefix: 'WAITER-');
      final ids = await Future.wait([store.getOrCreate(), store.getOrCreate()]);
      expect(ids[0], ids[1], reason: 'concurrent first callers share one id');
      expect(ids[0], matches(RegExp(r'^WAITER-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      store.resetMemoryForTesting();
      expect(await store.getOrCreate(), ids[0]);
      expect((await SharedPreferences.getInstance()).getString('terminal_id'), ids[0]);
    });

    test('keeps an id saved by an earlier version of the app', () async {
      SharedPreferences.setMockInitialValues({'terminal_id': ' POS-legacy '});
      expect(await TerminalIdStore(prefix: 'POS-').getOrCreate(), 'POS-legacy');
    });

    test('regenerates when persisted value is whitespace-only and supports custom storageKey & uuidV4', () async {
      SharedPreferences.setMockInitialValues({'custom_tid': '   '});
      final id = await TerminalIdStore(prefix: 'KITCHEN-', storageKey: 'custom_tid').getOrCreate();
      expect(id, startsWith('KITCHEN-'));
      expect(TerminalIdStore.uuidV4(Random(1)), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    });
  });

  group('StoreScopeRules', () {
    const rules = StoreScopeRules(
      lists: {'/api/shifts', '/api/devices'},
      reports: {'/api/reports/sales-summary'},
      alsoCombinable: {'/api/devices'},
    );
    int? add(String path, {String method = 'GET', Map<String, dynamic> query = const {}, int? store = 4, bool all = false}) =>
        rules.storeIdToAdd(method: method, path: path, queryParameters: query, storeId: store, allStoresView: all);

    test('a GET of a store-scoped list or report carries the store', () {
      expect(add('/api/shifts'), 4);
      expect(add('/api/shifts', method: 'get'), 4);
      expect(add('/api/reports/sales-summary?from=x'), 4);
      expect(add('/api/shifts?parentStoreId=1'), 4, reason: 'unrelated query param does not suppress storeId');
      expect(add('/api/shifts', query: {'storeId': null}), 4, reason: 'null storeId does not suppress');
      expect(add('/api/devices', query: {'allStores': false}), 4, reason: 'allStores=false still scopes to store');
    });
    test('nothing is added to other paths, writes, or when no store is known', () {
      expect(add('/api/products/1'), isNull);
      expect(add('/api/shifts', method: 'POST'), isNull);
      expect(add('/api/shifts', store: null), isNull);
    });
    test('the caller\'s own choice wins: storeId, or an explicit allStores read', () {
      expect(add('/api/shifts', query: {'storeId': 2}), isNull);
      expect(add('/api/shifts?storeId=2'), isNull);
      expect(add('/api/devices', query: {'allStores': true}), isNull);
      expect(add('/api/devices?allStores=true'), isNull);
    });
    test('"All stores" leaves the store off the combinable reads only', () {
      expect(add('/api/reports/sales-summary', all: true), isNull);
      expect(add('/api/devices', all: true), isNull, reason: 'listed as also combinable');
      expect(add('/api/shifts', all: true), 4, reason: 'a list keeps the selected store');
      expect(rules.isCombinable('/api/expenses/summary'), isTrue);
      expect(rules.isCombinable('/api/finance/ap-summary'), isTrue);
      expect(rules.isCombinable('/api/shifts/z-report/history'), isTrue);
    });
  });

  test('the device secret header name and error codes match backend contracts', () {
    expect(DeviceSecretHeader.name, 'X-Device-Secret');
    expect(DeviceSecretHeader.notEnrolled, 'DEVICE_NOT_ENROLLED');
    expect(DeviceSecretHeader.secretInvalid, 'DEVICE_SECRET_INVALID');
  });
}
