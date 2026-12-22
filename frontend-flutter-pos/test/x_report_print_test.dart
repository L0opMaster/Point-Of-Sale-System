import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/models/x_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/printing/khmer_text_rasterizer.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/x_report_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/x_report_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/print_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_a4_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_thermal_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_km.dart';
import 'package:image/image.dart' as img;

import 'test_l10n_helper.dart';
import 'x_report_fixture.dart';

/// Phase 2E-3: printing the X Report - 80mm thermal and A4 - from the ONE snapshot the screen holds.

final _en = XReportPrintLabels.fromL10n(AppLocalizationsEn());
final _km = XReportPrintLabels.fromL10n(AppLocalizationsKm());

XReport _report({double expected = 171, Map<String, dynamic>? mutate(Map<String, dynamic> j)?}) {
  final j = xReportJson(expected: expected);
  return XReport.fromJson(mutate == null ? j : (mutate(j) ?? j));
}

XReportPrintDocument _doc(XReport r, {XReportPrintLabels? labels, String currency = 'USD', String? business}) =>
    XReportPrintDocument.fromReport(r, labels ?? _en, currency: currency, businessName: business);

/// The printable ASCII of an ESC/POS byte stream, one line per LF.
String _decode(List<int> bytes) =>
    String.fromCharCodes(bytes.where((b) => b == 10 || (b >= 32 && b < 127)));

Future<BuildContext> _ctx(WidgetTester tester) async {
  late BuildContext ctx;
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: testLocalizationsDelegates,
    supportedLocales: testSupportedLocales,
    home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }),
  ));
  return ctx;
}

int _pageCount(List<int> bytes) => RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length;
int _imageCount(List<int> bytes) =>
    RegExp(r'/Subtype\s*/Image').allMatches(String.fromCharCodes(bytes)).length;

