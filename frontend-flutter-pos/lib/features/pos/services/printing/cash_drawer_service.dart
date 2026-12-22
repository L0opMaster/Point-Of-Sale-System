import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/store_context_provider.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/store_scoped_reads.dart';
import '../../../../core/storage/offline_database.dart';
import '../settings_service.dart';
import 'cash_drawer_commands.dart';
import 'printer_profile.dart';
import 'thermal_printer_service.dart';
import 'web_serial_drawer.dart';

enum CashDrawerTriggerStage { payment, print }

/// Loads backend cash drawer configuration and triggers connected hardware
/// cleanly across thermal ESC/POS transports (native USB, Network, Bluetooth,
/// Windows RAW) and Web Serial (Chrome/Edge HTTPS).
class CashDrawerService {
  CashDrawerService(this._ref);

  final Ref _ref;

  Future<CashDrawerSettings> loadSettings() async {
    try {
      final Map<String, dynamic> pos =
          await _ref.read(settingsServiceProvider).getPosSettings();
      return CashDrawerSettings.fromMap(pos);
    } on NetworkUnavailableException {
      try {
        final int storeId = StoreScopedReads.currentStoreId ??
            _ref.read(activeStoreIdProvider) ??
            1;
        final Map<String, dynamic>? cached =
            await _ref.read(offlineDatabaseProvider).getCachedSettings(storeId);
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

  /// Explicit hardware test invoked from Settings UI. Throws actionable errors
  /// when no compatible printer/drawer transport is connected.
  Future<void> testOpen() async {
    await _sendKickPulse(strict: true);
  }

  Future<bool> _sendKickPulse({required final bool strict}) async {
    final ThermalPrinterService thermal =
        _ref.read(thermalPrinterServiceProvider);
    final PrinterConfig config = await thermal.loadConfig();

    if (kIsWeb) {
      final bool sent = await WebSerialDrawer.trySendBytes(kCashDrawerKickBytes);
      if (!sent && strict) {
        if (!WebSerialDrawer.isSupported) {
          throw StateError(
            'Browser cash drawer kick requires Chrome or Edge over HTTPS with Web Serial support.',
          );
        }
        throw StateError(
          'No USB/Serial drawer connected in browser yet. Click "Connect USB/Serial Drawer" first.',
        );
      }
      return sent;
    }

    if (config.transportType == PrinterTransportType.pdfDriver) {
      if (strict) {
        throw StateError(
          'Cash drawer kick requires Network, USB, Bluetooth, or Windows RAW printer mode in Settings → Printers.',
        );
      }
      return false;
    }

    await thermal.openCashDrawer(config);
    return true;
  }
}

final Provider<CashDrawerService> cashDrawerServiceProvider =
    Provider<CashDrawerService>((final Ref ref) => CashDrawerService(ref));
