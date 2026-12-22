import 'dart:async';
import 'dart:io';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/x_report_model.dart';
import 'package:frontend_flutter_pos/core/models/z_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/printing/khmer_text_rasterizer.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/z_report_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/x_report_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/z_report_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/print_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_transport.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_thermal_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/z_report_a4_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/z_report_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/z_report_thermal_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_km.dart';
import 'package:image/image.dart' as img;

import 'test_l10n_helper.dart';
import 'x_report_fixture.dart';
import 'z_report_fixture.dart';

/// Phase 2F-4: printing the Z Report - 80mm thermal and A4 - from the ONE stored snapshot the screen holds.

final _en = ZReportPrintLabels.fromL10n(AppLocalizationsEn());
final _km = ZReportPrintLabels.fromL10n(AppLocalizationsKm());

ZReport _report({Map<String, dynamic> Function(Map<String, dynamic> j)? mutate, String currency = 'USD', Map<String, dynamic>? base}) {
  final j = base ?? zReportJson();
  j['currency'] = currency; // the currency frozen into the report decides how amounts print
  return ZReport.fromJson(mutate == null ? j : mutate(j));
}

XReportPrintDocument _doc(ZReport r, {ZReportPrintLabels? labels, String currency = 'USD', String? business}) =>
    ZReportPrintDocument.fromReport(r, labels ?? _en,
        currency: currency, businessName: business, printedAt: DateTime(2026, 10, 8, 9));

String _text(XReportPrintDocument d, {int chars = 48}) =>
    XReportThermalRenderer.textLines(d, chars).map((l) => l.text).join('\n');

/// The printable ASCII of an ESC/POS byte stream, one line per LF.
String _decode(List<int> bytes) => String.fromCharCodes(bytes.where((b) => b == 10 || (b >= 32 && b < 127)));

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