XReportThermalRenderer _fakeRaster(List<Widget> seen) => XReportThermalRenderer(
      rasterize: (context, content, paper) async {
        seen.add(content);
        final image = img.Image(width: paper.dotWidth, height: 16);
        img.fill(image, color: img.ColorRgb8(255, 255, 255));
        image.setPixelRgb(3, 3, 0, 0, 0);
        return image;
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(KhmerTextRasterizer.debugClearCache);

  group('one snapshot, no fetching', () {
    test('neither renderer, nor the document builder, can reach the network or the shift endpoint', () {
      for (final f in [
        'lib/features/pos/services/printing/x_report_thermal_renderer.dart',
        'lib/features/pos/services/printing/x_report_a4_renderer.dart',
        'lib/features/pos/services/printing/x_report_print_document.dart',
      ]) {
        final src = File(f).readAsStringSync();
        for (final banned in ['api_service', 'package:dio', 'ShiftService', 'getCurrentXReport', 'shift_service', 'http']) {
          expect(src.contains(banned), isFalse, reason: '$f must not reference $banned');
        }
      }
    });

    test('both formats are built from the same XReport: identical wording and figures', () {
      final r = _report();
      final doc = _doc(r);
      final thermal = _decode(XReportThermalRenderer.textLines(doc, 48).map((l) => '${l.text}\n').join().codeUnits);
      final a4 = XReportA4Renderer.sections(doc, _en)
          .expand((s) => s.rows.expand((row) => row))
          .toSet();
      // every value pair printed on the 80mm paper is also a row of an A4 table
      for (final s in doc.sections) {
        for (final row in s.rows.where((r) => r.value.isNotEmpty)) {
          expect(thermal, contains(row.label.substring(0, row.label.length.clamp(0, 20))), reason: row.label);
          expect(a4, contains(row.label));
          expect(a4, contains(row.value));
          expect(thermal, contains(row.value));
        }
      }
    });
  });

  group('80mm thermal (native text)', () {
    String lines(XReport r, {int chars = 48, String? business}) =>
        XReportThermalRenderer.textLines(_doc(r, business: business), chars).map((l) => l.text).join('\n');

    test('header: KAKNNEA, X REPORT, READ ONLY, shift / store / register / cashier / opened / status', () {
      final t = lines(_report());
      expect(t, contains('KAKNNEA'));
      expect(t, contains('X REPORT'));
      expect(t, contains('READ ONLY'));
      expect(t, contains('Shift #3991'));
      expect(t, contains('Main Store'));
      expect(t, contains('LIVE3-B1 - B1'));
      expect(t, contains('Manager User'));
      expect(t, contains('Opened at'));
      expect(t, contains('Status'));
      expect(t, contains('Open'));
      expect(lines(_report(), business: 'Cafe Phnom Penh'), contains('Cafe Phnom Penh'));
    });

    test('cash drawer, expected cash and the sign of every movement are the server\'s', () {
      final t = lines(_report());
      expect(RegExp(r'Opening cash\s+\$100\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Cash sales\s+\$55\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Cash repayments\s+\$25\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Cash refunds\s+-\$15\.00').hasMatch(t), isTrue); // negative stays negative
      expect(RegExp(r'Cash in\s+\$10\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Paid in\s+\$0\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Cash out\s+\$0\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Paid out\s+-\$4\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Expected cash\s+\$171\.00').hasMatch(t), isTrue);
    });

    test('sales: gross, discounts, tax, net, count', () {
      final t = lines(_report());
      expect(RegExp(r'Sales count\s+3').hasMatch(t), isTrue);
      expect(RegExp(r'Gross sales\s+\$150\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Discounts\s+\$5\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Tax\s+\$4\.50').hasMatch(t), isTrue);
      expect(RegExp(r'Net sales\s+\$149\.50').hasMatch(t), isTrue);
    });

    test('payment, refund and repayment methods are whatever the server sent', () {
      final r = _report(mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [
          {'method': 'WING', 'total': 7.0, 'count': 2},
          {'method': 'BANK_TRANSFER', 'total': 9.0, 'count': 1},
        ];
        (j['refunds'] as Map)['byMethod'] = [
          {'method': 'MOBILE_WALLET', 'total': -3.0, 'count': 1},
        ];
        (j['repayments'] as Map)['byMethod'] = [
          {'method': 'ABA', 'total': 25.0, 'count': 1},
        ];
        return j;
      });
      final t = lines(r);
      expect(RegExp(r'WING \(2\)\s+\$7\.00').hasMatch(t), isTrue);
      expect(RegExp(r'BANK_TRANSFER \(1\)\s+\$9\.00').hasMatch(t), isTrue);
      expect(RegExp(r'MOBILE_WALLET \(1\)\s+-\$3\.00').hasMatch(t), isTrue);
      expect(RegExp(r'ABA \(1\)\s+\$25\.00').hasMatch(t), isTrue);
    });

    test('a very long method name wraps and keeps its amount - nothing is cut, nothing exceeds the paper', () {
      final long = 'INTERNATIONAL_CORRESPONDENT_BANK_WIRE_TRANSFER_REFERENCE_${'X' * 30}';
      final r = _report(mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [
          {'method': long, 'total': 12345.67, 'count': 3},
        ];
        ((j['shift']) as Map)['storeName'] = 'A Store Name That Is Far Too Long To Fit On One 80mm Line Of Thermal Paper';
        return j;
      });
      for (final width in [48, 32]) {
        final all = XReportThermalRenderer.textLines(_doc(r), width);
        expect(all.every((l) => l.text.length <= width), isTrue, reason: 'width $width');
        expect(all.map((l) => l.text).join('\n'), contains(r'$12,345.67'));
      }
    });

    test('an empty report (no payments, refunds or repayments, all zeros) still prints', () {
      final r = _report(mutate: (j) {
        (j['payments'] as Map)
          ..['byMethod'] = []
          ..['cash'] = 0
          ..['nonCash'] = 0
          ..['total'] = 0;
        (j['refunds'] as Map)
          ..['byMethod'] = []
          ..['cashRefunds'] = 0
          ..['nonCashRefunds'] = 0
          ..['totalRefunds'] = 0;
        (j['repayments'] as Map)
          ..['byMethod'] = []
          ..['cashRepayments'] = 0
          ..['nonCashRepayments'] = 0
          ..['totalRepayments'] = 0;
        return j;
      });
      final t = lines(r);
      expect(t, contains('No payments received yet'));
      expect(RegExp(r'Total refunds\s+\$0\.00').hasMatch(t), isTrue);
    });

    testWidgets('bytes: ESC/POS reset, the report text, then a cut - and plain ASCII only', (tester) async {
      final ctx = await _ctx(tester);
      final bytes = (await tester.runAsync(
          () => XReportThermalRenderer().build(ctx, _report(), _en, PrinterPaperSize.mm80, currency: 'USD')))!;
      expect(bytes.take(2), [0x1B, 0x40]); // ESC @
      final t = _decode(bytes);
      expect(t, contains('KAKNNEA'));
      expect(t, contains('Expected cash'));
      expect(t, contains(r'$171.00'));
      expect(bytes.contains(0x1D), isTrue); // the cut (GS V)
      // the native path never carries a raster image
      expect(_findSeq(bytes, [0x1D, 0x76, 0x30]), isFalse);
    });
  });

  group('80mm thermal (bitmap path: riel and Khmer)', () {
    testWidgets('the riel sign routes to the existing raster pipeline: one image, then the cut', (tester) async {
      final ctx = await _ctx(tester);
      final seen = <Widget>[];
      final bytes = (await tester.runAsync(
          () => _fakeRaster(seen).build(ctx, _report(), _en, PrinterPaperSize.mm80, currency: 'KHR')))!;
      expect(seen, hasLength(1));
      expect(seen.single, isA<XReportThermalContent>());
      expect(bytes.take(2), [0x1B, 0x40]);
      expect(_findSeq(bytes, [0x1D, 0x76, 0x30]), isTrue); // GS v 0 raster image
      expect(bytes.contains(0x1D), isTrue);
      expect(XReportThermalRenderer.needsBitmap(_doc(_report(), currency: 'KHR')), isTrue);
      expect(XReportThermalRenderer.needsBitmap(_doc(_report())), isFalse);
    });

    testWidgets('Khmer wording also goes through the raster pipeline', (tester) async {
      final ctx = await _ctx(tester);
      final seen = <Widget>[];
      await tester.runAsync(
          () => _fakeRaster(seen).build(ctx, _report(), _km, PrinterPaperSize.mm80, currency: 'USD'));
      expect(seen, hasLength(1));
      expect(XReportThermalRenderer.needsBitmap(_doc(_report(), labels: _km)), isTrue);
    });

    testWidgets('the rasterized widget shows the server\'s figures in black, and long names wrap instead of overflowing',
        (tester) async {
      final long = 'INTERNATIONAL_CORRESPONDENT_BANK_WIRE_TRANSFER_REFERENCE_${'X' * 30}';
      final r = _report(expected: 999, mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [
          {'method': long, 'total': 12345.67, 'count': 3},
        ];
        return j;
      });
      tester.view.physicalSize = const Size(600, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 300, child: XReportThermalContent(_doc(r, currency: 'KHR'))),
          ),
        ),
      ));
      expect(tester.takeException(), isNull); // no RenderFlex overflow
      expect(find.text('KAKNNEA'), findsOneWidget);
      expect(find.text('X REPORT'), findsOneWidget);
      expect(find.text('READ ONLY'), findsOneWidget);
      expect(find.text('៛999'), findsOneWidget); // expected cash, the server's
      expect(find.text('-៛15'), findsWidgets);
      expect(find.textContaining(long), findsOneWidget);
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        expect(t.style?.color, const Color(0xFF000000), reason: t.data); // black only
      }
    });
  });

  group('A4', () {
    testWidgets('a real A4 PDF: valid, A4 page size, and every section is a table', (tester) async {
      final bytes = await tester.runAsync(() => const XReportA4Renderer().build(_report(), _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      final text = String.fromCharCodes(bytes);
      expect(RegExp(r'/MediaBox\s*\[\s*0(\.0+)?\s+0(\.0+)?\s+595\.2[0-9]*\s+841\.8[0-9]*\s*\]').hasMatch(text), isTrue,
          reason: 'A4 = 595.28 x 841.89 pt');
      expect(_pageCount(bytes), inInclusiveRange(1, 2)); // a normal report: one or two A4 pages
      expect(_imageCount(bytes), lessThanOrEqualTo(2)); // plain English: header logo only, fast vector path
    });

    test('the tables carry header, drawer, sales, payments, refunds, repayments and expected cash', () {
      final doc = _doc(_report(), business: 'Cafe');
      final tables = XReportA4Renderer.sections(doc, _en);
      expect(tables.map((t) => t.title), ['Cash Drawer', 'Sales', 'Payments', 'Refunds', 'Repayments']);
      expect(doc.title, 'X Report');
      expect(doc.readOnly, 'READ ONLY');
      expect(doc.footer, 'READ ONLY - X Report');
      expect(doc.businessName, 'Cafe');
      expect(doc.header.map((r) => r.label), containsAll(['Shift #3991', 'Store', 'Register', 'Cashier', 'Opened at', 'Status']));
      final drawer = tables.first;
      expect(drawer.columns, ['Item', 'Amount']);
      final expectedRow = drawer.rows.indexWhere((r) => r.first == 'Expected cash');
      expect(drawer.rows[expectedRow].last, r'$171.00');
      expect(drawer.boldRows, contains(expectedRow)); // the total is bold
      expect(drawer.rows.firstWhere((r) => r.first == 'Cash refunds').last, r'-$15.00'); // sign kept
      final sales = tables[1].rows.map((r) => '${r.first}=${r.last}').toList();
      expect(sales, containsAll(['Gross sales=\$150.00', 'Discounts=\$5.00', 'Tax=\$4.50', 'Net sales=\$149.50', 'Sales count=3']));
      expect(tables[2].rows.map((r) => r.first), containsAll(['CASH (1)', 'KHQR (1)', 'Total']));
      expect(tables[3].rows.map((r) => r.first), containsAll(['Cash refunds', 'Non-cash refunds', 'Total refunds', 'CARD (1)']));
      expect(tables[4].rows.map((r) => r.first), containsAll(['Cash repayments', 'Non-cash repayments', 'Total repayments']));
    });

    testWidgets('many methods with very long names flow onto more pages and still build', (tester) async {
      final r = _report(mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [
          for (var i = 0; i < 90; i++) {'method': 'METHOD_${i}_${'LONGNAME' * 8}', 'total': 1000.0 + i, 'count': i + 1},
        ];
        (j['refunds'] as Map)['byMethod'] = [
          for (var i = 0; i < 40; i++) {'method': 'REFUND_${i}_${'LONGNAME' * 8}', 'total': -1.0 * i, 'count': 1},
        ];
        return j;
      });
      final bytes = await tester.runAsync(() => const XReportA4Renderer().build(r, _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      expect(_pageCount(bytes), greaterThan(1)); // multi-page, not squeezed into one
    });

    testWidgets('Khmer wording and the riel sign are rasterized (existing Khmer-safe path)', (tester) async {
      final bytes = await tester.runAsync(() => const XReportA4Renderer().build(_report(), _km, currency: 'KHR'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      expect(_imageCount(bytes), greaterThan(2));
    });

    testWidgets('English wording in riel: the riel sign is rasterized (the PDF font cannot draw it); in USD nothing is',
        (tester) async {
      final khr = await tester.runAsync(() => const XReportA4Renderer().build(_report(), _en, currency: 'KHR'));
      final usd = await tester.runAsync(() => const XReportA4Renderer().build(_report(), _en, currency: 'USD'));
      expect(_imageCount(khr!), greaterThan(2));
      expect(_imageCount(usd!), lessThanOrEqualTo(2));
    });

    testWidgets('an empty report (nothing sold, no methods) and zeros build fine', (tester) async {
      final r = _report(mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [];
        (j['refunds'] as Map)['byMethod'] = [];
        (j['repayments'] as Map)['byMethod'] = [];
        return j;
      });
      final bytes = await tester.runAsync(() => const XReportA4Renderer().build(r, _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
    });
  });

  group('never recalculates', () {
    // Opening 100 + cash sales 55 + repayments 25 - refund 15 + in 10 - out 4 = 171, but the server says 999.
    test('80mm prints the server\'s expected cash (999), not 191/171', () {
      final r = _report(expected: 999);
      final t = XReportThermalRenderer.textLines(_doc(r), 48).map((l) => l.text).join('\n');
      expect(RegExp(r'Expected cash\s+\$999\.00').hasMatch(t), isTrue);
      expect(t.contains(r'$171.00'), isFalse);
      expect(t.contains(r'$191.00'), isFalse);
    });

    test('A4 prints the server\'s expected cash (999), not 171', () {
      final r = _report(expected: 999);
      final rows = XReportA4Renderer.sections(_doc(r), _en).first.rows;
      expect(rows.firstWhere((x) => x.first == 'Expected cash').last, r'$999.00');
      expect(rows.any((x) => x.last == r'$171.00' || x.last == r'$191.00'), isFalse);
    });

    testWidgets('screen, 80mm and A4 show the same figures for one XReport', (tester) async {
      final r = _report(expected: 999);
      final fake = _FakeShifts()..report = r;
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          shiftServiceProvider.overrideWithValue(fake),
          currencyCodeProvider.overrideWith((ref) async => 'USD'),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const XReportScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      final onScreen = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? '').toSet();

      final doc = _doc(r);
      final thermal = XReportThermalRenderer.textLines(doc, 48).map((l) => l.text).join('\n');
      final a4 = XReportA4Renderer.sections(doc, _en).expand((s) => s.rows).map((row) => row.last).toSet();
      final figures = <String>[
        formatAmount(r.cashDrawer.openingCash, 'USD'),
        formatAmount(r.cashDrawer.cashSales, 'USD'),
        formatAmount(r.cashDrawer.cashRepayments, 'USD'),
        formatAmount(r.cashDrawer.cashRefunds, 'USD'),
        formatAmount(r.cashDrawer.cashIn, 'USD'),
        formatAmount(r.cashDrawer.paidIn, 'USD'),
        formatAmount(r.cashDrawer.cashOut, 'USD'),
        formatAmount(r.cashDrawer.paidOut, 'USD'),
        formatAmount(r.cashDrawer.expectedCash, 'USD'),
        formatAmount(r.sales.grossSales, 'USD'),
        formatAmount(r.sales.discounts, 'USD'),
        formatAmount(r.sales.tax, 'USD'),
        formatAmount(r.sales.netSales, 'USD'),
        for (final m in [...r.payments.byMethod, ...r.refunds.byMethod, ...r.repayments.byMethod]) formatAmount(m.total, 'USD'),
      ];
      for (final f in figures) {
        expect(onScreen, contains(f), reason: 'screen $f');
        expect(thermal, contains(f), reason: '80mm $f');
        expect(a4, contains(f), reason: 'A4 $f');
      }
    });
  });

  group('print buttons on the X Report screen', () {
    Future<_FakeShifts> pump(WidgetTester tester, _FakePrint print, {XReport? report}) async {
      final shifts = _FakeShifts()..report = report ?? _report();
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          shiftServiceProvider.overrideWithValue(shifts),
          currencyCodeProvider.overrideWith((ref) async => 'USD'),
          printServiceProvider.overrideWith((ref) => print.._attach(ref)),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const XReportScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      return shifts;
    }

    testWidgets('one tap = one 80mm job, with the very report on screen, and no second fetch', (tester) async {
      final print = _FakePrint();
      final shifts = await pump(tester, print);
      final shown = ProviderScope.containerOf(tester.element(find.byType(XReportScreen))).read(xReportProvider).report;
      await tester.tap(find.byKey(const ValueKey('x-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(print.thermal, hasLength(1));
      expect(print.a4, isEmpty);
      expect(identical(print.thermal.single, shown), isTrue); // the same snapshot object, not a refetch
      expect(shifts.calls, 1); // only the screen's own load
      expect(find.text('Print succeeded'), findsOneWidget);
    });

    testWidgets('one tap on Print A4 = one A4 job', (tester) async {
      final print = _FakePrint();
      final shifts = await pump(tester, print);
      await tester.tap(find.byKey(const ValueKey('x-report-print-a4')));
      await tester.pumpAndSettle();
      expect(print.a4, hasLength(1));
      expect(print.thermal, isEmpty);
      expect(shifts.calls, 1);
    });

    testWidgets('while a job runs both buttons are off, progress shows, and repeated taps add no jobs', (tester) async {
      final gate = Completer<void>();
      final print = _FakePrint()..gate = gate;
      await pump(tester, print);
      await tester.tap(find.byKey(const ValueKey('x-report-print-80mm')));
      await tester.pump();
      expect(find.byKey(const ValueKey('x-report-printing')), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('x-report-print-80mm'))).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('x-report-print-a4'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('x-report-print-80mm')), warnIfMissed: false);
      await tester.tap(find.byKey(const ValueKey('x-report-print-a4')), warnIfMissed: false);
      await tester.pump();
      expect(print.thermal, hasLength(1));
      expect(print.a4, isEmpty);

      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('x-report-print-80mm'))).onPressed, isNotNull);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('x-report-print-a4'))).onPressed, isNotNull);
    });

    testWidgets('a printer failure shows the error, restores the buttons, keeps the report, and allows a retry',
        (tester) async {
      final print = _FakePrint()..failure = StateError('Printer offline');
      final shifts = await pump(tester, print, report: _report(expected: 999));
      await tester.tap(find.byKey(const ValueKey('x-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Print failed'), findsOneWidget);
      expect(find.textContaining('Printer offline'), findsOneWidget);
      expect(find.byKey(const ValueKey('xr-expected')), findsOneWidget); // report still there, unchanged
      expect(tester.widget<Text>(find.byKey(const ValueKey('xr-expected'))).data, r'$999.00');
      expect(shifts.calls, 1); // a failed print refetches nothing
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('x-report-print-80mm'))).onPressed, isNotNull);

      print.failure = null;
      await tester.tap(find.byKey(const ValueKey('x-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(print.thermal, hasLength(2)); // a deliberate retry
    });

    testWidgets('printing touches nothing but the printer: no shift, payment or refund call is made', (tester) async {
      final print = _FakePrint();
      final shifts = await pump(tester, print);
      await tester.tap(find.byKey(const ValueKey('x-report-print-80mm')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('x-report-print-a4')));
      await tester.pumpAndSettle();
      expect(shifts.calls, 1);
      expect(shifts.otherCalls, isEmpty); // _FakeShifts throws on any close/open/etc.; it also records them
    });
  });

  group('PrintService → ESC/POS transport', () {
    testWidgets('printXReportThermal sends exactly one job whose bytes carry the report', (tester) async {
      final transport = _FakeThermal();
      late BuildContext ctx;
      late WidgetRef widgetRef;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          thermalPrinterServiceProvider.overrideWithValue(transport),
          currencyCodeProvider.overrideWith((ref) async => 'USD'),
          settingsServiceProvider.overrideWithValue(_FakeSettings()),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Consumer(builder: (c, ref, _) {
            ctx = c;
            widgetRef = ref;
            return const SizedBox();
          }),
        ),
      ));
      await tester.pumpAndSettle();
      await widgetRef.read(currencyCodeProvider.future); // settled before printing, so the USD (native text) path is used
      final report = _report(expected: 999);
      await tester.runAsync(() => widgetRef.read(printServiceProvider).printXReportThermal(ctx, report));
      expect(transport.jobs, hasLength(1));
      final text = _decode(transport.jobs.single);
      expect(text, contains('Cafe Test')); // store name from settings
      expect(RegExp(r'Expected cash\s+\$999\.00').hasMatch(text), isTrue);
      expect(transport.config!.paperSize, PrinterPaperSize.mm80);
    });
  });
}

