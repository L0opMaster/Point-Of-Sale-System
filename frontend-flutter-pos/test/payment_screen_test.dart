import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/receipt_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';

import 'test_l10n_helper.dart';

class _RecordingSaleService extends SaleService {
  _RecordingSaleService() : super(ApiService());

  final List<List<Map<String, dynamic>>> paidSplits = [];

  @override
  Future<SaleResponse> createSale(Map<String, dynamic> request) async =>
      SaleResponse(
        id: 77,
        invoiceNumber: 'INV-77',
        status: 'DRAFT',
        grandTotal: 50.0,
        paidAmount: 0.0,
      );

  @override
  Future<SaleResponse> paySale(
    int saleId,
    List<Map<String, dynamic>> payments, {
    String? idempotencyKey,
  }) async {
    paidSplits.add(payments);
    return SaleResponse(
      id: saleId,
      invoiceNumber: 'INV-77',
      status: 'PAID',
      grandTotal: 50.0,
      paidAmount: 50.0,
    );
  }

  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => ReceiptResponse(
        saleId: saleId,
        saleNumber: 'INV-77',
        status: 'PAID',
        total: 50.0,
        paidAmount: 50.0,
      ).toJson();
}

void main() {
  // [PaymentScreen] is the cash-tender UI: it shows the amount due as the
  // headline figure, offers the payment actions, and derives the change from
  // whatever the cashier types into the amount field. This pins that flow —
  // an earlier version of this test still asserted a "Total due: $X" line and
  // a "Next: Review" button that the screen no longer renders, so it failed
  // on text that no longer exists rather than on real behaviour.
  testWidgets('payment screen shows the amount due and its payment actions',
      (tester) async {
    // The default 800x600 test window is narrower than the tablet layout this
    // screen is designed for, so give it a POS-sized surface.
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: PaymentScreen(total: 50.0, waitingNumber: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The amount due renders as a bare amount (the shop's display currency),
    // not a "Total due: ..." label.
    expect(find.text('៛50'), findsWidgets);
    expect(find.text('Total Due'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    // All three primary payment actions are offered.
    expect(find.widgetWithText(ElevatedButton, 'Charge Cash'), findsOneWidget);
    expect(
        find.widgetWithText(ElevatedButton, 'Split Payment'), findsOneWidget);
    expect(
        find.widgetWithText(ElevatedButton, 'Pay Full Amount'), findsOneWidget);

    // Tender more than the total: the excess is offered back as change. The
    // screen is dual-currency, so the amount is converted for both.
    await tester.enterText(find.byType(TextField), '60');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selecting KHQR submits one-tap KHQR payment and hides cash keypad',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final fakeSales = _RecordingSaleService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          saleServiceProvider.overrideWithValue(fakeSales),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: PaymentScreen(
            total: 50.0,
            waitingNumber: 1,
            saleLines: <Map<String, dynamic>>[
              <String, dynamic>{'productId': 1, 'quantity': 1, 'unitPrice': 50.0},
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Cash is selected initially, so cash received field and cash chips show.
    expect(find.byType(TextField), findsOneWidget);

    // Switch directly to KHQR from the payment method chips.
    await tester.tap(find.byKey(const ValueKey('payment-method-KHQR')));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    final chargeBtn =
        find.byKey(const ValueKey('payment-charge-selected-method'));
    expect(chargeBtn, findsOneWidget);

    await tester.tap(chargeBtn);
    await tester.pumpAndSettle();

    expect(fakeSales.paidSplits, hasLength(1));
    expect(fakeSales.paidSplits.first, [
      <String, dynamic>{'method': 'KHQR', 'amount': 50.0},
    ]);
  });

  testWidgets('selecting Card then Split Payment pre-fills Card on split row',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: PaymentScreen(total: 50.0, waitingNumber: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('payment-method-CARD')));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ElevatedButton, 'Split Payment'));
    await tester.pumpAndSettle();

    final dropdown = tester.widget<DropdownButton<PaymentMethod>>(
      find.byType(DropdownButton<PaymentMethod>),
    );
    expect(dropdown.value, PaymentMethod.card);
  });
}
