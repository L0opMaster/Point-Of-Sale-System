import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'report_api.dart';
import 'report_excel_export.dart';
import 'report_widgets.dart';

String _when(final DateTime? t) => t == null
    ? '—'
    : '${isoDate(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// May [u] open the X report of a shift (the server's FOR_SHIFT guard)?
bool canViewXReport(final AdminUser? u) => u?.canAny(const ['SHIFTS_XREPORT_VIEW', 'SHIFTS_REPORTS_VIEW_ALL']) ?? false;
bool canViewZReport(final AdminUser? u) => u?.can('SHIFTS_ZREPORT_VIEW') ?? false;
bool canApproveVariance(final AdminUser? u) => u?.can('SHIFTS_VARIANCE_APPROVE') ?? false;
bool canForceCloseShift(final AdminUser? u) => u?.can('SHIFTS_CURRENT_FORCE_CLOSE') ?? false;

/// Shift History (SHIFTS_HISTORY_VIEW), ported from the POS's `ShiftHistoryScreen` as a wide table: when each shift opened and closed, the
/// store and register, who ran it, opening / expected / counted cash, the variance and the sales - over the period picked, newest first.
/// A running shift opens its X report, a closed one its Z report (each with its own right). Store: the App Bar (report_api.dart).
class ShiftHistoryScreen extends ConsumerStatefulWidget {
  const ShiftHistoryScreen({super.key});

  @override
  ConsumerState<ShiftHistoryScreen> createState() => _ShiftHistoryScreenState();
}

