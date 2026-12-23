import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/device_register_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/sync/outbox_sync_worker.dart';
import '../../../core/utils/shift_access.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/approval_coordinator.dart';
import '../../../core/utils/api_error_text.dart';
import '../models/shift_model.dart';
import '../models/cash_event_model.dart';
import '../providers/cash_event_provider.dart';
import '../providers/shift_provider.dart';
import '../services/print_service.dart';
import '../services/shift_service.dart';
import '../../reports/services/report_excel_export_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../../../core/widgets/hover_builder.dart';
import '../../../core/widgets/hover_button_styles.dart';
import '../../../core/widgets/dialog_header.dart';

class ShiftScreen extends ConsumerStatefulWidget {
  const ShiftScreen({super.key});

  @override
  ConsumerState<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends ConsumerState<ShiftScreen> {
  int? _loadedShiftId;
  bool _initialLoading = true;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    Future.microtask(() async {
      try {
        await ref.read(shiftProvider.notifier).loadCurrentShift();
      } finally {
        if (mounted) setState(() => _initialLoading = false);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Loads the next page of cash events when scrolled within 200px of the
  /// bottom — same trigger the POS product grid uses. The notifier itself
  /// ignores this while a page is loading or once the last one has arrived.
  void _onScroll() {
    if (_loadedShiftId == null || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      ref.read(cashEventProvider.notifier).loadMore();
    }
  }

  /// A page that doesn't overflow the viewport leaves nothing to scroll, so
  /// no scroll event would ever ask for the next one (a tall screen shows a
  /// whole first page without scrolling). Check once layout is done and keep
  /// going, page after page, until the list overflows or runs out.
  void _loadMoreIfShort() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScroll();
    });
  }

  @override
  Widget build(BuildContext context) {
    void reloadShiftContext() {
      Future.microtask(() {
        if (!mounted) return;
        ref.read(shiftProvider.notifier).loadCurrentShift();
        if (ShiftAccess.canDecideShifts(ref.read(currentUserProvider))) {
          ref.read(pendingApprovalProvider.notifier).load();
        }
      });
    }

    // Re-read the active shift whenever the owner switches store or the device's binding changes.
    ref.listen<int>(storeContextProvider.select((c) => c.epoch), (_, __) => reloadShiftContext());
    ref.listen<int?>(deviceRegisterProvider.select((d) => d.valueOrNull?.storeId), (prev, next) {
      if (prev != null && prev != next) reloadShiftContext();
    });
    final shiftState = ref.watch(shiftProvider);
    final currentShift = shiftState.currentShift;
    // `currentShift` stays populated with the closed shift's data right
    // after Close Shift (so its closing summary is available) — whether a
    // shift is actually open for business is `isShiftOpen`, not merely
    // `currentShift != null`. Branching on presence alone kept showing the
    // active-shift card (with live Cash In/Out/Close buttons) for a shift
    // that had already been closed, until the screen was reopened and
    // re-fetched `/api/shifts/current`, which already filters to OPEN only.
    final bool shiftIsInactive = currentShift == null || !shiftState.isShiftOpen;
    if (!shiftIsInactive && _loadedShiftId != currentShift.id) {
      _loadedShiftId = currentShift.id;
      Future.microtask(
        () => ref.read(cashEventProvider.notifier).loadByShift(currentShift.id),
      );
    } else if (shiftIsInactive) {
      _loadedShiftId = null;
    }
    final cashState = ref.watch(cashEventProvider);
    // Only when the event list actually changed (a page arrived, or the list
    // was reloaded) — NOT on every isLoadingMore flip, or a failing request
    // would be retried in a tight loop.
    ref.listen<CashEventState>(cashEventProvider, (previous, next) {
      if (previous?.events.length != next.events.length) _loadMoreIfShort();
    });
    final cur = watchCurrency(ref);
    // Someone else's open shift, shown to a user who may manage any shift: Close becomes Force Close.
    final me = ref.watch(currentUserProvider);
    final forceClose = !shiftIsInactive &&
        ShiftAccess.isOthersShift(me, currentShift.openedById) &&
        ShiftAccess.canForceClose(me);
    final deviceRegister = ref.watch(deviceRegisterProvider).valueOrNull;
    final requireRegisterBinding =
        ref.watch(deviceControlPolicyProvider.select((p) => p.requireDeviceRegisterBinding));
    // The open shift's own register wins; otherwise what this device is bound to.
    final registerLabel = (!shiftIsInactive
            ? (currentShift.registerCode ?? currentShift.registerName)
            : null) ??
        deviceRegister?.registerLabel;
    final showUnassignedRegisterLine = requireRegisterBinding && (deviceRegister?.isUnassigned ?? false);
    final showEventRows = !shiftIsInactive &&
        !cashState.loading &&
        cashState.events.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.shiftScreenTitle),
        actions: [
          IconButton(
            key: const ValueKey('shift-export-excel'),
            icon: const Icon(Icons.table_view_outlined),
            tooltip: context.l10n.commonExportExcel,
            onPressed: currentShift == null
                ? null
                : () => saveExcelWorkbook(
                      context: context,
                      ref: ref,
                      filename: 'shift_${currentShift.id}_cash.xlsx',
                      workbook: PosReportExcelBuilder.shiftCash(
                        l10n: context.l10n,
                        currency: cur,
                        shift: currentShift,
                        cashEvents: cashState.events,
                      ),
                    ),
          ),
          // Re-read the shift (a manager may have decided a pending count).
          IconButton(
            key: const ValueKey('shift-refresh'),
            icon: const Icon(Icons.refresh),
            tooltip: context.l10n.commonRetry,
            onPressed: () {
              ref.read(shiftProvider.notifier).loadCurrentShift();
              if (ShiftAccess.canDecideShifts(ref.read(currentUserProvider))) {
                ref.read(pendingApprovalProvider.notifier).load();
              }
            },
          ),
        ],
      ),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.all(16),
        children: [
          // Small, read-only: which register this POS is working on. Only shown
          // once the backend has answered (never a guess).
          if (registerLabel != null || showUnassignedRegisterLine)
            Padding(
              key: const ValueKey('shift-register-line'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                registerLabel != null
                    ? context.l10n.shiftScreenRegister(registerLabel)
                    : context.l10n.shiftScreenRegisterNotAssigned,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: PosTheme.textSecondaryOf(context),
                ),
              ),
            ),
          if (ShiftAccess.canDecideShifts(ref.watch(currentUserProvider)))
            const _PendingApprovalsSection(),
          if (_initialLoading && currentShift == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (currentShift != null && currentShift.isPendingApproval)
            _PendingShiftCard(shift: currentShift, cur: cur)
          else if (shiftIsInactive)
            _ShiftSummaryCard(
              title: context.l10n.shiftScreenNoOpenShiftTitle,
              subtitle: context.l10n.shiftScreenNoOpenShiftSubtitle,
              child: ElevatedButton.icon(
                // Solid main-color fill: hover darkens it (a main-color tint
                // would be invisible on itself).
                style: ButtonStyle(overlayColor: mainColorOverlay(Colors.black)),
                onPressed: ShiftAccess.canOpenShift(me)
                    ? () => _showOpenShiftDialog(context)
                    : null,
                icon: const Icon(Icons.lock_open),
                label: Text(context.l10n.shiftScreenOpenShift),
              ),
            )
          else ...[
            _ShiftSummaryCard(
              title: context.l10n.shiftScreenShiftNumber(
                currentShift.id.toString(),
              ),
              // shiftScreenOpened interpolates its argument as a raw string
              // (no ICU date format), so `currentShift.startTime` (already
              // local, see Shift.fromJson) must be pre-formatted here rather
              // than passed as a DateTime — otherwise it shows
              // DateTime.toString() output instead of a readable date/time.
              subtitle: context.l10n.shiftScreenOpened(
                '${formatReceiptDate(currentShift.startTime)} '
                '${formatReceiptTime(currentShift.startTime)}',
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.shiftScreenOpeningCash(
                      formatAmount(currentShift.openingFloat, cur),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if ((currentShift.openedByName ?? '').isNotEmpty) ...[
                    Text(context.l10n.shiftScreenCashier(currentShift.openedByName!)),
                    const SizedBox(height: 4),
                  ],
                  Text(context.l10n.shiftScreenStatusOpen),
                  const SizedBox(height: 4),
                  if (currentShift.expectedCash != null)
                    Text(
                      context.l10n.shiftScreenExpectedCash(
                        formatAmount(currentShift.expectedCash!, cur),
                      ),
                    ),
                  if (currentShift.variance != null)
                    Text(
                      context.l10n.shiftScreenVariance(
                        formatAmount(currentShift.variance!, cur),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // Cash in needs SHIFTS_CASH_IN, cash out SHIFTS_CASH_OUT (the legacy CASH_EVENT opens both); closing needs
                      // SHIFTS_CURRENT_CLOSE (one's own shift) or SHIFTS_CURRENT_FORCE_CLOSE (anyone's).
                      if (ShiftAccess.canCashIn(me))
                      OutlinedButton.icon(
                        key: const ValueKey('shift-cash-in'),
                        style: _outlinedHoverStyle,
                        onPressed: () => _showCashEventDialog(
                          context,
                          currentShift.id,
                          CashEventType.cashIn,
                        ),
                        icon: const Icon(Icons.add_circle_outline),
                        label: Text(context.l10n.shiftScreenCashIn),
                      ),
                      if (ShiftAccess.canCashOut(me))
                      OutlinedButton.icon(
                        key: const ValueKey('shift-cash-out'),
                        style: _outlinedHoverStyle,
                        onPressed: () => _showCashEventDialog(
                          context,
                          currentShift.id,
                          CashEventType.cashOut,
                        ),
                        icon: const Icon(Icons.remove_circle_outline),
                        label: Text(context.l10n.shiftScreenCashOut),
                      ),
                      if (forceClose ||
                          (!ShiftAccess.isOthersShift(me, currentShift.openedById) &&
                              ShiftAccess.canCloseOwnShift(me)))
                      ElevatedButton.icon(
                        key: ValueKey(forceClose ? 'force-close-shift' : 'close-shift'),
                        style: ButtonStyle(
                          overlayColor: mainColorOverlay(Colors.black),
                        ),
                        onPressed: () => _showCloseShiftDialog(context, force: forceClose),
                        icon: Icon(forceClose ? Icons.admin_panel_settings : Icons.task_alt),
                        label: Text(forceClose
                            ? context.l10n.shiftScreenForceCloseShift
                            : context.l10n.shiftScreenCloseShift),
                      ),
                      if (ShiftAccess.can(me, ShiftAccess.xReportView))
                        OutlinedButton.icon(
                          key: const ValueKey('shift-open-x-report'),
                          style: _outlinedHoverStyle,
                          onPressed: () => Navigator.of(context).pushNamed('/report-x'),
                          icon: const Icon(Icons.receipt_long_outlined),
                          label: Text(context.l10n.xReportTitle),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.shiftScreenCashEvents,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.shiftCashDrawerSourceNote,
              key: const ValueKey('shift-cash-source-note'),
              style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context)),
            ),
            const SizedBox(height: 8),
            if (cashState.loading)
              const AdminListSkeleton(rowCount: 3)
            else if (cashState.events.isEmpty)
              Text(context.l10n.shiftScreenNoCashEvents)
            else
              ...cashState.events.map(
                (event) => _CashEventTile(event: event, currency: cur),
              ),
            // More pages exist — the next one loads as this scrolls into view.
            if (showEventRows && cashState.hasMore) const _LoadMoreIndicator(),
          ],
        ],
      ),
    );
  }

