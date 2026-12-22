import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/api_service.dart';
import '../../../../core/services/store_scoped_reads.dart';
import '../../../../core/storage/offline_database.dart';
import '../settings_service.dart';
import 'cash_drawer_commands.dart';
import 'printer_profile.dart';
import 'thermal_printer_service.dart';

enum CashDrawerTriggerStage { payment, print }

/// Loads backend cash drawer configuration and triggers connected hardware
/// cleanly across thermal ESC/POS transports (USB, Network, Bluetooth).
class CashDrawerService {
  CashDrawerService(this._ref);

  final Ref _ref;

  Future<CashDrawerSettings> loadSettings() async {
    try {
      final Map<String, dynamic> pos =
          await _ref.read(settingsServiceProvider).getPosSettings();
      return CashDrawerSettings.fromMap(pos);
    } on NetworkUnavailableException {
      if (kIsWeb) return CashDrawerSettings.defaults;
      try {
        final int? storeId =
            StoreScopedReads.currentStoreId ??
            int.tryParse(
              await OfflineDatabase.instance.getMetadata(
                    'last_bootstrap_store_id',
                  ) ??
                  '',
            );
        if (storeId == null || storeId <= 0) {
          return CashDrawerSettings.defaults;
        }
        final Map<String, dynamic>? cached =
            await OfflineDatabase.instance.getCachedSettings(storeId);
        return CashDrawerSettings.fromMap(cached);
      } catch (_) {
        return CashDrawerSettings.defaults;
      }
    } catch (e) {
      debugPrint('CashDrawerService.loadSettings fallback: $e');
      return CashDrawerSettings.defaults;
    }
  }

  /// Opens the cash drawer if enabled in Settings, [stage] matches the
  /// configured trigger mode, and the sale used Cash (`usedCash == true`).
  ///
  /// Non-fatal on purpose: hardware disconnects never roll back a completed sale.
  Future<bool> triggerIfConfigured({
    required final CashDrawerTriggerStage stage,
    required final bool usedCash,
  }) async {
    if (!usedCash) return false;
    final CashDrawerSettings settings = await loadSettings();
    final bool shouldOpen = stage == CashDrawerTriggerStage.payment
        ? settings.shouldTriggerOnPayment(usedCash: usedCash)
        : settings.shouldTriggerOnPrint(usedCash: usedCash);
    if (!shouldOpen) return false;

    try {
      return await _sendKickPulse(strict: false);
    } catch (e) {
      debugPrint('Cash drawer open skipped/failed: $e');
      return false;
    }
  }

  /// Explicit hardware test invoked from Settings UI.
  Future<void> testOpen() async {
    await _sendKickPulse(strict: true);
  }

  Future<bool> _sendKickPulse({required final bool strict}) async {
    final ThermalPrinterService thermal =
        _ref.read(thermalPrinterServiceProvider);
    final PrinterConfig config = await thermal.loadConfig();

    if (config.transportType == PrinterTransportType.pdfDriver) {
      if (strict) {
        throw StateError(
          'Cash drawer kick requires Network, USB, or Bluetooth printer mode in Settings → Printer.',
        );
      }
      return false;
    }

    await thermal.openCashDrawer(config);
    return true;
  }
}

final cashDrawerServiceProvider = Provider<CashDrawerService>((ref) {
  return CashDrawerService(ref);
});
