import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/managed_device.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_management_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/core/services/terminal_id_service.dart';
import 'package:frontend_flutter_pos/core/widgets/store_filter_dropdown.dart';
import 'package:frontend_flutter_pos/features/pos/screens/device_management_screen.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings -> Devices: lists the devices with their terminal id, status and store, renames one, terminates one after a confirmation,
/// shows the server's refusal, and offers a role only what it may try.
class _FakeDevices extends DeviceManagementService {
  _FakeDevices(this.devices) : super(ApiService());

  List<ManagedDevice> devices;
  final List<String> calls = [];
  Object? failNextWith;
  bool failList = false;

  void _maybeFail() {
    final f = failNextWith;
    if (f != null) {
      failNextWith = null;
      throw f;
    }
  }

  @override
  Future<List<ManagedDevice>> list({bool allStores = false}) async {
    calls.add(allStores ? 'list all' : 'list');
    if (failList) throw ApiException('down');
    return List.of(devices);
  }

  @override
  Future<ManagedDevice> rename(int deviceId, String name) async {
    calls.add('rename $deviceId $name');
    _maybeFail();
    final i = devices.indexWhere((d) => d.deviceId == deviceId);
    devices[i] = _copy(devices[i], name: name);
    return devices[i];
  }

  @override
  Future<ManagedDevice> reinstate(int deviceId) async {
    calls.add('reinstate $deviceId');
    _maybeFail();
    final i = devices.indexWhere((d) => d.deviceId == deviceId);
    devices[i] = _copy(devices[i], active: true);
    return devices[i];
  }

  @override
  Future<ManagedDevice> terminate(int deviceId) async {
    calls.add('terminate $deviceId');
    _maybeFail();
    final i = devices.indexWhere((d) => d.deviceId == deviceId);
    devices[i] = _copy(devices[i], active: false);
    return devices[i];
  }

  @override
  Future<ManagedDevice> create({
    required String name,
    String? terminalId,
    int? storeId,
    int? registerId,
  }) async {
    calls.add('create $name');
    _maybeFail();
    final created = ManagedDevice(
      deviceId: 99,
      terminalId: terminalId ?? 'POS-NEW',
      name: name,
      storeId: storeId,
    );
    devices.add(created);
    return created;
  }

  @override
  Future<void> delete(int deviceId) async {
    calls.add('delete $deviceId');
    _maybeFail();
    devices.removeWhere((d) => d.deviceId == deviceId);
  }
}

ManagedDevice _copy(ManagedDevice d, {String? name, bool? active}) => ManagedDevice(
      deviceId: d.deviceId,
      terminalId: d.terminalId,
      name: name ?? d.name,
      active: active ?? d.active,
      inUse: d.inUse,
      lastUserName: d.lastUserName,
      registerCode: d.registerCode,
      storeId: d.storeId,
      storeName: d.storeName,
    );

List<ManagedDevice> _devices() => [
      const ManagedDevice(
        deviceId: 1,
        terminalId: 'POS-front',
        name: 'Front counter',
        inUse: true,
        lastUserName: 'Sok',
        registerCode: 'REG1',
        storeId: 1,
        storeName: 'Riverside',
      ),
      const ManagedDevice(deviceId: 2, terminalId: 'WAITER-abc', name: 'Terrace phone'),
      const ManagedDevice(deviceId: 3, terminalId: 'KITCHEN-xyz', name: 'Old screen', active: false),
      const ManagedDevice(deviceId: 5, terminalId: 'WAITER-assigned', name: 'Bar phone', storeId: 2, storeName: 'Airport'),
      const ManagedDevice(deviceId: 4, terminalId: 'POS-me', name: 'This tablet', storeId: 1, storeName: 'Riverside', registerCode: 'REG2'),
    ];

User _user(List<String> permissions) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: permissions);

const _view = ['SHIFTS_REGISTERS_VIEW'];
const _manager = ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'DEVICE_TERMINATE'];
const _owner = ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'DEVICE_TERMINATE', 'DEVICE_TERMINATE_ALL'];

Finder _k(String key) => find.byKey(ValueKey(key));