bool _findSeq(List<int> bytes, List<int> seq) {
  for (var i = 0; i <= bytes.length - seq.length; i++) {
    var ok = true;
    for (var j = 0; j < seq.length; j++) {
      if (bytes[i + j] != seq[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

class _FakeShifts extends ShiftService {
  _FakeShifts() : super(ApiService());
  XReport? report;
  int calls = 0;
  final List<String> otherCalls = [];

  @override
  Future<XReport> getCurrentXReport() async {
    calls++;
    return report!;
  }

  @override
  Future<Shift?> getCurrentShift() async {
    otherCalls.add('current');
    return null;
  }

  @override
  Future<Shift> openShift(double openingCash) {
    otherCalls.add('open');
    throw UnimplementedError();
  }

  @override
  Future<Shift> closeShift(int shiftId, double closingCash) {
    otherCalls.add('close');
    throw UnimplementedError();
  }

  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async {
    otherCalls.add('precheck');
    return const {};
  }

  @override
  Future<List<Shift>> getShiftHistory() async {
    otherCalls.add('history');
    return const [];
  }
}

/// Stands in for PrintService at the screen boundary: records what it was asked to print.
class _FakePrint extends PrintService {
  _FakePrint() : super(ApiService(), _NoRef());

  final List<XReport> thermal = [];
  final List<XReport> a4 = [];
  Completer<void>? gate;
  Object? failure;

  void _attach(Ref ref) {}

  @override
  Future<void> printXReportThermal(BuildContext context, XReport report) async {
    thermal.add(report);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
  }

  @override
  Future<void> printXReportA4(BuildContext context, XReport report) async {
    a4.add(report);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
  }
}

class _NoRef implements Ref {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeThermal extends ThermalPrinterService {
  final List<List<int>> jobs = [];
  PrinterConfig? config;

  @override
  Future<PrinterConfig> loadConfig() async =>
      const PrinterConfig(transportType: PrinterTransportType.network, paperSize: PrinterPaperSize.mm80, networkHost: 'x');

  @override
  Future<void> printRaw(List<int> bytes, PrinterConfig config) async {
    this.config = config;
    jobs.add(bytes);
  }
}

class _FakeSettings extends SettingsService {
  _FakeSettings() : super(ApiService());
  @override
  Future<Map<String, dynamic>> getCompanyProfile() async => {'businessName': 'Cafe Test'};
}
