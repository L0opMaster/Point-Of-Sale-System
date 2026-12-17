import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/printing/a4_report_pdf.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/cashier_performance_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/category_performance_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/discounts_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/monthly_sales_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/payment_mix_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/reports_hub_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/sales_by_item_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/sales_by_modifier_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/sales_report_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/sales_summary_report_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/stock_movement_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/taxes_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/top_products_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/widgets/report_pdf_output.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

Map<String, Object> _page(List<Map<String, Object?>> rows) => {
  'content': rows,
  'number': 0,
  'size': 20,
  'totalElements': rows.length,
  'totalPages': 1,
};

const _longName = 'A Rather Long Name That Must Not Break A Phone Row';

FakeBackend _backend() => FakeBackend({
  '/api/reports/daily': {
    'summary': {
      'date': '2026-10-04',
      'grossSales': 120.5,
      'netSales': 110,
      'salesCount': 14,
    },
    'topProducts': [
      {
        'productId': 1,
        'nameEn': _longName,
        'nameKm': 'កាហ្វេទឹកកក',
        'quantity': 9,
        'total': 22.5,
      },
    ],
    'cashiers': [
      {
        'cashierId': 1,
        'cashierName': 'Sok Dara With A Long Name',
        'salesCount': 14,
        'salesTotal': 120.5,
      },
    ],
    'payments': [
      {'method': 'CASH', 'count': 10, 'total': 90.5},
      {'method': 'KHQR', 'count': 4, 'total': 30},
    ],
    'shifts': [],
  },
  '/api/reports/top-products': [
    {
      'productId': 1,
      'nameEn': _longName,
      'nameKm': 'កាហ្វេទឹកកកដែលមានឈ្មោះវែង',
      'quantity': 9,
      'total': 22.5,
    },
  ],
  '/api/reports/monthly': [
    {'month': '2026-09', 'total': 1200.5, 'count': 340},
    {'month': '2026-10', 'total': 300, 'count': 80},
  ],
  '/api/reports/payment-mix': _page([
    {'method': 'CASH', 'count': 10, 'total': 90.5},
    {'method': 'KHQR', 'count': 4, 'total': 30},
  ]),
  '/api/reports/cashier-performance': _page([
    {
      'cashierId': 1,
      'cashierName': 'Sok Dara With A Long Name',
      'salesCount': 14,
      'salesTotal': 120.5,
    },
  ]),
  '/api/reports/category-performance': _page([
    {
      'categoryId': 1,
      'categoryNameEn': 'Drinks and other long category',
      'categoryNameKm': 'ភេសជ្ជៈ',
      'quantity': 30,
      'total': 75,
    },
  ]),
  '/api/reports/tax-report': {
    ..._page([
      {
        'date': '2026-10-04',
        'taxableSales': 100,
        'taxCollected': 10,
        'salesCount': 14,
      },
    ]),
    'fromDate': '2026-10-01',
    'toDate': '2026-10-04',
    'totalTaxCollected': 10,
  },
}, fallback: _page([]));

Widget _app(Widget home) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [currencyCodeProvider.overrideWith((ref) async => 'USD')],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  final screens = <String, Widget Function()>{
    'hub': () => const ReportsHubScreen(),
    'daily': () => const DailyReportScreen(),
    'sales summary': () => const SalesSummaryReportScreen(),
    'sales by item': () => const SalesByItemScreen(),
    'sales by category': () => const CategoryPerformanceScreen(),
    'sales by cashier': () => const CashierPerformanceScreen(),
    'payment mix': () => const PaymentMixScreen(),
    'sales (receipts)': () => const SalesReportScreen(),
    'sales by modifier': () => const SalesByModifierScreen(),
    'discounts': () => const DiscountsScreen(),
    'taxes': () => const TaxesScreen(),
    'top products': () => const TopProductsScreen(),
    'monthly sales': () => const MonthlySalesScreen(),
    'stock movement': () => const StockMovementScreen(),
  };

  for (final e in screens.entries) {
    testWidgets('${e.key} at 360 dp', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _backend().install();
      await tester.pumpWidget(_app(e.value()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the A4 PDF builds with Khmer and English text', (tester) async {
    final bytes = await tester.runAsync(
      () => A4ReportPdf.build(
        title: 'របាយការណ៍លក់ Sales',
        businessName: 'KAKNNEA',
        columns: ['#', 'ឈ្មោះ Name', 'Total'],
        rows: [
          ['1', 'កាហ្វេទឹកកក Iced coffee', '2.50'],
          ['2', 'Tea', '1.00'],
        ],
        generatedAt: DateTime(2026, 10, 4),
        generatedLabel: 'Generated',
        pageLabel: 'Page',
      ),
    );
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(2000));
  });

  testWidgets('the PDF choice sheet offers save/share and print', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  outputReportPdf(context, Uint8List.fromList([1, 2, 3]), 'x'),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Save PDF'), findsOneWidget);
    expect(find.text('Print A4'), findsOneWidget);
  });
}
