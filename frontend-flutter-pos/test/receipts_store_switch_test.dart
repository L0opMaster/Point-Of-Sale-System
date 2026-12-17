// The Receipts list follows the store the app is working in.
//
// A device is bound to Sub 1. Its owner picks "Main Store" in the top-bar switcher: the list must show Main Store's receipts, not the
// open shift of this device's register (`GET /api/pos/sales/active-shift`, which the server resolves from the device binding and which
// takes no store). For another store the open shift is looked up (`GET /api/shifts?storeId=`) and its sales read by id
// (`GET /api/pos/sales?shiftId=`); no open shift is an empty list. A cashier has no switcher, so the Shift list stays exactly as it was.
// Moving the device to another register does the same as the switcher.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/receipts_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

SaleResponse _sale(int id, String number) =>
    SaleResponse(id: id, invoiceNumber: number, status: 'PAID', grandTotal: 10, paidAmount: 10, customerName: 'C$id');

/// Sub 1 (store 1) has one receipt in its open shift. Main Store (2) has an open shift (20) and a closed one (21); Sub 2 (3) has none.
class _SalesByStore extends SaleService {
  _SalesByStore() : super(ApiService());

  final List<String> calls = [];

  @override
  Future<List<SaleResponse>> getActiveShiftSales({String status = 'PAID', int? page, int? size}) async {
    calls.add('active-shift');
    return [_sale(1, 'SUB1-SHIFT')];
  }

  @override
  Future<List<SaleResponse>> listShiftSales(int shiftId, {String status = 'PAID'}) async {
    // what the store-scoped-reads interceptor would put on the request at this moment
    calls.add('listSales(store=${StoreScopedReads.currentStoreId},shift=$shiftId)');
    if (shiftId == 20) return [_sale(20, 'MAIN-SHIFT-0001'), _sale(22, 'MAIN-SHIFT-0002')];
    return [_sale(21, 'MAIN-CLOSED-SHIFT')];
  }

  @override
  Future<List<SaleResponse>> listSales({String? query, String? status, DateTime? dateFrom, DateTime? dateTo}) async {
    final store = StoreScopedReads.currentStoreId;
    calls.add('listSales(store=$store,shift=null)');
    return switch (store) {
      2 => [_sale(20, 'MAIN-ALL-0001'), _sale(21, 'MAIN-ALL-0002')],
      3 => [_sale(30, 'SUB2-ALL-0001')],
      _ => [_sale(10, 'SUB1-ALL-0001')],
    };
  }

  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => {};
}

Shift _shift(int id, String status) => Shift(id: id, status: status, startTime: DateTime(2026, 1, 1), openingFloat: 0);

class _ShiftsByStore extends ShiftService {
  _ShiftsByStore() : super(ApiService());

  final List<int?> asked = [];

  @override
  Future<List<Shift>> listShifts({int? storeId}) async {
    asked.add(storeId);
    return switch (storeId) {
      2 => [_shift(21, 'CLOSED'), _shift(20, 'OPEN')],
      _ => const [],
    };
  }

  @override
  Future<Shift?> getCurrentShift() async => null;
  @override
  Future<Shift> openShift(double openingCash) => throw UnimplementedError();
  @override
  Future<Shift> closeShift(int shiftId, double closingCash) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) => throw UnimplementedError();
  @override
  Future<List<Shift>> getShiftHistory() async => const [];
}

class _FakeDeviceService extends DeviceRegisterService {
  _FakeDeviceService() : super(ApiService());
  DeviceRegisterContext next = const DeviceRegisterContext(deviceKnown: true, deviceBound: true, registerId: 1, storeId: 1);

  @override
  Future<DeviceRegisterContext> fetchCurrent() async => next;
}

Future<ProviderContainer> _pump(WidgetTester tester, _SalesByStore sales, _FakeDeviceService device,
    {required bool canSwitch, _ShiftsByStore? shifts}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(ProviderScope(
    overrides: [
      saleServiceProvider.overrideWithValue(sales),
      shiftServiceProvider.overrideWithValue(shifts ?? _ShiftsByStore()),
      storeContextProvider.overrideWith((ref) => StoreContextNotifier(userId: 7, canSwitch: canSwitch)),
      deviceRegisterProvider.overrideWith((ref) => DeviceRegisterNotifier(device)),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: ReceiptsScreen(),
    ),
  ));
  final container = ProviderScope.containerOf(tester.element(find.byType(ReceiptsScreen)));
  // the device says it is bound to Sub 1 (store 1), before the screen first loads
  await container.read(deviceRegisterProvider.notifier).load();
  await tester.pumpAndSettle();
  return container;
}

Finder _segment(String label) => find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text(label)).first;

bool _shiftSegmentEnabled(WidgetTester tester) =>
    tester.widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>)).segments.first.enabled;

