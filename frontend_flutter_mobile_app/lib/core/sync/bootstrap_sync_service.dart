import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/pos/providers/cart_provider.dart';
import '../services/api_service.dart';
import '../services/store_scoped_reads.dart';
import '../storage/offline_database.dart';

/// Pulls the POS terminal's offline master-data snapshot (products, barcodes,
/// modifiers, categories, tax/store settings, payment methods, and customers)
/// from `/api/pos/offline-sync/bootstrap` into [OfflineDatabase] atomically.
class BootstrapSyncService {
  BootstrapSyncService({
    required final ApiService api,
    required final OfflineDatabase database,
    final void Function(bool taxInclusive)? onTaxInclusiveUpdated,
  })  : _api = api,
        _database = database,
        _onTaxInclusiveUpdated = onTaxInclusiveUpdated;

  final ApiService _api;
  final OfflineDatabase _database;
  final void Function(bool taxInclusive)? _onTaxInclusiveUpdated;
  Future<bool>? _inFlight;

  static const Duration defaultAutoCooldown = Duration(minutes: 10);

  Future<bool> syncNow({
    final int? storeId,
    final bool force = false,
  }) {
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _run(storeId: storeId, force: force).whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  Future<bool> _run({
    final int? storeId,
    final bool force = false,
  }) async {
    try {
      final effectiveStore = storeId ?? StoreScopedReads.currentStoreId;
      if (!force && effectiveStore != null) {
        final lastAt = await _database.getMetadata(
          'last_bootstrap_at_$effectiveStore',
        );
        final parsed = lastAt != null ? DateTime.tryParse(lastAt) : null;
        if (parsed != null &&
            DateTime.now().toUtc().difference(parsed.toUtc()) <
                defaultAutoCooldown) {
          return true;
        }
      }
      final resp = await _api.getBackground<Map<String, dynamic>>(
        '/api/pos/offline-sync/bootstrap',
        queryParameters: effectiveStore != null
            ? <String, dynamic>{'storeId': effectiveStore}
            : null,
      );
      final resolvedStoreId =
          (resp['storeId'] as num?)?.toInt() ?? effectiveStore ?? 0;
      if (resolvedStoreId <= 0) {
        debugPrint('BootstrapSyncService.syncNow skipped: no resolved storeId');
        return false;
      }
      final settings = resp['settings'] is Map
          ? Map<String, dynamic>.from(resp['settings'] as Map)
          : null;
      final categories = _castList(resp['categories']);
      final products = _castList(resp['products']);
      final methods = _castList(resp['paymentMethods']);
      final customers = _castList(resp['customers']);
      final generatedAt =
          resp['generatedAt']?.toString() ??
          DateTime.now().toUtc().toIso8601String();

      await _database.replaceBootstrapSnapshot(
        storeId: resolvedStoreId,
        settingsJson: settings,
        categoriesJson: categories,
        productsJson: products,
        paymentMethodsJson: methods,
        customersJson: customers,
        generatedAt: generatedAt,
      );
      if (settings != null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          final cur = settings['currency']?.toString();
          if (cur != null && cur.isNotEmpty) {
            await prefs.setString('cached_currency_code', cur);
          }
          if (settings['taxInclusive'] is bool) {
            final taxInc = settings['taxInclusive'] as bool;
            await prefs.setBool(
              'cached_tax_inclusive',
              taxInc,
            );
            _onTaxInclusiveUpdated?.call(taxInc);
          }
          final khr = (settings['exchangeRateKhr'] as num?)?.toDouble();
          if (khr != null && khr > 0) {
            await prefs.setDouble('cached_exchange_rate_khr', khr);
          }
        } catch (_) {}
      }
      return true;
    } catch (e) {
      debugPrint('BootstrapSyncService.syncNow skipped/failed: $e');
      return false;
    }
  }

  static List<Map<String, dynamic>> _castList(final Object? raw) {
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
}

final Provider<BootstrapSyncService> bootstrapSyncServiceProvider =
    Provider<BootstrapSyncService>((final Ref ref) {
  return BootstrapSyncService(
    api: ref.watch(apiServiceProvider),
    database: ref.watch(offlineDatabaseProvider),
    onTaxInclusiveUpdated: (final bool taxInclusive) {
      ref.read(cartProvider.notifier).syncTaxInclusive(taxInclusive);
    },
  );
});
