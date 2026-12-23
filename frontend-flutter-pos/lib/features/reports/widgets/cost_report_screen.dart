import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:printing/printing.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../../core/widgets/print_font_scale_control.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../pos/services/settings_service.dart';
import '../models/report_models.dart';
import '../services/report_excel_export_service.dart';
import '../services/report_service.dart';
import 'report_filter_bar.dart';
import 'report_skeleton.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/reports_access.dart';

/// The frame the cost reports share: a period bar with Show all, a Billed /
/// Received switch for which supplier figure counts as cost, Print / Save PDF,
/// and loading + error handling. The report itself ([contentBuilder]) and its
/// PDF ([pdfBuilder]) are supplied by each screen.
class CostReportScreen<T> extends ConsumerStatefulWidget {
  const CostReportScreen({
    super.key,
    required this.title,
    required this.pdfName,
    this.loader,
    this.modeLoader,
    required this.contentBuilder,
    this.pdfBuilder,
    this.excelBuilder,
    this.showCostBasis = true,
    this.showDailyPurchasesToggle = false,
    this.showProfitModeToggle = false,
  }) : assert(loader != null || modeLoader != null);

  final String title;
  final String pdfName;

  /// Fetches the report for a period and cost basis.
  final Future<T> Function(
    ReportService reports,
    String from,
    String to,
    CostBasis basis,
    bool includeDailyPurchases,
  )? loader;

  /// Fetches the report with an optional explicit [profitMode].
  final Future<T> Function(
    ReportService reports,
    String from,
    String to,
    CostBasis basis,
    bool includeDailyPurchases,
    String? profitMode,
  )? modeLoader;

  /// Draws the report body.
  final Widget Function(BuildContext context, T data, String currency)
      contentBuilder;

  /// Whether the Billed / Received switch (which supplier figure counts as
  /// cost) is shown. Only the purchase-cost report has a use for it.
  final bool showCostBasis;

  /// Whether the Include Daily Purchases switch is shown (Profit & Loss only).
  /// Daily purchases can repeat a cost already carried in a product's cost, so
  /// the owner chooses; the choice is sent to the server, never guessed.
  final bool showDailyPurchasesToggle;

  /// Whether the COGS vs PURCHASES mode switch is shown (Profit & Loss only).
  final bool showProfitModeToggle;

  /// Builds the A4 PDF of what is on screen; null = this report has no PDF.
  final Future<Uint8List> Function(
    AppLocalizations l10n,
    String currency,
    T data,
    String periodLabel,
    String basisLabel,
    Map<String, dynamic> company,
    double fontScaleOffset,
  )? pdfBuilder;

  /// Builds the Excel workbook of what is on screen; null = no Excel export.
  final ExcelWorkbook Function(
    AppLocalizations l10n,
    AppLanguage language,
    String currency,
    T data,
    String periodLabel,
    String basisLabel,
  )? excelBuilder;

  @override
  ConsumerState<CostReportScreen<T>> createState() =>
      _CostReportScreenState<T>();
}

class _CostReportScreenState<T> extends ConsumerState<CostReportScreen<T>> {
  ReportFilterState _filter = ReportFilterState.resolvePeriod(
    ReportFilterState.initial(),
    ReportPeriod.thisMonth,
  );
  CostBasis _basis = CostBasis.received;
  bool _includeDailyPurchases = true;
  String? _profitMode;
  T? _data;
  bool _loading = true;
  bool _generatingPdf = false;
  String? _error;