class _ShiftHistoryScreenState extends ConsumerState<ShiftHistoryScreen> {
  DateSpan _span = PeriodPicker.presets()['week']!;
  String? _status;
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final AsyncValue<List<ShiftRow>> shifts = ref.watch(shiftHistoryProvider);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<String>(
          key: const ValueKey('shift-status'),
          initialValue: _status ?? '',
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.filter_list, size: 18)),
          items: [
            const DropdownMenuItem(value: '', child: Text('Every status')),
            for (final s in ['OPEN', 'PENDING_APPROVAL', 'CLOSED']) DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' '))),
          ],
          onChanged: (v) => setState(() => _status = (v == null || v.isEmpty) ? null : v),
        ),
      ),
      Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
    ];
    final List<ShiftRow>? visibleForExport = shifts.valueOrNull == null
        ? null
        : [
            for (final s in shifts.valueOrNull!)
              if ((s.openedAt == null || _span.contains(s.openedAt!)) && (_status == null || s.status == _status)) s,
          ];
    final actions = [
      ExcelExportButton(
        enabled: visibleForExport != null && visibleForExport.isNotEmpty,
        onExport: () => saveAdminWorkbook(
          context,
          ref,
          'shift_history_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
          AdminReportExcelBuilder.shiftHistory(rows: visibleForExport!, span: _span, scopeLabel: scope, currency: currency),
        ),
      ),
      IconButton(key: const ValueKey('report-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(shiftHistoryProvider), icon: const Icon(Icons.refresh)),
    ];
    return shifts.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(filters: filters, actions: actions,
          child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the shifts', body: apiErrorText(e), onRetry: () => ref.invalidate(shiftHistoryProvider))),
      data: (all) {
        final visible = [
          for (final s in all)
            if ((s.openedAt == null || _span.contains(s.openedAt!)) && (_status == null || s.status == _status)) s,
        ];
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: const DataViewMessage(key: ValueKey('shifts-empty'), icon: Icons.schedule, title: 'No shift in this period'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          refreshing: shifts.isRefreshing,
          child: PaginatedDataTable(
            key: const ValueKey('shifts-table'),
            header: Text('${visible.length} shifts', key: const ValueKey('shifts-count')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (n) => setState(() => _rowsPerPage = n ?? _rowsPerPage),
            showFirstLastButtons: true,
            // the report button first: the table is wide and it must not hide past the right edge
            columns: const [
              DataColumn(label: Text('Report')),
              DataColumn(label: Text('Opened')),
              DataColumn(label: Text('Closed')),
              DataColumn(label: Text('Store')),
              DataColumn(label: Text('Register')),
              DataColumn(label: Text('Opened by')),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('Opening'), numeric: true),
              DataColumn(label: Text('Expected'), numeric: true),
              DataColumn(label: Text('Counted'), numeric: true),
              DataColumn(label: Text('Variance'), numeric: true),
              DataColumn(label: Text('Sales'), numeric: true),
            ],
            source: _ShiftSource(
              visible,
              currency,
              Theme.of(context).colorScheme,
              canViewXReport(me),
              canViewZReport(me),
              canApproveVariance(me),
              canForceCloseShift(me),
              (s, kind) => showShiftReportDialog(context, kind, s.id, '${kind.toUpperCase()} report · ${s.register ?? 'shift #${s.id}'}'),
              (s, approve) => _handleVarianceDecision(s, approve: approve, defaultEmail: me?.email ?? ''),
              (s) => _handleForceClose(s, defaultEmail: me?.email ?? ''),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleForceClose(final ShiftRow shift, {required final String defaultEmail}) async {
    final messenger = ScaffoldMessenger.of(context);
    final ShiftRow? closed = await showDialog<ShiftRow>(
      context: context,
      builder: (_) => _ShiftForceCloseDialog(shift: shift, defaultEmail: defaultEmail),
    );
    if (closed != null) {
      ref.invalidate(shiftHistoryProvider);
      messenger.showSnackBar(SnackBar(
        content: Text(
          closed.isPendingApproval
              ? 'Shift #${shift.id} closed and sent for variance approval'
              : 'Shift #${shift.id} force-closed',
        ),
      ));
    }
  }

  Future<void> _handleVarianceDecision(final ShiftRow shift, {required final bool approve, required final String defaultEmail}) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ShiftVarianceDialog(shift: shift, approve: approve, defaultEmail: defaultEmail),
    );
    if (ok == true) {
      ref.invalidate(shiftHistoryProvider);
      messenger.showSnackBar(SnackBar(
        content: Text(approve ? 'Shift #${shift.id} variance approved' : 'Shift #${shift.id} sent back for recount'),
      ));
    }
  }
}

class _ShiftSource extends DataTableSource {
  _ShiftSource(
    this.rows,
    this.currency,
    this.scheme,
    this.x,
    this.z,
    this.canApprove,
    this.canForceClose,
    this.open,
    this.onVariance,
    this.onForceClose,
  );

  final List<ShiftRow> rows;
  final String currency;
  final ColorScheme scheme;
  final bool x;
  final bool z;
  final bool canApprove;
  final bool canForceClose;
  final void Function(ShiftRow, String) open;
  final void Function(ShiftRow, bool) onVariance;
  final void Function(ShiftRow) onForceClose;

  String _m(final double? v) => v == null ? '—' : formatAmount(v, currency);

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final ShiftRow s = rows[index];
    final double v = s.variance ?? 0;
    return DataRow.byIndex(index: index, cells: [
      DataCell(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.isOpen)
            if (x) TextButton(key: ValueKey('shift-x-${s.id}'), onPressed: () => open(s, 'x'), child: const Text('X report')) else const SizedBox.shrink()
          else
            if (z) TextButton(key: ValueKey('shift-z-${s.id}'), onPressed: () => open(s, 'z'), child: const Text('Z report')) else const SizedBox.shrink(),
          if (s.status == 'OPEN' && canForceClose)
            TextButton(
              key: ValueKey('shift-force-close-${s.id}'),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => onForceClose(s),
              child: const Text('Force close'),
            ),
          if (s.isPendingApproval && canApprove) ...[
            TextButton(
              key: ValueKey('shift-approve-${s.id}'),
              onPressed: () => onVariance(s, true),
              child: const Text('Approve'),
            ),
            TextButton(
              key: ValueKey('shift-reject-${s.id}'),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => onVariance(s, false),
              child: const Text('Reject'),
            ),
          ],
        ],
      )),
      DataCell(Text(_when(s.openedAt))),
      DataCell(Text(_when(s.closedAt))),
      DataCell(Text(s.storeName ?? '—')),
      DataCell(Text(s.register ?? '—')),
      DataCell(Text(s.openedBy ?? '—')),
      DataCell(_statusChip(s.status)),
      DataCell(Text(_m(s.openingCash), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]))),
      DataCell(Text(_m(s.expectedCash), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]))),
      DataCell(Text(_m(s.closingCash), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]))),
      DataCell(Text(
        s.variance == null ? '—' : '${v > 0 ? '+' : ''}${_m(s.variance)}',
        style: TextStyle(
          fontWeight: v != 0 ? FontWeight.w600 : null,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: v < 0 ? scheme.error : (v > 0 ? Colors.orange.shade800 : null),
        ),
      )),
      DataCell(Text('${_m(s.salesTotal)} · ${s.salesCount}', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]))),
    ]);
  }

  Widget _statusChip(final String status) {
    final (String label, IconData icon, Color? bg, Color? fg) = switch (status) {
      'PENDING_APPROVAL' => ('Pending approval', Icons.warning_amber_rounded, Colors.amber.shade100, Colors.amber.shade900),
      'OPEN' => ('Open', Icons.radio_button_checked, scheme.primaryContainer, scheme.onPrimaryContainer),
      'CLOSED' => ('Closed', Icons.check_circle_outline, null, scheme.onSurfaceVariant),
      _ => (status.replaceAll('_', ' '), Icons.info_outline, null, null),
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      backgroundColor: bg,
      avatar: Icon(icon, size: 15, color: fg),
      label: Text(label, style: TextStyle(fontSize: 12, color: fg, fontWeight: status == 'PENDING_APPROVAL' ? FontWeight.w600 : null)),
    );
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}

