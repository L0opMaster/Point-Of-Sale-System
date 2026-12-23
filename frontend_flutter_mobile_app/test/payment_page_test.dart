import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/payment_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/print_actions.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records what the page sends instead of calling the backend.
class _FakeSaleService extends SaleService {
  _FakeSaleService(this.serverTotal) : super(apiService);

  final double serverTotal;
  Map<String, dynamic>? createdRequest;
  List<Map<String, dynamic>>? paidWith;

  @override
  Future<SaleResponse> createSale(Map<String, dynamic> request) async {
    createdRequest = request;
    return SaleResponse(
      id: 11,
      invoiceNumber: 'INV-11',
      status: 'OPEN',
      grandTotal: serverTotal,
      paidAmount: 0,
    );
  }

  @override
  Future<SaleResponse> paySale(
    int saleId,
    List<Map<String, dynamic>> payments, {
    String? idempotencyKey,
  }) async {
    paidWith = payments;
    return SaleResponse(
      id: saleId,
      invoiceNumber: 'INV-11',
      status: 'PAID',
      grandTotal: serverTotal,
      paidAmount: (payments.first['amount'] as num).toDouble(),
    );
  }
}

ProviderContainer _container(_FakeSaleService sales) {
  SharedPreferences.setMockInitialValues({});
  return ProviderContainer(
    overrides: [
      cartServiceProvider.overrideWithValue(LocalCartService()),
      saleServiceProvider.overrideWithValue(sales),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      tenderCurrenciesProvider.overrideWith(
        (ref) async => const {
          'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
        },
      ),
    ],
  );
}

Widget _app(ProviderContainer c) => UncontrolledProviderScope(
  container: c,
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const PaymentPage(
      total: 5,
      saleLines: [
        {'productId': 1, 'quantity': 2, 'unitPrice': 2.5},
      ],
      waitingNumber: 3,
    ),
  ),
);

FilledButton _chargeButton(WidgetTester t) =>
    t.widget<FilledButton>(find.byType(FilledButton).last);

void main() {
  testWidgets('cash: Charge stays disabled until enough is received', (
    tester,
  ) async {
    final c = _container(_FakeSaleService(5));
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pumpAndSettle();

    expect(_chargeButton(tester).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '3');
    await tester.pump();
    expect(find.textContaining('Short'), findsOneWidget);
    expect(_chargeButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '10');
    await tester.pump();
    expect(find.textContaining('Change'), findsOneWidget);
    expect(_chargeButton(tester).onPressed, isNotNull);
  });

  testWidgets('charging sends the tendered cash and shows the result', (
    tester,
  ) async {
    final sales = _FakeSaleService(5);
    final c = _container(sales);
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '10');
    await tester.pump();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();

    expect(sales.createdRequest!['lines'], isNotEmpty);
    expect(sales.createdRequest!['payments'], [
      {'method': 'CASH', 'amount': 10.0},
    ]);
    expect(sales.paidWith, isNotNull);
    expect(find.text('Payment Complete'), findsOneWidget);
    expect(find.text('Invoice #INV-11'), findsOneWidget);
  });

  testWidgets('a server total that differs stops before taking payment', (
    tester,
  ) async {
    final sales = _FakeSaleService(6); // cashier saw 5, server says 6
    final c = _container(sales);
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '10');
    await tester.pump();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();

    expect(sales.paidWith, isNull, reason: 'no payment before review');
    expect(find.text('Payment Complete'), findsNothing);
  });

  testWidgets('Print Bill button prints pre-charge bill without charging', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final sales = _FakeSaleService(5);
    final printer = _RecordingPrintActions();
    final c = ProviderContainer(
      overrides: [
        cartServiceProvider.overrideWithValue(LocalCartService()),
        saleServiceProvider.overrideWithValue(sales),
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
        tenderCurrenciesProvider.overrideWith(
          (ref) async => const {
            'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
          },
        ),
        printActionsProvider.overrideWithValue(printer),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pumpAndSettle();

    final printBtn = find.byKey(const ValueKey('payment-print-bill'));
    expect(printBtn, findsOneWidget);
    await tester.tap(printBtn);
    await tester.pumpAndSettle();

    expect(printer.cartBillsPrinted, 1);
    expect(sales.createdRequest, isNull);
    expect(sales.paidWith, isNull);
  });
}

class _RecordingPrintActions implements PrintActions {
  int cartBillsPrinted = 0;

  @override
  Future<PrintResult> printCartBill(
    BuildContext context, {
    required CartState cart,
    required double total,
    int waitingNumber = 0,
    String? tableNumber,
  }) async {
    cartBillsPrinted++;
    return const PrintResult.ok();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
