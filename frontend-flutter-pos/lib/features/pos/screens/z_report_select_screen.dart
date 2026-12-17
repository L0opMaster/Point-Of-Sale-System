import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/models/z_report_model.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../providers/z_report_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/shift_access.dart';
import 'daily_close_screen.dart';
import 'z_report_screen.dart';

/// Reports > Z Report: pick a finalized shift, then open its Z Report.
///
/// The list comes from the Z Report's own endpoint (`GET /api/shifts/z-report/history`), which the server limits to
/// finalized shifts the signed-in user may open: a cashier's own, or any shift for a manager / report viewer. It needs
/// no shift-management permission, and the screen makes no authorization decision - an open or pending shift is not
/// in the list because it has no Z Report. The report itself is still fetched (and authorized) per shift.
class ZReportSelectScreen extends ConsumerStatefulWidget {
  const ZReportSelectScreen({super.key});

  @override
  ConsumerState<ZReportSelectScreen> createState() =>
      _ZReportSelectScreenState();
}

class _ZReportSelectScreenState extends ConsumerState<ZReportSelectScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(zReportListProvider.notifier).load();
    });
  }

  void _reload() => ref.read(zReportListProvider.notifier).load();

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(zReportListProvider);
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.zReportSelectTitle),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          // the store daily close needs SHIFTS_ZREPORT_DAILY_CLOSE on the server; a cashier would only get a 403
          if (ShiftAccess.canOpenDailyClose(ref.watch(currentUserProvider)))
            IconButton(
              key: const ValueKey('z-select-daily-close'),
              tooltip: l10n.dailyCloseTitle,
              icon: const Icon(Icons.event_note),
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const DailyCloseScreen())),
            ),
          IconButton(
            key: const ValueKey('z-select-refresh'),
            tooltip: l10n.commonRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: state.loading ? null : _reload,
          ),
        ],
      ),
      body: _body(context, state),
    );
  }

  String _failureText(BuildContext context, ZReportListState state) {
    final l10n = context.l10n;
    switch (state.failure) {
      case ZReportListFailure.permissionDenied:
        return l10n.zReportListPermissionDenied;
      case ZReportListFailure.malformed:
        return l10n.zReportMalformed;
      case ZReportListFailure.other:
      case null:
        return l10n.zReportListLoadFailed;
    }
  }

  Widget _body(BuildContext context, ZReportListState state) {
    final l10n = context.l10n;
    if (state.loading && state.items.isEmpty && state.failure == null) {
      return ListView(
        key: const ValueKey('z-select-loading'),
        padding: const EdgeInsets.all(16),
        children: const [AdminListSkeleton(rowCount: 5)],
      );
    }
    if (state.failure != null && state.items.isEmpty) {
      return Center(
        key: ValueKey('z-select-failure-${state.failure!.name}'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline,
                  size: 48, color: PosTheme.errorRed),
              const SizedBox(height: 12),
              Text(_failureText(context, state), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const ValueKey('z-select-retry'),
                onPressed: state.loading ? null : _reload,
                child: Text(l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
    }
    if (state.items.isEmpty) {
      return Center(
          key: const ValueKey('z-select-empty'),
          child: Text(l10n.zReportSelectEmpty));
    }
    return RefreshIndicator(
      onRefresh: () => ref.read(zReportListProvider.notifier).load(),
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: state.items.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(l10n.zReportSelectHint,
                  style: const TextStyle(color: PosTheme.textSecondary)),
            );
          }
          return _ReportTile(item: state.items[index - 1]);
        },
      ),
    );
  }
}

class _ReportTile extends ConsumerWidget {
  const _ReportTile({required this.item});

  final ZReportListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    final register = [item.registerCode, item.registerName]
        .where((e) => e != null && e.isNotEmpty)
        .join(' · ');
    final opened = item.openedAt;
    final closed = item.closedAt;
    return Card(
      key: ValueKey('z-select-shift-${item.shiftId}'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        side: const BorderSide(color: PosTheme.borderColor),
      ),
      child: ListTile(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
              builder: (_) => ZReportScreen(shiftId: item.shiftId)),
        ),
        title: Text(
            '${item.reportNumber} · ${l10n.shiftScreenShiftNumber(item.shiftId.toString())}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text([
          if ((item.storeName ?? '').isNotEmpty) item.storeName!,
          if (register.isNotEmpty) register,
          if ((item.openedBy ?? '').isNotEmpty) item.openedBy!,
          if (opened != null)
            l10n.shiftScreenOpened(
                '${formatReceiptDate(opened)} ${formatReceiptTime(opened)}'),
          if (closed != null)
            l10n.shiftHistoryClosed(
                '${formatReceiptDate(closed)} ${formatReceiptTime(closed)}'),
          if (item.closingCash != null)
            l10n.shiftHistoryClosingCash(formatAmount(item.closingCash!, cur)),
        ].join('\n')),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
