import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../features/pos/services/sale_service.dart';
import '../providers/auth_provider.dart';
import '../providers/connectivity_provider.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../storage/offline_database.dart';
import 'bootstrap_sync_service.dart';

/// Serialized FIFO worker that drains [OfflineDatabase]'s `sync_outbox`
/// when internet connectivity and a valid auth session are present.
class OutboxSyncWorker {
  OutboxSyncWorker({
    required final OfflineDatabase database,
    required final SaleService saleService,
    required final BootstrapSyncService bootstrapSyncService,
    required final ConnectivityStatusNotifier connectivityNotifier,
    required final Future<String?> Function() tokenReader,
    final bool Function()? isOfflineSessionReader,
  })  : _database = database,
        _saleService = saleService,
        _bootstrapSyncService = bootstrapSyncService,
        _connectivity = connectivityNotifier,
        _tokenReader = tokenReader,
        _isOfflineSessionReader = isOfflineSessionReader;

  final OfflineDatabase _database;
  final SaleService _saleService;
  final BootstrapSyncService _bootstrapSyncService;
  final ConnectivityStatusNotifier _connectivity;
  final Future<String?> Function() _tokenReader;
  final bool Function()? _isOfflineSessionReader;

  Future<void>? _drainFuture;
  Timer? _heartbeat;
  bool _disposed = false;

  static bool get _isWidgetTest {
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  void startLifecycle() {
    if (_isWidgetTest) return;
    unawaited(refreshQueueCounts());
    _heartbeat ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (_disposed) return;
      if (_connectivity.isOnline && _connectivity.pendingCount > 0) {
        unawaited(drainNow());
      }
    });
  }

  Future<void> refreshQueueCounts() async {
    try {
      final counts = await _database.getOutboxCounts();
      if (!_disposed) {
        _connectivity.updateQueueCounts(
          pendingCount: counts.pending,
          conflictCount: counts.conflict,
        );
      }
    } catch (_) {}
  }

  Future<void> onConnectedTransition() async {
    await refreshQueueCounts();
    await drainNow();
    await _bootstrapSyncService.syncNow(force: true);
  }

  Future<void> drainNow() {
    final active = _drainFuture;
    if (active != null) return active;
    final future = _runDrain().whenComplete(() {
      _drainFuture = null;
    });
    _drainFuture = future;
    return future;
  }

  Future<void> _runDrain() async {
    await refreshQueueCounts();
    if (!_connectivity.isOnline) return;

    final token = await _tokenReader();
    if (token == null || token.isEmpty || isJwtExpired(token)) {
      if (_connectivity.pendingCount > 0 ||
          (_isOfflineSessionReader?.call() ?? false)) {
        _connectivity.updateQueueCounts(reauthRequired: true, syncing: false);
      }
      return;
    }

    _connectivity.updateQueueCounts(syncing: true, reauthRequired: false);
    try {
      while (!_disposed && _connectivity.isOnline) {
        final item = await _database.claimNextDuePendingOutboxItem();
        if (item == null) break;

        try {
          if (item.entityType == 'SALE') {
            final payload = Map<String, dynamic>.from(
              jsonDecode(item.payloadJson) as Map,
            );
            final resp = await _saleService.syncOfflineSale(payload);
            final saleMap = resp['sale'] is Map
                ? Map<String, dynamic>.from(resp['sale'] as Map)
                : const <String, dynamic>{};
            final serverSaleId = (saleMap['id'] as num?)?.toInt();
            final serverInvoice = saleMap['invoiceNumber']?.toString();
            final warningsRaw = resp['warnings'] is List
                ? (resp['warnings'] as List)
                      .map((e) => e.toString())
                      .join(';')
                : null;
            await _database.markOutboxSynced(
              outboxId: item.id,
              clientRef: item.clientRef,
              serverSaleId: serverSaleId,
              serverInvoiceNumber: serverInvoice,
              warnings: (warningsRaw != null && warningsRaw.isNotEmpty)
                  ? warningsRaw
                  : null,
            );
          } else {
            await _database.markOutboxConflict(
              outboxId: item.id,
              clientRef: item.clientRef,
              error: 'Unsupported offline outbox entityType: ${item.entityType}',
            );
          }
        } on NetworkUnavailableException catch (e) {
          await _scheduleBackoff(item, e.message);
          _connectivity.markOffline();
          break;
        } on ApiException catch (e) {
          final status = e.statusCode;
          if (status == 401) {
            await _database.releaseInFlightBackToPending(item.id);
            _connectivity.updateQueueCounts(reauthRequired: true);
            break;
          } else if (status != null &&
              status >= 400 &&
              status < 500 &&
              status != 408 &&
              status != 429) {
            await _database.markOutboxConflict(
              outboxId: item.id,
              clientRef: item.clientRef,
              error: e.message,
            );
          } else {
            await _scheduleBackoff(item, e.message);
            break;
          }
        } catch (e) {
          await _scheduleBackoff(item, e.toString());
          break;
        }
      }
    } finally {
      if (!_disposed) {
        _connectivity.updateQueueCounts(syncing: false);
        await refreshQueueCounts();
        if (!_isWidgetTest) {
          unawaited(_database.pruneSyncedHistory());
        }
      }
    }
  }

  Future<void> _scheduleBackoff(
    final OfflineOutboxItem item,
    final String error,
  ) async {
    final nextRetry = item.retryCount + 1;
    final delaySeconds =
        (10 * (1 << (nextRetry - 1).clamp(0, 6))).clamp(10, 600);
    await _database.scheduleOutboxRetry(
      outboxId: item.id,
      clientRef: item.clientRef,
      nextRetryCount: nextRetry,
      nextAttemptAt: DateTime.now().toUtc().add(
        Duration(seconds: delaySeconds),
      ),
      error: error,
    );
  }

  Future<void> retryConflict(final String clientRef) async {
    await _database.retryConflictItem(clientRef);
    await refreshQueueCounts();
    await drainNow();
  }

  void dispose() {
    _disposed = true;
    _heartbeat?.cancel();
    _heartbeat = null;
  }
}

final Provider<OutboxSyncWorker> outboxSyncWorkerProvider =
    Provider<OutboxSyncWorker>((final Ref ref) {
  final authService = ref.watch(authServiceProvider);
  final worker = OutboxSyncWorker(
    database: ref.watch(offlineDatabaseProvider),
    saleService: ref.watch(saleServiceProvider),
    bootstrapSyncService: ref.watch(bootstrapSyncServiceProvider),
    connectivityNotifier: ref.read(connectivityStatusProvider.notifier),
    tokenReader: authService.getToken,
    isOfflineSessionReader: () => ref.read(authProvider.notifier).isOfflineSession,
  );
  worker.startLifecycle();
  ref.listen<bool>(
    connectivityStatusProvider.select((s) => s.online),
    (final bool? previous, final bool next) {
      if (next && previous == false) {
        unawaited(worker.onConnectedTransition());
      }
    },
  );
  ref.onDispose(worker.dispose);
  return worker;
});
