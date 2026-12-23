// Regression coverage for the reported bug: paying a table's dining-session
// bill via DiningSessionTicketCard's "Pay Bill"/"Credit" (or the combined
// multi-table payment in open_ticket_page.dart) showed the correct total but
// an empty "Cart" panel on the Checkout screen. PaymentScreen's on-screen
// item list always read from the live `cartProvider` — which a session
// settlement never populates, since it's paying one or more existing Sales
// directly, not the local cart. PaymentScreen.sessionItems now lets the
// caller supply the bill's actual line items for display in that case.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/dining_session_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/print_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';

import 'test_l10n_helper.dart';

class _NoopRef implements Ref {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _RecordingPrintService extends PrintService {
  _RecordingPrintService() : super(ApiService(), _NoopRef());

  final List<ReceiptViewModel> printedReceipts = [];
  final List<String> jobNames = [];

  @override
  Future<PrintOutcome> printReceiptViewModel(
    BuildContext context,
    ReceiptViewModel receipt, {
    required String jobName,
    double scaleOffset = 0,
    bool openCashDrawer = false,
  }) async {
    printedReceipts.add(receipt);
    jobNames.add(jobName);
    return (success: true, errorMessage: null);
  }
}

class _SeededDiningSessionsNotifier extends DiningSessionsNotifier {
  _SeededDiningSessionsNotifier(List<DiningSession> sessions)
      : super(ApiDiningSessionService(ApiService())) {
    state = DiningSessionsState(sessions: sessions, loading: false);
  }
}

DiningSessionBillItem _item(String name, double qty, double lineTotal) =>
    DiningSessionBillItem(
      saleId: 1,
      quantity: qty,
      unitPrice: lineTotal / qty,
      lineTotal: lineTotal,
      productNameEn: name,
    );

Future<void> _pumpPaymentScreen(
  WidgetTester tester, {
  required double total,
  int? sessionId,
  List<int>? sessionIds,
  List<DiningSessionBillItem>? sessionItems,
  double? sessionSubtotal,
  PrintService? printService,
  List<DiningSession> openSessions = const [],
}) async {
  // This screen's two-column layout (Cart panel + payment panel side by
  // side) overflows the default small test surface — same fix
  // receipts_screen_filter_test.dart already uses for a similarly wide
  // screen.
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
        if (printService != null)
          printServiceProvider.overrideWithValue(printService),
        if (openSessions.isNotEmpty)
          diningSessionsProvider.overrideWith(
            (ref) => _SeededDiningSessionsNotifier(openSessions),
          ),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: PaymentScreen(
          total: total,
          sessionId: sessionId,
          sessionIds: sessionIds,
          sessionItems: sessionItems,
          sessionSubtotal: sessionSubtotal,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'a single-table session payment shows the bill\'s real items, not an '
      'empty cart', (tester) async {
    await _pumpPaymentScreen(
      tester,
      total: 6.00,
      sessionId: 50,
      sessionItems: [
        _item('Iced Coffee', 1, 3.50),
        _item('Milk Tea', 1, 2.50),
      ],
    );

    expect(find.text('Cart is empty'), findsNothing);
    expect(find.textContaining('Cart (2)'), findsOneWidget);
    expect(find.text('Iced Coffee'), findsOneWidget);
    expect(find.text('Milk Tea'), findsOneWidget);
  });

  testWidgets(
      'a combined multi-table payment shows every selected table\'s items',
      (tester) async {
    await _pumpPaymentScreen(
      tester,
      total: 10.00,
      sessionIds: [50, 51],
      sessionItems: [
        _item('Iced Coffee', 1, 3.50),
        _item('Fried Rice', 1, 6.50),
      ],
    );

    expect(find.text('Cart is empty'), findsNothing);
    expect(find.textContaining('Cart (2)'), findsOneWidget);
    expect(find.text('Iced Coffee'), findsOneWidget);
    expect(find.text('Fried Rice'), findsOneWidget);
  });

  testWidgets(
      'a normal (non-session) payment with no sessionItems still falls back '
      'to the live cart, unchanged', (tester) async {
    await _pumpPaymentScreen(tester, total: 0);

    // No table/session, no items ever added to the real cart — this must
    // still resolve to the ordinary empty-cart state, not crash or
    // misbehave now that sessionItems exists.
    expect(find.text('Cart is empty'), findsOneWidget);
    expect(find.textContaining('Cart (0)'), findsOneWidget);
  });

  testWidgets(
      'combined multi-table payment shows Print Bill button and prints an unpaid combined bill',
      (tester) async {
    final printSpy = _RecordingPrintService();
    final t1Item = _item('Iced Coffee', 1, 3.50);
    final t2Item = _item('Fried Rice', 1, 6.50);
    final sessions = [
      DiningSession(
        id: 50,
        tableId: 1,
        tableNumber: 'T01',
        status: 'OPEN',
        openedAt: '2026-12-23T08:00:00Z',
        orders: const [],
        openBill: DiningSessionOpenBill(
          items: [t1Item],
          tickets: const [],
          subtotal: 3.50,
          taxAmount: 0,
          grandTotal: 3.50,
          paidAmount: 0,
          balanceDue: 3.50,
        ),
      ),
      DiningSession(
        id: 51,
        tableId: 2,
        tableNumber: 'T02',
        status: 'OPEN',
        openedAt: '2026-12-23T08:00:00Z',
        orders: const [],
        openBill: DiningSessionOpenBill(
          items: [t2Item],
          tickets: const [],
          subtotal: 6.50,
          taxAmount: 0,
          grandTotal: 6.50,
          paidAmount: 0,
          balanceDue: 6.50,
        ),
      ),
    ];

    await _pumpPaymentScreen(
      tester,
      total: 10.00,
      sessionIds: [50, 51],
      sessionItems: [t1Item, t2Item],
      sessionSubtotal: 10.00,
      printService: printSpy,
      openSessions: sessions,
    );

    final printBtn = find.byKey(const ValueKey('payment-print-bill'));
    expect(printBtn, findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Print Bill'), findsOneWidget);

    await tester.ensureVisible(printBtn);
    await tester.tap(printBtn);
    await tester.pumpAndSettle();

    expect(printSpy.jobNames, ['combined_bill_50_51']);
    expect(printSpy.printedReceipts, hasLength(1));
    final receipt = printSpy.printedReceipts.single;
    expect(receipt.isBill, isTrue);
    expect(receipt.paidAmount, 0);
    expect(receipt.total, 10.00);
    expect(receipt.combinedTableNumbers, ['T01', 'T02']);
    expect(receipt.lines.map((l) => l.name).toList(),
        ['Iced Coffee', 'Fried Rice']);
  });
}
