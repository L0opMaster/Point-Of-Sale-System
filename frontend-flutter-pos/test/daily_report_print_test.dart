import 'dart:async';
import 'dart:io';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/models/daily_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/printing/khmer_text_rasterizer.dart';
import 'package:frontend_flutter_pos/features/pos/services/print_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/daily_report_a4_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/daily_report_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/daily_report_thermal_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_thermal_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/reports/providers/daily_report_provider.dart';
import 'package:frontend_flutter_pos/features/reports/screens/daily_report_screen.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_km.dart';
import 'package:image/image.dart' as img;

import 'daily_report_fixture.dart';
import 'test_l10n_helper.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'fixtures/role_permissions.dart';

/// Phase 2G-6: printing the Daily Report - 80mm thermal and A4 - from the ONE report the Daily screen holds.
/// Physical printers are not available here: these tests verify the document, the ESC/POS bytes, the PDF and the
/// transport invocation, not paper.

final _en = DailyReportPrintLabels.fromL10n(AppLocalizationsEn());
final _km = DailyReportPrintLabels.fromL10n(AppLocalizationsKm());

DailyReport _report({
  Map<String, dynamic>? totals,
  Map<String, dynamic>? filters,
  Map<String, dynamic>? semantics,
  List<dynamic>? stores,
  Map<String, dynamic>? unassigned,
}) =>
    DailyReport.fromJson(dailyJson(totals: totals, filters: filters, semantics: semantics, stores: stores, unassigned: unassigned));

XReportPrintDocument _doc(DailyReport r, {DailyReportPrintLabels? labels, String currency = 'USD', String? business}) =>
    DailyReportPrintDocument.fromReport(r, labels ?? _en, currency: currency, businessName: business, printedAt: DateTime(2026, 10, 8, 9));

String _usd(num v) => formatAmount(v.toDouble(), 'USD');
XReportPrintSection _sec(XReportPrintDocument d, String title) => d.sections.firstWhere((s) => s.title == title);
List<String> _rowText(XReportPrintSection s) => [for (final r in s.rows) '${r.label}=${r.value}'];
String _lines(XReportPrintDocument d, {int chars = 48}) => XReportThermalRenderer.textLines(d, chars).map((l) => l.text).join('\n');
String _decode(List<int> bytes) => String.fromCharCodes(bytes.where((b) => b == 10 || (b >= 32 && b < 127)));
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