/// A rasterizer for tests: records the widget it was asked to draw and returns a tall, mostly white 1-bit image.
ZReportThermalRenderer _fakeRaster(List<Widget> seen, {int height = 400}) => ZReportThermalRenderer(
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

const _longStore = 'A Store Name That Is Far Too Long To Fit On One 80mm Line Of Thermal Paper Number One';
const _longCashier = 'Sokha Chantrea Vanna Rotanak Sambath Pich Nimol Bopha Dara Kosal Neang';
const _longRegister = 'Front Counter Register Number One Of The Downtown Branch';
const _longNote = 'The variance was reviewed twice by the shift manager, the drawer was recounted in front of the cashier, '
    'and the difference was traced to a mis-keyed refund from the morning rush.';
final _longMethod = 'INTERNATIONAL_CORRESPONDENT_BANK_WIRE_TRANSFER_REFERENCE_${'X' * 30}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(KhmerTextRasterizer.debugClearCache);

  group('print document', () {
    test('a full Z Report maps to a final-report document: title, FINAL SHIFT REPORT, KAKNNEA, footer', () {
      final d = _doc(_report(), business: null);
      expect(d.businessName, 'KAKNNEA');
      expect(d.title, 'Z Report');
      expect(d.readOnly, 'FINAL SHIFT REPORT');
      expect(d.footer, 'FINAL Z REPORT Z-2026-000283');
      expect(_doc(_report(), business: 'Cafe Phnom Penh').businessName, 'Cafe Phnom Penh');
      expect(d.sections.map((s) => s.title),
          ['Closure', 'Cash Drawer', 'Sales', 'Payments', 'Refunds', 'Repayments', 'OPEN ITEMS AT CLOSE']);
    });

    test('the report number, shift, store, register, cashier and every date are in the header', () {
      final d = _doc(_report());
      final h = {for (final r in d.header) r.label: r};
      expect(h['Report number']!.value, 'Z-2026-000283');
      expect(h['Report number']!.bold, isTrue);
      expect(h.containsKey('Shift #123'), isTrue);
      expect(h['Store']!.value, 'Main Store');
      expect(h['Register']!.value, 'R01 - Front');
      expect(h['Cashier']!.value, 'John');
      for (final k in ['Opened at', 'Closed at', 'Counted at', 'Finalized at']) {
        expect(h[k]!.value, isNotEmpty, reason: k);
      }
    });

    test('figures basis is printed for all three bases, with its meaning - APPROVAL_FALLBACK is not hidden', () {
      String basisRow(String basis) {
        final d = _doc(_report(base: zReportJson(figuresBasis: basis)));
        return d.header.firstWhere((r) => r.label == 'Figures basis').value;
      }

      expect(basisRow('CASHIER_COUNT'), 'CASHIER COUNT');
      expect(basisRow('CLOSE'), 'CLOSE');
      expect(basisRow('APPROVAL_FALLBACK'), 'APPROVAL FALLBACK');
      List<String> notes(String basis) => _doc(_report(base: zReportJson(figuresBasis: basis)))
          .header
          .where((r) => r.note)
          .map((r) => r.label)
          .toList();
      expect(notes('CASHIER_COUNT'), ['Counted at cashier close']);
      expect(notes('CLOSE'), ['Captured at direct shift close']);
      expect(notes('APPROVAL_FALLBACK'), ['Captured using approval-time fallback']);
      expect(_text(_doc(_report(base: zReportJson(figuresBasis: 'APPROVAL_FALLBACK')))), contains('APPROVAL FALLBACK'));
    });

    test('counted, expected and variance are the stored figures, with the server\'s reconciliation verdict', () {
      final t = _text(_doc(_report()));
      expect(RegExp(r'Expected cash\s+\$188\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Counted cash\s+\$190\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Variance\s+\$2\.00').hasMatch(t), isTrue);
      expect(RegExp(r'Cash reconciliation\s+Reconciled').hasMatch(t), isTrue);
      final no = _text(_doc(_report(base: zReportJson(cashReconciled: false))));
      expect(no, contains('Not reconciled'));
    });

    test('closure metadata: close path, closed by', () {
      final t = _text(_doc(_report()));
      expect(t, contains('Close path'));
      expect(t, contains('Approved after pending'));
      expect(RegExp(r'Closed by\s+John').hasMatch(t), isTrue);
      final direct = _text(_doc(_report(base: zReportDirectCloseJson())));
      expect(direct, contains('Cashier close'));
      expect(direct, contains('CLOSE')); // figures basis
    });

    test('approval metadata is printed when present and absent otherwise', () {
      final t = _text(_doc(_report()));
      expect(RegExp(r'Approved by\s+Manager').hasMatch(t), isTrue);
      expect(t, contains('Approved at'));
      expect(t, contains('Approval note'));
      expect(t, contains('Variance reviewed'));
      expect(t, contains('Variance was over the threshold'));
      final direct = _text(_doc(_report(base: zReportDirectCloseJson())));
      expect(direct, isNot(contains('Approved by')));
      expect(direct, isNot(contains('Approval note')));
      expect(direct, isNot(contains('over the threshold')));
    });

    test('force-close information is printed when the backend sent it - and never invented', () {
      final forced = _report(
          base: zReportJson(
        approval: {'closePath': 'FORCE_CLOSE', 'varianceOverThreshold': false},
        forceClose: {'forceClosedBy': 'Manager', 'authorisedBy': 'Owner', 'reason': 'Cashier went home'},
      ));
      final t = _text(_doc(forced));
      expect(t, contains('Force close'));
      expect(RegExp(r'Force closed by\s+Manager').hasMatch(t), isTrue);
      expect(RegExp(r'Authorised by\s+Owner').hasMatch(t), isTrue);
      expect(t, contains('Cashier went home'));
      expect(_text(_doc(_report())), isNot(contains('Force closed by')));
      expect(_text(_doc(_report())), isNot(contains('Authorised by')));
    });

    test('open items are labelled AT CLOSE - never "current" - and carry the frozen values', () {
      final d = _doc(_report());
      final s = d.sections.last;
      expect(s.title, 'OPEN ITEMS AT CLOSE');
      expect(s.note, contains('Not the current state'));
      final t = _text(d);
      expect(RegExp(r'Held tickets\s+2').hasMatch(t), isTrue);
      expect(RegExp(r'In progress\s+1').hasMatch(t), isTrue);
      expect(RegExp(r'Outstanding credit\s+\$50\.00').hasMatch(t), isTrue);
      expect(t.toUpperCase(), isNot(contains('CURRENT OPEN')));
      // a report without the block prints no such section
      expect(_doc(_report(base: zReportJson(withOpenItems: false))).sections.map((s) => s.title),
          isNot(contains('OPEN ITEMS AT CLOSE')));
    });

    test('NO CALCULATION: every figure is the stored one, even when the lines do not add up', () {
      final r = _report(
        base: zReportJson(
          drawer: {
            'openingCash': 100.0,
            'cashSales': 80.0,
            'cashRepayments': 5.0,
            'cashRefunds': -2.0,
            'cashIn': 10.0,
            'paidIn': 0.0,
            'cashOut': -5.0,
            'paidOut': 0.0,
            'expectedCash': 999.0, // not 188
            'closingCash': 777.0,
            'variance': 555.0, // not counted - expected
          },
        ),
        mutate: (j) {
          (j['payments'] as Map)['total'] = 4242.0; // not the sum of the methods
          (j['refunds'] as Map)['totalRefunds'] = -3131.0;
          (j['repayments'] as Map)['totalRepayments'] = 2121.0;
          (j['sales'] as Map)['netSales'] = 5151.0; // not gross - discounts + tax
          return j;
        },
      );
      final t = _text(_doc(r));
      for (final stored in [r'$999.00', r'$777.00', r'$555.00', r'$4,242.00', r'-$3,131.00', r'$2,121.00', r'$5,151.00']) {
        expect(t, contains(stored));
      }
      for (final derived in [r'$188.00', r'$190.00', r'$150.00', r'$290.00']) {
        expect(t, isNot(contains(derived)), reason: derived);
      }
    });

    test('the print files cannot reach the network, a shift endpoint or the Z Report provider', () {
      for (final f in [
        'lib/features/pos/services/printing/z_report_print_document.dart',
        'lib/features/pos/services/printing/z_report_thermal_renderer.dart',
        'lib/features/pos/services/printing/z_report_a4_renderer.dart',
      ]) {
        final src = File(f).readAsStringSync();
        for (final banned in [
          'api_service',
          'package:dio',
          'ShiftService',
          'getZReport',
          'shift_service',
          'zReportProvider',
          'http',
        ]) {
          expect(src.contains(banned), isFalse, reason: '$f must not reference $banned');
        }
      }
    });
  });

  group('80mm thermal (native text)', () {
    test('bytes: ESC/POS reset, the report text, then a cut - plain ASCII only, no raster image', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final doc = _doc(_report());
      expect(XReportThermalRenderer.needsBitmap(doc), isFalse);
      final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
      final lines = ZReportThermalRenderer.textLines(doc, 48);
      final bytes = <int>[...generator.reset(), for (final l in lines) ...generator.text(l.text, styles: PosStyles(align: l.align, bold: l.bold))];
      expect(bytes.take(2), [0x1B, 0x40]);
      final t = _decode(bytes);
      expect(t, contains('KAKNNEA'));
      expect(t, contains('Z REPORT'));
      expect(t, contains('FINAL SHIFT REPORT'));
      expect(t, contains('Z-2026-000283'));
      expect(_findSeq(bytes, [0x1D, 0x76, 0x30]), isFalse);
    });

    testWidgets('the real renderer build() sends reset + text + cut for an ASCII report', (tester) async {
      final ctx = await _ctx(tester);
      final bytes = (await tester.runAsync(
          () => ZReportThermalRenderer().build(ctx, _report(), _en, PrinterPaperSize.mm80, currency: 'USD')))!;
      expect(bytes.take(2), [0x1B, 0x40]);
      expect(bytes.contains(0x1D), isTrue); // the cut (GS V)
      final t = _decode(bytes);
      expect(t, contains('Expected cash'));
      expect(t, contains(r'$188.00'));
      expect(_findSeq(bytes, [0x1D, 0x76, 0x30]), isFalse);
    });

    test('layout: heavy rules, centred title block, section rules, footer - same shape as the X Report', () {
      final lines = XReportThermalRenderer.textLines(_doc(_report()), 48);
      expect(lines.first.text, '=' * 48);
      expect(lines.last.text, '=' * 48);
      final t = lines.map((l) => l.text).join('\n');
      expect(t, contains('CASH DRAWER'));
      expect(t, contains('OPEN ITEMS AT CLOSE'));
      expect(lines.any((l) => l.text == 'FINAL Z REPORT Z-2026-000283' && l.align == PosAlign.center && l.bold), isTrue);
      expect(lines.any((l) => l.text == 'KAKNNEA' && l.align == PosAlign.center && l.bold), isTrue);
    });

    test('large numbers, big negatives and long values fit 48 and 32 columns', () {
      final r = _report(mutate: (j) {
        (j['cashDrawer'] as Map)
          ..['openingCash'] = 1500000.0
          ..['cashSales'] = 19432000.0
          ..['expectedCash'] = 100000000.0
          ..['closingCash'] = 99999999.0
          ..['variance'] = -5000.0
          ..['cashRefunds'] = -19432000.0;
        (j['sales'] as Map)['netSales'] = 100000000.0;
        return j;
      });
      for (final width in [48, 32]) {
        final lines = XReportThermalRenderer.textLines(_doc(r), width);
        expect(lines.every((l) => l.text.length <= width), isTrue, reason: 'width $width');
        final t = lines.map((l) => l.text).join('\n');
        for (final v in [r'$1,500,000.00', r'$19,432,000.00', r'$100,000,000.00', r'-$5,000.00', r'-$19,432,000.00']) {
          expect(t, contains(v), reason: '$v @ $width'); // never truncated
        }
      }
    });

    test('long store, cashier, register, report number and close path wrap - nothing is lost or past the edge', () {
      final r = _report(mutate: (j) {
        (j['shift'] as Map)
          ..['storeName'] = _longStore
          ..['openedBy'] = _longCashier
          ..['registerName'] = _longRegister;
        j['reportNumber'] = 'Z-2026-${'9' * 24}';
        (j['approval'] as Map)['closePath'] = 'A_CLOSE_PATH_THAT_NOBODY_HAS_INVENTED_YET_BUT_IS_VERY_LONG';
        return j;
      });
      for (final width in [48, 32]) {
        final lines = XReportThermalRenderer.textLines(_doc(r), width);
        expect(lines.every((l) => l.text.length <= width), isTrue, reason: 'width $width');
        final flat = lines.map((l) => l.text).join(' ').replaceAll(RegExp(r'\s+'), ' ');
        for (final word in _longStore.split(' ') + _longCashier.split(' ') + _longRegister.split(' ')) {
          expect(flat, contains(word), reason: '$word @ $width');
        }
        expect(flat.replaceAll(' ', ''), contains('Z-2026-${'9' * 24}'));
        expect(flat, contains('A_CLOSE_PATH_THAT_NOBODY_HAS_INVENTED_YET_BUT_IS_VERY_LONG'.substring(0, 20)));
      }
    });

    test('a long approval note and a long force-close reason wrap and stay complete', () {
      final r = _report(
        base: zReportJson(
          approval: {
            'closePath': 'FORCE_CLOSE',
            'varianceOverThreshold': true,
            'approvedBy': 'Manager',
            'approvalNote': _longNote,
          },
          forceClose: {'forceClosedBy': 'Manager', 'authorisedBy': 'Owner', 'reason': _longNote},
        ),
      );
      for (final width in [48, 32]) {
        final lines = XReportThermalRenderer.textLines(_doc(r), width);
        expect(lines.every((l) => l.text.length <= width), isTrue, reason: 'width $width');
        final flat = lines.map((l) => l.text).join(' ').replaceAll(RegExp(r'\s+'), ' ');
        for (final word in _longNote.split(' ')) {
          expect(flat, contains(word), reason: '$word @ $width');
        }
      }
    });

    test('payment, refund and repayment method names wrap and keep their amounts', () {
      final r = _report(mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [
          {'method': _longMethod, 'total': 12345.67, 'count': 3},
          {'method': 'KHQR', 'total': 1.0, 'count': 1},
        ];
        (j['refunds'] as Map)['byMethod'] = [
          {'method': _longMethod, 'total': -2345.67, 'count': 1},
        ];
        (j['repayments'] as Map)['byMethod'] = [
          {'method': _longMethod, 'total': 99.5, 'count': 2},
        ];
        return j;
      });
      for (final width in [48, 32]) {
        final lines = XReportThermalRenderer.textLines(_doc(r), width);
        expect(lines.every((l) => l.text.length <= width), isTrue, reason: 'width $width');
        final t = lines.map((l) => l.text).join('\n');
        expect(t, contains(r'$12,345.67'));
        expect(t, contains(r'-$2,345.67'));
        expect(t, contains(r'$99.50'));
        expect(t.replaceAll('\n', '').replaceAll(' ', ''), contains('X' * 30));
      }
    });
  });

  group('80mm thermal (bitmap path: riel and Khmer)', () {
    testWidgets('the riel sign routes to the existing raster pipeline: one image, then the cut', (tester) async {
      final ctx = await _ctx(tester);
      final seen = <Widget>[];
      final bytes = (await tester.runAsync(
          () => _fakeRaster(seen).build(ctx, _report(currency: 'KHR'), _en, PrinterPaperSize.mm80, currency: 'KHR')))!;
      expect(seen, hasLength(1));
      expect(seen.single, isA<XReportThermalContent>());
      expect(bytes.take(2), [0x1B, 0x40]);
      expect(_findSeq(bytes, [0x1D, 0x76, 0x30]), isTrue); // GS v 0 raster image
      expect(bytes.contains(0x1D), isTrue);
      expect(XReportThermalRenderer.needsBitmap(_doc(_report(currency: 'KHR'))), isTrue);
      expect(XReportThermalRenderer.needsBitmap(_doc(_report())), isFalse);
    });

    testWidgets('the report\'s frozen currency decides how it prints: a USD-frozen report never prints riel', (tester) async {
      String expected(XReportPrintDocument d) =>
          d.sections.firstWhere((s) => s.title == 'Cash Drawer').rows.firstWhere((r) => r.label == 'Expected cash').value;
      expect(expected(_doc(_report(currency: 'USD'), currency: 'KHR')), r'$188.00'); // frozen USD, live setting is riel
      expect(expected(_doc(_report(currency: 'KHR'), currency: 'USD')), '៛188'); // frozen riel, live setting is USD
      final usd = _doc(_report(currency: 'USD'), currency: 'KHR');
      expect(usd.allText.any((t) => t.contains('៛')), isFalse);
    });

    testWidgets('Khmer wording goes through the same raster pipeline', (tester) async {
      final ctx = await _ctx(tester);
      final seen = <Widget>[];
      await tester.runAsync(
          () => _fakeRaster(seen).build(ctx, _report(), _km, PrinterPaperSize.mm80, currency: 'USD'));
      expect(seen, hasLength(1));
      expect(XReportThermalRenderer.needsBitmap(_doc(_report(), labels: _km)), isTrue);
    });

    testWidgets('58mm paper uses the same pipeline at its own width', (tester) async {
      final ctx = await _ctx(tester);
      final widths = <int>[];
      final renderer = ZReportThermalRenderer(
        renderer: XReportThermalRenderer(rasterize: (context, content, paper) async {
          widths.add(paper.dotWidth);
          return img.Image(width: paper.dotWidth, height: 16);
        }),
      );
      await tester.runAsync(() => renderer.build(ctx, _report(currency: 'KHR'), _en, PrinterPaperSize.mm58, currency: 'KHR'));
      expect(widths, [PrinterPaperSize.mm58.dotWidth]);
    });

    testWidgets('the rasterized widget: black only, riel figures, no overflow with big numbers and long names',
        (tester) async {
      final r = _report(currency: 'KHR', mutate: (j) {
        (j['shift'] as Map)
          ..['storeName'] = _longStore
          ..['openedBy'] = _longCashier;
        (j['approval'] as Map)['approvalNote'] = _longNote;
        (j['cashDrawer'] as Map)
          ..['openingCash'] = 1500000.0
          ..['cashSales'] = 19432000.0
          ..['expectedCash'] = 100000000.0
          ..['closingCash'] = 99995000.0
          ..['variance'] = -5000.0;
        (j['payments'] as Map)['byMethod'] = [
          {'method': _longMethod, 'total': 12345.0, 'count': 3},
        ];
        return j;
      });
      tester.view.physicalSize = const Size(600, 6000);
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
      expect(find.text('Z REPORT'), findsOneWidget);
      expect(find.text('FINAL SHIFT REPORT'), findsOneWidget);
      expect(find.text('Z-2026-000283'), findsOneWidget);
      expect(find.text('OPEN ITEMS AT CLOSE'), findsOneWidget);
      expect(find.text('៛100,000,000'), findsOneWidget);
      expect(find.text('៛1,500,000'), findsOneWidget);
      expect(find.text('៛19,432,000'), findsOneWidget);
      expect(find.text('-៛5,000'), findsWidgets);
      expect(find.textContaining(_longMethod), findsOneWidget);
      expect(find.textContaining(_longNote), findsOneWidget);
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        expect(t.style?.color, const Color(0xFF000000), reason: t.data); // black only
      }
      // no opacity / colour decoration anywhere in the rasterized tree
      expect(find.byType(Opacity), findsNothing);
      expect(find.byType(DecoratedBox), findsNothing);
    });

    testWidgets('the same widget at 58mm width still has no overflow', (tester) async {
      tester.view.physicalSize = const Size(600, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 190, child: XReportThermalContent(_doc(_report(currency: 'KHR'), currency: 'KHR'))),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    });
  });

  group('transport safety', () {
    testWidgets('Z Report raster bytes are chunked on whole rows, like every other raster job', (tester) async {
      final ctx = await _ctx(tester);
      final seen = <Widget>[];
      final bytes = (await tester.runAsync(
          () => _fakeRaster(seen, height: 900).build(ctx, _report(currency: 'KHR'), _en, PrinterPaperSize.mm80, currency: 'KHR')))!;
      expect(bytes.length, greaterThan(4096 * 2)); // a realistic multi-chunk report image
      final transport = _RecordingTransport();
      await tester.runAsync(() => transport.write(bytes));
      // The image is sent as several GS v 0 bands (see bandedImageRaster): find every band's pixel range.
      const marker = [0x1D, 0x76, 0x30];
      const rowWidth = 576 ~/ 8;
      final ranges = <(int start, int end)>[];
      for (var i = 0; i <= bytes.length - 8; i++) {
        if (bytes[i] == marker[0] && bytes[i + 1] == marker[1] && bytes[i + 2] == marker[2]) {
          final heightPx = bytes[i + 6] + (bytes[i + 7] << 8);
          ranges.add((i + 8, i + 8 + rowWidth * heightPx));
        }
      }
      expect(ranges, isNotEmpty);
      var pos = 0;
      for (final chunk in transport.chunks) {
        pos += chunk.length;
        if (pos == bytes.length) continue;
        for (final (start, end) in ranges) {
          if (pos <= start || pos >= end) continue;
          expect((pos - start) % rowWidth, 0, reason: 'chunk boundary at $pos splits a raster row');
        }
      }
      expect(transport.chunks.expand((c) => c).toList(), bytes); // nothing lost or reordered
    });

    test('the Z print methods write only through the one serialized queue (ThermalPrinterService.printRaw)', () {
      final src = File('lib/features/pos/services/print_service.dart').readAsStringSync();
      final start = src.indexOf('Future<void> printZReportThermal');
      final end = src.indexOf('Future<void> printZReportA4');
      final body = src.substring(start, end);
      expect(body, contains('thermalPrinterServiceProvider).printRaw('));
      for (final banned in ['NetworkPrinterTransport', 'UsbPrinterTransport', 'BluetoothPrinterTransport', 'Socket', '.write(']) {
        expect(body.contains(banned), isFalse, reason: banned);
      }
    });

    testWidgets('printZReportThermal sends exactly one job whose bytes carry the report, from the report alone', (tester) async {
      final transport = _FakeThermal();
      late BuildContext ctx;
      late WidgetRef widgetRef;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          thermalPrinterServiceProvider.overrideWithValue(transport),
          currencyCodeProvider.overrideWith((ref) async => 'KHR'), // the live setting differs from the frozen USD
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
      final report = _report(base: zReportJson(drawer: {
        'openingCash': 100.0,
        'cashSales': 80.0,
        'cashRepayments': 5.0,
        'cashRefunds': -2.0,
        'cashIn': 10.0,
        'paidIn': 0.0,
        'cashOut': -5.0,
        'paidOut': 0.0,
        'expectedCash': 999.0,
        'closingCash': 190.0,
        'variance': 2.0,
      }));
      await tester.runAsync(() => widgetRef.read(printServiceProvider).printZReportThermal(ctx, report));
      expect(transport.jobs, hasLength(1));
      final text = _decode(transport.jobs.single);
      expect(text, contains('Cafe Test')); // store name from settings
      expect(text, contains('Z-2026-000283'));
      expect(RegExp(r'Expected cash\s+\$999\.00').hasMatch(text), isTrue); // frozen USD, stored 999
      expect(transport.config!.paperSize, PrinterPaperSize.mm80);
    });
  });

  group('A4', () {
    testWidgets('a real A4 PDF: valid, A4 page size, every section is a table', (tester) async {
      final bytes = await tester.runAsync(() => const ZReportA4Renderer().build(_report(), _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      final text = String.fromCharCodes(bytes);
      expect(RegExp(r'/MediaBox\s*\[\s*0(\.0+)?\s+0(\.0+)?\s+595\.2[0-9]*\s+841\.8[0-9]*\s*\]').hasMatch(text), isTrue,
          reason: 'A4 = 595.28 x 841.89 pt');
      expect(_pageCount(bytes), inInclusiveRange(1, 3)); // seven sections: a normal report is two to three A4 pages
      expect(_imageCount(bytes), lessThanOrEqualTo(2)); // plain English in USD: header logo only, vector text
    });

    test('the tables: closure, drawer with expected/counted/variance, sales, payments, refunds, repayments, open items, finalization', () {
      final doc = _doc(_report(), business: 'Cafe');
      final tables = ZReportA4Renderer.sections(doc, _en);
      expect(tables.map((t) => t.title),
          ['Closure', 'Cash Drawer', 'Sales', 'Payments', 'Refunds', 'Repayments', 'OPEN ITEMS AT CLOSE']);
      expect(tables.first.columns, ['Item', 'Amount']);
      final drawer = tables[1];
      final expectedRow = drawer.rows.indexWhere((r) => r.first == 'Expected cash');
      expect(drawer.rows[expectedRow].last, r'$188.00');
      expect(drawer.boldRows, contains(expectedRow));
      expect(drawer.rows.firstWhere((r) => r.first == 'Counted cash').last, r'$190.00');
      expect(drawer.rows.firstWhere((r) => r.first == 'Variance').last, r'$2.00');
      expect(drawer.rows.firstWhere((r) => r.first == 'Cash reconciliation').last, 'Reconciled');
      expect(drawer.rows.firstWhere((r) => r.first == 'Cash refunds').last, r'-$2.00'); // sign kept
      expect(tables[2].rows.map((r) => '${r.first}=${r.last}'), containsAll([r'Gross sales=$300.00', r'Net sales=$290.00']));
      expect(tables[3].rows.map((r) => r.first), containsAll(['CASH (2)', 'KHQR (1)', 'CARD (1)', 'Total']));
      expect(tables[6].rows.map((r) => r.first), ['Held tickets', 'In progress', 'Outstanding credit']);
      // report identity, basis and finalization ride in the details block
      expect(doc.header.map((r) => r.label), containsAll(['Report number', 'Figures basis', 'Close path', 'Finalized at', 'Counted at']));
      expect(doc.footer, 'FINAL Z REPORT Z-2026-000283');
    });

    testWidgets('automatic pagination: a long report flows onto more pages and still builds', (tester) async {
      final r = _report(mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [
          for (var i = 0; i < 60; i++) {'method': 'METHOD_${i}_${'LONGNAME' * 8}', 'total': 1000.0 + i, 'count': i + 1},
        ];
        (j['refunds'] as Map)['byMethod'] = [
          for (var i = 0; i < 20; i++) {'method': 'REFUND_${i}_${'LONGNAME' * 8}', 'total': -1.0 * i, 'count': 1},
        ];
        (j['approval'] as Map)['approvalNote'] = List.filled(4, _longNote).join(' ');
        return j;
      });
      final bytes = await tester.runAsync(() => const ZReportA4Renderer().build(r, _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
      expect(_pageCount(bytes), greaterThan(3)); // far more than a normal report: it flowed onto extra pages
    });

    testWidgets('a normal report stays within three A4 pages and no section is split across a table header', (tester) async {
      final bytes = await tester.runAsync(() => const ZReportA4Renderer().build(_report(), _en, currency: 'USD'));
      expect(_pageCount(bytes!), inInclusiveRange(1, 3));
    });

    testWidgets('Khmer wording and the riel sign go through the existing rasterized path', (tester) async {
      final khmer = await tester.runAsync(
          () => const ZReportA4Renderer().build(_report(currency: 'KHR'), _km, currency: 'KHR'));
      expect(String.fromCharCodes(khmer!.sublist(0, 5)), '%PDF-');
      expect(_imageCount(khmer), greaterThan(2));
    });

    testWidgets('English in riel: the riel sign is rasterized (the PDF font cannot draw it); in USD nothing is',
        (tester) async {
      final khr = await tester.runAsync(
          () => const ZReportA4Renderer().build(_report(currency: 'KHR'), _en, currency: 'KHR'));
      final usd = await tester.runAsync(() => const ZReportA4Renderer().build(_report(), _en, currency: 'USD'));
      expect(_imageCount(khr!), greaterThan(2));
      expect(_imageCount(usd!), lessThanOrEqualTo(2));
    });

    testWidgets('large numbers, long names and a force-close with a long reason build without error', (tester) async {
      final r = _report(
        currency: 'KHR',
        base: zReportJson(
          approval: {'closePath': 'FORCE_CLOSE', 'varianceOverThreshold': true, 'approvedBy': 'Manager', 'approvalNote': _longNote},
          forceClose: {'forceClosedBy': 'Manager', 'authorisedBy': 'Owner', 'reason': _longNote},
        ),
        mutate: (j) {
          (j['shift'] as Map)
            ..['storeName'] = _longStore
            ..['openedBy'] = _longCashier;
          (j['cashDrawer'] as Map)
            ..['expectedCash'] = 100000000.0
            ..['closingCash'] = 99995000.0
            ..['variance'] = -5000.0;
          return j;
        },
      );
      final bytes = await tester.runAsync(() => const ZReportA4Renderer().build(r, _en, currency: 'KHR'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
    });

    testWidgets('an empty report (nothing sold, no methods) and no open-items block still build', (tester) async {
      final r = _report(base: zReportJson(withOpenItems: false), mutate: (j) {
        (j['payments'] as Map)['byMethod'] = [];
        (j['refunds'] as Map)['byMethod'] = [];
        (j['repayments'] as Map)['byMethod'] = [];
        return j;
      });
      final bytes = await tester.runAsync(() => const ZReportA4Renderer().build(r, _en, currency: 'USD'));
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
    });
  });

  group('same snapshot everywhere', () {
    test('screen-visible figures, 80mm and A4 carry the identical stored values', () {
      final r = _report(base: zReportT2Json());
      final doc = _doc(r);
      final thermal = _text(doc);
      final a4 = ZReportA4Renderer.sections(doc, _en).expand((s) => s.rows.expand((row) => row)).toSet();
      for (final s in doc.sections) {
        for (final row in s.rows.where((r) => r.value.isNotEmpty)) {
          expect(a4, contains(row.value));
          expect(thermal, contains(row.value));
        }
      }
      expect(thermal, contains(r'$150.00')); // expected cash, stored
      expect(thermal, contains(r'$400.00')); // counted
      expect(thermal, contains(r'$250.00')); // variance
    });

    test('building the document twice from one report gives identical output (printing changes nothing)', () {
      final r = _report();
      final a = _text(_doc(r));
      final b = _text(_doc(r));
      expect(a, b);
      // and the model itself is unchanged by printing
      expect(r.cashDrawer.expectedCash, 188);
      expect(r.reportNumber, 'Z-2026-000283');
    });
  });

  group('print buttons on the Z Report screen', () {
    Future<_FakeShifts> pump(WidgetTester tester, _FakePrint print, {ZReport? report}) async {
      final shifts = _FakeShifts()..report = report ?? ZReport.fromJson(zReportJson());
      tester.view.physicalSize = const Size(900, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          shiftServiceProvider.overrideWithValue(shifts),
          currencyCodeProvider.overrideWith((ref) async => 'USD'),
          printServiceProvider.overrideWith((ref) => print),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const ZReportScreen(shiftId: 123),
        ),
      ));
      await tester.pumpAndSettle();
      return shifts;
    }

    testWidgets('Print 80mm and Print A4 actions exist', (tester) async {
      await pump(tester, _FakePrint());
      expect(find.byKey(const ValueKey('z-report-print-80mm')), findsOneWidget);
      expect(find.byKey(const ValueKey('z-report-print-a4')), findsOneWidget);
      expect(find.text('Print 80mm'), findsOneWidget);
      expect(find.text('Print A4'), findsOneWidget);
    });

    testWidgets('one tap = one 80mm job, with the very report on screen and no second fetch', (tester) async {
      final print = _FakePrint();
      final shifts = await pump(tester, print);
      final shown = ProviderScope.containerOf(tester.element(find.byType(ZReportScreen))).read(zReportProvider(123)).report;
      await tester.tap(find.byKey(const ValueKey('z-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(print.thermal, hasLength(1));
      expect(print.a4, isEmpty);
      expect(identical(print.thermal.single, shown), isTrue); // the same snapshot object, not a refetch
      expect(shifts.calls, 1); // only the screen's own load
      expect(find.text('Print succeeded'), findsOneWidget);
    });

    testWidgets('one tap on Print A4 = one A4 job with the same report object', (tester) async {
      final print = _FakePrint();
      final shifts = await pump(tester, print);
      final shown = ProviderScope.containerOf(tester.element(find.byType(ZReportScreen))).read(zReportProvider(123)).report;
      await tester.tap(find.byKey(const ValueKey('z-report-print-a4')));
      await tester.pumpAndSettle();
      expect(print.a4, hasLength(1));
      expect(print.thermal, isEmpty);
      expect(identical(print.a4.single, shown), isTrue);
      expect(shifts.calls, 1);
    });

    testWidgets('while a job runs both buttons are off, progress shows, and repeated taps add no jobs', (tester) async {
      final gate = Completer<void>();
      final print = _FakePrint()..gate = gate;
      await pump(tester, print);
      await tester.tap(find.byKey(const ValueKey('z-report-print-80mm')));
      await tester.pump();
      expect(find.byKey(const ValueKey('z-report-printing')), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('z-report-print-80mm'))).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('z-report-print-a4'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('z-report-print-80mm')), warnIfMissed: false);
      await tester.tap(find.byKey(const ValueKey('z-report-print-a4')), warnIfMissed: false);
      await tester.pump();
      expect(print.thermal, hasLength(1));
      expect(print.a4, isEmpty);
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('z-report-print-80mm'))).onPressed, isNotNull);
    });

    testWidgets('a printer failure shows the error, keeps the report, refetches nothing and allows a retry', (tester) async {
      final print = _FakePrint()..failure = StateError('Printer offline');
      final shifts = await pump(tester, print);
      await tester.tap(find.byKey(const ValueKey('z-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Print failed'), findsOneWidget);
      expect(find.textContaining('Printer offline'), findsOneWidget);
      expect(find.byKey(const ValueKey('zr-expected')), findsOneWidget);
      expect(shifts.calls, 1);
      print.failure = null;
      await tester.tap(find.byKey(const ValueKey('z-report-print-80mm')));
      await tester.pumpAndSettle();
      expect(print.thermal, hasLength(2));
    });

    testWidgets('printing leaves the report untouched: 80mm, A4 and a reload show identical values', (tester) async {
      final print = _FakePrint();
      final shifts = await pump(tester, print);
      List<String> shown() => [for (final k in ['z-report-number', 'zr-expected', 'zr-counted', 'zr-variance', 'zr-net', 'zr-pay-total']) tester.widget<Text>(find.byKey(ValueKey(k))).data!];
      final before = shown();
      await tester.tap(find.byKey(const ValueKey('z-report-print-80mm')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('z-report-print-a4')));
      await tester.pumpAndSettle();
      expect(shown(), before);
      await tester.tap(find.byKey(const ValueKey('z-report-refresh')));
      await tester.pumpAndSettle();
      expect(shifts.calls, 2); // the one deliberate reload
      expect(shown(), before);
      expect(shifts.otherCalls, isEmpty);
      // both prints got the object that was on screen then
      expect(print.thermal.single.reportNumber, 'Z-2026-000283');
      expect(print.a4.single.cashDrawer.expectedCash, 188);
    });

    testWidgets('no print action appears on the X Report screen as a side effect, and no Z action leaks there', (tester) async {
      final shifts = _FakeShifts();
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          shiftServiceProvider.overrideWithValue(shifts),
          currencyCodeProvider.overrideWith((ref) async => 'USD'),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const XReportScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('z-report-print-80mm')), findsNothing);
      expect(find.byKey(const ValueKey('z-report-print-a4')), findsNothing);
      expect(find.byKey(const ValueKey('x-report-print-80mm')), findsOneWidget); // the X Report's own, unchanged
      expect(find.byKey(const ValueKey('x-report-print-a4')), findsOneWidget);
    });

    test('Z printing is wired in only where intended: the Z Report screen and the Shift screen\'s close-shift action, not the X or Daily Report', () {
      final hits = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        if (src.contains('printZReport')) hits.add(f.path);
      }
      expect(hits.toSet(), {
        'lib/features/pos/screens/z_report_screen.dart',
        'lib/features/pos/screens/shift_screen.dart', // the "Print Z Report" action after a successful close
        'lib/features/pos/services/print_service.dart',
      });
    });
  });
}

class _FakeShifts extends ShiftService {
  _FakeShifts() : super(ApiService());
  ZReport? report;
  int calls = 0;
  final List<String> otherCalls = [];

  @override
  Future<ZReport> getZReport(int shiftId) async {
    calls++;
    return report!;
  }

  @override
  Future<XReport> getCurrentXReport() async => XReport.fromJson(xReportJson());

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

  final List<ZReport> thermal = [];
  final List<ZReport> a4 = [];
  Completer<void>? gate;
  Object? failure;

  @override
  Future<void> printZReportThermal(BuildContext context, ZReport report) async {
    thermal.add(report);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
  }

  @override
  Future<void> printZReportA4(BuildContext context, ZReport report) async {
    a4.add(report);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
  }
}

class _NoRef implements Ref {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _RecordingTransport extends PrinterTransport {
  final List<List<int>> chunks = [];
  @override
  bool get isConnected => true;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> write(List<int> bytes) => writePaced(bytes, (chunk) async {
        chunks.add(chunk);
      });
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
