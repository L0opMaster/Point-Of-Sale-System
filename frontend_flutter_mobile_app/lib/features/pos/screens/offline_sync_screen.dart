import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/offline_pin_store.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/storage/offline_database.dart';
import '../../../core/sync/bootstrap_sync_service.dart';
import '../../../core/sync/outbox_sync_worker.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../services/offline_checkout_service.dart';
import '../services/print_actions.dart';

class OfflineSyncScreen extends ConsumerStatefulWidget {
  const OfflineSyncScreen({super.key});

  @override
  ConsumerState<OfflineSyncScreen> createState() => _OfflineSyncScreenState();
}

class _OfflineSyncScreenState extends ConsumerState<OfflineSyncScreen> {
  List<OfflineSaleRecord> _sales = const <OfflineSaleRecord>[];
  String? _lastBootstrapAt;
  bool _hasPin = false;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final db = ref.read(offlineDatabaseProvider);
      final storeId =
          StoreScopedReads.currentStoreId ??
          ref.read(selectedStoreIdProvider) ??
          0;
      final sales = await db.listOfflineSales(
        limit: 200,
        storeId: storeId > 0 ? storeId : null,
      );
      final lastBoot = await db.getMetadata('last_bootstrap_at_$storeId');
      final user = ref.read(currentUserProvider);
      final hasPin =
          user != null ? await OfflinePinStore.instance.hasPin(user.id) : false;
      await ref.read(outboxSyncWorkerProvider).refreshQueueCounts();
      if (!mounted) return;
      setState(() {
        _sales = sales;
        _lastBootstrapAt = lastBoot;
        _hasPin = hasPin;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    try {
      await ref.read(connectivityStatusProvider.notifier).probeNow();
      await ref.read(outboxSyncWorkerProvider).drainNow();
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshCatalogCache() async {
    setState(() => _busy = true);
    try {
      final ok = await ref.read(bootstrapSyncServiceProvider).syncNow(
            storeId:
                StoreScopedReads.currentStoreId ??
                ref.read(selectedStoreIdProvider),
            force: true,
          );
      if (!mounted) return;
      final l10n = context.l10n;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? l10n.offlineCatalogUpdatedSnackbar
                : l10n.offlineCatalogFailedSnackbar,
          ),
          backgroundColor:
              ok ? PosTheme.successBannerFill : PosTheme.warningBannerFill,
        ),
      );
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _configurePinDialog() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final pinCtl = TextEditingController();
    final confirmCtl = TextEditingController();
    String? err;

    final saved = await showDialog<bool>(
      context: context,
      builder: (final BuildContext ctx) => _SyncDialogControllerOwner(
        controllers: [pinCtl, confirmCtl],
        child: StatefulBuilder(
          builder: (final BuildContext ctx, final StateSetter setLocal) {
          final dialogL10n = AppLocalizations.of(ctx);
          return AlertDialog(
            title: Text(
              _hasPin
                  ? dialogL10n.offlinePinUpdateTitle
                  : dialogL10n.offlinePinSetTitle,
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: pinCtl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.newPassword],
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: dialogL10n.offlinePinNewLabel,
                      helperText: dialogL10n.offlinePinHelper,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.newPassword],
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: dialogL10n.offlinePinConfirmLabel,
                      border: const OutlineInputBorder(),
                      errorText: err,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(dialogL10n.commonCancel),
              ),
              FilledButton(
                onPressed: () async {
                  final pin = pinCtl.text.trim();
                  if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
                    setLocal(() => err = dialogL10n.offlinePinRangeError);
                    return;
                  }
                  if (pin != confirmCtl.text.trim()) {
                    setLocal(() => err = dialogL10n.offlinePinMismatchError);
                    return;
                  }
                  await OfflinePinStore.instance.cacheUserProfile(user);
                  await OfflinePinStore.instance.setPin(
                    userId: user.id,
                    pin: pin,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                },
                child: Text(dialogL10n.offlinePinSaveAction),
              ),
            ],
          );
        },
        ),
      ),
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.offlinePinSavedSnackbar),
          backgroundColor: PosTheme.successBannerFill,
        ),
      );
      await _reload();
    }
  }

  Future<void> _copyPendingConflictsJson() async {
    final unresolved = _sales
        .where((s) => s.syncStatus != SyncOutboxStatus.synced)
        .map(
          (s) => <String, dynamic>{
            'clientRef': s.clientRef,
            'offlineReceiptRef': s.offlineReceiptRef,
            'syncStatus': s.syncStatus,
            'lastError': s.lastError,
            'payload': jsonDecode(s.payloadJson),
          },
        )
        .toList();
    await Clipboard.setData(
      ClipboardData(
        text: const JsonEncoder.withIndent('  ').convert(unresolved),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.offlineCopiedUnsyncedSnackbar(unresolved.length),
        ),
      ),
    );
  }

  Future<void> _printOfflineSale(final OfflineSaleRecord sale) async {
    final actions = ref.read(printActionsProvider);
    if (sale.serverSaleId != null && ref.read(connectivityStatusProvider).online) {
      final result = await actions.printSale(context, sale.serverSaleId!);
      if (mounted) showPrintResult(context, result);
      return;
    }

    try {
      final db = ref.read(offlineDatabaseProvider);
      final receipt = await OfflineCheckoutService.buildReceiptFromRecord(
        sale: sale,
        database: db,
        cashierName: ref.read(currentUserProvider)?.fullName ?? 'Staff',
        fallbackStoreId: StoreScopedReads.currentStoreId,
      );
      if (!mounted) return;
      final result = await actions.printReceiptResponse(
        context,
        receipt,
        jobName: 'offline_${sale.offlineReceiptRef}',
      );
      if (mounted) showPrintResult(context, result);
    } catch (e) {
      if (mounted) {
        showPrintResult(
          context,
          PrintResult.failed(PrintFailure.other, e.toString()),
        );
      }
    }
  }

  String _formatDateTime(final DateTime dt) {
    final local = dt.toLocal();
    return '${formatReceiptDate(local)} ${formatReceiptTime(local)}';
  }

  String _syncStatusLabel(final AppLocalizations l10n, final String status) {
    switch (status) {
      case SyncOutboxStatus.synced:
        return l10n.offlineStatusSyncedLabel;
      case SyncOutboxStatus.conflict:
        return l10n.offlineStatusConflictLabel;
      case SyncOutboxStatus.inFlight:
        return l10n.offlineStatusSyncingLabel;
      default:
        return l10n.offlineStatusPendingLabel;
    }
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = context.l10n;
    final conn = ref.watch(connectivityStatusProvider);
    final currencyCode = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final pendingTotal = _sales
        .where((s) => s.syncStatus != SyncOutboxStatus.synced)
        .fold<double>(0.0, (sum, s) => sum + s.grandTotal);
    final parsedLastSync = parseBackendTimestamp(_lastBootstrapAt);
    final formattedLastSync = parsedLastSync != null
        ? '${formatReceiptDate(parsedLastSync)} ${formatReceiptTime(parsedLastSync)}'
        : (_lastBootstrapAt ?? l10n.offlineNeverSynced);

    final okColor = PosTheme.successTextOf(context);
    final warnColor = PosTheme.warningTextOf(context);
    final errColor = PosTheme.errorTextOf(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.offlineSyncTitle),
        actions: [
          IconButton(
            tooltip: l10n.commonRefresh,
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (conn.reauthRequired)
                  Semantics(
                    liveRegion: true,
                    child: Card(
                      color: PosTheme.warningAmber.withValues(alpha: 0.14),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ExcludeSemantics(
                                  child: Icon(Icons.lock_clock, color: warnColor),
                                ),
                                const SizedBox(width: 12),
                                Expanded(child: Text(l10n.offlineReauthBanner)),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton(
                                onPressed: () {
                                  ref.read(authProvider.notifier).logout();
                                  Navigator.of(context).popUntil((r) => r.isFirst);
                                },
                                child: Text(l10n.offlineReLoginAction),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _summaryChip(
                      icon: conn.online ? Icons.cloud_done : Icons.cloud_off,
                      color: conn.online ? okColor : errColor,
                      label: conn.online
                          ? l10n.offlineServerReachable
                          : l10n.offlineModeLabel,
                    ),
                    _summaryChip(
                      icon: Icons.pending_actions,
                      color: conn.pendingCount > 0 ? warnColor : okColor,
                      label: l10n.offlinePendingSummary(
                        conn.pendingCount,
                        formatAmount(pendingTotal, currencyCode),
                      ),
                    ),
                    _summaryChip(
                      icon: Icons.warning_amber,
                      color: conn.conflictCount > 0
                          ? errColor
                          : PosTheme.textSecondaryOf(context),
                      label: l10n.offlineConflictsSummary(conn.conflictCount),
                    ),
                    _summaryChip(
                      icon: Icons.pin,
                      color: _hasPin ? okColor : warnColor,
                      label: _hasPin
                          ? l10n.offlinePinConfiguredSummary
                          : l10n.offlinePinMissingSummary,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.offlineLastCatalogSync(formattedLastSync),
                  style: TextStyle(
                    color: PosTheme.textSecondaryOf(context),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _syncNow,
                      icon: const Icon(Icons.sync),
                      label: Text(l10n.offlineSyncNow),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _refreshCatalogCache,
                      icon: const Icon(Icons.download_for_offline_outlined),
                      label: Text(l10n.offlineWarmCatalog),
                    ),
                    OutlinedButton.icon(
                      onPressed: _configurePinDialog,
                      icon: const Icon(Icons.pin_outlined),
                      label: Text(
                        _hasPin
                            ? l10n.offlineChangePinButton
                            : l10n.offlineSetPinButton,
                      ),
                    ),
                    if (_sales.any(
                      (s) => s.syncStatus != SyncOutboxStatus.synced,
                    ))
                      OutlinedButton.icon(
                        onPressed: _copyPendingConflictsJson,
                        icon: const Icon(Icons.copy_all),
                        label: Text(l10n.offlineExportUnsyncedJson),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(
                    l10n.offlineLedgerHeading,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (_sales.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(l10n.offlineNoReceipts),
                      ),
                    ),
                  )
                else
                  ..._sales.map((sale) {
                    final statusLabel = _syncStatusLabel(l10n, sale.syncStatus);
                    final statusColor =
                        sale.syncStatus == SyncOutboxStatus.synced
                            ? okColor
                            : sale.syncStatus == SyncOutboxStatus.conflict
                                ? errColor
                                : warnColor;
                    return Card(
                      child: ListTile(
                        leading: ExcludeSemantics(
                          child: Icon(
                            sale.syncStatus == SyncOutboxStatus.synced
                                ? Icons.check_circle
                                : sale.syncStatus == SyncOutboxStatus.conflict
                                    ? Icons.error
                                    : Icons.schedule,
                            color: statusColor,
                          ),
                        ),
                        title: Text(
                          sale.serverInvoiceNumber != null
                              ? '${sale.offlineReceiptRef}  ->  ${sale.serverInvoiceNumber}'
                              : sale.offlineReceiptRef,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${sale.grandTotal.toStringAsFixed(2)}  •  ${_formatDateTime(sale.createdAt)}',
                            ),
                            if (sale.syncWarning != null &&
                                sale.syncWarning!.isNotEmpty)
                              Text(
                                sale.syncWarning!,
                                style: TextStyle(
                                  color: warnColor,
                                  fontSize: 12,
                                ),
                              ),
                            if (sale.lastError != null &&
                                sale.lastError!.isNotEmpty)
                              Text(
                                sale.lastError!,
                                style: TextStyle(
                                  color: errColor,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: l10n.paymentScreenPrintReceipt,
                              icon: const Icon(Icons.print_outlined),
                              onPressed: () => _printOfflineSale(sale),
                            ),
                            if (sale.syncStatus == SyncOutboxStatus.conflict) ...[
                              Text(
                                statusLabel,
                                style: TextStyle(
                                  color: errColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 4),
                              TextButton(
                                onPressed: () async {
                                  await ref
                                      .read(outboxSyncWorkerProvider)
                                      .retryConflict(sale.clientRef);
                                  await _reload();
                                },
                                child: Text(l10n.offlineRetryAction),
                              ),
                            ] else
                              Text(
                                statusLabel,
                                style: TextStyle(
                                  color: statusColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }

  Widget _summaryChip({
    required final IconData icon,
    required final Color color,
    required final String label,
  }) {
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(child: Icon(icon, size: 16, color: color)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _SyncDialogControllerOwner extends StatefulWidget {
  const _SyncDialogControllerOwner({
    required this.controllers,
    required this.child,
  });

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_SyncDialogControllerOwner> createState() =>
      _SyncDialogControllerOwnerState();
}

class _SyncDialogControllerOwnerState
    extends State<_SyncDialogControllerOwner> {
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