void main() {
  setUp(() {
    StoreScopedReads.reset();
  });
  tearDown(StoreScopedReads.reset);

  testWidgets('a cashier (no switcher): the Shift list is the register\'s shift and stays that way', (tester) async {
    final sales = _SalesByStore();
    await _pump(tester, sales, _FakeDeviceService(), canSwitch: false);

    expect(sales.calls, contains('active-shift'));
    expect(sales.calls.where((c) => c.startsWith('listSales')), isEmpty);
    expect(find.textContaining('SUB1-SHIFT'), findsOneWidget);
    expect(_shiftSegmentEnabled(tester), isTrue);
  });

  testWidgets('the owner switches to Main Store: its OPEN shift is looked up and read by id, never the device\'s register shift', (tester) async {
    final sales = _SalesByStore();
    final shifts = _ShiftsByStore();
    final container = await _pump(tester, sales, _FakeDeviceService(), canSwitch: true, shifts: shifts);
    expect(find.textContaining('SUB1-SHIFT'), findsOneWidget, reason: 'on the device\'s own store the Shift list is unchanged');

    // Sub 1 is the owner's store, then the owner picks Main Store (2)
    container.read(storeContextProvider.notifier).select(1);
    await tester.pumpAndSettle();
    sales.calls.clear();
    shifts.asked.clear();
    container.read(storeContextProvider.notifier).select(2);
    await tester.pumpAndSettle();

    expect(shifts.asked, [2], reason: 'the shifts of the NEW store are asked for');
    expect(sales.calls, ['listSales(store=2,shift=20)'], reason: 'only the open shift is read, by id; /active-shift is not called');
    expect(find.textContaining('MAIN-SHIFT-0001'), findsOneWidget);
    expect(find.textContaining('MAIN-SHIFT-0002'), findsOneWidget);
    expect(find.textContaining('MAIN-CLOSED-SHIFT'), findsNothing, reason: 'a closed shift is not "the shift"');
    expect(find.textContaining('SUB1-SHIFT'), findsNothing);
    expect(_shiftSegmentEnabled(tester), isTrue, reason: 'Shift mode still works for the other store');
  });

  testWidgets('a store with no open shift shows the empty state (not the device\'s shift)', (tester) async {
    final sales = _SalesByStore();
    final container = await _pump(tester, sales, _FakeDeviceService(), canSwitch: true);
    container.read(storeContextProvider.notifier).select(1);
    await tester.pumpAndSettle();
    sales.calls.clear();

    container.read(storeContextProvider.notifier).select(3);
    await tester.pumpAndSettle();

    expect(sales.calls, isEmpty, reason: 'no open shift: no sales are read at all');
    expect(find.textContaining('SUB1-SHIFT'), findsNothing);
    expect(find.byWidgetPredicate((w) => w is Icon && w.icon == Icons.receipt_long_outlined && w.size == 56), findsOneWidget,
        reason: 'the empty state');
  });

  testWidgets('"All" while another store is shown lists that store\'s receipts; switching back restores the device Shift list', (tester) async {
    final sales = _SalesByStore();
    final container = await _pump(tester, sales, _FakeDeviceService(), canSwitch: true);
    container.read(storeContextProvider.notifier).select(2);
    await tester.pumpAndSettle();
    expect(find.textContaining('MAIN-SHIFT-0001'), findsOneWidget);

    await tester.tap(_segment('All'));
    await tester.pumpAndSettle();
    expect(find.textContaining('MAIN-ALL-0001'), findsOneWidget);

    await tester.tap(_segment('Shift'));
    await tester.pumpAndSettle();
    expect(find.textContaining('MAIN-SHIFT-0001'), findsOneWidget, reason: 'back on Shift, still Main Store\'s open shift');

    sales.calls.clear();
    container.read(storeContextProvider.notifier).select(1);
    await tester.pumpAndSettle();

    expect(sales.calls, ['active-shift']);
    expect(find.textContaining('SUB1-SHIFT'), findsOneWidget);
  });

  testWidgets('the device moves to another store\'s register: the list follows without a restart', (tester) async {
    final sales = _SalesByStore();
    final device = _FakeDeviceService();
    final container = await _pump(tester, sales, device, canSwitch: false);
    expect(find.textContaining('SUB1-SHIFT'), findsOneWidget);

    sales.calls.clear();
    device.next = const DeviceRegisterContext(deviceKnown: true, deviceBound: true, registerId: 5, storeId: 3);
    await container.read(deviceRegisterProvider.notifier).refresh();
    await tester.pumpAndSettle();

    expect(container.read(activeStoreIdProvider), 3, reason: 'the active store follows the device binding');
    expect(sales.calls, isNotEmpty, reason: 'the screen read its list again');
  });
}
