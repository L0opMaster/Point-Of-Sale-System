import 'package:flutter/material.dart';
import '../../inventory/widgets/current_store_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/shift_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../models/shift_model.dart';
import '../providers/shift_provider.dart';
import '../services/shift_service.dart';
import '../../reports/services/report_excel_export_service.dart';
import '../../../core/widgets/dialog_header.dart';

class ShiftHistoryScreen extends ConsumerStatefulWidget {
  const ShiftHistoryScreen({super.key});

  @override
  ConsumerState<ShiftHistoryScreen> createState() =>
      _ShiftHistoryScreenState();
}

class _ShiftHistoryScreenState extends ConsumerState<ShiftHistoryScreen> {
  @override
  void initState() {
    super.initState();
    // Reloads fresh every time this screen is navigated to, so it never
    // shows stale data from a shift opened/closed earlier in the session.
    Future.microtask(
      () => ref.read(shiftHistoryProvider.notifier).loadHistory(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(shiftHistoryProvider);
    final cur = watchCurrency(ref);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.shiftHistoryScreenTitle),
        actions: [
          IconButton(
            key: const ValueKey('shift-history-export-excel'),
            tooltip: context.l10n.commonExportExcel,
            icon: const Icon(Icons.table_view_outlined),
            onPressed: state.shifts.isEmpty
                ? null
                : () => saveExcelWorkbook(
                      context: context,
                      ref: ref,
                      filename: 'shift_history.xlsx',
                      workbook: PosReportExcelBuilder.shiftHistory(
                        l10n: context.l10n,
                        currency: cur,
                        shifts: state.shifts,
                      ),
                    ),
          ),
          IconButton(
            tooltip: context.l10n.commonRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: state.loading
                ? null
                : () => ref.read(shiftHistoryProvider.notifier).loadHistory(),
          ),
        ],
      ),
      body: Column(children: [const CurrentStoreLine(), Expanded(child: _buildBody(context, state))]),
    );
  }

  Widget _buildBody(BuildContext context, ShiftHistoryState state) {
    if (state.loading && state.shifts.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [AdminListSkeleton(rowCount: 5)],
      );
    }
    if (state.error != null && state.shifts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n.shiftHistoryLoadFailed(state.error!),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () =>
                    ref.read(shiftHistoryProvider.notifier).loadHistory(),
                child: Text(context.l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
    }
    if (state.shifts.isEmpty) {
      return Center(child: Text(context.l10n.shiftHistoryEmpty));
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(shiftHistoryProvider.notifier).loadHistory(),
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: state.shifts.length,
        itemBuilder: (context, index) =>
            _ShiftHistoryCard(shift: state.shifts[index]),
      ),
    );
  }
}

class _ShiftHistoryCard extends ConsumerWidget {
  const _ShiftHistoryCard({required this.shift});

  final Shift shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cur = watchCurrency(ref);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.l10n.shiftScreenShiftNumber(shift.id.toString()),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              _StatusBadge(status: shift.status),
            ],
          ),
          if (shift.storeName != null) ...[
            const SizedBox(height: 4),
            Text(
              shift.storeName!,
              style: const TextStyle(color: PosTheme.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            context.l10n.shiftScreenOpened(
              '${formatReceiptDate(shift.startTime)} '
              '${formatReceiptTime(shift.startTime)}',
            ),
          ),
          if (shift.closedAt != null)
            Text(
              context.l10n.shiftHistoryClosed(
                '${formatReceiptDate(shift.closedAt!)} '
                '${formatReceiptTime(shift.closedAt!)}',
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(context.l10n.shiftScreenOpeningCash(
                formatAmount(shift.openingFloat, cur),
              )),
              if (shift.salesTotal != null)
                Text(context.l10n.shiftHistorySales(
                  formatAmount(shift.salesTotal!, cur),
                )),
              if (shift.closingCash != null)
                Text(context.l10n.shiftHistoryClosingCash(
                  formatAmount(shift.closingCash!, cur),
                )),
              if (shift.expectedCash != null)
                Text(context.l10n.shiftScreenExpectedCash(
                  formatAmount(shift.expectedCash!, cur),
                )),
              if (shift.variance != null)
                Text(context.l10n.shiftScreenVariance(
                  formatAmount(shift.variance!, cur),
                )),
            ],
          ),
          if (shift.isOpen && ShiftAccess.canForceClose(ref.watch(currentUserProvider))) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: ValueKey('history-force-close-${shift.id}'),
                onPressed: () => _forceClose(context, ref),
                icon: const Icon(Icons.admin_panel_settings),
                label: Text(context.l10n.shiftScreenForceCloseShift),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _forceClose(BuildContext context, WidgetRef ref) async {
    final user = ref.read(currentUserProvider);
    final done = await showDialog<_ForceCloseResult>(
      context: context,
      builder: (_) => _ForceCloseDialog(
        shift: shift,
        initialEmail: ShiftAccess.isManagerOrOwner(user) ? (user?.email ?? '') : '',
      ),
    );
    if (done == null || !context.mounted) return;
    if (done.closed) {
      await ref.read(shiftHistoryProvider.notifier).loadHistory();
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done.message)));
  }
}