  Future<void> _showOpenShiftDialog(BuildContext context) async {
    final controller = TextEditingController(text: '0');
    bool submitting = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => HeaderedAlertDialog(
          closeEnabled: !submitting,
          title: Text(context.l10n.shiftScreenOpenShift),
          content: TextField(
            controller: controller,
            enabled: !submitting,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: context.l10n.shiftScreenOpeningCashLabel,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(context).pop(),
              child: Text(context.l10n.commonCancel),
            ),
            ElevatedButton(
              // Guards against a double-tap/slow-network firing a second
              // POST /api/shifts/open before the first one returns.
              onPressed: submitting
                  ? null
                  : () async {
                      setDialogState(() => submitting = true);
                      try {
                        final deviceBound = ref.read(deviceRegisterProvider).valueOrNull?.deviceBound ?? false;
                        final selectedStoreId = deviceBound ? null : ref.read(activeStoreIdProvider);
                        await ref.read(shiftProvider.notifier).openShift(
                              openingFloat: double.tryParse(controller.text) ?? 0,
                              storeId: selectedStoreId,
                            );
                        if (mounted) Navigator.of(context).pop();
                      } catch (e) {
                        setDialogState(() => submitting = false);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              context.l10n.shiftScreenOpenShiftFailed(e.toString()),
                            ),
                          ),
                        );
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(context.l10n.shiftScreenOpen),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCloseShiftDialog(BuildContext context, {bool force = false}) async {
    final preDrainConn = ref.read(connectivityStatusProvider);
    if (preDrainConn.online && preDrainConn.pendingCount > 0) {
      await ref.read(outboxSyncWorkerProvider).drainNow();
    }
    if (!mounted) return;
    final shiftNotifier = ref.read(shiftProvider.notifier);
    Map<String, dynamic> precheck = const {};
    try {
      precheck = await shiftNotifier.getClosePrecheck();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              this.context.l10n.shiftScreenPrecheckFailed(e.toString()),
            ),
          ),
        );
      }
    }
    if (!mounted) return;
    final offlineQueue = ref.read(connectivityStatusProvider);
    final shift = ref.read(shiftProvider).currentShift;
    // No default: the cashier must type what they actually counted.
    final controller = TextEditingController();
    // Force-close only: the manager's own credentials and why. The e-mail is offered, the password never is;
    // nothing here is kept beyond this dialog.
    final me = ref.read(currentUserProvider);
    final reasonCtl = TextEditingController();
    final emailCtl = TextEditingController(
        text: ShiftAccess.isManagerOrOwner(me) ? (me?.email ?? '') : '');
    final passCtl = TextEditingController();
    bool submitting = false;
    Map<String, dynamic>? preview;
    Timer? debounce;
    int previewSeq = 0;
    final cur = readCurrency(ref);

    Future<void> refreshPreview(StateSetter setDialogState) async {
      final count = double.tryParse(controller.text.trim());
      final seq = ++previewSeq;
      if (count == null) {
        setDialogState(() => preview = null);
        return;
      }
      try {
        // All the arithmetic (expected, difference, needs approval) is the server's.
        final result = await shiftNotifier.previewClose(count);
        final complete = result['expectedCash'] is num &&
            result['closingCash'] is num &&
            result['variance'] is num;
        if (seq == previewSeq) setDialogState(() => preview = complete ? result : null);
      } catch (_) {
        if (seq == previewSeq) setDialogState(() => preview = null);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final l10n = context.l10n;
          final needsApproval = preview?['requiresApproval'] == true;
          final limit = preview?['varianceThreshold'];
          return HeaderedAlertDialog(
            closeEnabled: !submitting,
            key: ValueKey(force ? 'force-close-dialog' : 'close-shift-dialog'),
            title: Text(force ? l10n.shiftScreenForceCloseShift : l10n.shiftScreenCloseShift),
            // Wrapped in a scroll view — the keyboard shrinks the available
            // height, worse here since the blockers banner can also be showing.
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (force) ...[
                    Text(l10n.shiftForceCloseBody(shift?.openedByName ?? '-'),
                        key: const ValueKey('force-close-body')),
                    const SizedBox(height: 12),
                  ],
                  if (offlineQueue.pendingCount > 0 || offlineQueue.conflictCount > 0)
                    Container(
                      key: const ValueKey('close-shift-offline-warning'),
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        border: Border.all(color: Colors.orange.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Unsynced offline sales (${offlineQueue.pendingCount} pending, ${offlineQueue.conflictCount} conflict) have not reached the server yet. Closing now excludes them from this Z-report.',
                            style: TextStyle(color: Colors.orange.shade900, fontSize: 13),
                          ),
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: submitting
                                ? null
                                : () {
                                    Navigator.of(context).pop();
                                    Navigator.of(this.context).pushNamed('/offline-sync');
                                  },
                            icon: const Icon(Icons.sync, size: 16),
                            label: const Text('Review & Sync Offline Sales'),
                            style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          ),
                        ],
                      ),
                    ),
                  if ((precheck['blockers'] as List<dynamic>? ?? const [])
                      .isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      color: Colors.amber.shade50,
                      child: Text(
                        l10n.shiftScreenBlockers(
                          (precheck['blockers'] as List<dynamic>).join(', '),
                        ),
                      ),
                    ),
                  TextField(
                    key: const ValueKey('close-shift-count'),
                    controller: controller,
                    enabled: !submitting,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: l10n.shiftScreenCloseCountLabel,
                      helperText: l10n.shiftCloseDrawerCashOnlyHelper,
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) {
                      setDialogState(() => preview = null);
                      debounce?.cancel();
                      debounce = Timer(const Duration(milliseconds: 350),
                          () => refreshPreview(setDialogState));
                    },
                  ),
                  const SizedBox(height: 12),
                  if (preview == null)
                    Text(l10n.shiftScreenCloseEnterCount,
                        key: const ValueKey('close-shift-hint'))
                  else ...[
                    Text(l10n.shiftScreenOpeningCash(
                        formatAmount(shift?.openingFloat ?? 0, cur))),
                    Text(l10n.shiftScreenExpectedCash(formatAmount(
                        (preview!['expectedCash'] as num).toDouble(), cur))),
                    Text(l10n.shiftScreenCounted(formatAmount(
                        (preview!['closingCash'] as num).toDouble(), cur))),
                    Text(
                      l10n.shiftScreenVariance(formatAmount(
                          (preview!['variance'] as num).toDouble(), cur)),
                      key: const ValueKey('close-shift-variance'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      key: ValueKey(needsApproval
                          ? 'close-shift-needs-approval'
                          : 'close-shift-within-limit'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (needsApproval
                                ? PosTheme.warningAmber
                                : PosTheme.successGreen)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(needsApproval
                          ? l10n.shiftScreenCloseNeedsApproval(
                              formatAmount((limit as num?)?.toDouble() ?? 0, cur))
                          : l10n.shiftScreenCloseWithinLimit),
                    ),
                  ],
                  if (force) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('force-close-reason'),
                      controller: reasonCtl,
                      enabled: !submitting,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: l10n.shiftForceCloseReasonLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('force-close-email'),
                      controller: emailCtl,
                      enabled: !submitting,
                      onChanged: (_) => setDialogState(() {}),
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: l10n.shiftApprovalManagerEmail,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('force-close-password'),
                      controller: passCtl,
                      enabled: !submitting,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: l10n.shiftApprovalManagerPassword,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed:
                    submitting ? null : () => Navigator.of(context).pop(),
                child: Text(l10n.commonCancel),
              ),
              ElevatedButton(
                key: const ValueKey('close-shift-submit'),
                // Needs a counted amount; and guards against a double-tap /
                // slow network firing a second close before the first returns.
                onPressed: submitting ||
                        double.tryParse(controller.text.trim()) == null ||
                        (force &&
                            (reasonCtl.text.trim().isEmpty ||
                                emailCtl.text.trim().isEmpty ||
                                passCtl.text.isEmpty))
                    ? null
                    : () async {
                        setDialogState(() => submitting = true);
                        try {
                          final count = double.parse(controller.text.trim());
                          final closed = force
                              ? await shiftNotifier.forceCloseShift(
                                  closingCash: count,
                                  managerEmail: emailCtl.text.trim(),
                                  managerPassword: passCtl.text,
                                  reason: reasonCtl.text.trim(),
                                )
                              : await shiftNotifier.closeShift(closingCash: count);
                          debounce?.cancel();
                          if (context.mounted) Navigator.of(context).pop();
                          if (mounted && closed != null) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(closed.isPendingApproval
                                    ? this.context.l10n
                                        .shiftScreenCloseSentForApproval
                                    : force
                                        ? this.context.l10n.shiftForceCloseDone
                                        : this.context.l10n.shiftScreenClosedOk),
                                // A shift waiting for approval has no Z Report yet; a closed one prints it from here.
                                duration: closed.isPendingApproval ? const Duration(seconds: 4) : const Duration(seconds: 12),
                                action: closed.isPendingApproval
                                    ? null
                                    : SnackBarAction(
                                        key: const ValueKey('close-shift-print-z'),
                                        label: this.context.l10n.shiftScreenPrintZReport,
                                        onPressed: () => _printClosedShiftZReport(closed.id),
                                      ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (force && _isCredentialRefusal(e)) {
                            // Typo in the e-mail / password: let the manager fix it and press again (their
                            // press, not an automatic retry). The password field is emptied first.
                            passCtl.clear();
                            setDialogState(() => submitting = false);
                            if (!mounted) return;
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(content: Text(_forceCloseError(this.context, e))),
                            );
                            return;
                          }
                          if (force) {
                            // One attempt only. The notifier has already re-read the shift; say what happened.
                            debounce?.cancel();
                            if (context.mounted) Navigator.of(context).pop();
                            if (!mounted) return;
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(content: Text(_forceCloseError(this.context, e))),
                            );
                            return;
                          }
                          setDialogState(() => submitting = false);
                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                this.context.l10n
                                    .shiftScreenCloseShiftFailed(e.toString()),
                              ),
                            ),
                          );
                        }
                      },
                child: submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(force ? l10n.shiftScreenForceCloseShift : l10n.shiftScreenCloseShift),
              ),
            ],
          );
        },
      ),
    );
    debounce?.cancel();
    passCtl.clear(); // the manager's password does not outlive the dialog
  }

  /// Prints the stored Z Report of the shift that was just closed on the 80mm thermal printer, without leaving this screen.
  /// One press is one job (no automatic retry); a failure is shown and the report is never changed.
  Future<void> _printClosedShiftZReport(int shiftId) async {
    if (!mounted) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final report = await ref.read(shiftServiceProvider).getZReport(shiftId);
      if (!mounted) return;
      await ref.read(printServiceProvider).printZReportThermal(context, report);
      messenger.showSnackBar(SnackBar(content: Text(l10n.printerPrintSuccess)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.xReportPrintFailed(e.toString()))));
    }
  }

  /// The server refused the manager's credentials or the missing reason - nothing about the shift itself.
  bool _isCredentialRefusal(Object e) {
    if (e is! ApiException || e.statusCode != 400) return false;
    final text = e.message.toLowerCase();
    return !text.contains('register') &&
        (text.contains('manager') || text.contains('credential') || text.contains('override reason'));
  }

  /// Which message a failed force-close deserves. Credential / validation refusals show the server's words.
  String _forceCloseError(BuildContext context, Object e) {
    final l10n = context.l10n;
    final code = e is ApiException ? e.statusCode : null;
    final text = e.toString().toLowerCase();
    if (code == 403) return l10n.shiftForceCloseNotAllowed;
    if (text.contains('shift not open') || text.contains('shift not found')) {
      return l10n.shiftForceCloseNoLongerActive;
    }
    return l10n.shiftScreenCloseShiftFailed(e.toString());
  }

  Future<void> _showCashEventDialog(
    BuildContext context,
    int shiftId,
    CashEventType type,
  ) async {
    final amountCtl = TextEditingController();
    final reasonCtl = TextEditingController();
    bool submitting = false;
    String? inlineError;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => HeaderedAlertDialog(
          closeEnabled: !submitting,
          title: Text(type.label),
          // Wrapped in a scroll view so the on-screen keyboard shrinking the
          // available height (especially the Khmer keyboard, which is taller
          // than the Latin one — see the reported overflow) makes this
          // content scroll instead of overflowing the dialog.
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: amountCtl,
                  enabled: !submitting,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: context.l10n.receiptAmount,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtl,
                  enabled: !submitting,
                  decoration: InputDecoration(
                    labelText: context.l10n.shiftScreenReasonLabel,
                    helperText: type == CashEventType.cashOut
                        ? context.l10n.shiftCashOutDrawerOnlyHelper
                        : context.l10n.shiftCashInDrawerOnlyHelper,
                    helperMaxLines: 2,
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (inlineError != null) ...[
                  const SizedBox(height: 8),
                  Text(inlineError!, style: const TextStyle(color: PosTheme.errorRed, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: Text(context.l10n.commonCancel),
            ),
            ElevatedButton(
              onPressed: submitting
                  ? null
                  : () async {
                      final amount = double.tryParse(amountCtl.text.trim()) ?? 0;
                      final reason = reasonCtl.text.trim();
                      if (amount <= 0) {
                        setDialogState(() => inlineError = 'Amount must be greater than zero.');
                        return;
                      }
                      // A reason is always sent (the server requires one for every cash event).
                      if (reason.isEmpty) {
                        setDialogState(() => inlineError = context.l10n.shiftScreenReasonRequired);
                        return;
                      }
                      setDialogState(() {
                        submitting = true;
                        inlineError = null;
                      });
                      try {
                        // Cash going out above the store's limit needs a manager. The limit comes from the server (GET /api/auth/me),
                        // and the till asks in AUDIT mode too.
                        final needsApproval = type == CashEventType.cashOut &&
                            ApprovalRules.cashOutNeedsApproval(
                                ref.read(currentUserProvider), ref.read(storePolicyProvider), amount);
                        await ApprovalCoordinator.run<void>(
                          (tokens) => ref.read(cashEventProvider.notifier).createForShift(
                                shiftId: shiftId,
                                type: type,
                                amount: amount,
                                reason: reason,
                                approvalToken: tokens.isEmpty ? null : tokens.first,
                              ),
                          upfront: needsApproval
                              ? [
                                  ApprovalRequest(
                                    actionType: 'CASH_EVENT_OVERLIMIT',
                                    targetId: shiftId,
                                    amount: ApprovalRules.round2(amount),
                                  ),
                                ]
                              : const [],
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      } on ApprovalCancelled {
                        if (ctx.mounted) {
                          setDialogState(() => submitting = false);
                        }
                      } catch (e) {
                        if (!ctx.mounted) return;
                        setDialogState(() {
                          submitting = false;
                          inlineError = context.l10n.shiftScreenSaveCashEventFailed(
                            apiErrorText(context, e),
                          );
                        });
                      }
                    },
              child: submitting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(context.l10n.commonSave),
            ),
          ],
        ),
      ),
    );
  }
}