  /// Only the newest request may write its result, so a quick change of period
  /// or basis can't end with the older numbers on screen.
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final reports = ref.read(reportServiceProvider);
      final data = widget.modeLoader != null
          ? await widget.modeLoader!(
              reports,
              _filter.fromStr,
              _filter.toStr,
              _basis,
              _includeDailyPurchases,
              _profitMode,
            )
          : await widget.loader!(
              reports,
              _filter.fromStr,
              _filter.toStr,
              _basis,
              _includeDailyPurchases,
            );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _data = data;
        if (data is ProfitLossReport) {
          _profitMode = data.profitMode;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _applyFilter(ReportFilterState filter) {
    setState(() => _filter = filter);
    _load();
  }

  bool get _showingAll => _filter.period == ReportPeriod.all;

  /// "Show all": everything since the beginning. Tapping it again goes back to
  /// This month. The range runs to tomorrow so nothing dated a day ahead is
  /// left out.
  void _toggleShowAll() {
    if (_showingAll) {
      _applyFilter(
        ReportFilterState.resolvePeriod(_filter, ReportPeriod.thisMonth),
      );
      return;
    }
    final all = ReportFilterState.resolvePeriod(_filter, ReportPeriod.all);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    _applyFilter(
      all.copyWith(to: DateTime(tomorrow.year, tomorrow.month, tomorrow.day)),
    );
  }

  void _setBasis(CostBasis basis) {
    if (basis == _basis) return;
    setState(() => _basis = basis);
    _load();
  }

  void _setIncludeDailyPurchases(bool value) {
    if (value == _includeDailyPurchases) return;
    setState(() => _includeDailyPurchases = value);
    _load();
  }

  void _setProfitMode(String mode) {
    if (mode == _profitMode) return;
    setState(() => _profitMode = mode);
    _load();
  }

  String _basisLabel(AppLocalizations l10n) => _basis == CostBasis.billed
      ? l10n.costBasisBilled
      : l10n.costBasisReceived;

  bool get _canExport =>
      widget.pdfBuilder != null && !_loading && _error == null && _data != null;

  bool get _canExportExcel =>
      widget.excelBuilder != null &&
      !_loading &&
      _error == null &&
      _data != null;

  Future<Uint8List> _buildPdf() async {
    final l10n = context.l10n;
    final currency = readCurrency(ref);
    final fontScale = ref.read(printFontScaleOffsetProvider);
    final company = await ref.read(settingsServiceProvider).getCompanyProfile();
    return widget.pdfBuilder!(
      l10n,
      currency,
      _data as T,
      _showingAll
          ? l10n.dailyPurchasesShowAll
          : '${_filter.fromStr} — ${_filter.toStr}',
      _basisLabel(l10n),
      company,
      fontScale,
    );
  }

  Future<void> _export(Future<void> Function(Uint8List bytes) output) async {
    if (_generatingPdf || !_canExport) return;
    setState(() => _generatingPdf = true);
    try {
      await output(await _buildPdf());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${context.l10n.printerPrintFailed}: $e'),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _generatingPdf = false);
    }
  }

  Future<void> _printReport() => _export(
        (bytes) =>
            Printing.layoutPdf(onLayout: (_) => bytes, name: widget.pdfName),
      );

  Future<void> _savePdf() => _export(
        (bytes) =>
            Printing.sharePdf(bytes: bytes, filename: '${widget.pdfName}.pdf'),
      );

  Future<void> _exportExcel() async {
    if (_generatingPdf || !_canExportExcel) return;
    final l10n = context.l10n;
    final currency = readCurrency(ref);
    final language = ref.read(appLanguageProvider);
    final periodLabel = _showingAll
        ? l10n.dailyPurchasesShowAll
        : '${_filter.fromStr} - ${_filter.toStr}';
    final wb = widget.excelBuilder!(
      l10n,
      language,
      currency,
      _data as T,
      periodLabel,
      _basisLabel(l10n),
    );
    await saveExcelWorkbook(
      context: context,
      ref: ref,
      filename: '${widget.pdfName}_${_filter.fromStr}_${_filter.toStr}.xlsx',
      workbook: wb,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          const PrintFontScaleControl(),
          if (_generatingPdf)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          // Print, PDF, and Excel are exports: REPORTS_PROFIT_EXPORT
          else if ((widget.pdfBuilder != null || widget.excelBuilder != null) &&
              ReportsAccess.canExportProfit(ref.watch(currentUserProvider))) ...[
            if (widget.excelBuilder != null)
              IconButton(
                key: const ValueKey('export-excel'),
                icon: const Icon(Icons.table_view_outlined),
                tooltip: l10n.commonExportExcel,
                onPressed: _canExportExcel ? _exportExcel : null,
              ),
            if (widget.pdfBuilder != null) ...[
              IconButton(
                key: const ValueKey('export-print'),
                icon: const Icon(Icons.print_outlined),
                tooltip: l10n.commonPrint,
                onPressed: _canExport ? _printReport : null,
              ),
              IconButton(
                key: const ValueKey('export-pdf'),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                tooltip: l10n.commonSavePdf,
                onPressed: _canExport ? _savePdf : null,
              ),
            ],
          ],
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRetry,
            onPressed: _load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            ReportFilterBar(
              value: _filter,
              onChanged: _applyFilter,
              showEmployeeFilter: false,
              showHourFilter: false,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PosFilterChip(
                    key: const ValueKey('cost-show-all'),
                    label: l10n.dailyPurchasesShowAll,
                    selected: _showingAll,
                    onTap: _toggleShowAll,
                  ),
                  if (widget.showDailyPurchasesToggle) ...[
                    Text(
                      '${l10n.profitIncludeDailyPurchases}:',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    PosFilterChip(
                      key: const ValueKey('daily-purchases-on'),
                      label: l10n.profitDailyPurchasesOn,
                      selected: _includeDailyPurchases,
                      onTap: () => _setIncludeDailyPurchases(true),
                    ),
                    PosFilterChip(
                      key: const ValueKey('daily-purchases-off'),
                      label: l10n.profitDailyPurchasesOff,
                      selected: !_includeDailyPurchases,
                      onTap: () => _setIncludeDailyPurchases(false),
                    ),
                  ],
                  if (widget.showProfitModeToggle) ...[
                    Text(
                      '${l10n.profitModeLabel}:',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    PosFilterChip(
                      key: const ValueKey('profit-mode-cogs'),
                      label: l10n.profitModeCogs,
                      selected: (_profitMode ?? 'COGS') != 'PURCHASES',
                      onTap: () => _setProfitMode('COGS'),
                    ),
                    PosFilterChip(
                      key: const ValueKey('profit-mode-purchases'),
                      label: l10n.profitModePurchases,
                      selected: _profitMode == 'PURCHASES',
                      onTap: () => _setProfitMode('PURCHASES'),
                    ),
                  ],
                  if (widget.showCostBasis) ...[
                    Text(
                      '${l10n.costBasisLabel}:',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    PosFilterChip(
                      key: const ValueKey('cost-basis-billed'),
                      label: l10n.costBasisBilled,
                      selected: _basis == CostBasis.billed,
                      onTap: () => _setBasis(CostBasis.billed),
                    ),
                    PosFilterChip(
                      key: const ValueKey('cost-basis-received'),
                      label: l10n.costBasisReceived,
                      selected: _basis == CostBasis.received,
                      onTap: () => _setBasis(CostBasis.received),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.showDailyPurchasesToggle)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l10n.profitDailyPurchasesHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (widget.showCostBasis)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l10n.costBasisHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (_loading)
              const ReportSkeleton()
            else if (_error != null)
              _errorView()
            else if (_data != null)
              widget.contentBuilder(context, _data as T, watchCurrency(ref)),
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
            ElevatedButton(
                onPressed: _load, child: Text(context.l10n.commonRetry)),
          ],
        ),
      );
}
