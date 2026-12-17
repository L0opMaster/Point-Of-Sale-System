import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/models/daily_close_model.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../services/daily_close_service.dart';
import '../services/print_service.dart';

/// Reports > Store daily close (decision 38): one store's day, added up from the Z Reports of all its shifts. Read only; printable on the
/// 80mm printer or as an A4 PDF under the store's header. The server decides which store(s) the caller may see.
class DailyCloseScreen extends ConsumerStatefulWidget {
  const DailyCloseScreen({super.key});

  @override
  ConsumerState<DailyCloseScreen> createState() => _DailyCloseScreenState();
}

class _DailyCloseScreenState extends ConsumerState<DailyCloseScreen> {
  DateTime _day = DateTime.now();
  DailyClose? _close;
  bool _loading = true;
  bool _failed = false;
  bool _printing = false;

  String get _date => '${_day.year.toString().padLeft(4, '0')}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final c = await ref.read(dailyCloseServiceProvider).dailyClose(_date, storeId: StoreScopedReads.allStoresView ? null : StoreScopedReads.currentStoreId);
      if (!mounted) return;
      setState(() {
        _close = c;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (picked != null) {
      _day = picked;
      await _load();
    }
  }

  Future<void> _print({required bool thermal}) async {
    final close = _close;
    if (close == null) return;
    setState(() => _printing = true);
    try {
      final printer = ref.read(printServiceProvider);
      if (thermal) {
        await printer.printDailyCloseThermal(context, close);
      } else {
        await printer.printDailyCloseA4(context, close);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.xReportPrintFailed('$e'))));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.dailyCloseTitle),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        actions: [
          IconButton(key: const ValueKey('daily-close-date'), tooltip: l10n.dailyCloseDate, icon: const Icon(Icons.calendar_today), onPressed: _pickDay),
          IconButton(tooltip: l10n.commonRefresh, icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
        ],
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final l10n = context.l10n;
    final close = _close;
    if (_loading && close == null) return const Center(child: CircularProgressIndicator());
    if (_failed || close == null) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(l10n.dailyCloseLoadFailed),
        TextButton(onPressed: _load, child: Text(l10n.commonRefresh)),
      ]));
    }
    final currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    String money(double v) => formatAmount(v, currency);
    final h = close.storeHeader;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(close.date, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        if ((close.storeName ?? '').isNotEmpty)
          Text(close.storeName!, key: const ValueKey('daily-close-store'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        if ((h?.address ?? '').isNotEmpty) Text(h!.address!),
        if ((h?.phone ?? '').isNotEmpty) Text(h!.phone!),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            key: const ValueKey('daily-close-print-80mm'),
            onPressed: _printing ? null : () => _print(thermal: true),
            icon: const Icon(Icons.receipt_long),
            label: Text(l10n.xReportPrint80),
          ),
          OutlinedButton.icon(
            key: const ValueKey('daily-close-print-a4'),
            onPressed: _printing ? null : () => _print(thermal: false),
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(l10n.xReportPrintA4),
          ),
        ]),
        const SizedBox(height: 12),
        if (close.shiftCount == 0)
          Text(l10n.dailyCloseNoShifts, key: const ValueKey('daily-close-empty'))
        else ...[
          _section(l10n.dailyCloseZReports, [
            for (final z in close.shiftReports) _row('${z.reportNumber}${(z.registerCode ?? '').isNotEmpty ? ' · ${z.registerCode}' : ''}', money(z.netSales)),
          ]),
          _section(l10n.xReportSales, [
            _row(l10n.xReportGrossSales, money(close.sales.grossSales)),
            _row(l10n.xReportDiscounts, money(close.discounts)),
            _row(l10n.xReportNetSales, money(close.sales.netSales), bold: true),
            _row(l10n.dailyCloseVoids, '${close.voids.count} / ${money(close.voids.total)}'),
          ]),
          _section(l10n.xReportPayments, [
            for (final m in close.payments.byMethod) _row(m.method, money(m.total)),
            _row(l10n.xReportTotal, money(close.payments.total), bold: true),
          ]),
          _section(l10n.xReportRefunds, [_row(l10n.xReportTotalRefunds, money(close.refunds.totalRefunds))]),
          _section(l10n.xReportCashDrawer, [
            _row(l10n.xReportExpectedCash, money(close.cashDrawer.expectedCash), bold: true),
            if (close.cashDrawer.closingCash != null) _row(l10n.xReportCountedCash, money(close.cashDrawer.closingCash!)),
            if (close.cashDrawer.variance != null) _row(l10n.xReportVariance, money(close.cashDrawer.variance!)),
          ]),
        ],
      ],
    );
  }

  Widget _section(String title, List<Widget> rows) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            const Divider(),
            ...rows,
          ]),
        ),
      );

  Widget _row(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(value, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
        ]),
      );
}