/// A shift's X or Z report in a responsive wide dialog.
Future<void> showShiftReportDialog(final BuildContext context, final String kind, final int shiftId, final String title) => showDialog<void>(
      context: context,
      builder: (c) {
        final Size screen = MediaQuery.sizeOf(c);
        return HeaderedAlertDialog(
          key: const ValueKey('shift-report-dialog'),
          title: Text(title),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (screen.width - 64).clamp(320, 900),
              maxHeight: (screen.height * 0.78).clamp(320, 640),
            ),
            child: SizedBox(
              width: (screen.width - 64).clamp(320, 900),
              height: (screen.height * 0.75).clamp(320, 600),
              child: ShiftReportView(kind: kind, shiftId: shiftId),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Close'))],
        );
      },
    );

class _ShiftVarianceDialog extends ConsumerStatefulWidget {
  const _ShiftVarianceDialog({required this.shift, required this.approve, required this.defaultEmail});

  final ShiftRow shift;
  final bool approve;
  final String defaultEmail;

  @override
  ConsumerState<_ShiftVarianceDialog> createState() => _ShiftVarianceDialogState();
}

class _ShiftVarianceDialogState extends ConsumerState<_ShiftVarianceDialog> {
  late final TextEditingController _email = TextEditingController(text: widget.defaultEmail);
  final TextEditingController _password = TextEditingController();
  final TextEditingController _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String email = _email.text.trim();
    final String password = _password.text;
    final String note = _note.text.trim();
    if (email.isEmpty || password.isEmpty) {
      return setState(() => _error = 'Manager email and password are required.');
    }
    if (!widget.approve && note.isEmpty) {
      return setState(() => _error = 'Please enter a reason for sending the shift back.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(authServiceProvider);
      if (widget.approve) {
        await approveShiftVariance(auth, widget.shift.id, managerEmail: email, password: password, note: note);
      } else {
        await rejectShiftVariance(auth, widget.shift.id, managerEmail: email, password: password, reason: note);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String label = widget.shift.register ?? 'Shift #${widget.shift.id}';
    return HeaderedAlertDialog(
      key: const ValueKey('shift-variance-dialog'),
      closeEnabled: !_busy,
      title: Text(widget.approve ? 'Approve shift variance · $label' : 'Reject shift count · $label'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.approve
                  ? 'Confirm your manager credentials to finalize this shift with its cash variance.'
                  : 'Confirm your manager credentials to reopen this shift so the cashier can recount.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('variance-email'),
              controller: _email,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Manager email *', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('variance-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password *', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('variance-note'),
              controller: _note,
              enabled: !_busy,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: widget.approve ? 'Approval note (optional)' : 'Reason for rejection *',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, key: const ValueKey('variance-error'), style: TextStyle(color: scheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('variance-submit'),
          style: widget.approve ? null : FilledButton.styleFrom(backgroundColor: scheme.error),
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Saving...' : (widget.approve ? 'Approve & close' : 'Reject & reopen')),
        ),
      ],
    );
  }
}

class _ShiftForceCloseDialog extends ConsumerStatefulWidget {
  const _ShiftForceCloseDialog({required this.shift, required this.defaultEmail});

  final ShiftRow shift;
  final String defaultEmail;

  @override
  ConsumerState<_ShiftForceCloseDialog> createState() => _ShiftForceCloseDialogState();
}

class _ShiftForceCloseDialogState extends ConsumerState<_ShiftForceCloseDialog> {
  final TextEditingController _closingCash = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  late final TextEditingController _email = TextEditingController(text: widget.defaultEmail);
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _closingCash.dispose();
    _reason.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final double? cash = double.tryParse(_closingCash.text.trim());
    final String reason = _reason.text.trim();
    final String email = _email.text.trim();
    final String password = _password.text;
    if (cash == null || cash < 0) {
      return setState(() => _error = 'Enter a valid counted closing cash amount.');
    }
    if (reason.isEmpty) {
      return setState(() => _error = 'Override reason is required for force close.');
    }
    if (email.isEmpty || password.isEmpty) {
      return setState(() => _error = 'Manager email and password are required.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ShiftRow closed = await forceCloseShift(
        ref.read(authServiceProvider),
        widget.shift.id,
        closingCash: cash,
        managerEmail: email,
        managerPassword: password,
        overrideReason: reason,
      );
      if (mounted) Navigator.of(context).pop(closed);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String label = widget.shift.register ?? 'Shift #${widget.shift.id}';
    final String opener = widget.shift.openedBy == null ? '' : ' (opened by ${widget.shift.openedBy})';
    return HeaderedAlertDialog(
      key: const ValueKey('shift-force-close-dialog'),
      closeEnabled: !_busy,
      title: Text('Force close shift · $label'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Text(
              'Enter the counted drawer cash, reason, and your credentials to close this shift$opener. '
              'This creates a final Z Report (or routes large cash variances for approval).',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('force-close-cash'),
              controller: _closingCash,
              enabled: !_busy,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Counted closing cash ($currency) *',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('force-close-reason'),
              controller: _reason,
              enabled: !_busy,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Override reason *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('force-close-email'),
              controller: _email,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Manager / Admin email *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('force-close-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password *',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, key: const ValueKey('force-close-error'), style: TextStyle(color: scheme.error)),
            ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('force-close-submit'),
          style: FilledButton.styleFrom(backgroundColor: scheme.error),
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Closing...' : 'Force close'),
        ),
      ],
    );
  }
}

/// X Report (SHIFTS_XREPORT_VIEW): the running shifts on the left, the chosen one's live X report on the right. The web panel has no register
/// of its own, so the shift is chosen from the list (`GET /api/shifts/{id}/x-report`) - listing the shifts needs SHIFTS_HISTORY_VIEW.
class XReportScreen extends ConsumerStatefulWidget {
  const XReportScreen({super.key});

  @override
  ConsumerState<XReportScreen> createState() => _XReportScreenState();
}

class _XReportScreenState extends ConsumerState<XReportScreen> {
  int? _shift;

  @override
  Widget build(final BuildContext context) {
    if (!(ref.watch(currentUserProvider)?.can('SHIFTS_HISTORY_VIEW') ?? false)) {
      return const DataView(filters: [], child: DataViewMessage(key: ValueKey('x-needs-history'), icon: Icons.lock_outline,
          title: 'Choosing a shift needs the Shift History right', body: 'The web panel has no register: an X report is opened from the list of running shifts.'));
    }
    final AsyncValue<List<ShiftRow>> shifts = ref.watch(shiftHistoryProvider);
    return shifts.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => DataView(filters: const [], child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the shifts', body: apiErrorText(e), onRetry: () => ref.invalidate(shiftHistoryProvider))),
      data: (all) {
        final open = [for (final s in all) if (s.isOpen) s];
        final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
        final String scope = reportScopeLabel(ref);
        return _MasterDetail(
          listTitle: '${open.length} running shifts · $scope',
          empty: 'No shift is running',
          listAction: ExcelExportButton(
            enabled: open.isNotEmpty,
            onExport: () => saveAdminWorkbook(
              context,
              ref,
              'running_shifts.xlsx',
              AdminReportExcelBuilder.shiftHistory(rows: open, scopeLabel: scope, currency: currency),
            ),
          ),
          items: [
            for (final s in open)
              (s.id, '${s.register ?? 'Shift #${s.id}'} · ${s.storeName ?? ''}', 'Opened ${_when(s.openedAt)} by ${s.openedBy ?? '—'}'),
          ],
          selected: _shift,
          onSelect: (id) => setState(() => _shift = id),
          detail: _shift == null || !open.any((s) => s.id == _shift) ? null : ShiftReportView(key: ValueKey('x-$_shift'), kind: 'x', shiftId: _shift!),
          keyPrefix: 'x',
        );
      },
    );
  }
}

/// Z Report (SHIFTS_ZREPORT_VIEW): the finalized shifts of the period on the left (`GET /api/shifts/z-report/history`), the chosen one's
/// stored Z snapshot on the right - never a recalculation.
class ZReportScreen extends ConsumerStatefulWidget {
  const ZReportScreen({super.key});

  @override
  ConsumerState<ZReportScreen> createState() => _ZReportScreenState();
}

class _ZReportScreenState extends ConsumerState<ZReportScreen> {
  DateSpan _span = PeriodPicker.presets()['week']!;
  int? _shift;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<ZListItem>> list = ref.watch(zReportListProvider);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    final List<ZListItem>? shownForExport = list.valueOrNull == null
        ? null
        : [for (final z in list.valueOrNull!) if (z.finalizedAt == null || _span.contains(z.finalizedAt!)) z];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
          Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
          ExcelExportButton(
            enabled: shownForExport != null && shownForExport.isNotEmpty,
            onExport: () => saveAdminWorkbook(
              context,
              ref,
              'z_reports_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.zReportList(rows: shownForExport!, span: _span, scopeLabel: scope, currency: currency),
            ),
          ),
        ]),
      ),
      Expanded(
        child: list.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => DataView(filters: const [], child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the Z reports', body: apiErrorText(e), onRetry: () => ref.invalidate(zReportListProvider))),
          data: (all) {
            final shown = [for (final z in all) if (z.finalizedAt == null || _span.contains(z.finalizedAt!)) z];
            return _MasterDetail(
              listTitle: '${shown.length} Z reports',
              empty: 'No shift was closed in this period',
              items: [
                for (final z in shown)
                  (z.shiftId, '${z.number ?? 'Z #${z.shiftId}'} · ${z.register ?? ''}',
                      '${z.storeName ?? ''} · ${_when(z.finalizedAt)} · counted ${z.closingCash == null ? '—' : formatAmount(z.closingCash!, currency)}'),
              ],
              selected: _shift,
              onSelect: (id) => setState(() => _shift = id),
              detail: _shift == null || !shown.any((z) => z.shiftId == _shift) ? null : ShiftReportView(key: ValueKey('z-$_shift'), kind: 'z', shiftId: _shift!),
              keyPrefix: 'z',
            );
          },
        ),
      ),
    ]);
  }
}

