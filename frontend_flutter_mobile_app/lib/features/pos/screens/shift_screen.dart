import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/approval_coordinator.dart';
import '../../../core/sync/outbox_sync_worker.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/shift_access.dart';
import '../models/cash_event_model.dart';
import '../providers/cash_event_provider.dart';
import '../providers/shift_provider.dart';
import '../../reports/services/report_excel_export_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../../../core/widgets/hover_builder.dart';
import '../../../core/widgets/hover_button_styles.dart';
import '../../../core/widgets/store_gate.dart';
import '../../../core/services/api_service.dart';

class ShiftScreen extends ConsumerStatefulWidget {
  const ShiftScreen({super.key});

  @override
  ConsumerState<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends ConsumerState<ShiftScreen> {
  int? _loadedShiftId;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    Future.microtask(() => ref.read(shiftProvider.notifier).loadCurrentShift());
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
    final shiftState = ref.watch(shiftProvider);
    final currentShift = shiftState.currentShift;
    // `currentShift` stays populated with the closed shift's data right
    // after Close Shift (so its closing summary is available) — whether a
    // shift is actually open for business is `isShiftOpen`, not merely
    // `currentShift != null`. Branching on presence alone kept showing the
    // active-shift card (with live Cash In/Out/Close buttons) for a shift
    // that had already been closed, until the screen was reopened and
    // re-fetched `/api/shifts/current`, which already filters to OPEN only.
    final bool isPendingApproval = currentShift != null && currentShift.isPendingApproval;
    final bool shiftIsInactive =
        currentShift == null || !shiftState.isShiftOpen;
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
    final me = ref.watch(currentUserProvider);
    final showEventRows =
        !shiftIsInactive && !cashState.loading && cashState.events.isNotEmpty;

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
                      workbook: MobileReportExcelBuilder.shiftCash(
                        l10n: context.l10n,
                        currency: cur,
                        shift: currentShift,
                        cashEvents: cashState.events,
                      ),
                    ),
          ),
        ],
      ),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.all(16),
        children: [
          if (isPendingApproval)
            _ShiftSummaryCard(
              title: 'Shift #${currentShift.id} Pending Manager Approval',
              subtitle:
                  'Cash variance requires manager approval before this shift is finalized.',
              child: OutlinedButton.icon(
                onPressed: () => ref.read(shiftProvider.notifier).loadCurrentShift(),
                icon: const Icon(Icons.refresh),
                label: Text(context.l10n.commonRefresh),
              ),
            )
          else if (shiftIsInactive)
            _ShiftSummaryCard(
              title: context.l10n.shiftScreenNoOpenShiftTitle,
              subtitle: context.l10n.shiftScreenNoOpenShiftSubtitle,
              child: ElevatedButton.icon(
                // Solid main-color fill: hover darkens it (a main-color tint
                // would be invisible on itself).
                style: ButtonStyle(
                  overlayColor: mainColorOverlay(Colors.black),
                ),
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
                      // Cash in and cash out are one right each (SHIFTS_CASH_IN / SHIFTS_CASH_OUT); closing one's own shift is SHIFTS_CURRENT_CLOSE.
                      if (ShiftAccess.canCashIn(me))
                        OutlinedButton.icon(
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
                          style: _outlinedHoverStyle,
                          onPressed: () => _showCashEventDialog(
                            context,
                            currentShift.id,
                            CashEventType.cashOut,
                          ),
                          icon: const Icon(Icons.remove_circle_outline),
                          label: Text(context.l10n.shiftScreenCashOut),
                        ),
                      if (ShiftAccess.canCloseOwnShift(me))
                      ElevatedButton.icon(
                        style: ButtonStyle(
                          overlayColor: mainColorOverlay(Colors.black),
                        ),
                        onPressed: () => _showCloseShiftDialog(context),
                        icon: const Icon(Icons.task_alt),
                        label: Text(context.l10n.shiftScreenCloseShift),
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

  /// The backend asks for a register when the store has several. Choosing one is not offered in the mobile app yet,
  /// so say so instead of retrying with an arbitrary register or store.
  static bool _needsRegisterChoice(Object e) =>
      e is ApiException &&
      e.statusCode == 400 &&
      e.message.toLowerCase().contains('several registers');

  Future<void> _showOpenShiftDialog(BuildContext context) async {
    // The shift is opened in the user's selected store (asking when they have several). With no usable store,
    // nothing is requested.
    final store = await ensureStoreSelected(context, ref);
    if (store == null || !context.mounted) return;
    final controller = TextEditingController(text: '0');
    bool submitting = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _DialogControllerOwner(
        controllers: [controller],
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(dialogContext.l10n.shiftScreenOpenShift),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dialogContext.l10n.storeContextBanner(store.name),
                key: const ValueKey('shift-store'),
                style: const TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                enabled: !submitting,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: dialogContext.l10n.shiftScreenOpeningCashLabel,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: submitting
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: Text(dialogContext.l10n.commonCancel),
            ),
            ElevatedButton(
              // Guards against a double-tap/slow-network firing a second
              // POST /api/shifts/open before the first one returns.
              onPressed: submitting
                  ? null
                  : () async {
                      setDialogState(() => submitting = true);
                      try {
                        await ref
                            .read(shiftProvider.notifier)
                            .openShift(
                              openingFloat:
                                  double.tryParse(controller.text) ?? 0,
                              storeId: store.id,
                            );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      } catch (e) {
                        if (!dialogContext.mounted) return;
                        final message = _needsRegisterChoice(e)
                            ? dialogContext.l10n.shiftOpenNeedsRegister
                            : await describeStoreFailure(
                                dialogContext,
                                ref,
                                e,
                                fallback: dialogContext
                                    .l10n
                                    .shiftScreenOpenShiftFailed,
                              );
                        if (!dialogContext.mounted) return;
                        setDialogState(() => submitting = false);
                        ScaffoldMessenger.of(
                          dialogContext,
                        ).showSnackBar(SnackBar(content: Text(message)));
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(dialogContext.l10n.shiftScreenOpen),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Future<void> _showCloseShiftDialog(BuildContext context) async {
    final preDrainConn = ref.read(connectivityStatusProvider);
    if (!preDrainConn.online || preDrainConn.pendingCount > 0) {
      await ref.read(connectivityStatusProvider.notifier).probeNow();
      if (!context.mounted) return;
    }
    final refreshedConn = ref.read(connectivityStatusProvider);
    if (refreshedConn.online && refreshedConn.pendingCount > 0) {
      await ref.read(outboxSyncWorkerProvider).drainNow();
    }
    if (!context.mounted) return;
    final connAfterDrain = ref.read(connectivityStatusProvider);
    final shiftNotifier = ref.read(shiftProvider.notifier);
    Map<String, dynamic> precheck = const {};
    try {
      precheck = await shiftNotifier.getClosePrecheck();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.shiftScreenPrecheckFailed(e.toString())),
          ),
        );
      }
    }
    if (!context.mounted) return;
    final controller = TextEditingController(
      text: '${ref.read(shiftProvider).currentShift?.openingFloat ?? 0}',
    );
    bool submitting = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _DialogControllerOwner(
        controllers: [controller],
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(dialogContext.l10n.shiftScreenCloseShift),
          // Wrapped in a scroll view — same overflow risk as the Cash
          // In/Out dialog once the on-screen keyboard shrinks available
          // height, worse here since the blockers banner can also be showing.
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (connAfterDrain.pendingCount > 0 ||
                    connAfterDrain.conflictCount > 0)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PosTheme.warningAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: PosTheme.warningTextOf(dialogContext),
                      ),
                    ),
                    child: Text(
                      dialogContext.l10n.shiftUnsyncedWarning(
                        connAfterDrain.pendingCount,
                        connAfterDrain.conflictCount,
                      ),
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.onSurface,
                      ),
                    ),
                  ),
                if ((precheck['blockers'] as List<dynamic>? ?? const [])
                    .isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PosTheme.warningAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: PosTheme.warningTextOf(dialogContext),
                      ),
                    ),
                    child: Text(
                      dialogContext.l10n.shiftScreenBlockers(
                        (precheck['blockers'] as List<dynamic>).join(', '),
                      ),
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.onSurface,
                      ),
                    ),
                  ),
                TextField(
                  controller: controller,
                  enabled: !submitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: dialogContext.l10n.shiftScreenClosingCashLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: Text(dialogContext.l10n.commonCancel),
            ),
            ElevatedButton(
              // Block closing while offline sales remain unsynced/conflicted
              // so a closed Z-report shift does not diverge from late outbox replays,
              // and guard against double-taps.
              onPressed: (submitting ||
                      connAfterDrain.pendingCount > 0 ||
                      connAfterDrain.conflictCount > 0)
                  ? null
                  : () async {
                      final parsedClosing = double.tryParse(controller.text.trim());
                      if (parsedClosing == null || parsedClosing < 0) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              dialogContext.l10n.shiftScreenCloseShiftFailed(
                                'Enter a valid counted cash amount',
                              ),
                            ),
                          ),
                        );
                        return;
                      }
                      setDialogState(() => submitting = true);
                      try {
                        await shiftNotifier.closeShift(
                          closingCash: parsedClosing,
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      } catch (e) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => submitting = false);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              dialogContext.l10n.shiftScreenCloseShiftFailed(
                                e.toString(),
                              ),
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
                  : Text(dialogContext.l10n.shiftScreenCloseShift),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Future<void> _showCashEventDialog(
    BuildContext context,
    int shiftId,
    CashEventType type,
  ) async {
    final amountCtl = TextEditingController();
    final reasonCtl = TextEditingController();
    bool submitting = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _DialogControllerOwner(
        controllers: [amountCtl, reasonCtl],
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(type.label),
          // Wrapped in a scroll view so the on-screen keyboard shrinking the
          // available height (especially the Khmer keyboard, which is taller
          // than the Latin one — see the reported overflow) makes this
          // content scroll instead of overflowing the dialog.
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountCtl,
                  enabled: !submitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: dialogContext.l10n.receiptAmount,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtl,
                  enabled: !submitting,
                  decoration: InputDecoration(
                    labelText: dialogContext.l10n.shiftScreenReasonLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: Text(dialogContext.l10n.commonCancel),
            ),
            ElevatedButton(
              onPressed: submitting
                  ? null
                  : () async {
                      final amount = double.tryParse(amountCtl.text.trim()) ?? 0;
                      final reason = reasonCtl.text.trim();
                      // A reason is always sent (the server requires one for every cash event).
                      if (reason.isEmpty) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(dialogContext.l10n.shiftScreenReasonRequired),
                          ),
                        );
                        return;
                      }
                      setDialogState(() => submitting = true);
                      try {
                        // Cash going out above the store's limit needs a manager. The limit comes from the server (GET /api/auth/me),
                        // and the app asks in AUDIT mode too.
                        final needsApproval = type == CashEventType.cashOut &&
                            ApprovalRules.cashOutNeedsApproval(
                                ref.read(currentUserProvider), ref.read(storePolicyProvider), amount);
                        await ApprovalCoordinator.run<void>(
                          (tokens) => ref
                              .read(cashEventProvider.notifier)
                              .createForShift(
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
                        if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                      } catch (e) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => submitting = false);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              dialogContext.l10n.shiftScreenSaveCashEventFailed(
                                apiErrorText(dialogContext, e),
                              ),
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
                  : Text(dialogContext.l10n.commonSave),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _DialogControllerOwner extends StatefulWidget {
  const _DialogControllerOwner({
    required this.controllers,
    required this.child,
  });

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_DialogControllerOwner> createState() => _DialogControllerOwnerState();
}

class _DialogControllerOwnerState extends State<_DialogControllerOwner> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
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
              backgroundColor: PosTheme.primaryGreenLight,
              child: Icon(
                event.type == CashEventType.cashOut
                    ? Icons.arrow_upward
                    : Icons.arrow_downward,
                color: PosTheme.primaryGreen,
              ),
            ),
            title: Text(event.type.label),
            subtitle: Text(event.reason),
            trailing: Text(
              formatAmount(event.amount, currency),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: PosTheme.textSecondary)),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}
