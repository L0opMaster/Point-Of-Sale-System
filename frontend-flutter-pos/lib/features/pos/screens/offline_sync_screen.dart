import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/offline_pin_store.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/storage/offline_database.dart';
import '../../../core/sync/bootstrap_sync_service.dart';
import '../../../core/sync/outbox_sync_worker.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../services/offline_checkout_service.dart';
import '../services/print_service.dart';
import '../services/printing/receipt_view_model.dart';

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
    if (kIsWeb) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final db = ref.read(offlineDatabaseProvider);
      final sales = await db.listOfflineSales(limit: 200);
      final storeId = StoreScopedReads.currentStoreId ?? ref.read(activeStoreIdProvider) ?? 0;
      final lastBoot = await db.getMetadata('last_bootstrap_at_$storeId');
      final user = ref.read(currentUserProvider);
      final hasPin = user != null ? await OfflinePinStore.instance.hasPin(user.id) : false;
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
    if (kIsWeb) return;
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
    if (kIsWeb) return;
    setState(() => _busy = true);
    try {
      final ok = await ref.read(bootstrapSyncServiceProvider).syncNow(
            storeId: StoreScopedReads.currentStoreId ?? ref.read(activeStoreIdProvider),
            force: true,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok
              ? 'Offline catalog & settings cache updated.'
              : 'Could not reach server to refresh offline cache.'),
          backgroundColor: ok ? PosTheme.primaryGreen : PosTheme.warningAmber,
        ),
      );
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _configurePinDialog() async {
    if (kIsWeb) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final authCtl = TextEditingController();
    final pinCtl = TextEditingController();
    final confirmCtl = TextEditingController();
    String? err;
    bool verifying = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (final BuildContext ctx) => StatefulBuilder(
        builder: (final BuildContext ctx, final StateSetter setLocal) => AlertDialog(
          title: Text(_hasPin ? 'Update Offline Quick PIN' : 'Set Offline Quick PIN'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: authCtl,
                  obscureText: true,
                  enabled: !verifying,
                  keyboardType: _hasPin ? TextInputType.number : TextInputType.visiblePassword,
                  maxLength: _hasPin ? 8 : null,
                  inputFormatters: _hasPin ? [FilteringTextInputFormatter.digitsOnly] : null,
                  decoration: InputDecoration(
                    labelText: _hasPin ? 'Current PIN' : 'Account Password',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinCtl,
                  obscureText: true,
                  enabled: !verifying,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'New PIN (4-8 digits)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmCtl,
                  obscureText: true,
                  enabled: !verifying,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Confirm PIN',
                    border: const OutlineInputBorder(),
                    errorText: err,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: verifying ? null : () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: verifying
                  ? null
                  : () async {
                      final secret = authCtl.text.trim();
                      final pin = pinCtl.text.trim();
                      if (secret.isEmpty) {
                        setLocal(() => err = _hasPin
                            ? 'Enter your current PIN to verify.'
                            : 'Enter your account password to verify.');
                        return;
                      }
                      if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
                        setLocal(() => err = 'PIN must be 4 to 8 digits');
                        return;
                      }
                      if (pin != confirmCtl.text.trim()) {
                        setLocal(() => err = 'PINs do not match');
                        return;
                      }
                      setLocal(() {
                        verifying = true;
                        err = null;
                      });
                      try {
                        if (_hasPin) {
                          final check = await OfflinePinStore.instance.verifyPin(
                            userId: user.id,
                            pin: secret,
                          );
                          if (check.status != OfflinePinVerifyStatus.valid) {
                            setLocal(() {
                              verifying = false;
                              err = check.status == OfflinePinVerifyStatus.lockedOut
                                  ? 'Too many incorrect PIN attempts. Try again later.'
                                  : 'Current PIN is incorrect.';
                            });
                            return;
                          }
                        } else {
                          await ref.read(authServiceProvider).login(user.email, secret);
                        }
                        await OfflinePinStore.instance.cacheUserProfile(user);
                        await OfflinePinStore.instance.setPin(userId: user.id, pin: pin);
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } catch (_) {
                        if (!ctx.mounted) return;
                        setLocal(() {
                          verifying = false;
                          err = 'Verification failed. Check your password and connection.';
                        });
                      }
                    },
              child: verifying
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save PIN'),
            ),
          ],
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      authCtl.dispose();
      pinCtl.dispose();
      confirmCtl.dispose();
    });

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Offline Quick PIN saved securely.'),
          backgroundColor: PosTheme.primaryGreen,
        ),
      );
      await _reload();
    }
  }

  Future<void> _copyPendingConflictsJson() async {
    final unresolved = _sales
        .where((s) => s.syncStatus != SyncOutboxStatus.synced)
        .map((s) => <String, dynamic>{
              'clientRef': s.clientRef,
              'offlineReceiptRef': s.offlineReceiptRef,
              'syncStatus': s.syncStatus,
              'lastError': s.lastError,
              'payload': jsonDecode(s.payloadJson),
            })
        .toList();
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(unresolved)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied ${unresolved.length} unsynced receipt(s) JSON to clipboard.')),
    );
  }

  Future<void> _printOfflineSale(final OfflineSaleRecord sale) async {
    if (sale.serverSaleId != null && ref.read(connectivityStatusProvider).online) {
      final outcome = await ref.read(printServiceProvider).printReceipt(context, sale.serverSaleId!);
      if (mounted && !outcome.success) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(outcome.failureText(l10n, l10n.printerPrintFailed)),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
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
      final language = ref.read(appLanguageProvider);
      final l10n = AppLocalizations.of(context);
      final rates = await ref.read(tenderCurrenciesProvider.future).catchError((_) => const <String, TenderCurrency>{});
      if (!mounted) return;
      final vm = ReceiptViewModel.fromReceiptResponse(
        receipt,
        language,
        l10n,
        exchangeRateKhrFallback: rates['KHR']?.ratePerUsd,
        localKhrUsdRate: ref.read(khrUsdExchangeRateProvider),
      );
      final outcome = await ref.read(printServiceProvider).printReceiptViewModel(
            context,
            vm,
            jobName: 'offline_${sale.offlineReceiptRef}',
          );
      if (mounted && !outcome.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(outcome.failureText(l10n, l10n.printerPrintFailed)),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to print receipt: $e'),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final conn = ref.watch(connectivityStatusProvider);
    final pendingTotal = _sales
        .where((s) => s.syncStatus != SyncOutboxStatus.synced)
        .fold<double>(0.0, (sum, s) => sum + s.grandTotal);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline Sync & Cache'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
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
                  Card(
                    color: const Color(0xFFFFF7ED),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_clock, color: PosTheme.warningAmber),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Your sign-in session expired while offline. Your queued sales are safely preserved — sign in online to resume syncing.',
                            ),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              ref.read(authProvider.notifier).logout();
                              Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
                            },
                            child: const Text('Re-Login'),
                          ),
                        ],
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _summaryChip(
                      icon: conn.online ? Icons.cloud_done : Icons.cloud_off,
                      color: conn.online ? PosTheme.primaryGreen : PosTheme.errorRed,
                      label: conn.online ? 'Server Reachable' : 'Offline Mode',
                    ),
                    _summaryChip(
                      icon: Icons.pending_actions,
                      color: conn.pendingCount > 0 ? PosTheme.warningAmber : PosTheme.primaryGreen,
                      label: 'Pending: ${conn.pendingCount} (\$${pendingTotal.toStringAsFixed(2)})',
                    ),
                    _summaryChip(
                      icon: Icons.warning_amber,
                      color: conn.conflictCount > 0 ? PosTheme.errorRed : PosTheme.textSecondaryOf(context),
                      label: 'Conflicts: ${conn.conflictCount}',
                    ),
                    _summaryChip(
                      icon: Icons.pin,
                      color: _hasPin ? PosTheme.primaryGreen : PosTheme.warningAmber,
                      label: _hasPin ? 'Offline PIN Configured' : 'No Offline PIN Set',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Last catalog sync: ${_lastBootstrapAt ?? "Never synced for offline yet"}',
                  style: TextStyle(color: PosTheme.textSecondaryOf(context), fontSize: 13),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _busy ? null : _syncNow,
                      icon: const Icon(Icons.sync),
                      label: const Text('Sync Outbox Now'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _refreshCatalogCache,
                      icon: const Icon(Icons.download_for_offline_outlined),
                      label: const Text('Warm Offline Catalog'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _configurePinDialog,
                      icon: const Icon(Icons.pin_outlined),
                      label: Text(_hasPin ? 'Change Offline PIN' : 'Set Offline PIN'),
                    ),
                    if (_sales.any((s) => s.syncStatus != SyncOutboxStatus.synced))
                      OutlinedButton.icon(
                        onPressed: _copyPendingConflictsJson,
                        icon: const Icon(Icons.copy_all),
                        label: const Text('Export Unsynced JSON'),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  'Offline Checkout Ledger',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                if (_sales.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('No offline receipts recorded on this terminal yet.')),
                    ),
                  )
                else
                  ..._sales.map((sale) => Card(
                        child: ListTile(
                          leading: Icon(
                            sale.syncStatus == SyncOutboxStatus.synced
                                ? Icons.check_circle
                                : sale.syncStatus == SyncOutboxStatus.conflict
                                    ? Icons.error
                                    : Icons.schedule,
                            color: sale.syncStatus == SyncOutboxStatus.synced
                                ? PosTheme.primaryGreen
                                : sale.syncStatus == SyncOutboxStatus.conflict
                                    ? PosTheme.errorRed
                                    : PosTheme.warningAmber,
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
                              Text('Total: \$${sale.grandTotal.toStringAsFixed(2)}  •  ${sale.createdAt.toLocal()}'),
                              if (sale.syncWarning != null && sale.syncWarning!.isNotEmpty)
                                Text(
                                  'Warnings: ${sale.syncWarning}',
                                  style: const TextStyle(color: PosTheme.warningAmber, fontSize: 12),
                                ),
                              if (sale.lastError != null && sale.lastError!.isNotEmpty)
                                Text(
                                  'Error: ${sale.lastError}',
                                  style: const TextStyle(color: PosTheme.errorRed, fontSize: 12),
                                ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Print Receipt',
                                icon: const Icon(Icons.print_outlined),
                                onPressed: () => _printOfflineSale(sale),
                              ),
                              if (sale.syncStatus == SyncOutboxStatus.conflict)
                                TextButton(
                                  onPressed: () async {
                                    await ref.read(outboxSyncWorkerProvider).retryConflict(sale.clientRef);
                                    await _reload();
                                  },
                                  child: const Text('Retry'),
                                )
                              else
                                Text(sale.syncStatus),
                            ],
                          ),
                        ),
                      )),
              ],
            ),
    );
  }

  Widget _summaryChip({
    required final IconData icon,
    required final Color color,
    required final String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
