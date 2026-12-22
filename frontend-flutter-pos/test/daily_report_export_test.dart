import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/models/daily_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/printing/khmer_text_rasterizer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/daily_report_print_document.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/reports/providers/daily_report_provider.dart';
import 'package:frontend_flutter_pos/features/reports/screens/daily_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/services/daily_report_csv.dart';
import 'package:frontend_flutter_pos/features/reports/services/daily_report_export_service.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_file_saver.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_km.dart';

import 'daily_report_fixture.dart';
import 'test_l10n_helper.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'fixtures/role_permissions.dart';

/// Phase 2G-7: exporting the Daily Report as CSV and PDF from the ONE report the Daily screen holds.

final _en = DailyReportPrintLabels.fromL10n(AppLocalizationsEn());
final _km = DailyReportPrintLabels.fromL10n(AppLocalizationsKm());
final _at = DateTime(2026, 10, 8, 9);

DailyReport _report({
  Map<String, dynamic>? totals,
  Map<String, dynamic>? filters,
  Map<String, dynamic>? semantics,
  List<dynamic>? stores,
  Map<String, dynamic>? unassigned,
}) =>
    DailyReport.fromJson(dailyJson(totals: totals, filters: filters, semantics: semantics, stores: stores, unassigned: unassigned));

/// A small RFC 4180 reader so the tests read the file the way a spreadsheet does.
List<List<String>> _parse(String csv) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < csv.length; i++) {
    final c = csv[i];
    if (quoted) {
      if (c == '"' && i + 1 < csv.length && csv[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (c == '"') {
        quoted = false;
      } else {
        cell.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\r' && i + 1 < csv.length && csv[i + 1] == '\n') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
      i++;
    } else {
      cell.write(c);
    }
  }
  row.add(cell.toString());
  rows.add(row);
  return rows;
}

List<List<String>> _csv(DailyReport r, {DailyReportPrintLabels? labels, String currency = 'KHR'}) =>
    _parse(DailyReportCsv.build(r, labels ?? _en, currency: currency, printedAt: _at));

/// The rows of one section: after its title row, up to the next blank row.
List<List<String>> _section(List<List<String>> rows, String title) {
  final start = rows.indexWhere((r) => r.length == 1 && r.first == title.toUpperCase());
  expect(start, isNonNegative, reason: 'section $title');
  final out = <List<String>>[];
  for (var i = start + 1; i < rows.length && !(rows[i].length == 1 && rows[i].first.isEmpty); i++) {
    out.add(rows[i]);
  }
  return out;
}

Map<String, String> _kv(List<List<String>> rows) => {for (final r in rows.where((r) => r.length >= 2)) r.first: r.last};

int _pageCount(List<int> bytes) => RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length;
int _imageCount(List<int> bytes) =>
    RegExp(r'/Subtype\s*/Image').allMatches(String.fromCharCodes(bytes)).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(KhmerTextRasterizer.debugClearCache);

  group('CSV', () {
    test('header/context: title, business day, scope spelled out as All..., method All, currency, timezone', () {
      final rows = _csv(_report());
      expect(rows.first, ['DAILY REPORT']);
      final ctx = _kv(rows.take(9).toList());
      expect(ctx['Business Day'], '2026-10-07');
      expect(ctx['Store'], 'All Stores');
      expect(ctx['Register'], 'All Registers');
      expect(ctx['Shift'], 'All Shifts');
      expect(ctx['Payment method'], 'All');
      expect(ctx['Currency'], 'KHR');
      expect(ctx['Timezone'], 'Asia/Phnom_Penh');
      expect(ctx['Generated'], isNotEmpty);
    });

    test('a scoped report names the store, register, shift and payment method', () {
      final ctx = _kv(_csv(_report(filters: {'date': '2026-10-07', 'storeId': 1, 'registerId': 11, 'shiftId': 101, 'paymentMethod': 'CASH'})).take(9).toList());
      expect(ctx['Store'], 'Main Store');
      expect(ctx['Register'], 'Front');
      expect(ctx['Shift'], '#101 - John');
      expect(ctx['Payment method'], 'CASH');
    });

    test('summary and sales carry the backend figures as plain numbers', () {
      final rows = _csv(_report());
      expect(_section(rows, 'Summary'), [
        ['Metric', 'Amount'],
        ['Total Sales (incl. tax)', '1000'],
        ['Payments Received', '800'],
        ['Refunds', '-10'],
        ['Customer Repayments', '65'],
        ['Cash Movement', '550'],
      ]);
      final sales = _kv(_section(rows, 'Sales'));
      expect(sales['Gross Sales'], '1100');
      expect(sales['Discounts'], '100');
      expect(sales['Before Tax'], '910');
      expect(sales['Tax'], '90');
      expect(sales['Total Sales (incl. tax)'], '1000');
      expect(sales['Sales count'], '3');
    });

    test('payments, refunds and repayments: one row per method with its count, then the server totals', () {
      final rows = _csv(_report());
      expect(_section(rows, 'Payments Received'), [
        ['Method', 'Count', 'Amount'],
        ['CASH', '2', '500'],
        ['KHQR', '1', '300'],
        ['Cash', '', '500'],
        ['Non-cash', '', '300'],
        ['Total', '', '800'],
      ].map((r) => r).toList().sublist(0, 3) + [
        ['Cash', '', '500'],
        ['Non-cash', '', '300'],
        ['Total', '', '800'],
      ]);
      final refunds = _section(rows, 'Refunds');
      expect(refunds.any((r) => r.first == 'Money paid back to customers'), isTrue);
      expect(refunds.firstWhere((r) => r.first == 'CASH'), ['CASH', '1', '-10']);
      expect(refunds.firstWhere((r) => r.first == 'Total').last, '-10');
      final rep = _section(rows, 'Customer Repayments');
      expect(rep.firstWhere((r) => r.first == 'CASH'), ['CASH', '1', '60']);
      expect(rep.firstWhere((r) => r.first == 'CARD'), ['CARD', '1', '5']);
      expect(rep.firstWhere((r) => r.first == 'Total').last, '65');
    });

    test('cash movement is the backend ledger, net as sent', () {
      final cash = _kv(_section(_csv(_report()), 'Cash Movement'));
      expect(cash['Cash sales'], '500');
      expect(cash['Cash repayments'], '60');
      expect(cash['Cash refunds'], '-10');
      expect(cash['Net cash movement'], '550');
    });

    test('CRITICAL credit return: refund -10 and cash refunded 10 are related by the server flags - no second outflow, no -20', () {
      final rows = _csv(_report());
      final credit = _section(rows, 'Credit Returns');
      final kv = _kv(credit);
      expect(kv['Cash refunded'], '10');
      expect(kv['Included in refunds'], 'true');
      expect(kv['Additional cash outflow'], 'false');
      expect(kv['Accounting note'], 'Included in Refunds - not an additional outflow');
      expect(kv['Returned'], '50');
      expect(kv['Returned tax'], '4');
      expect(credit.expand((r) => r).where((c) => c.startsWith('-')), isEmpty, reason: 'no negative amount in the credit-return block');
      // refunds -10 is where the outflow lives; cash movement is the server's 550 and nothing reads -20 or 540
      expect(_section(rows, 'Refunds').firstWhere((r) => r.first == 'CASH'), ['CASH', '1', '-10']);
      final all = rows.expand((r) => r).toList();
      expect(all, isNot(contains('-20')));
      expect(all, isNot(contains('540')));
    });

    test('the note is exported only when the server says so', () {
      final j = dailyJson();
      ((j['financials'] as Map)['totals']['creditReturns'] as Map).remove('cashRefundAccounting');
      final kv = _kv(_section(_csv(DailyReport.fromJson(j)), 'Credit Returns'));
      expect(kv.containsKey('Accounting note'), isFalse);
      expect(kv.containsKey('Included in refunds'), isFalse);
    });

    test('credit-return sources keep the backend codes: LIVE, BACKFILL_AUDIT, BACKFILL_UNDATED with their precision', () {
      for (final c in [('LIVE', 'EXACT'), ('BACKFILL_AUDIT', 'EXACT'), ('BACKFILL_UNDATED', 'SALE_DAY_FALLBACK')]) {
        final rows = _csv(_report(totals: dailyTotalsJson(crSource: c.$1, crPrecision: c.$2)));
        expect(rows.any((r) => r.length >= 6 && r[0] == c.$1 && r[1] == c.$2 && r[2] == '1' && r[3] == '50'), isTrue, reason: c.$1);
      }
    });

    test('a payment-method filter: the context says CASH and the notes say sales / credit returns are not filtered', () {
      final rows = _csv(_report(
        filters: {'date': '2026-10-07', 'paymentMethod': 'CASH'},
        semantics: {'sales': 'NOT_ATTRIBUTABLE', 'creditReturns': 'NOT_ATTRIBUTABLE', 'payments': 'FILTERED', 'cashMovement': 'PAYMENT_EVENTS_ONLY'},
      ));
      expect(_kv(rows.take(9).toList())['Payment method'], 'CASH');
      expect(_section(rows, 'Sales').first, ['All sales - not filtered by payment method']);
      expect(_section(rows, 'Credit Returns').first, ['All credit returns - not filtered by payment method']);
      expect(_section(rows, 'Cash Movement').first, ['Cash payment events only']);
      final plain = _csv(_report());
      expect(_section(plain, 'Sales').first, ['Metric', 'Amount']);
    });

    test('unassigned is never dropped: INCLUDED and OUTSIDE_SELECTED_SCOPE are exported with the backend scope code', () {
      final inc = _csv(_report(unassigned: {'scope': 'INCLUDED', 'includedInTotals': true, 'totals': dailyTotalsJson(), 'shifts': []}));
      final i = _kv(_section(inc, 'Unassigned / Legacy'));
      expect(i['Scope'], 'INCLUDED');
      expect(i['Included in totals'], 'true');
      final out = _csv(_report(unassigned: {'scope': 'OUTSIDE_SELECTED_SCOPE', 'includedInTotals': false, 'totals': dailyTotalsJson(), 'shifts': []}));
      final o = _kv(_section(out, 'Unassigned / Legacy'));
      expect(o['Scope'], 'OUTSIDE_SELECTED_SCOPE');
      expect(o['Included in totals'], 'false');
      expect(_section(out, 'Unassigned / Legacy').first, ['Outside selected scope - not included in the totals above.']);
    });

    test('overnight: appearsBecause, spansDates and dateSlice are exported as sent, and the amounts are the backend slice', () {
      final shifts = _section(_csv(_report()), 'Shifts');
      final head = shifts.first;
      final row = shifts.firstWhere((r) => r.first == '101');
      String col(String name) => row[head.indexOf(name)];
      expect(col('Appears because'), 'ACTIVITY|CLOSED');
      expect(col('Spans dates'), 'true');
      expect(col('Date slice'), 'true');
      expect(col('Total Sales (incl. tax)'), '777'); // the server's slice, not the day's 1000
      expect(col('Status'), 'CLOSED');
      final plain = _section(
          _csv(_report(stores: [
            {
              'storeId': 1,
              'storeName': 'Main Store',
              'totals': dailyTotalsJson(),
              'registers': [
                {'registerId': 11, 'code': 'R01', 'name': 'Front', 'totals': dailyTotalsJson(), 'shifts': [dailyShiftJson(102)]}
              ],
              'shiftsWithoutRegister': [],
            }
          ])),
          'Shifts');
      expect(plain.firstWhere((r) => r.first == '102')[plain.first.indexOf('Date slice')], 'false');
    });

    test('reconciliation is its own section labelled NOT PART OF DAILY TOTALS and appears nowhere in the totals', () {
      final rows = _csv(_report());
      final recon = _section(rows, 'Shift Reconciliation');
      expect(recon.first, ['NOT PART OF DAILY TOTALS']);
      final head = recon[1];
      final row = recon.firstWhere((r) => r.first == '101');
      String col(String n) => row[head.indexOf(n)];
      expect(col('Basis'), 'Z_FINAL');
      expect(col('Opening cash'), '100');
      expect(col('Expected cash'), '650');
      expect(col('Counted cash'), '640');
      expect(col('Variance'), '-10');
      expect(col('Z Report'), 'Z-2026-000007');
      expect(col('Counted at'), isNotEmpty);
      for (final title in ['Summary', 'Sales', 'Payments Received', 'Refunds', 'Customer Repayments', 'Cash Movement', 'Credit Returns']) {
        final cells = _section(rows, title).expand((r) => r).toList();
        expect(cells, isNot(contains('650')), reason: title);
        expect(cells, isNot(contains('640')), reason: title);
      }
    });

    test('late completions: exported from the backend numbers, and absent when there are none', () {
      final late = _kv(_section(_csv(_report(totals: dailyTotalsJson(lateCount: 3))), 'Late Completions'));
      expect(late['Completed after shift close'], 'true');
      expect(late['Count'], '3');
      expect(late['Total'], '120');
      expect(_csv(_report()).any((r) => r.length == 1 && r.first == 'LATE COMPLETIONS'), isFalse);
    });

    test('NO CALCULATION: inconsistent backend figures are written exactly as sent', () {
      final t = dailyTotalsJson();
      (t['sales'] as Map)
        ..['totalSales'] = 123.0
        ..['salesBeforeTax'] = 7.0
        ..['tax'] = 9999.0;
      (t['payments'] as Map)['total'] = 5.0;
      (t['cashMovement'] as Map)['netMovement'] = 31.5;
      final rows = _csv(_report(totals: t));
      expect(_kv(_section(rows, 'Summary'))['Total Sales (incl. tax)'], '123');
      final sales = _kv(_section(rows, 'Sales'));
      expect(sales['Before Tax'], '7');
      expect(sales['Tax'], '9999');
      expect(_kv(_section(rows, 'Cash Movement'))['Net cash movement'], '31.5');
      expect(_section(rows, 'Payments Received').last, ['Total', '', '5']);
    });

    test('currency: the configured code is stated once; amounts are plain numbers, never a hard-coded symbol', () {
      final usd = DailyReportCsv.build(_report(), _en, currency: 'USD', printedAt: _at);
      final khr = DailyReportCsv.build(_report(), _en, currency: 'KHR', printedAt: _at);
      expect(_parse(usd).any((r) => r.length == 2 && r[0] == 'Currency' && r[1] == 'USD'), isTrue);
      expect(_parse(khr).any((r) => r.length == 2 && r[0] == 'Currency' && r[1] == 'KHR'), isTrue);
      for (final s in [usd, khr]) {
        expect(s.contains('៛'), isFalse);
        expect(s.contains(r'$'), isFalse);
      }
      // the amounts are identical in both: only the stated currency differs
      expect(usd.replaceAll('USD', 'X'), khr.replaceAll('KHR', 'X'));
    });

    test('encoding: UTF-8 with BOM, CRLF lines, quotes and commas escaped, formula text neutralised, numbers untouched', () {
      final j = dailyJson();
      final store = ((j['financials'] as Map)['stores'] as List).first as Map;
      store['storeName'] = '=HYPERLINK("http://x","click"), Inc';
      final csv = DailyReportCsv.build(DailyReport.fromJson(j), _en, currency: 'KHR', printedAt: _at);
      final bytes = DailyReportCsv.encode(csv);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(csv.contains('\r\n'), isTrue);
      expect(csv.replaceAll('\r\n', '').contains('\n'), isFalse);
      final rows = _parse(csv);
      final storeCell = rows.expand((r) => r).firstWhere((c) => c.contains('HYPERLINK'));
      expect(storeCell.startsWith("'="), isTrue); // never starts a formula
      expect(rows.any((r) => r.length == 2 && r[0] == 'Refunds' && r[1] == '-10'), isTrue); // a number is not mangled
      expect(utf8.decode(bytes.sublist(3)), csv);
    });

    test('Khmer labels come from localization and survive the UTF-8 round trip', () {
      final csv = DailyReportCsv.build(_report(), _km, currency: 'KHR', printedAt: _at);
      expect(csv, contains('ថ្ងៃអាជីវកម្ម'));
      expect(utf8.decode(DailyReportCsv.encode(csv).sublist(3)), csv);
    });

    test('an empty business day exports the context and the summary header without failing', () {
      final r = DailyReport.fromJson({
        'financials': {'date': '2026-10-07', 'totals': <String, dynamic>{}, 'stores': []}
      });
      final rows = _csv(r);
      expect(rows.first, ['DAILY REPORT']);
      expect(_section(rows, 'Summary'), [
        ['Metric', 'Amount']
      ]);
    });

    test('file names: deterministic, filter-aware, no ids', () {
      expect(DailyReportCsv.fileName(_report(), 'csv'), 'KAKNNEA_Daily_Report_2026-10-07.csv');
      expect(DailyReportCsv.fileName(_report(), 'pdf'), 'KAKNNEA_Daily_Report_2026-10-07.pdf');
      expect(DailyReportCsv.fileName(_report(filters: {'date': '2026-10-07', 'paymentMethod': 'CASH'}), 'csv'),
          'KAKNNEA_Daily_Report_2026-10-07_CASH.csv');
      expect(DailyReportCsv.fileName(_report(filters: {'date': '2026-10-07', 'storeId': 1, 'paymentMethod': 'KH/QR'}), 'pdf'),
          'KAKNNEA_Daily_Report_2026-10-07_KH-QR_Scoped.pdf');
    });

    test('the export files contain no network access and no arithmetic on report figures', () {
      for (final f in [
        'lib/features/reports/services/daily_report_csv.dart',
        'lib/features/reports/services/daily_report_export_service.dart',
        'lib/features/reports/services/report_file_saver.dart',
      ]) {
        var src = File(f).readAsStringSync();
        for (final banned in ['ApiService', 'dio', 'http', 'getDailyReport', '/api/']) {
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

  group('file saver', () {
    test('writes the bytes, and never overwrites an earlier export', () async {
      final dir = await Directory.systemTemp.createTemp('daily_export_test');
      addTearDown(() => dir.delete(recursive: true));
      final saver = DownloadsFileSaver(directory: Directory('${dir.path}/Downloads'));
      final a = await saver.save('KAKNNEA_Daily_Report_2026-10-07.csv', [1, 2, 3]);
      final b = await saver.save('KAKNNEA_Daily_Report_2026-10-07.csv', [4, 5]);
      expect(File(a).readAsBytesSync(), [1, 2, 3]);
      expect(File(b).readAsBytesSync(), [4, 5]);
      expect(a == b, isFalse);
      expect(b.endsWith('KAKNNEA_Daily_Report_2026-10-07 (1).csv'), isTrue);
    });
  });

  group('PDF', () {
    test('the PDF document names the scope in full: All Stores / Registers / Shifts / payment method All', () {
      final d = DailyReportPrintDocument.fromReport(_report(), _en, currency: 'USD', printedAt: _at, explicitScope: true);
      final h = {for (final r in d.header) r.label: r.value};
      expect(h['Store'], 'All Stores');
      expect(h['Register'], 'All Registers');
      expect(h['Shift'], 'All Shifts');
      expect(h['Payment method'], 'All');
      expect(d.title, 'DAILY REPORT');
      // printing is unchanged: without the flag nothing is invented
      final p = DailyReportPrintDocument.fromReport(_report(), _en, currency: 'USD', printedAt: _at);
      expect(p.header.map((r) => r.label), isNot(contains('Store')));
    });

    test('integrity: inconsistent backend values are printed exactly (Total 123, Before Tax 7, Tax 9999)', () {
      final t = dailyTotalsJson();
      (t['sales'] as Map)
        ..['totalSales'] = 123.0
        ..['salesBeforeTax'] = 7.0
        ..['tax'] = 9999.0;
      final d = DailyReportPrintDocument.fromReport(_report(totals: t), _en, currency: 'USD', printedAt: _at, explicitScope: true);
      final sales = {for (final r in d.sections.firstWhere((s) => s.title == 'Sales').rows) r.label: r.value};
      expect(sales['Total Sales (incl. tax)'], formatAmount(123, 'USD'));
      expect(sales['Before Tax'], formatAmount(7, 'USD'));
      expect(sales['Tax'], formatAmount(9999, 'USD'));
    });

    test('credit return in the PDF document: refund -10, cash refunded 10, the note, no -20, cash movement untouched', () {
      final d = DailyReportPrintDocument.fromReport(_report(), _en, currency: 'USD', printedAt: _at, explicitScope: true);
      String usd(num v) => formatAmount(v.toDouble(), 'USD');
      expect(d.sections.firstWhere((s) => s.title == 'Refunds').rows.first.value, usd(-10));
      final credit = d.sections.firstWhere((s) => s.title == 'Credit Returns');
      expect({for (final r in credit.rows) r.label: r.value}['Cash refunded'], usd(10));
      expect(credit.rows.map((r) => r.label), contains('Included in Refunds - not an additional outflow'));
      expect(credit.rows.where((r) => r.value.startsWith('-')), isEmpty);
      expect(d.allText, isNot(contains(usd(-20))));
      expect({for (final r in d.sections.firstWhere((s) => s.title == 'Cash Movement').rows) r.label: r.value}['Net cash movement'], usd(550));
    });

    testWidgets('a real A4 PDF is built, named, and handed to save/share - not to the print dialog', (tester) async {
      final shared = <(Uint8List, String)>[];
      final svc = DailyReportExportService(saver: _MemSaver(), sharePdf: (b, n) async {
        shared.add((b, n));
        return true;
      });
      final ok = await tester.runAsync(() => svc.exportPdf(_report(filters: {'date': '2026-10-07', 'paymentMethod': 'CASH'}), _en, currency: 'USD', generatedAt: _at));
      expect(ok, isTrue);
      expect(shared, hasLength(1));
      expect(shared.single.$2, 'KAKNNEA_Daily_Report_2026-10-07_CASH.pdf');
      final bytes = shared.single.$1;
      expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
      expect(RegExp(r'/MediaBox\s*\[\s*0(\.0+)?\s+0(\.0+)?\s+595\.2[0-9]*\s+841\.8[0-9]*\s*\]').hasMatch(String.fromCharCodes(bytes)), isTrue);
      expect(_pageCount(bytes), inInclusiveRange(1, 4));
      expect(_imageCount(bytes), lessThanOrEqualTo(2)); // plain English in USD: header logo only, vector text
    });

    testWidgets('a cancelled save/share reports false and builds nothing twice', (tester) async {
      final svc = DailyReportExportService(saver: _MemSaver(), sharePdf: (b, n) async => false);
      expect(await tester.runAsync(() => svc.exportPdf(_report(), _en, currency: 'USD')), isFalse);
    });

    testWidgets('Khmer and the riel sign go through the existing rasterized path; USD stays vector', (tester) async {
      Future<Uint8List> build(DailyReportPrintLabels l, String cur) async {
        late Uint8List out;
        final svc = DailyReportExportService(saver: _MemSaver(), sharePdf: (b, n) async {
          out = b;
          return true;
        });
        await svc.exportPdf(_report(), l, currency: cur);
        return out;
      }

      expect(_imageCount((await tester.runAsync(() => build(_km, 'KHR')))!), greaterThan(2));
      expect(_imageCount((await tester.runAsync(() => build(_en, 'KHR')))!), greaterThan(2));
      expect(_imageCount((await tester.runAsync(() => build(_en, 'USD')))!), lessThanOrEqualTo(2));
    });

    testWidgets('pagination: many methods, many shifts and long notes flow onto more pages without a page cap', (tester) async {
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
      late Uint8List out;
      final svc = DailyReportExportService(saver: _MemSaver(), sharePdf: (b, n) async {
        out = b;
        return true;
      });
      await tester.runAsync(() => svc.exportPdf(r, _en, currency: 'USD'));
      expect(_pageCount(out), greaterThan(4));
    });

    testWidgets('an empty day and a big-number, every-filter, unassigned report still export', (tester) async {
      final empty = DailyReport.fromJson({
        'financials': {'date': '2026-10-07', 'totals': <String, dynamic>{}, 'stores': []}
      });
      final svc = DailyReportExportService(saver: _MemSaver(), sharePdf: (b, n) async => b.length > 100);
      expect(await tester.runAsync(() => svc.exportPdf(empty, _en, currency: 'KHR')), isTrue);
      final t = dailyTotalsJson(sales: 99999999999, lateCount: 4);
      final big = _report(
        totals: t,
        filters: {'date': '2026-10-07', 'storeId': 1, 'registerId': 11, 'shiftId': 101, 'paymentMethod': 'KHQR'},
        semantics: {'sales': 'NOT_ATTRIBUTABLE', 'creditReturns': 'NOT_ATTRIBUTABLE', 'cashMovement': 'EMPTY_FOR_METHOD'},
        unassigned: {'scope': 'OUTSIDE_SELECTED_SCOPE', 'includedInTotals': false, 'totals': t, 'shifts': [dailyShiftJson(300)]},
      );
      expect(await tester.runAsync(() => svc.exportPdf(big, _km, currency: 'KHR')), isTrue);
    });
  });

  group('export actions on the Daily Report screen', () {
    Future<_FakeExporter> pump(WidgetTester tester, {_FakeExporter? exporter}) async {
      tester.view.physicalSize = const Size(1366, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ex = exporter ?? _FakeExporter();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          dailyReportServiceProvider.overrideWithValue(_FakeDailyService()),
          currentUserProvider.overrideWithValue(kManagerUser), // exports need REPORTS_DAILY_EXPORT (or the legacy REPORTS_VIEW)
          dailyReportExportServiceProvider.overrideWithValue(ex),
          settingsServiceProvider.overrideWithValue(_FakeSettings()),
          currencyCodeProvider.overrideWith((ref) async => 'KHR'),
        ],
        child: const MaterialApp(localizationsDelegates: testLocalizationsDelegates, supportedLocales: testSupportedLocales, home: DailyReportScreen()),
      ));
      await tester.pumpAndSettle();
      return ex;
    }

    testWidgets('Export CSV, Export PDF, Print 80mm and Print A4 all exist side by side', (tester) async {
      await pump(tester);
      for (final k in ['daily-report-export-csv', 'daily-report-export-pdf', 'daily-report-print-80mm', 'daily-report-print-a4']) {
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      expect(find.text('Export CSV'), findsOneWidget);
      expect(find.text('Export PDF'), findsOneWidget);
    });

    testWidgets('Export CSV: one file from the very report on screen, no second query, path shown', (tester) async {
      final ex = await pump(tester);
      final shown = ProviderScope.containerOf(tester.element(find.byType(DailyReportScreen))).read(dailyReportProvider).report;
      await tester.tap(find.byKey(const ValueKey('daily-report-export-csv')));
      await tester.pumpAndSettle();
      expect(ex.csv, hasLength(1));
      expect(identical(ex.csv.single, shown), isTrue);
      expect(find.text('Saved to /tmp/KAKNNEA_Daily_Report_2026-10-07.csv'), findsOneWidget);
    });

    testWidgets('Export PDF: one export of the same report object, success message', (tester) async {
      final ex = await pump(tester);
      final shown = ProviderScope.containerOf(tester.element(find.byType(DailyReportScreen))).read(dailyReportProvider).report;
      await tester.tap(find.byKey(const ValueKey('daily-report-export-pdf')));
      await tester.pumpAndSettle();
      expect(ex.pdf, hasLength(1));
      expect(identical(ex.pdf.single, shown), isTrue);
      expect(find.text('The PDF was saved or shared.'), findsOneWidget);
    });

    testWidgets('a PDF the user did not complete says so', (tester) async {
      final ex = _FakeExporter()..pdfResult = false;
      await pump(tester, exporter: ex);
      await tester.tap(find.byKey(const ValueKey('daily-report-export-pdf')));
      await tester.pumpAndSettle();
      expect(find.text('The export was not completed.'), findsOneWidget);
    });

    testWidgets('a failed export shows the error, keeps the report and its figures, and a retry works', (tester) async {
      final ex = _FakeExporter()..failure = const FileSystemException('Disk full');
      await pump(tester, exporter: ex);
      await tester.tap(find.byKey(const ValueKey('daily-report-export-csv')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Export failed'), findsOneWidget);
      expect(find.textContaining('Disk full'), findsOneWidget);
      expect(find.byKey(const ValueKey('daily-summary-sales')), findsOneWidget);
      ex.failure = null;
      await tester.tap(find.byKey(const ValueKey('daily-report-export-csv')));
      await tester.pumpAndSettle();
      expect(ex.csv, hasLength(2));
      expect(identical(ex.csv.first, ex.csv.last), isTrue);
    });

    testWidgets('a platform without a downloads folder gets an understandable message', (tester) async {
      final ex = _FakeExporter()..failure = UnsupportedError('no downloads');
      await pump(tester, exporter: ex);
      await tester.tap(find.byKey(const ValueKey('daily-report-export-csv')));
      await tester.pumpAndSettle();
      expect(find.text('Saving files is not supported on this device.'), findsOneWidget);
    });

    testWidgets('while an export runs every action is off and repeated taps add no files', (tester) async {
      final gate = Completer<void>();
      final ex = _FakeExporter()..gate = gate;
      await pump(tester, exporter: ex);
      await tester.tap(find.byKey(const ValueKey('daily-report-export-csv')));
      await tester.pump();
      expect(find.byKey(const ValueKey('daily-report-exporting')), findsOneWidget);
      for (final k in ['daily-report-export-csv', 'daily-report-export-pdf', 'daily-report-print-80mm', 'daily-report-print-a4']) {
        expect(tester.widget<OutlinedButton>(find.byKey(ValueKey(k))).onPressed, isNull, reason: k);
      }
      await tester.tap(find.byKey(const ValueKey('daily-report-export-csv')), warnIfMissed: false);
      await tester.pump();
      expect(ex.csv, hasLength(1));
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('daily-report-export-csv'))).onPressed, isNotNull);
    });

    testWidgets('exporting never changes the report: the same object before and after, no refetch', (tester) async {
      final ex = await pump(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(DailyReportScreen)));
      final before = c.read(dailyReportProvider).report;
      await tester.tap(find.byKey(const ValueKey('daily-report-export-csv')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('daily-report-export-pdf')));
      await tester.pumpAndSettle();
      expect(identical(c.read(dailyReportProvider).report, before), isTrue);
      expect(ex.csv.length + ex.pdf.length, 2);
    });

    test('export is wired in only where intended: the Daily screen and the export service', () {
      final hits = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        if (f.readAsStringSync().contains('dailyReportExportServiceProvider')) hits.add(f.path);
      }
      expect(hits.toSet(), {
        'lib/features/reports/screens/daily_report_screen.dart',
        'lib/features/reports/services/daily_report_export_service.dart',
      });
    });
  });
}

class _FakeSettings extends SettingsService {
  _FakeSettings() : super(ApiService());
  @override
  Future<Map<String, dynamic>> getCompanyProfile() async => {'businessName': 'Cafe Test'};
}

class _MemSaver implements ReportFileSaver {
  @override
  Future<String> save(String filename, List<int> bytes) async => '/tmp/$filename';
}

class _FakeDailyService implements DailyReportService {
  @override
  Future<DailyReport> fetch(DailyReportFilters filters) async => DailyReport.fromJson(dailyJson());
}

class _FakeExporter extends DailyReportExportService {
  _FakeExporter() : super(saver: _MemSaver());
  final List<DailyReport> csv = [];
  final List<DailyReport> pdf = [];
  Object? failure;
  bool pdfResult = true;
  Completer<void>? gate;

  @override
  Future<String> exportCsv(DailyReport report, DailyReportPrintLabels labels, {required String currency, DateTime? generatedAt}) async {
    csv.add(report);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return '/tmp/KAKNNEA_Daily_Report_${report.date}.csv';
  }

  @override
  Future<bool> exportPdf(DailyReport report, DailyReportPrintLabels labels,
      {required String currency, String? businessName, DateTime? generatedAt}) async {
    pdf.add(report);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return pdfResult;
  }
}
