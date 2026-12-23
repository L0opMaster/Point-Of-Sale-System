import 'dart:typed_data';

import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/core/widgets/period_picker.dart';
import 'package:admin_panel_flutter_web/features/reports/report_api.dart';
import 'package:admin_panel_flutter_web/features/reports/report_excel_export.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

class _RecordingAdminExcelExporter implements AdminExcelExporter {
  final List<(String filename, Uint8List bytes)> saved = [];

  @override
  Future<void> save(final String filename, final Uint8List bytes) async {
    saved.add((filename, bytes));
  }
}

void main() {
  test('AdminReportExcelBuilder generates valid ZIP/OOXML bytes', () {
    final span = DateSpan(DateTime(2026, 12, 1), DateTime(2026, 12, 23));
    final bytes = AdminReportExcelBuilder.salesSummary(
      summary: const SalesSummary(
        totals: SalesDay(date: '', orders: 5, quantity: 12, gross: 50000, net: 48000),
        days: [SalesDay(date: '2026-12-22', orders: 5, quantity: 12, gross: 50000, net: 48000)],
      ),
      span: span,
      scopeLabel: 'Main Store',
      currency: 'KHR',
    ).encode();

    // Standard ZIP magic header ("PK\x03\x04").
    expect(bytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
  });

  testWidgets('Web Admin SalesSummaryScreen exports Excel when Export Excel is tapped',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final exporter = _RecordingAdminExcelExporter();
    final backend = FakeBackend({
      ...backendRoutes(permissions: ownerPermissions, allStoresAccess: true),
      '/api/reports/sales-summary': {
        'totals': {'orders': 2, 'quantity': 3, 'gross': 20000, 'discount': 0, 'tax': 0, 'net': 20000},
        'rows': {
          'content': [
            {'date': '2026-12-22', 'orders': 2, 'quantity': 3, 'gross': 20000, 'discount': 0, 'tax': 0, 'net': 20000},
          ],
        },
      },
    });
    final store = MemorySessionStore(
      SavedSession(validToken, userJson(permissions: ownerPermissions, allStoresAccess: true)),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(authWith(backend, store)),
          adminExcelExporterProvider.overrideWithValue(exporter),
        ],
        child: const AdminPanelApp(),
      ),
    );
    await tester.pumpAndSettle();

    ProviderScope.containerOf(tester.element(find.byType(WebShell)))
        .read(currentRouteProvider.notifier)
        .state = 'report-sales-summary';
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('report-export-excel')));
    await tester.pumpAndSettle();

    expect(exporter.saved, hasLength(1));
    expect(exporter.saved.single.$1, startsWith('sales_summary_'));
    expect(exporter.saved.single.$1, endsWith('.xlsx'));
    expect(exporter.saved.single.$2.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
  });

  testWidgets('Web Admin FinanceListScreen exports filtered rows to Excel',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final exporter = _RecordingAdminExcelExporter();
    final backend = FakeBackend({
      ...backendRoutes(permissions: ownerPermissions, allStoresAccess: true),
      '/api/expenses': [
        {
          'id': 1,
          'expenseNumber': 'EXP-100',
          'expenseDate': '2026-12-22',
          'categoryId': 1,
          'categoryNameEn': 'Rent',
          'description': 'Monthly Rent',
          'amount': 300000,
          'paymentMethod': 'BANK_TRANSFER',
          'storeName': 'Main Store',
        },
      ],
      '/api/expense-categories': [
        {'id': 1, 'nameEn': 'Rent', 'active': true},
      ],
    });
    final store = MemorySessionStore(
      SavedSession(validToken, userJson(permissions: ownerPermissions, allStoresAccess: true)),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(authWith(backend, store)),
          adminExcelExporterProvider.overrideWithValue(exporter),
        ],
        child: const AdminPanelApp(),
      ),
    );
    await tester.pumpAndSettle();

    ProviderScope.containerOf(tester.element(find.byType(WebShell)))
        .read(currentRouteProvider.notifier)
        .state = 'expenses';
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('report-export-excel')));
    await tester.pumpAndSettle();

    expect(exporter.saved, hasLength(1));
    expect(exporter.saved.single.$1, startsWith('expenses_'));
    expect(exporter.saved.single.$1, endsWith('.xlsx'));
    expect(exporter.saved.single.$2.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
  });

  testWidgets('Web Admin ShiftHistoryScreen exports shifts to Excel',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final exporter = _RecordingAdminExcelExporter();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final backend = FakeBackend({
      ...backendRoutes(permissions: ownerPermissions, allStoresAccess: true),
      '/api/shifts/history': [
        {
          'id': 77,
          'openedAt': nowIso,
          'storeName': 'Main Store',
          'registerName': 'Front Desk',
          'openedBy': 'Alice',
          'status': 'OPEN',
          'openingCash': 100000,
          'expectedCash': 180000,
          'salesTotal': 80000,
        },
      ],
    });
    final store = MemorySessionStore(
      SavedSession(validToken, userJson(permissions: ownerPermissions, allStoresAccess: true)),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(authWith(backend, store)),
          adminExcelExporterProvider.overrideWithValue(exporter),
        ],
        child: const AdminPanelApp(),
      ),
    );
    await tester.pumpAndSettle();

    ProviderScope.containerOf(tester.element(find.byType(WebShell)))
        .read(currentRouteProvider.notifier)
        .state = 'shift-history';
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('report-export-excel')));
    await tester.pumpAndSettle();

    expect(exporter.saved, hasLength(1));
    expect(exporter.saved.single.$1, startsWith('shift_history_'));
    expect(exporter.saved.single.$1, endsWith('.xlsx'));
    expect(exporter.saved.single.$2.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
  });
}