/// Main-color border and tint on hover/press for the theme's grey outlined
/// buttons (Cash In / Cash Out). Only hover state is overridden, so their
/// resting look stays the theme's.
final ButtonStyle _outlinedHoverStyle = ButtonStyle(
  overlayColor: mainColorOverlay(PosTheme.primaryGreen),
  side: mainColorHoverSide(),
);

/// One cash-event row, highlighted in the main color while the mouse is over
/// it. The row isn't tappable, so it keeps the normal arrow cursor.
class _CashEventTile extends StatelessWidget {
  const _CashEventTile({required this.event, required this.currency});

  final CashEvent event;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      cursor: SystemMouseCursors.basic,
      builder: (context, hovered) => Stack(
        clipBehavior: Clip.none,
        children: [
          // Bleeds 8px past the row on each side so the highlight has room
          // around the content, which stays exactly where it was.
          Positioned.fill(
            left: -8,
            right: -8,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                color: hovered
                    ? PosTheme.primaryGreen.withValues(alpha: 0.08)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
              ),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: event.type == CashEventType.cashOut
                  ? PosTheme.errorRed.withValues(alpha: 0.12)
                  : PosTheme.primaryGreen.withValues(alpha: 0.14),
              child: Icon(
                event.type == CashEventType.cashOut
                    ? Icons.arrow_upward
                    : Icons.arrow_downward,
                color: event.type == CashEventType.cashOut
                    ? PosTheme.errorRed
                    : PosTheme.primaryGreen,
              ),
            ),
            title: Text(event.type.label),
            subtitle: Text(event.reason),
            trailing: Text(
              '${event.type == CashEventType.cashOut ? '-' : '+'}${formatAmount(event.amount, currency)}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: event.type == CashEventType.cashOut
                    ? PosTheme.errorRed
                    : PosTheme.primaryGreen,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Spinner at the bottom of the list while more cash events remain — same
/// idea as the POS product grid's load-more tile.
class _LoadMoreIndicator extends StatelessWidget {
  const _LoadMoreIndicator();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: PosTheme.primaryGreen,
          ),
        ),
      ),
    );
  }
}

