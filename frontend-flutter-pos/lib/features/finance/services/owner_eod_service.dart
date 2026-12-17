import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/services/api_service.dart';

double _num(final Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(final Object? v) => (v as num?)?.toInt() ?? 0;

/// The headline figures of one end-of-day (`EodReportResponse.summary`).
class EodSummary {
  const EodSummary({
    required this.eodDate,
    this.status,
    this.snapshotBacked = false,
    this.storeName,
    this.companyWide = false,
    this.netSalesToday = 0,
    this.cashCollectedToday = 0,
    this.newCreditToday = 0,
    this.totalArBalance = 0,
    this.overdueGt30Days = 0,
    this.totalSalesCount = 0,
    this.totalPaymentsCount = 0,
    this.processedAt,
  });

  factory EodSummary.fromJson(final Map<String, dynamic> j) => EodSummary(
        eodDate: j['eodDate']?.toString() ?? '',
        status: j['status']?.toString(),
        snapshotBacked: j['snapshotBacked'] == true,
        storeName: j['storeName']?.toString(),
        companyWide: j['companyWide'] == true,
        netSalesToday: _num(j['netSalesToday']),
        cashCollectedToday: _num(j['cashCollectedToday']),
        newCreditToday: _num(j['newCreditToday']),
        totalArBalance: _num(j['totalArBalance']),
        overdueGt30Days: _num(j['overdueGt30Days']),
        totalSalesCount: _int(j['totalSalesCount']),
        totalPaymentsCount: _int(j['totalPaymentsCount']),
        processedAt: j['processedAt']?.toString(),
      );

  final String eodDate;
  final String? status;

  /// True when the figures come from a saved end-of-day snapshot rather than being calculated live.
  final bool snapshotBacked;
  final String? storeName;
  final bool companyWide;
  final double netSalesToday;
  final double cashCollectedToday;
  final double newCreditToday;
  final double totalArBalance;
  final double overdueGt30Days;
  final int totalSalesCount;
  final int totalPaymentsCount;
  final String? processedAt;
}

class EodCollection {
  const EodCollection({required this.paymentMethod, required this.totalAmount, required this.transactionCount});

  factory EodCollection.fromJson(final Map<String, dynamic> j) => EodCollection(
        paymentMethod: j['paymentMethod']?.toString() ?? '',
        totalAmount: _num(j['totalAmount']),
        transactionCount: _int(j['transactionCount']),
      );

  final String paymentMethod;
  final double totalAmount;
  final int transactionCount;
}

class EodAging {
  const EodAging({required this.bucket, required this.totalBalance, required this.invoiceCount});

  factory EodAging.fromJson(final Map<String, dynamic> j) => EodAging(
        bucket: j['agingBucket']?.toString() ?? '',
        totalBalance: _num(j['totalBalance']),
        invoiceCount: _int(j['invoiceCount']),
      );

  final String bucket;
  final double totalBalance;
  final int invoiceCount;
}

class EodCustomerCredit {
  const EodCustomerCredit({required this.customerName, required this.creditLimit, required this.currentBalance, this.status});

  factory EodCustomerCredit.fromJson(final Map<String, dynamic> j) => EodCustomerCredit(
        customerName: j['customerName']?.toString() ?? '',
        creditLimit: _num(j['creditLimit']),
        currentBalance: _num(j['currentBalance']),
        status: j['status']?.toString(),
      );

  final String customerName;
  final double creditLimit;
  final double currentBalance;
  final String? status;
}

class EodInvoice {
  const EodInvoice({
    required this.invoiceNo,
    required this.customerName,
    required this.totalSale,
    required this.paidAmount,
    required this.balance,
    required this.daysOutstanding,
    this.agingBucket,
  });

  factory EodInvoice.fromJson(final Map<String, dynamic> j) => EodInvoice(
        invoiceNo: j['invoiceNo']?.toString() ?? '',
        customerName: j['customerName']?.toString() ?? '',
        totalSale: _num(j['totalSale']),
        paidAmount: _num(j['paidAmount']),
        balance: _num(j['balance']),
        daysOutstanding: _int(j['daysOutstanding']),
        agingBucket: j['agingBucket']?.toString(),
      );

  final String invoiceNo;
  final String customerName;
  final double totalSale;
  final double paidAmount;
  final double balance;
  final int daysOutstanding;
  final String? agingBucket;
}

class OwnerEodReport {
  const OwnerEodReport({
    required this.summary,
    this.invoices = const [],
    this.collections = const [],
    this.aging = const [],
    this.customerCredits = const [],
  });

  factory OwnerEodReport.fromJson(final Map<String, dynamic> j) {
    List<T> rows<T>(final String key, final T Function(Map<String, dynamic>) parse) =>
        ((j[key] as List<dynamic>?) ?? const []).whereType<Map<String, dynamic>>().map(parse).toList(growable: false);
    return OwnerEodReport(
      summary: EodSummary.fromJson((j['summary'] as Map<String, dynamic>?) ?? const {}),
      invoices: rows('invoices', EodInvoice.fromJson),
      collections: rows('collectionSummary', EodCollection.fromJson),
      aging: rows('agingSummary', EodAging.fromJson),
      customerCredits: rows('customerCredits', EodCustomerCredit.fromJson),
    );
  }

  final EodSummary summary;
  final List<EodInvoice> invoices;
  final List<EodCollection> collections;
  final List<EodAging> aging;
  final List<EodCustomerCredit> customerCredits;
}

class EodRunResult {
  const EodRunResult({this.snapshotId, this.status, this.message});

  factory EodRunResult.fromJson(final Map<String, dynamic> j) => EodRunResult(
        snapshotId: (j['snapshotId'] as num?)?.toInt(),
        status: j['status']?.toString(),
        message: j['message']?.toString(),
      );

  final int? snapshotId;
  final String? status;
  final String? message;
}

/// `GET /api/owner/eod` and `POST /api/owner/eod/run` (PERM_OWNER_REPORT_VIEW). [storeId] null = the server's default: a
/// store-level caller their own store, an all-stores caller the company-wide figures.
class OwnerEodService {
  OwnerEodService(this._api);

  final ApiService _api;

  static String _day(final DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  Future<OwnerEodReport> fetch(final DateTime date, {final int? storeId}) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/api/owner/eod',
      queryParameters: {'date': _day(date), if (storeId != null) 'storeId': storeId},
    );
    return OwnerEodReport.fromJson(json);
  }

  Future<EodRunResult> run(final DateTime date, {final int? storeId}) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/api/owner/eod/run',
      queryParameters: {'date': _day(date), if (storeId != null) 'storeId': storeId},
    );
    return EodRunResult.fromJson(json);
  }
}

final Provider<OwnerEodService> ownerEodServiceProvider =
    Provider<OwnerEodService>((final Ref ref) => OwnerEodService(ref.watch(apiServiceProvider)));