class _ForceCloseResult {
  const _ForceCloseResult(this.closed, this.message);
  final bool closed;
  final String message;
}

/// Manager force-close of an open shift from Shift History - the way to close an old shift no screen of the current
/// register shows (for example one opened before registers existed). Same rules as the Shift screen: the counted
/// cash, a reason, and a manager's or owner's own e-mail and password; the server decides CLOSED or waiting for
/// approval, and one failed attempt is reported, never retried.
class _ForceCloseDialog extends ConsumerStatefulWidget {
  const _ForceCloseDialog({required this.shift, required this.initialEmail});

  final Shift shift;
  final String initialEmail;

  @override
  ConsumerState<_ForceCloseDialog> createState() => _ForceCloseDialogState();
}

class _ForceCloseDialogState extends ConsumerState<_ForceCloseDialog> {
  late final TextEditingController _count = TextEditingController();
  late final TextEditingController _reason = TextEditingController();
  late final TextEditingController _email = TextEditingController(text: widget.initialEmail);
  final TextEditingController _password = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _count.dispose();
    _reason.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _ready =>
      !_submitting &&
      double.tryParse(_count.text.trim()) != null &&
      _reason.text.trim().isNotEmpty &&
      _email.text.trim().isNotEmpty &&
      _password.text.isNotEmpty;

  /// A typo in the manager's e-mail or password: the dialog stays open so they can fix it and press again.
  bool _isCredentialRefusal(Object e) {
    if (e is! ApiException || e.statusCode != 400) return false;
    final text = e.message.toLowerCase();
    return !text.contains('register') &&
        (text.contains('manager') || text.contains('credential') || text.contains('override reason'));
  }

  Future<void> _submit() async {
    final l10n = context.l10n;
    setState(() => _submitting = true);
    try {
      final closed = await ref.read(shiftServiceProvider).forceCloseShift(
            widget.shift.id,
            double.parse(_count.text.trim()),
            managerEmail: _email.text.trim(),
            managerPassword: _password.text,
            reason: _reason.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(_ForceCloseResult(
        true,
        closed.isPendingApproval ? l10n.shiftScreenCloseSentForApproval : l10n.shiftForceCloseDone,
      ));
    } catch (e) {
      if (!mounted) return;
      if (_isCredentialRefusal(e)) {
        _password.clear();
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.shiftScreenCloseShiftFailed(e.toString()))));
        return;
      }
      final code = e is ApiException ? e.statusCode : null;
      final text = e.toString().toLowerCase();
      final message = code == 403
          ? l10n.shiftForceCloseNotAllowed
          : (text.contains('shift not open') || text.contains('shift not found'))
              ? l10n.shiftForceCloseNoLongerActive
              : l10n.shiftScreenCloseShiftFailed(e.toString());
      Navigator.of(context).pop(_ForceCloseResult(false, message));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      closeEnabled: !_submitting,
      key: const ValueKey('history-force-close-dialog'),
      title: Text(l10n.shiftScreenForceCloseShift),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.shiftForceCloseBody(widget.shift.openedByName ?? '-')),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('history-force-close-count'),
              controller: _count,
              enabled: !_submitting,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l10n.shiftScreenCloseCountLabel, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('history-force-close-reason'),
              controller: _reason,
              enabled: !_submitting,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l10n.shiftForceCloseReasonLabel, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('history-force-close-email'),
              controller: _email,
              enabled: !_submitting,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l10n.shiftApprovalManagerEmail, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('history-force-close-password'),
              controller: _password,
              enabled: !_submitting,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l10n.shiftApprovalManagerPassword, border: const OutlineInputBorder()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _submitting ? null : () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        ElevatedButton(
          key: const ValueKey('history-force-close-submit'),
          onPressed: _ready ? _submit : null,
          child: _submitting
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n.shiftScreenForceCloseShift),
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toUpperCase();
    final String label;
    final Color color;
    switch (normalized) {
      case 'OPEN':
        label = context.l10n.shiftHistoryStatusOpen;
        color = PosTheme.primaryGreen;
        break;
      case 'PENDING_APPROVAL':
        label = context.l10n.shiftHistoryStatusPendingApproval;
        color = PosTheme.warningAmber;
        break;
      default:
        label = context.l10n.shiftHistoryStatusClosed;
        color = PosTheme.textSecondary;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(PosTheme.radiusPill),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