/// [allStores]: the server's all-stores flag (top management): the store filter and each card's store line.
Future<void> _pump(WidgetTester tester, _FakeDevices fake, User user, {bool allStores = false}) async {
  tester.view.physicalSize = const Size(900, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      deviceManagementServiceProvider.overrideWithValue(fake),
      currentUserProvider.overrideWithValue(user),
      storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const DeviceManagementScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

AppLocalizations _l10n(WidgetTester tester) => AppLocalizations.of(tester.element(find.byType(Scaffold).first));

RequestOptions _get(String path) => RequestOptions(path: path, method: 'GET', queryParameters: <String, dynamic>{});

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'terminal_id': 'POS-me'});
    TerminalIdService.resetMemoryForTesting();
  });

  testWidgets('lists each device with its name, terminal id, status and store', (tester) async {
    await _pump(tester, _FakeDevices(_devices()), _user(_view), allStores: true);
    final l10n = _l10n(tester);

    expect(find.text('Front counter'), findsOneWidget);
    expect(find.text(l10n.deviceMgmtTerminalId('POS-front')), findsOneWidget);
    expect(find.text(l10n.deviceMgmtStore('Riverside')), findsNWidgets(2));
    // a waiter phone is bound to no register, so to no store
    expect(find.descendant(of: _k('device-2'), matching: find.text(l10n.deviceMgmtNoStore)), findsOneWidget);

    expect(find.descendant(of: _k('device-status-1'), matching: find.text(l10n.deviceMgmtStatusActive)), findsOneWidget);
    expect(find.descendant(of: _k('device-status-3'), matching: find.text(l10n.deviceMgmtStatusTerminated)), findsOneWidget);
    expect(_k('device-in-use-1'), findsOneWidget);
    expect(_k('device-in-use-2'), findsNothing);
    expect(_k('device-this-4'), findsOneWidget);
  });

  testWidgets('someone who only views the list is offered neither rename nor terminate', (tester) async {
    await _pump(tester, _FakeDevices(_devices()), _user(_view));
    expect(_k('device-rename-1'), findsNothing);
    expect(_k('device-terminate-1'), findsNothing);
  });

  testWidgets('no access to the list shows a notice and loads nothing', (tester) async {
    final fake = _FakeDevices(_devices());
    await _pump(tester, fake, _user(const []));
    expect(_k('devices-not-allowed'), findsOneWidget);
    expect(fake.calls, isEmpty, reason: 'the server would refuse the list; do not ask');
    expect(_k('device-1'), findsNothing);
  });

  testWidgets('terminate asks first: cancelling calls nothing, confirming terminates and reloads the list', (tester) async {
    final fake = _FakeDevices(_devices());
    await _pump(tester, fake, _user(_manager));
    final l10n = _l10n(tester);

    await tester.tap(_k('device-terminate-2'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.deviceMgmtTerminateTitle('Terrace phone')), findsOneWidget);
    await tester.tap(find.text(l10n.commonCancel));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c.startsWith('terminate')), isEmpty);

    await tester.tap(_k('device-terminate-2'));
    await tester.pumpAndSettle();
    await tester.tap(_k('device-terminate-confirm'));
    await tester.pumpAndSettle();

    expect(fake.calls.where((c) => c.startsWith('terminate')).toList(), ['terminate 2']);
    expect(find.descendant(of: _k('device-status-2'), matching: find.text(l10n.deviceMgmtStatusTerminated)), findsOneWidget);
    expect(_k('device-terminate-2'), findsNothing, reason: 'a terminated device cannot be terminated again');
    expect(find.text(l10n.deviceMgmtTerminated), findsOneWidget);
  });

  testWidgets('a terminated device and the device you are on have no terminate button', (tester) async {
    await _pump(tester, _FakeDevices(_devices()), _user(_manager));
    expect(_k('device-terminate-3'), findsNothing); // already terminated
    expect(_k('device-terminate-4'), findsNothing); // this tablet
    expect(_k('device-terminate-1'), findsOneWidget);
  });

  testWidgets('renaming sends the new name; an empty name is not sent', (tester) async {
    final fake = _FakeDevices(_devices());
    await _pump(tester, fake, _user(_manager));
    final l10n = _l10n(tester);

    await tester.tap(_k('device-rename-1'));
    await tester.pumpAndSettle();
    await tester.enterText(_k('device-name-field'), '   ');
    await tester.tap(_k('device-name-save'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.deviceMgmtNameRequired), findsOneWidget);
    expect(fake.calls.where((c) => c.startsWith('rename')), isEmpty);

    await tester.enterText(_k('device-name-field'), 'Main till');
    await tester.tap(_k('device-name-save'));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c.startsWith('rename')).toList(), ['rename 1 Main till']);
    expect(find.text('Main till'), findsOneWidget);
    expect(find.text(l10n.deviceMgmtRenamed), findsOneWidget);
  });

  testWidgets("the server's refusal (403) is shown and changes nothing", (tester) async {
    final fake = _FakeDevices(_devices())..failNextWith = ApiException('forbidden', statusCode: 403);
    await _pump(tester, fake, _user(_manager));
    final l10n = _l10n(tester);

    await tester.tap(_k('device-terminate-1'));
    await tester.pumpAndSettle();
    await tester.tap(_k('device-terminate-confirm'));
    await tester.pumpAndSettle();

    expect(find.text(l10n.deviceMgmtForbidden), findsOneWidget);
    expect(find.descendant(of: _k('device-status-1'), matching: find.text(l10n.deviceMgmtStatusActive)), findsOneWidget);
  });

  testWidgets('a list that cannot be loaded offers a retry', (tester) async {
    final fake = _FakeDevices(_devices())..failList = true;
    await _pump(tester, fake, _user(_view));
    expect(_k('devices-load-failed'), findsOneWidget);

    fake.failList = false;
    await tester.tap(find.text(_l10n(tester).commonRetry));
    await tester.pumpAndSettle();
    expect(_k('device-1'), findsOneWidget);
  });

  testWidgets('top management reinstates a terminated device after a confirmation; nobody else is offered it', (tester) async {
    final fake = _FakeDevices(_devices());
    await _pump(tester, fake, _user(_owner));
    final l10n = _l10n(tester);
    expect(_k('device-reinstate-1'), findsNothing, reason: 'only a terminated device');

    await tester.tap(_k('device-reinstate-3'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.deviceMgmtReinstateTitle('Old screen')), findsOneWidget);
    await tester.tap(find.text(l10n.commonCancel));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c.startsWith('reinstate')), isEmpty);

    await tester.tap(_k('device-reinstate-3'));
    await tester.pumpAndSettle();
    await tester.tap(_k('device-reinstate-confirm'));
    await tester.pumpAndSettle();

    expect(fake.calls.where((c) => c.startsWith('reinstate')).toList(), ['reinstate 3']);
    expect(find.descendant(of: _k('device-status-3'), matching: find.text(l10n.deviceMgmtStatusActive)), findsOneWidget);
    expect(_k('device-reinstate-3'), findsNothing);
    expect(find.text(l10n.deviceMgmtReinstated), findsOneWidget);
  });

  testWidgets('a branch manager (terminate, but not terminate-all) is not offered Reinstate', (tester) async {
    await _pump(tester, _FakeDevices(_devices()), _user(_manager));
    expect(_k('device-terminate-1'), findsOneWidget);
    expect(_k('device-reinstate-3'), findsNothing);
  });

  testWidgets('terminating a device whose register has an open shift says the shift stays open; otherwise it does not', (tester) async {
    await _pump(tester, _FakeDevices(_devices()), _user(_manager));
    final l10n = _l10n(tester);

    await tester.tap(_k('device-terminate-1')); // in use
    await tester.pumpAndSettle();
    expect(find.textContaining(l10n.deviceMgmtTerminateShiftNote), findsOneWidget);
    await tester.tap(find.text(l10n.commonCancel));
    await tester.pumpAndSettle();

    await tester.tap(_k('device-terminate-2')); // not in use
    await tester.pumpAndSettle();
    expect(find.textContaining(l10n.deviceMgmtTerminateShiftNote), findsNothing);
  });

  testWidgets('a phone that belongs to a store through an assignment shows that store', (tester) async {
    await _pump(tester, _FakeDevices(_devices()), _user(_view), allStores: true);
    final l10n = _l10n(tester);
    expect(find.descendant(of: _k('device-5'), matching: find.text(l10n.deviceMgmtStore('Airport'))), findsOneWidget);
  });

  test('the model reads the device\'s own store, and falls back to its register\'s', () {
    final assigned = ManagedDevice.fromJson({'deviceId': 9, 'terminalId': 'WAITER-q', 'storeId': 3, 'storeName': 'Airport'});
    expect([assigned.storeId, assigned.storeName, assigned.hasStore], [3, 'Airport', true]);
    final viaRegister = ManagedDevice.fromJson({
      'deviceId': 9,
      'terminalId': 'POS-q',
      'register': {'code': 'R1', 'storeId': 4, 'storeName': 'Riverside'},
    });
    expect([viaRegister.storeId, viaRegister.storeName], [4, 'Riverside']);
    expect(ManagedDevice.fromJson({'deviceId': 9, 'terminalId': 'X'}).hasStore, isFalse);
  });

  group('the store the list follows', () {
    tearDown(StoreScopedReads.reset);

    test('GET /api/devices carries the active store; "All stores" lists every device', () {
      StoreScopedReads.deviceStoreId = 4;
      StoreScopedReads.switcherStoreId = 2;
      final one = _get('/api/devices');
      StoreScopedReads.addTo(one);
      expect(one.queryParameters['storeId'], 2);

      StoreScopedReads.allStoresView = true; // top management on "All stores": unbound phones and screens appear too
      final all = _get('/api/devices');
      StoreScopedReads.addTo(all);
      expect(all.queryParameters.containsKey('storeId'), isFalse);

      // the lookup of THIS device's own register is not a store-scoped list
      final current = _get('/api/devices/current');
      StoreScopedReads.addTo(current);
      expect(current.queryParameters.containsKey('storeId'), isFalse);
    });
  });

  testWidgets('an enrolled device (it holds a device secret) is marked Enrolled; the model reads the flag', (tester) async {
    expect(ManagedDevice.fromJson({'deviceId': 9, 'terminalId': 'POS-q', 'enrolled': true}).enrolled, isTrue);
    expect(ManagedDevice.fromJson({'deviceId': 9, 'terminalId': 'POS-q'}).enrolled, isFalse);
    await _pump(tester, _FakeDevices([
      const ManagedDevice(deviceId: 7, terminalId: 'POS-secured', name: 'Secured', enrolled: true),
      const ManagedDevice(deviceId: 8, terminalId: 'POS-open', name: 'Open'),
    ]), _user(_view));
    expect(_k('device-enrolled-7'), findsOneWidget);
    expect(_k('device-enrolled-8'), findsNothing);
  });

  group('top management: store filter and store line; a branch manager gets neither', () {
    Future<void> pickStore(WidgetTester tester, String label) async {
      await tester.tap(_k('store-filter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    testWidgets('top management reads every store at once and narrows with the filter (stores offered from the list itself)', (tester) async {
      final fake = _FakeDevices(_devices());
      await _pump(tester, fake, _user(_owner), allStores: true);
      expect(fake.calls, ['list all'], reason: 'no store is sent: every device, the unbound ones included');
      expect(_k('store-filter'), findsOneWidget);
      expect([for (final id in [1, 2, 3, 4, 5]) _k('device-$id').evaluate().isNotEmpty], everyElement(isTrue));

      await pickStore(tester, 'Airport');
      expect(_k('device-5'), findsOneWidget);
      for (final id in [1, 2, 3, 4]) {
        expect(_k('device-$id'), findsNothing, reason: 'device $id is not in Airport');
      }

      await pickStore(tester, 'No store');
      expect([for (final id in [1, 2, 3, 4, 5]) if (_k('device-$id').evaluate().isNotEmpty) id], [2, 3]);

      await pickStore(tester, 'All stores');
      expect([for (final id in [1, 2, 3, 4, 5]) _k('device-$id').evaluate().isNotEmpty], everyElement(isTrue));
    });

    testWidgets('a branch manager: no store filter and no store line (their list is their own store), read with their store', (tester) async {
      final fake = _FakeDevices(_devices());
      await _pump(tester, fake, _user(_manager));
      expect(fake.calls, ['list']);
      expect(_k('store-filter'), findsNothing);
      expect(_k('device-1'), findsOneWidget);
      expect(_k('device-store-1'), findsNothing);
      expect(_k('device-store-2'), findsNothing);
    });

    testWidgets('single-store top management: no store filter and no store line, still reads allStores for unbound devices',
        (tester) async {
      final fake = _FakeDevices([_devices().first, _devices()[1]]);
      await _pump(
        tester,
        fake,
        _user(_owner),
        allStores: true,
      );
      expect(fake.calls, ['list all']);
      expect(_k('store-filter'), findsNothing);
      expect(_k('device-1'), findsOneWidget);
      expect(_k('device-2'), findsOneWidget);
      expect(_k('device-store-1'), findsNothing);
      expect(_k('device-store-2'), findsNothing);
    });

    test('StoreFilter.matches: a store, "No store", and every store', () {
      expect(StoreFilter.matches(null, const []), isTrue);
      expect(StoreFilter.matches(2, const [2]), isTrue);
      expect(StoreFilter.matches(2, const [1]), isFalse);
      expect(StoreFilter.matches(StoreFilter.noStore, const []), isTrue);
      expect(StoreFilter.matches(StoreFilter.noStore, const [1]), isFalse);
      expect(StoreFilter.matches(2, const [], everyStore: true), isTrue, reason: 'an all-stores account works in every store');
      expect(StoreFilter.matches(StoreFilter.noStore, const [], everyStore: true), isFalse);
    });
  });

  testWidgets('manager can delete an idle device after confirmation', (tester) async {
    final fake = _FakeDevices(_devices());
    await _pump(tester, fake, _user(_manager));

    await tester.tap(_k('device-delete-2'));
    await tester.pumpAndSettle();
    await tester.tap(_k('device-delete-confirm'));
    await tester.pumpAndSettle();

    expect(fake.calls, contains('delete 2'));
    expect(_k('device-2'), findsNothing);
  });
}