class _ShiftSummaryCard extends StatelessWidget {
  const _ShiftSummaryCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: PosTheme.textPrimaryOf(context)),
          ),
          const SizedBox(height: 4),
          Text(subtitle,
              style: TextStyle(color: PosTheme.textSecondaryOf(context))),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}


/// The shift was counted and is waiting for a manager: the register is locked.
class _PendingShiftCard extends ConsumerWidget {
  const _PendingShiftCard({required this.shift, required this.cur});

  final Shift shift;
  final String cur;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final me = ref.watch(currentUserProvider);
    final isMine = (shift.openedById != null && me != null)
        ? shift.openedById == me.id
        : ((shift.openedByName ?? '').isEmpty || shift.openedByName == me?.fullName);
    return Container(
      key: const ValueKey('pending-shift-card'),
      padding: const EdgeInsets.all(PosTheme.spacingLg),
      decoration: BoxDecoration(
        color: PosTheme.warningAmber.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.warningAmber),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.lock_clock, color: PosTheme.warningAmber),
            const SizedBox(width: 8),
            Expanded(
              child: Text(l10n.shiftScreenPendingTitle,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 8),
          Text(isMine
              ? l10n.shiftScreenPendingBody
              : l10n.shiftScreenPendingBodyOther(shift.openedByName ?? '')),
          const SizedBox(height: 12),
          Text(l10n.shiftScreenShiftNumber(shift.id.toString())),
          if ((shift.closedByName ?? shift.openedByName ?? '').isNotEmpty)
            Text(l10n.shiftScreenClosedByLine(shift.closedByName ?? shift.openedByName!)),
          Text(l10n.shiftScreenOpeningCash(formatAmount(shift.openingFloat, cur))),
          if (shift.expectedCash != null)
            Text(l10n.shiftScreenExpectedCash(formatAmount(shift.expectedCash!, cur))),
          if (shift.closingCash != null)
            Text(l10n.shiftScreenCounted(formatAmount(shift.closingCash!, cur))),
          if (shift.variance != null)
            Text(l10n.shiftScreenVariance(formatAmount(shift.variance!, cur)),
                style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Managers only: shifts whose count is waiting for a decision.
class _PendingApprovalsSection extends ConsumerStatefulWidget {
  const _PendingApprovalsSection();

  @override
  ConsumerState<_PendingApprovalsSection> createState() => _PendingApprovalsSectionState();
}

class _PendingApprovalsSectionState extends ConsumerState<_PendingApprovalsSection> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      if (mounted) ref.read(pendingApprovalProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(pendingApprovalProvider);
    final cur = watchCurrency(ref);
    if (state.shifts.isEmpty && state.error == null && !state.loading) {
      return const SizedBox.shrink(key: ValueKey('pending-approvals-none'));
    }
    return Container(
      key: const ValueKey('pending-approvals'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(PosTheme.spacingLg),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.warningAmber),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.shiftApprovalsTitle,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (state.error != null)
            Text(l10n.shiftApprovalsLoadFailed, style: const TextStyle(color: PosTheme.errorRed)),
          for (final s in state.shifts)
            _approvalTile(context, s, cur, state.busyShiftId),
        ],
      ),
    );
  }

