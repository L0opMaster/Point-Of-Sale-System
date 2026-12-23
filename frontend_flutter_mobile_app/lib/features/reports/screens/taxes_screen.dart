import 'package:pdf/widgets.dart' as pw;
import '../../../core/services/printing/a4_report_pdf.dart';
import '../../pos/services/settings_service.dart';
import '../widgets/report_pdf_output.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../services/report_excel_export_service.dart';
import '../services/report_service.dart';
import '../models/report_models.dart';
import '../widgets/report_filter_bar.dart';
import '../widgets/report_skeleton.dart';
import '../widgets/report_pagination_bar.dart';
import '../widgets/report_charts.dart';

/// Taxes — tax collected per day over a date range, with totals.
class TaxesScreen extends ConsumerStatefulWidget {
  const TaxesScreen({super.key});

  @override
  ConsumerState<TaxesScreen> createState() => _TaxesScreenState();
}

class _TaxesScreenState extends ConsumerState<TaxesScreen> {
  ReportFilterState _filter = ReportFilterState.initial().copyWith(
    period: ReportPeriod.thisWeek,
    from: DateTime.now().subtract(const Duration(days: 7)),
    to: DateTime.now(),
  );
  int _page = 0;
  static const _pageSize = 20;
  TaxRangeReportResponse? _data;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final svc = ref.read(reportServiceProvider);
      final data = await svc.taxRangeReport(
        from: _filter.fromStr,
        to: _filter.toStr,
        fromHour: _filter.fromHour == 0 ? null : _filter.fromHour,
        toHour: _filter.toHour == 23 ? null : _filter.toHour,
        employeeId: _filter.employeeId,
        page: _page,
        size: _pageSize,
      );
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _applyFilter(ReportFilterState filter) {
    setState(() {
      _filter = filter;
      _page = 0;
    });
    _load();
  }

  void _changePage(int page) {
    setState(() => _page = page);
    _load();
  }

  Future<void> _exportExcel() async {
    final data = _data;
    if (data == null || data.rows.isEmpty) return;
    final l10n = context.l10n;
    final cur = readCurrency(ref);
    final svc = ref.read(reportServiceProvider);
    final allRows = await fetchAllPages<TaxReportRow>(
      fetchPage: (page) async {
        final pageData = await svc.taxRangeReport(
          from: _filter.fromStr,
          to: _filter.toStr,
          fromHour: _filter.fromHour == 0 ? null : _filter.fromHour,
          toHour: _filter.toHour == 23 ? null : _filter.toHour,
          employeeId: _filter.employeeId,
          page: page,
          size: reportPrintPageSize,
        );
        return (pageData.rows, pageData.meta);
      },
    );
    if (!mounted) return;
    final full = TaxRangeReportResponse(
      fromDate: data.fromDate,
      toDate: data.toDate,
      rows: allRows,
      meta: data.meta,
      totalTaxCollected: data.totalTaxCollected,
    );
    await saveExcelWorkbook(
      context: context,
      ref: ref,
      filename: 'taxes_${_filter.fromStr}_${_filter.toStr}.xlsx',
      workbook: MobileReportExcelBuilder.taxes(
        l10n: l10n,
        currency: cur,
        periodLabel: '${_filter.fromStr} — ${_filter.toStr}',
        report: full,
      ),
    );
  }

