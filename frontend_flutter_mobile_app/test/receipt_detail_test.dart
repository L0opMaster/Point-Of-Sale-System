import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/receipt_detail_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSales extends SaleService {
  _FakeSales(this.status) : super(apiService);

  final String status;

  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => {
    'saleId': saleId,
    'saleNumber': 'INV-$saleId',
    'status': status,
    'currency': 'USD',
    'businessName': 'Test Shop',
    'subtotal': 5,
    'total': 5,
    'paidAmount': 5,
    'lines': [
      {
        'nameEn': 'Coffee',
        'nameKm': 'កាហ្វេ',
        'qty': 2,
        'unitPrice': 2.5,
        'lineTotal': 5,
      },
    ],
    'payments': [
      {'method': 'CASH', 'amount': 5},
    ],
  };
}

Widget _app(String status, {double width = 360}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      saleServiceProvider.overrideWithValue(_FakeSales(status)),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800)),
        child: const ReceiptDetailPage(saleId: 9),
      ),
    ),
  );
}

void main() {
  testWidgets('paid receipt: shows the receipt and a Refund action', (
    tester,
  ) async {
    await tester.pumpWidget(_app('PAID'));
    await tester.pumpAndSettle();
    expect(find.text('INV-9'), findsWidgets);
    expect(find.text('Refund'), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the refund dialog says it refunds money only, not stock or COGS', (
    tester,
  ) async {
    await tester.pumpWidget(_app('PAID'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Refund'));
    await tester.tap(find.text('Refund'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Amount Refund'), findsOneWidget);
    expect(find.textContaining('Inventory and cost of goods sold'), findsOneWidget);
  });

  testWidgets('void receipt: offers Restore, not Refund', (tester) async {
    await tester.pumpWidget(_app('VOID'));
    await tester.pumpAndSettle();
    expect(find.text('Refund'), findsNothing);
    expect(find.textContaining('Restore'), findsWidgets);
  });

  testWidgets('a 360 dp wide phone lays the receipt out without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app('PAID'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