class _MasterDetail extends StatelessWidget {
  const _MasterDetail({required this.listTitle, required this.empty, required this.items, required this.selected, required this.onSelect, required this.detail, required this.keyPrefix, this.listAction});

  final String listTitle;
  final String empty;

  /// (id, title, subtitle).
  final List<(int, String, String)> items;
  final int? selected;
  final ValueChanged<int> onSelect;
  final Widget? detail;
  final String keyPrefix;
  final Widget? listAction;

  @override
  Widget build(final BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final Widget listCard = Card(
              margin: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(children: [
                    Expanded(child: Text(listTitle, key: ValueKey('$keyPrefix-list-title'), style: Theme.of(context).textTheme.titleMedium)),
                    ?listAction,
                  ]),
                ),
                const Divider(height: 1),
                if (items.isEmpty)
                  ReportEmpty(empty)
                else
                  Flexible(
                    child: ListView(shrinkWrap: true, children: [
                      for (final (id, title, sub) in items)
                        ListTile(
                          key: ValueKey('$keyPrefix-item-$id'),
                          selected: id == selected,
                          title: Text(title),
                          subtitle: Text(sub),
                          onTap: () => onSelect(id),
                        ),
                    ]),
                  ),
              ]),
            );
            final Widget detailPane = detail ??
                Card(margin: EdgeInsets.zero, child: ReportEmpty(items.isEmpty ? empty : 'Choose a shift to see its report'));
            if (constraints.maxWidth >= 920) {
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 380, child: listCard),
                const SizedBox(width: 16),
                Expanded(child: detailPane),
              ]);
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: listCard),
              const SizedBox(height: 16),
              Expanded(child: detailPane),
            ]);
          },
        ),
      );
}