  /// A4 PDF of every day in the range (all pages, not just the one on screen).
  Future<void> _exportPdf() async {
    final data = _data;
    if (data == null || data.rows.isEmpty) return;
    final l10n = context.l10n;
    try {
      final company = await ref
          .read(settingsServiceProvider)
          .getCompanyProfile();
      final cur = readCurrency(ref);
      final svc = ref.read(reportServiceProvider);
      final all = await fetchAllPages<TaxReportRow>(
        fetchPage: (page) async {
          final d = await svc.taxRangeReport(
            from: _filter.fromStr,
            to: _filter.toStr,
            fromHour: _filter.fromHour == 0 ? null : _filter.fromHour,
            toHour: _filter.toHour == 23 ? null : _filter.toHour,
            employeeId: _filter.employeeId,
            page: page,
            size: reportPrintPageSize,
          );
          return (d.rows, d.meta);
        },
      );
      final pdf = await A4ReportPdf.build(
        title: l10n.reportsTaxes,
        subtitle: '${_filter.fromStr} — ${_filter.toStr}',
        businessName: '${company['businessName'] ?? ''}',
        businessAddress: '${company['address'] ?? ''}',
        businessPhone: '${company['phone'] ?? ''}',
        columns: [
          l10n.reportsDailyBreakdown,
          l10n.reportsSalesLabel,
          l10n.reportsTaxableSales,
          l10n.reportsTaxCollected,
        ],
        rows: all
            .map(
              (r) => [
                r.date,
                '${r.salesCount}',
                formatAmount(r.taxableSales, cur),
                formatAmount(r.taxCollected, cur),
              ],
            )
            .toList(),
        columnAlignments: const {
          1: pw.Alignment.centerRight,
          2: pw.Alignment.centerRight,
          3: pw.Alignment.centerRight,
        },
        summary: [
          MapEntry(
            l10n.reportsTotalTaxCollected,
            formatAmount(all.fold(0.0, (s, r) => s + r.taxCollected), cur),
          ),
        ],
        generatedAt: DateTime.now(),
        generatedLabel: l10n.reportPdfGeneratedLabel,
        pageLabel: l10n.reportPdfPageLabel,
      );
      if (!mounted) return;
      await outputReportPdf(context, pdf, 'taxes_report');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l10n.printerPrintFailed}: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.reportsTaxes),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            key: const ValueKey('report-export-excel'),
            icon: const Icon(Icons.table_view_outlined),
            onPressed: (_data?.rows.isEmpty ?? true) ? null : _exportExcel,
            tooltip: context.l10n.commonExportExcel,
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: (_data?.rows.isEmpty ?? true) ? null : _exportPdf,
            tooltip: context.l10n.receiptsScreenSavePdf,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _load,
            tooltip: context.l10n.commonRefresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ReportFilterBar(value: _filter, onChanged: _applyFilter),
            if (_loading)
              const ReportSkeleton()
            else if (_error != null)
              _errorView()
            else
              _buildContent(),
          ],
        ),
      ),
    );
  }

  Widget _errorView() => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.error_outline, size: 48, color: PosTheme.errorRed),
        const SizedBox(height: 12),
        Text(
          _error!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: PosTheme.errorRed),
        ),
        const SizedBox(height: 16),
        ElevatedButton(onPressed: _load, child: Text(context.l10n.commonRetry)),
      ],
    ),
  );

  Widget _buildContent() {
    final data = _data;
    if (data == null) return const SizedBox();
    final chartData = data.rows
        .map((r) => (label: r.date, value: r.taxCollected))
        .toList();
    final cur = watchCurrency(ref);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Totals card ──
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: PosTheme.dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  context.l10n.reportsSummary,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                _sRow(
                  context.l10n.reportsTotalTaxCollected,
                  formatAmount(data.totalTaxCollected, cur),
                  bold: true,
                  color: PosTheme.primaryGreen,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        if (data.rows.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                context.l10n.reportsNoTaxDataForPeriod,
                style: const TextStyle(color: PosTheme.textHint),
              ),
            ),
          )
        else ...[
          Text(
            context.l10n.reportsTaxCollectedPerDay,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: PosTheme.textPrimary,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          ReportLineChart(
            data: chartData,
            valueFormatter: (v) => formatAmount(v, cur),
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.reportsDailyBreakdown,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: PosTheme.textPrimary,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          ...data.rows.map((r) => _rowCard(r, cur)),
          ReportPaginationBar(meta: data.meta, onPageChange: _changePage),
        ],
      ],
    );
  }

  Widget _rowCard(TaxReportRow r, String cur) {
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: PosTheme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              r.date,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: PosTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _chip(
                  context.l10n.reportsTaxableSales,
                  formatAmount(r.taxableSales, cur),
                ),
                const SizedBox(width: 8),
                _chip(
                  context.l10n.reportsTaxCollected,
                  formatAmount(r.taxCollected, cur),
                  bold: true,
                ),
                const SizedBox(width: 8),
                _chip(context.l10n.reportsSalesLabel, '${r.salesCount}'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, String value, {bool bold = false}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
        decoration: BoxDecoration(
          color: PosTheme.backgroundPage,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: bold ? FontWeight.bold : FontWeight.w600,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 10, color: PosTheme.textHint),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sRow(String label, String value, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                color: bold ? PosTheme.textPrimary : PosTheme.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