  Widget _approvalTile(BuildContext context, Shift s, String cur, int? busyId) {
    final l10n = context.l10n;
    final busy = busyId != null;
    return Padding(
      key: ValueKey('pending-shift-${s.id}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.shiftApprovalShiftLine(
              s.id.toString(),
              s.closedByName ?? s.openedByName ?? '-',
              s.registerCode ?? s.registerName ?? '-',
            ),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(l10n.shiftApprovalFigures(
            formatAmount(s.expectedCash ?? 0, cur),
            formatAmount(s.closingCash ?? 0, cur),
            formatAmount(s.variance ?? 0, cur),
          )),
          if (s.endTime != null || s.closedAt != null)
            Text('${formatReceiptDate((s.closedAt ?? s.endTime)!)} ${formatReceiptTime((s.closedAt ?? s.endTime)!)}',
                style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            FilledButton(
              key: ValueKey('approve-${s.id}'),
              onPressed: busy ? null : () => _decide(s, approve: true),
              child: busyId == s.id ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Text(l10n.shiftApprovalApprove),
            ),
            OutlinedButton(
              key: ValueKey('reject-${s.id}'),
              onPressed: busy ? null : () => _decide(s, approve: false),
              child: Text(l10n.shiftApprovalReject),
            ),
          ]),
        ],
      ),
    );
  }

  Future<void> _decide(Shift s, {required bool approve}) async {
    final me = ref.read(currentUserProvider);
    final emailCtl = TextEditingController(text: ShiftAccess.isManagerOrOwner(me) ? (me?.email ?? '') : '');
    final passCtl = TextEditingController();
    final textCtl = TextEditingController();
    final cur = readCurrency(ref);
    bool submitting = false;
    String? inlineError;
    final succeeded = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return StatefulBuilder(builder: (ctx, setDialogState) {
          final textMissing = !approve && textCtl.text.trim().isEmpty;
          final ready = !submitting && emailCtl.text.trim().isNotEmpty && passCtl.text.isNotEmpty && !textMissing;
          return HeaderedAlertDialog(
            key: const ValueKey('shift-decision-dialog'),
            closeEnabled: !submitting,
            title: Text(approve ? l10n.shiftApprovalApproveTitle : l10n.shiftApprovalRejectTitle),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(approve
                    ? l10n.shiftApprovalApproveBody(
                        formatAmount(s.closingCash ?? 0, cur),
                        formatAmount(s.expectedCash ?? 0, cur),
                        formatAmount(s.variance ?? 0, cur))
                    : l10n.shiftApprovalRejectBody),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('decision-text'),
                  controller: textCtl,
                  enabled: !submitting,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: approve ? l10n.shiftApprovalNoteLabel : l10n.shiftApprovalReasonLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('decision-email'),
                  controller: emailCtl,
                  enabled: !submitting,
                  onChanged: (_) => setDialogState(() {}),
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: l10n.shiftApprovalManagerEmail, border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('decision-password'),
                  controller: passCtl,
                  enabled: !submitting,
                  obscureText: true,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(labelText: l10n.shiftApprovalManagerPassword, border: const OutlineInputBorder()),
                ),
                if (inlineError != null) ...[
                  const SizedBox(height: 8),
                  Text(inlineError!, style: const TextStyle(color: PosTheme.errorRed, fontSize: 12)),
                ],
              ]),
            ),
            actions: [
              TextButton(onPressed: submitting ? null : () => Navigator.of(ctx).pop(false), child: Text(l10n.commonCancel)),
              FilledButton(
                key: const ValueKey('decision-confirm'),
                onPressed: ready
                    ? () async {
                        setDialogState(() {
                          submitting = true;
                          inlineError = null;
                        });
                        final notifier = ref.read(pendingApprovalProvider.notifier);
                        final error = approve
                            ? await notifier.approve(s.id, managerEmail: emailCtl.text.trim(), password: passCtl.text, note: textCtl.text)
                            : await notifier.reject(s.id, managerEmail: emailCtl.text.trim(), password: passCtl.text, reason: textCtl.text.trim());
                        if (!ctx.mounted) return;
                        if (error == null) {
                          Navigator.of(ctx).pop(true);
                        } else {
                          setDialogState(() {
                            submitting = false;
                            inlineError = l10n.shiftApprovalFailed(error);
                          });
                        }
                      }
                    : null,
                child: submitting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(approve ? l10n.shiftApprovalApprove : l10n.shiftApprovalReject),
              ),
            ],
          );
        });
      },
    );
    if (succeeded != true || !mounted) return;
    final l10n = context.l10n;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(approve ? l10n.shiftApprovalApproved : l10n.shiftApprovalRejected),
      backgroundColor: PosTheme.successGreen,
    ));
  }
}
