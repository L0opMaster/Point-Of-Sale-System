import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/z_report_model.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/x_report_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/z_report_print_document.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';

import 'z_report_fixture.dart';

// Multi-store step 11: the Z Report prints under the header of ITS store (frozen into the report), and the finance summaries / Z list carry the store.

XReportPrintDocument _doc(ZReport r, {String? business}) => ZReportPrintDocument.fromReport(r, ZReportPrintLabels.fromL10n(AppLocalizationsEn()),
    currency: 'KHR', businessName: business, printedAt: DateTime(2026, 10, 8, 9));

Map<String, dynamic> _withHeader() => zReportJson()
  ..['storeHeader'] = {
    'businessName': 'Branch Cafe',
    'address': 'Branch street 7',
    'phone': '012 777',
    'taxIdLine': 'VAT 99',
    'footer': 'See you',
  };

RequestOptions _req(String method, String path) => RequestOptions(path: path, method: method, queryParameters: <String, dynamic>{});

void main() {
  tearDown(StoreScopedReads.reset);

  test('the store header is read from the report', () {
    final r = ZReport.fromJson(_withHeader());
    expect(r.storeHeader, isNotNull);
    expect(r.storeHeader!.businessName, 'Branch Cafe');
    expect(r.storeHeader!.address, 'Branch street 7');
    expect(r.storeHeader!.phone, '012 777');
  });

  test('an older report has no store header', () {
    expect(ZReport.fromJson(zReportJson()).storeHeader, isNull);
  });

  test('the print shows the store header and the store name', () {
    final d = _doc(ZReport.fromJson(_withHeader()), business: 'Company Name');
    expect(d.businessName, 'Branch Cafe', reason: 'the store\'s own name, not the company name passed in');
    final labels = d.header.map((r) => '${r.label}|${r.value}').join('\n');
    expect(labels, contains('Branch street 7'));
    expect(labels, contains('012 777'));
    expect(labels, contains('Main Store'), reason: 'the store name row');
  });

  test('without a frozen header the print keeps using the business name it is given', () {
    expect(_doc(ZReport.fromJson(zReportJson()), business: 'Company Name').businessName, 'Company Name');
    expect(_doc(ZReport.fromJson(zReportJson())).businessName, 'KAKNNEA');
  });

  test('the Z list and the finance summaries carry the store; writes and other paths do not', () {
    StoreScopedReads.deviceStoreId = 4;
    for (final path in [
      '/api/shifts/z-report/history', '/api/finance/ap-summary', '/api/finance/ar-summary', '/api/finance/ap-ledger', '/api/expenses/summary',
      '/api/other-incomes/summary', '/api/daily-purchases/summary',
    ]) {
      final o = _req('GET', path);
      StoreScopedReads.addTo(o);
      expect(o.queryParameters['storeId'], 4, reason: path);
    }
    final post = _req('POST', '/api/expenses/summary');
    StoreScopedReads.addTo(post);
    expect(post.queryParameters.containsKey('storeId'), isFalse);
  });
}