/// A shift's X (running) or Z (stored) report, section by section: the shift, sales, payments, refunds, credit repayments and the cash
/// drawer, each a two-column list of its figures (payment methods as their own lines).
class ShiftReportView extends ConsumerWidget {
  const ShiftReportView({super.key, required this.kind, required this.shiftId});

  /// 'x' or 'z'.
  final String kind;
  final int shiftId;

  static const Map<String, String> _titles = {
    'sales': 'Sales',
    'payments': 'Payments',
    'refunds': 'Refunds',
    'repayments': 'Credit repayments',
    'cashDrawer': 'Cash drawer',
  };

  static String _label(final String field) =>
      field.replaceAllMapped(RegExp('([A-Z])'), (m) => ' ${m[1]!.toLowerCase()}').replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase());

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final AsyncValue<ShiftReport> report = ref.watch(shiftReportProvider((kind, shiftId)));
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    String fmt(final String field, final Object? v) {
      if (v == null) return '—';
      if (v is num) return field.toLowerCase().endsWith('count') ? '$v' : formatAmount(v.toDouble(), currency);
      return '$v';
    }

    return report.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Card(margin: EdgeInsets.zero, child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the ${kind.toUpperCase()} report', body: apiErrorText(e))),
      data: (r) {
        final Map<String, dynamic> shift = r.shift;
        return SingleChildScrollView(
          key: ValueKey('shift-report-$kind-$shiftId'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(kind == 'x' ? Icons.receipt_long_rounded : Icons.lock_clock_rounded),
                title: Text('${kind.toUpperCase()} report${r.number == null ? '' : ' ${r.number}'} · ${shift['registerName'] ?? shift['registerCode'] ?? ''}'),
                subtitle: Text('${shift['storeName'] ?? ''} · opened ${_when(DateTime.tryParse('${shift['openedAt'] ?? ''}')?.toLocal())} by ${shift['openedBy'] ?? '—'}'
                    '${shift['closedAt'] == null ? '' : ' · closed ${_when(DateTime.tryParse('${shift['closedAt']}')?.toLocal())}'}'),
                trailing: ExcelExportButton(
                  onExport: () => saveAdminWorkbook(
                    context,
                    ref,
                    '${kind}_report_shift_$shiftId.xlsx',
                    AdminReportExcelBuilder.shiftReport(report: r, kind: kind, shiftId: shiftId, currency: currency),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final MapEntry(key: name, value: section) in r.sections.entries)
                if (section.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
                    child: Card(
                      key: ValueKey('section-$name'),
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(_titles[name] ?? name, style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 8),
                          for (final MapEntry(key: field, value: v) in section.entries)
                            if (v is List)
                              // the payment methods of the section, one line each
                              for (final m in v.whereType<Map>())
                                _line('  ${'${m['method'] ?? ''}'.replaceAll('_', ' ')} (${m['count'] ?? 0})', formatAmount((m['total'] as num?)?.toDouble() ?? 0, currency))
                            else
                              _line(_label(field), fmt(field, v), id: '$kind-$name-$field'),
                        ]),
                      ),
                    ),
                  ),
            ]),
          ]),
        );
      },
    );
  }

  static Widget _line(final String label, final String v, {String? id}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(v, key: id == null ? null : ValueKey(id), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        ]),
      );
}