DailyReportThermalRenderer _fakeRaster(List<Widget> seen, {int height = 400}) => DailyReportThermalRenderer(
      renderer: XReportThermalRenderer(
        rasterize: (context, content, paper) async {
          seen.add(content);
          final image = img.Image(width: paper.dotWidth, height: height);
          img.fill(image, color: img.ColorRgb8(255, 255, 255));
          image.setPixelRgb(3, 3, 0, 0, 0);
          return image;
        },
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(KhmerTextRasterizer.debugClearCache);

  group('print document', () {
    test('it is a DAILY REPORT: never Z, X, Daily Z or Shift Report; KAKNNEA by default; business day on top', () {
      final d = _doc(_report());
      expect(d.title, 'DAILY REPORT');
      expect(d.businessName, 'KAKNNEA');
      expect(_doc(_report(), business: 'Cafe Phnom Penh').businessName, 'Cafe Phnom Penh');
      expect(d.header.first.label, 'Business Day: 2026-10-07');
      expect(d.footer, 'DAILY REPORT 2026-10-07');
      // what the paper IS says Daily; a shift's own Z number may appear only inside its reconciliation block
      final identity = [d.title, d.readOnly, d.footer, d.businessName, ...d.header.map((r) => r.label), ...d.header.map((r) => r.value)].join('\n');
      for (final banned in ['Z REPORT', 'Z Report', 'X Report', 'X REPORT', 'DAILY Z', 'SHIFT REPORT', 'Shift Report', 'FINAL']) {
        expect(identity.contains(banned), isFalse, reason: banned);
      }
      for (final s in d.sections.where((s) => !s.title.startsWith('Shift Reconciliation'))) {
        expect(s.rows.map((r) => r.label).join('\n').contains('Z Report'), isFalse, reason: s.title);
      }
    });

    test('summary, sales, payments, refunds, repayments, cash movement and credit returns carry the backend figures', () {
      final d = _doc(_report());
      expect(_sec(d, 'Summary').rows.map((r) => '${r.label}=${r.value}'), [
        'Total Sales (incl. tax)=${_usd(1000)}',
        'Payments Received=${_usd(800)}',
        'Refunds=${_usd(-10)}',
        'Customer Repayments=${_usd(65)}',
        'Cash Movement=${_usd(550)}',
      ]);
      final sales = {for (final r in _sec(d, 'Sales').rows) r.label: r.value};
      expect(sales['Gross Sales'], _usd(1100));
      expect(sales['Discounts'], _usd(100));
      expect(sales['Before Tax'], _usd(910));
      expect(sales['Tax'], _usd(90));
      expect(sales['Total Sales (incl. tax)'], _usd(1000));
      expect(sales['Credit Sales (1)'], _usd(400));
      expect(_rowText(_sec(d, 'Payments Received')), ['CASH (2)=${_usd(500)}', 'KHQR (1)=${_usd(300)}', 'Total=${_usd(800)}']);
      expect(_rowText(_sec(d, 'Refunds')), ['CASH (1)=${_usd(-10)}', 'Total=${_usd(-10)}']);
      expect(_rowText(_sec(d, 'Customer Repayments')), ['CASH (1)=${_usd(60)}', 'CARD (1)=${_usd(5)}', 'Total=${_usd(65)}']);
      final cash = {for (final r in _sec(d, 'Cash Movement').rows) r.label: r.value};
      expect(cash['Net cash movement'], _usd(550));
      expect(cash['Cash refunds'], _usd(-10));
      final cr = {for (final r in _sec(d, 'Credit Returns').rows) r.label: r.value};
      expect(cr['Returned (1)'], _usd(50));
      expect(cr['Returned tax'], _usd(4));
      expect(cr['Cash refunded'], _usd(10));
    });

    test('CRITICAL: credit-return cash 10 with refunds -10 is never a second outflow', () {
      final d = _doc(_report());
      final credit = _sec(d, 'Credit Returns');
      expect(credit.rows.map((r) => r.label), contains('Included in Refunds - not an additional outflow'));
      // the credit-return block holds no negative amount: the 10 is informational, the outflow is the refund row
      expect(credit.rows.where((r) => r.value.startsWith('-')), isEmpty);
      // cash movement is the server's 550 (= 500 + 60 - 10): no row anywhere reads -20 or a net of 540
      final all = d.allText.toList();
      expect(all, isNot(contains(_usd(-20))));
      expect(all, isNot(contains(_usd(540))));
      expect(_sec(d, 'Cash Movement').rows.where((r) => r.value == _usd(-10)).length, 1);
      // on the paper (thermal text) no -20 and no 540 exist anywhere
      final t = _lines(d);
      expect(t.contains('-\$20.00'), isFalse);
      expect(t.contains('\$540.00'), isFalse);
      expect(t, contains('Included in Refunds'));
    });

    test('the note is printed only if the server says so', () {
      final j = dailyJson();
      ((j['financials'] as Map)['totals']['creditReturns'] as Map).remove('cashRefundAccounting');
      final d = _doc(DailyReport.fromJson(j));
      expect(_sec(d, 'Credit Returns').rows.map((r) => r.label), isNot(contains('Included in Refunds - not an additional outflow')));
    });

    test('credit-return sources and date precision: Live, audit backfill and the undated fallback keep their honesty', () {
      for (final c in [
        ('LIVE', 'EXACT', 'Live (1)', 'Exact date'),
        ('BACKFILL_AUDIT', 'EXACT', 'Historical audit backfill (1)', 'Exact date'),
        ('BACKFILL_UNDATED', 'SALE_DAY_FALLBACK', 'Historical date fallback (1)', "Shown on the sale's day - the real return date is unknown"),
      ]) {
        final d = _doc(_report(totals: dailyTotalsJson(crSource: c.$1, crPrecision: c.$2)));
        final labels = _sec(d, 'Credit Returns').rows.map((r) => r.label).toList();
        expect(labels, contains(c.$3), reason: c.$1);
        expect(labels, contains(c.$4), reason: c.$1);
      }
    });

    test('a payment-method filter is in the header, and sales / credit returns say they are not filtered', () {
      final d = _doc(_report(
        filters: {'date': '2026-10-07', 'paymentMethod': 'CASH'},
        semantics: {'sales': 'NOT_ATTRIBUTABLE', 'creditReturns': 'NOT_ATTRIBUTABLE', 'payments': 'FILTERED', 'cashMovement': 'PAYMENT_EVENTS_ONLY'},
      ));
      final h = {for (final r in d.header) r.label: r.value};
      expect(h['Payment method'], 'CASH');
      expect(_sec(d, 'Sales').note, 'All sales - not filtered by payment method');
      expect(_sec(d, 'Credit Returns').note, 'All credit returns - not filtered by payment method');
      expect(_sec(d, 'Cash Movement').note, 'Cash payment events only');
      // without a method filter nothing is claimed
      final plain = _doc(_report());
      expect(_sec(plain, 'Sales').note, isNull);
      expect(_sec(plain, 'Credit Returns').note, isNull);
    });

    test('store, register and selected shift appear in the header when the backend scoped the report to them', () {
      final d = _doc(_report(filters: {'date': '2026-10-07', 'storeId': 1, 'registerId': 11, 'shiftId': 101}));
      final h = {for (final r in d.header) r.label: r.value};
      expect(h['Store'], 'Main Store');
      expect(h['Register'], 'Front');
      expect(h['Shift'], '#101 - John');
      expect(_doc(_report()).header.map((r) => r.label), isNot(contains('Store')));
    });

    test('unassigned: included, outside the selected scope, and absent when there is nothing', () {
      final inc = _doc(_report(unassigned: {'scope': 'INCLUDED', 'includedInTotals': true, 'totals': dailyTotalsJson(), 'shifts': []}));
      expect(_sec(inc, 'Unassigned / Legacy').note, 'Records with no shift. Included in the totals above.');
      final out = _doc(_report(unassigned: {'scope': 'OUTSIDE_SELECTED_SCOPE', 'includedInTotals': false, 'totals': dailyTotalsJson(), 'shifts': []}));
      expect(_sec(out, 'Unassigned / Legacy').note, 'Outside selected scope - not included in the totals above.');
      final none = _doc(_report(unassigned: {'scope': 'INCLUDED', 'includedInTotals': true, 'totals': <String, dynamic>{}, 'shifts': []}));
      expect(none.sections.map((s) => s.title), isNot(contains('Unassigned / Legacy')));
    });

    test('overnight shift: why it is listed, spans dates and "this date\'s slice only" - the slice figures are the backend\'s', () {
      final d = _doc(_report());
      final shift = d.sections.firstWhere((s) => s.title.startsWith('Shift #101'));
      final labels = shift.rows.map((r) => r.label).toList();
      expect(labels, containsAll(['Had activity, Closed this day', 'Spans several dates', "Figures are this date's slice only"]));
      expect(_rowText(shift), contains('Total Sales (incl. tax)=${_usd(777)}')); // the slice the server sent, not the day's 1000
      final plain = _doc(_report(stores: [
        {
          'storeId': 1,
          'storeName': 'Main Store',
          'totals': dailyTotalsJson(),
          'registers': [
            {'registerId': 11, 'code': 'R01', 'name': 'Front', 'totals': dailyTotalsJson(), 'shifts': [dailyShiftJson(102)]}
          ],
          'shiftsWithoutRegister': [],
        }
      ]));
      expect(plain.sections.firstWhere((s) => s.title.startsWith('Shift #102')).rows.map((r) => r.label),
          isNot(contains("Figures are this date's slice only")));
    });

    test('reconciliation is its own section, marked not part of the daily totals, and never inside them', () {
      final d = _doc(_report());
      final recon = d.sections.firstWhere((s) => s.title.startsWith('Shift Reconciliation'));
      expect(recon.note, 'Drawer count facts. Not part of the daily totals.');
      final rows = {for (final r in recon.rows) r.label: r.value};
      expect(rows['Opening cash'], _usd(100));
      expect(rows['Expected cash'], _usd(650));
      expect(rows['Counted cash'], _usd(640));
      expect(rows['Variance'], _usd(-10));
      expect(rows['Z Report'], 'Z-2026-000007');
      expect(rows['Counted at'], isNotEmpty);
      expect(recon.rows.map((r) => r.label), contains('Final (Z Report)'));
      // none of the day's totals sections mention a reconciliation figure
      for (final title in ['Summary', 'Sales', 'Payments Received', 'Refunds', 'Customer Repayments', 'Cash Movement', 'Credit Returns']) {
        final v = _sec(d, title).rows.map((r) => r.value).toList();
        expect(v, isNot(contains(_usd(650))), reason: title);
        expect(v, isNot(contains(_usd(640))), reason: title);
      }
    });

    test('late completions: a separate section only when the backend reports some', () {
      final late = _doc(_report(totals: dailyTotalsJson(lateCount: 3)));
      final s = _sec(late, 'Late Completions');
      expect(_rowText(s), ['3 sales=${_usd(120)}']);
      expect(s.note, 'Completed after the originating shift was closed.');
      expect(_doc(_report()).sections.map((s) => s.title), isNot(contains('Late Completions')));
    });

    test('NO CALCULATION: every figure is the backend\'s, even when the lines do not add up', () {
      final t = dailyTotalsJson();
      (t['sales'] as Map)
        ..['totalSales'] = 123.0
        ..['salesBeforeTax'] = 7.0
        ..['tax'] = 9999.0;
      (t['payments'] as Map)['total'] = 5.0;
      (t['cashMovement'] as Map)['netMovement'] = 31.0;
      final d = _doc(_report(totals: t));
      expect(_sec(d, 'Summary').rows.first.value, _usd(123));
      final sales = {for (final r in _sec(d, 'Sales').rows) r.label: r.value};
      expect(sales['Before Tax'], _usd(7));
      expect(sales['Tax'], _usd(9999));
      expect(_sec(d, 'Payments Received').rows.last.value, _usd(5));
      expect(_sec(d, 'Cash Movement').rows.last.value, _usd(31));
    });

    test('building the document twice from one report gives identical output', () {
      final r = _report();
      expect(_doc(r).allText.toList(), _doc(r).allText.toList());
    });

    test('an empty business day and a report with missing sections still produce a document', () {
      final empty = DailyReport.fromJson({
        'financials': {'date': '2026-10-07', 'totals': <String, dynamic>{}, 'stores': []}
      });
      final d = _doc(empty);
      expect(d.sections.map((s) => s.title), ['Summary']);
      expect(_lines(d), contains('DAILY REPORT'));
    });

    test('the currency decides how it prints: USD never prints a riel sign, KHR does', () {
      expect(_doc(_report(), currency: 'USD').allText.any((t) => t.contains('៛')), isFalse);
      expect(_doc(_report(), currency: 'KHR').allText.any((t) => t.contains('៛')), isTrue);
      expect(_sec(_doc(_report(), currency: 'KHR'), 'Summary').rows.first.value, formatAmount(1000, 'KHR'));
    });

    test('the print files contain no network access and no arithmetic on report figures', () {
      for (final f in [
        'lib/features/pos/services/printing/daily_report_print_document.dart',
        'lib/features/pos/services/printing/daily_report_thermal_renderer.dart',
        'lib/features/pos/services/printing/daily_report_a4_renderer.dart',
      ]) {
        var src = File(f).readAsStringSync();
        for (final banned in ['ApiService', 'dio', 'http', 'Provider', 'getDailyReport', '/api/']) {
          expect(src.contains(banned), isFalse, reason: '$f uses $banned');
        }
        src = src
            .replaceAll(RegExp(r'//.*'), '')
            .replaceAll(RegExp(r"'(?:[^'\\]|\\.)*'"), "''")
            .replaceAll(RegExp(r'"(?:[^"\\]|\\.)*"'), '""');
        expect(RegExp(r'[\w\)\]]\s[+\-*/]\s[\w\(]').hasMatch(src), isFalse, reason: '$f has arithmetic');
      }
    });
  });

  group('80mm thermal', () {
    test('layout: heavy rules, centred bold title, footer', () {
      final lines = XReportThermalRenderer.textLines(_doc(_report()), 48);
      expect(lines.first.text, '=' * 48);
      expect(lines.last.text, '=' * 48);
      expect(lines.any((l) => l.text == 'DAILY REPORT' && l.align == PosAlign.center && l.bold), isTrue);
      expect(lines.any((l) => l.text == 'KAKNNEA' && l.align == PosAlign.center && l.bold), isTrue);
      final t = lines.map((l) => l.text).join('\n');
      for (final s in ['SUMMARY', 'SALES', 'PAYMENTS RECEIVED', 'REFUNDS', 'CASH MOVEMENT', 'CREDIT RETURNS', 'SHIFT RECONCILIATION']) {
        expect(t.toUpperCase(), contains(s), reason: s);
      }
    });

    test('every printed line fits 48 and 32 columns - nothing is clipped, nothing is lost', () {
      for (final chars in [48, 32]) {
        final d = _doc(_report(), business: 'A Business Name That Is Far Too Long To Fit On One Thermal Line At All');
        for (final l in XReportThermalRenderer.textLines(d, chars)) {
          expect(l.text.length, lessThanOrEqualTo(chars), reason: '"${l.text}" at $chars');
        }
        final t = XReportThermalRenderer.textLines(d, chars).map((l) => l.text).join(' ').replaceAll(RegExp(r'\s+'), ' ');
        expect(t, contains(r'$1,000.00'));
        expect(t, contains('Z-2026-000007'));
      }
    });

    test('bytes: ESC/POS reset, the report text, no raster image for plain ASCII', () async {
      final doc = _doc(_report());
      expect(XReportThermalRenderer.needsBitmap(doc), isFalse);
      final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
      final lines = DailyReportThermalRenderer.textLines(doc, 48);
      final bytes = <int>[...generator.reset(), for (final l in lines) ...generator.text(l.text, styles: PosStyles(align: l.align, bold: l.bold))];
      expect(bytes.take(2), [0x1B, 0x40]);
      final t = _decode(bytes);
      expect(t, contains('DAILY REPORT'));
      expect(t, contains('Business Day: 2026-10-07'));
      expect(t, contains('Included in Refunds'));
      expect(_findSeq(bytes, [0x1D, 0x76, 0x30]), isFalse);
    });

    testWidgets('the real renderer build() sends reset + text + cut', (tester) async {
      final ctx = await _ctx(tester);
      final bytes = (await tester.runAsync(() => DailyReportThermalRenderer().build(ctx, _report(), _en, PrinterPaperSize.mm80, currency: 'USD')))!;
      expect(bytes.take(2), [0x1B, 0x40]);
      expect(bytes.contains(0x1D), isTrue);
      final t = _decode(bytes);
      expect(t, contains('Net cash movement'));
      expect(t, contains(r'$550.00'));
    });

    testWidgets('the riel sign routes to the existing raster pipeline: one image, black on white, then the cut', (tester) async {
      final ctx = await _ctx(tester);
      final seen = <Widget>[];
      final bytes = (await tester.runAsync(() => _fakeRaster(seen).build(ctx, _report(), _en, PrinterPaperSize.mm80, currency: 'KHR')))!;
      expect(seen, hasLength(1));
      expect(seen.single, isA<XReportThermalContent>());
      expect(_findSeq(bytes, [0x1D, 0x76, 0x30]), isTrue);
      expect(XReportThermalRenderer.needsBitmap(_doc(_report(), currency: 'KHR')), isTrue);
    });

    testWidgets('Khmer wording goes through the same raster pipeline at 80mm and at 58mm width', (tester) async {
      final ctx = await _ctx(tester);
      final seen = <Widget>[];
      await tester.runAsync(() => _fakeRaster(seen).build(ctx, _report(), _km, PrinterPaperSize.mm80, currency: 'USD'));
      expect(seen, hasLength(1));
      expect(XReportThermalRenderer.needsBitmap(_doc(_report(), labels: _km)), isTrue);
      final widths = <int>[];
      final renderer = DailyReportThermalRenderer(
        renderer: XReportThermalRenderer(rasterize: (context, content, paper) async {
          widths.add(paper.dotWidth);
          return img.Image(width: paper.dotWidth, height: 16);
        }),
      );
      await tester.runAsync(() => renderer.build(ctx, _report(), _km, PrinterPaperSize.mm58, currency: 'KHR'));
      expect(widths, [PrinterPaperSize.mm58.dotWidth]);
    });

    testWidgets('the rasterized widget has no overflow with Khmer text and big riel numbers (80mm and 58mm)', (tester) async {
      for (final paper in [PrinterPaperSize.mm80, PrinterPaperSize.mm58]) {
        final t = dailyTotalsJson(sales: 123456789);
        final doc = _doc(_report(totals: t), labels: _km, currency: 'KHR');
        tester.view.physicalSize = Size(paper.dotWidth.toDouble(), 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: XReportThermalContent(doc))),
        ));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$paper');
      }
    });

    test('the Daily print methods write only through the one serialized queue (ThermalPrinterService.printRaw)', () {
      final src = File('lib/features/pos/services/print_service.dart').readAsStringSync();
      final body = src.substring(src.indexOf('Future<void> printDailyReportThermal'), src.indexOf('Future<void> printDailyReportA4'));
      expect(body, contains('thermalPrinterServiceProvider).printRaw('));
      for (final banned in ['NetworkPrinterTransport', 'UsbPrinterTransport', 'BluetoothPrinterTransport', 'Socket', '.write(']) {
        expect(body.contains(banned), isFalse, reason: banned);
      }
    });

    testWidgets('printDailyReportThermal sends exactly one job whose bytes carry the report, from the report alone', (tester) async {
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
      await widgetRef.read(currencyCodeProvider.future);
      await tester.runAsync(() => widgetRef.read(printServiceProvider).printDailyReportThermal(ctx, _report()));
      expect(transport.jobs, hasLength(1));
      final text = _decode(transport.jobs.single);
      expect(text, contains('Cafe Test'));
      expect(text, contains('DAILY REPORT'));
      expect(RegExp(r'Total Sales \(incl\. tax\)\s+\$1,000\.00').hasMatch(text), isTrue);
      expect(transport.config!.paperSize, PrinterPaperSize.mm80);
    });
  });

  group('A4', () {
    testWidgets('a real A4 PDF: valid, A4 size, a normal day within a few pages, plain English USD is vector only', (tester) async {
      final bytes = await tester.runAsync(() => const DailyReportA4Renderer().build(_report(), _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      final text = String.fromCharCodes(bytes);
      expect(RegExp(r'/MediaBox\s*\[\s*0(\.0+)?\s+0(\.0+)?\s+595\.2[0-9]*\s+841\.8[0-9]*\s*\]').hasMatch(text), isTrue);
      expect(_pageCount(bytes), inInclusiveRange(1, 4));
      expect(_imageCount(bytes), lessThanOrEqualTo(2));
    });

    test('the tables: summary, sales, payments, refunds, repayments, cash, credit returns, shift blocks and reconciliation', () {
      final doc = _doc(_report());
      final tables = DailyReportA4Renderer.sections(doc, _en);
      final titles = tables.map((t) => t.title).toList();
      expect(titles.take(7), ['Summary', 'Sales', 'Payments Received', 'Refunds', 'Customer Repayments', 'Cash Movement', 'Credit Returns']);
      expect(titles.any((t) => t.startsWith('Shift #101')), isTrue);
      expect(titles.any((t) => t.startsWith('Shift Reconciliation')), isTrue);
      expect(tables.first.columns, ['Item', 'Amount']);
      final summary = tables.first;
      expect(summary.rows.first, ['Total Sales (incl. tax)', _usd(1000)]);
      expect(summary.boldRows, contains(0));
      final credit = tables[6];
      expect(credit.rows.map((r) => r.first), containsAll(['Returned (1)', 'Returned tax', 'Cash refunded', 'Live (1)', 'Exact date']));
      expect(credit.rows.map((r) => r.first), contains('Included in Refunds - not an additional outflow'));
      expect(credit.rows.where((r) => r.last.startsWith('-')), isEmpty);
      final recon = tables.firstWhere((t) => t.title.startsWith('Shift Reconciliation'));
      expect(recon.note, 'Drawer count facts. Not part of the daily totals.');
      expect(recon.rows.firstWhere((r) => r.first == 'Expected cash').last, _usd(650));
      expect(doc.header.map((r) => r.label), contains('Business Day: 2026-10-07'));
      expect(doc.footer, 'DAILY REPORT 2026-10-07');
    });

    test('A4 carries the same stored values as the 80mm text - one document, two renderers', () {
      final doc = _doc(_report());
      final tables = DailyReportA4Renderer.sections(doc, _en);
      final a4 = tables.expand((t) => t.rows).map((r) => r.last).where((v) => v.isNotEmpty).toSet();
      final thermal = _lines(doc);
      for (final v in a4) {
        expect(thermal, contains(v));
      }
    });

    testWidgets('automatic pagination: a long day with many methods and shifts flows onto more pages', (tester) async {
      final t = dailyTotalsJson();
      (t['payments'] as Map)['byMethod'] = [
        for (var i = 0; i < 60; i++) {'method': 'METHOD_${i}_${'LONGNAME' * 6}', 'total': 1000.0 + i, 'count': i + 1},
      ];
      final shifts = [for (var i = 0; i < 25; i++) dailyShiftJson(200 + i, slice: i.isEven)];
      final r = _report(totals: t, stores: [
        {
          'storeId': 1,
          'storeName': 'Main Store',
          'totals': t,
          'registers': [
            {'registerId': 11, 'code': 'R01', 'name': 'Front', 'totals': t, 'shifts': shifts}
          ],
          'shiftsWithoutRegister': [],
        }
      ]);
      final bytes = await tester.runAsync(() => const DailyReportA4Renderer().build(r, _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      expect(_pageCount(bytes), greaterThan(4));
    });

    testWidgets('Khmer wording and the riel sign go through the existing rasterized path; USD stays vector', (tester) async {
      final khmer = await tester.runAsync(() => const DailyReportA4Renderer().build(_report(), _km, currency: 'KHR'));
      expect(String.fromCharCodes(khmer!.sublist(0, 5)), '%PDF-');
      expect(_imageCount(khmer), greaterThan(2));
      final khr = await tester.runAsync(() => const DailyReportA4Renderer().build(_report(), _en, currency: 'KHR'));
      final usd = await tester.runAsync(() => const DailyReportA4Renderer().build(_report(), _en, currency: 'USD'));
      expect(_imageCount(khr!), greaterThan(2));
      expect(_imageCount(usd!), lessThanOrEqualTo(2));
    });

    testWidgets('an empty day, big numbers and every filter at once still build', (tester) async {
      final empty = DailyReport.fromJson({
        'financials': {'date': '2026-10-07', 'totals': <String, dynamic>{}, 'stores': []}
      });
      final a = await tester.runAsync(() => const DailyReportA4Renderer().build(empty, _en, currency: 'KHR'));
      expect(String.fromCharCodes(a!.sublist(0, 5)), '%PDF-');
      final t = dailyTotalsJson(sales: 99999999999, lateCount: 4);
      final r = _report(
        totals: t,
        filters: {'date': '2026-10-07', 'storeId': 1, 'registerId': 11, 'shiftId': 101, 'paymentMethod': 'KHQR'},
        semantics: {'sales': 'NOT_ATTRIBUTABLE', 'creditReturns': 'NOT_ATTRIBUTABLE', 'cashMovement': 'EMPTY_FOR_METHOD'},
        unassigned: {'scope': 'OUTSIDE_SELECTED_SCOPE', 'includedInTotals': false, 'totals': t, 'shifts': [dailyShiftJson(300)]},
      );
      final b = await tester.runAsync(() => const DailyReportA4Renderer().build(r, _km, currency: 'KHR'));
      expect(String.fromCharCodes(b!.sublist(0, 5)), '%PDF-');
    });
  });

  group('print action on the Daily Report screen', () {
    Future<(_FakeDailyService, _FakePrint)> pump(WidgetTester tester, {Completer<void>? gate, Object? failure}) async {
      tester.view.physicalSize = const Size(1366, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final svc = _FakeDailyService();
      final print = _FakePrint()
        ..gate = gate
        ..failure = failure;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          dailyReportServiceProvider.overrideWithValue(svc),
          currentUserProvider.overrideWithValue(kManagerUser), // printing needs REPORTS_DAILY_EXPORT (or the legacy REPORTS_VIEW)
          printServiceProvider.overrideWithValue(print),
          currencyCodeProvider.overrideWith((ref) async => 'KHR'),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: DailyReportScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      return (svc, print);
    }

    testWidgets('Print 80mm and Print A4 exist once a report is loaded', (tester) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('daily-report-print-80mm')), findsOneWidget);
      expect(find.byKey(const ValueKey('daily-report-print-a4')), findsOneWidget);
      expect(find.text('Print 80mm'), findsOneWidget);
      expect(find.text('Print A4'), findsOneWidget);
    });

    testWidgets('no print buttons while there is no report (error state)', (tester) async {
      tester.view.physicalSize = const Size(1366, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final svc = _FakeDailyService()..failure = ApiException('boom', statusCode: 500);
      await tester.pumpWidget(ProviderScope(
        overrides: [dailyReportServiceProvider.overrideWithValue(svc), currencyCodeProvider.overrideWith((ref) async => 'KHR')],
        child: const MaterialApp(localizationsDelegates: testLocalizationsDelegates, supportedLocales: testSupportedLocales, home: DailyReportScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('daily-report-print-80mm')), findsNothing);
    });

    testWidgets('one tap = one 80mm job with the very report on screen and no second query', (tester) async {
      final (svc, print) = await pump(tester);
      final shown = ProviderScope.containerOf(tester.element(find.byType(DailyReportScreen))).read(dailyReportProvider).report;
      await tester.tap(find.byKey(const ValueKey('daily-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(print.thermal, hasLength(1));
      expect(print.a4, isEmpty);
      expect(identical(print.thermal.single, shown), isTrue);
      expect(svc.calls, 1);
      expect(find.text('Print succeeded'), findsOneWidget);
    });

    testWidgets('one tap on Print A4 = one A4 job with the same report object', (tester) async {
      final (svc, print) = await pump(tester);
      final shown = ProviderScope.containerOf(tester.element(find.byType(DailyReportScreen))).read(dailyReportProvider).report;
      await tester.tap(find.byKey(const ValueKey('daily-report-print-a4')));
      await tester.pumpAndSettle();
      expect(print.a4, hasLength(1));
      expect(print.thermal, isEmpty);
      expect(identical(print.a4.single, shown), isTrue);
      expect(svc.calls, 1);
    });

    testWidgets('while a job runs both buttons are off and repeated taps add no jobs', (tester) async {
      final gate = Completer<void>();
      final (_, print) = await pump(tester, gate: gate);
      await tester.tap(find.byKey(const ValueKey('daily-report-print-80mm')));
      await tester.pump();
      expect(find.byKey(const ValueKey('daily-report-printing')), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('daily-report-print-80mm'))).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('daily-report-print-a4'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('daily-report-print-80mm')), warnIfMissed: false);
      await tester.pump();
      expect(print.thermal, hasLength(1));
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('daily-report-print-80mm'))).onPressed, isNotNull);
    });

    testWidgets('a printer failure shows the error, keeps the report and filters, refetches nothing and allows a retry', (tester) async {
      final (svc, print) = await pump(tester, failure: StateError('Printer offline'));
      await tester.tap(find.byKey(const ValueKey('daily-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Print failed'), findsOneWidget);
      expect(find.textContaining('Printer offline'), findsOneWidget);
      expect(find.byKey(const ValueKey('daily-summary-sales')), findsOneWidget);
      expect(svc.calls, 1);
      print.failure = null;
      await tester.tap(find.byKey(const ValueKey('daily-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(print.thermal, hasLength(2));
      expect(identical(print.thermal.first, print.thermal.last), isTrue); // the report object never changed
    });

    test('Daily printing is wired in only where intended: the Daily screen and the print service', () {
      final hits = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        if (f.readAsStringSync().contains('printDailyReport')) hits.add(f.path);
      }
      expect(hits.toSet(), {
        'lib/features/reports/screens/daily_report_screen.dart',
        'lib/features/pos/services/print_service.dart',
      });
    });
  });
}

class _FakeDailyService implements DailyReportService {
  int calls = 0;
  Object? failure;
  @override
  Future<DailyReport> fetch(DailyReportFilters filters) async {
    calls++;
    if (failure != null) throw failure!;
    return DailyReport.fromJson(dailyJson());
  }
}

class _FakePrint extends PrintService {
  _FakePrint() : super(ApiService(), _NoRef());
  final List<DailyReport> thermal = [];
  final List<DailyReport> a4 = [];
  Completer<void>? gate;
  Object? failure;

  @override
  Future<void> printDailyReportThermal(BuildContext context, DailyReport report) async {
    thermal.add(report);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
  }

  @override
  Future<void> printDailyReportA4(BuildContext context, DailyReport report) async {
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
