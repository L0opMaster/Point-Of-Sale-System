import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/services/store_scoped_reads.dart';
import '../../../../core/utils/print_perf.dart';
import 'bluetooth_printer_transport.dart';
import 'cash_drawer_commands.dart';
import 'escpos_receipt_builder.dart';
import 'web_serial_drawer.dart';
import 'network_printer_transport.dart';
import 'printer_permission.dart';
import 'printer_platform_support.dart';
import 'printer_profile.dart';
import 'printer_transport.dart';
import 'receipt_view_model.dart';
import 'usb_printer_transport.dart';
import 'windows_raw_printer_transport.dart';

const _printerConfigPrefKey = 'thermal_printer_config';

/// Persists the selected printer transport/paper-size (Settings → Printers)
/// and drives an ESC/POS print job end-to-end: connect the configured
/// transport, build the receipt bytes (native text or Khmer bitmap — see
/// [EscPosReceiptBuilder]), write them, disconnect.
class ThermalPrinterService {
  ThermalPrinterService({
    this.builder = const EscPosReceiptBuilder(),
  });

  final EscPosReceiptBuilder builder;

  /// Serializes print jobs so two never overlap on the physical printer.
  /// A large Khmer raster job takes seconds to transmit and print; a second
  /// job started mid-stream (or while the first is still draining) can
  /// interleave bytes and garble the output. Every public print method runs
  /// its whole connect→write→disconnect cycle through this mutex.
  Future<void> _printQueue = Future.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final run = _printQueue.then((_) => action());
    // Keep the queue alive even when a job fails — the error still propagates
    // to this job's caller.
    _printQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// The saved printer setup is kept PER STORE (`thermal_printer_config_<storeId>`), so a tablet that works in Store 1 and Store 2 keeps a
  /// separate setup for each. With no store known it uses the original single key, which is also what a store's first load falls back
  /// to (so a setup saved before this existed is not lost).
  static String _keyFor(int? storeId) =>
      storeId == null ? _printerConfigPrefKey : '${_printerConfigPrefKey}_$storeId';

  Future<PrinterConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final storeId = StoreScopedReads.currentStoreId;
    final raw = prefs.getString(_keyFor(storeId)) ?? (storeId == null ? null : prefs.getString(_printerConfigPrefKey));
    if (raw == null) return PrinterConfig.defaultConfig;
    try {
      return PrinterConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return PrinterConfig.defaultConfig;
    }
  }

  Future<void> saveConfig(PrinterConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyFor(StoreScopedReads.currentStoreId), jsonEncode(config.toJson()));
  }

  PrinterTransport _transportFor(PrinterConfig config) {
    switch (config.transportType) {
      case PrinterTransportType.bluetooth:
        final address = config.bluetoothAddress;
        if (address == null || address.isEmpty) {
          throw StateError('No Bluetooth printer selected');
        }
        return BluetoothPrinterTransport(address);
      case PrinterTransportType.usb:
        return UsbPrinterTransport(
          vendorId: config.usbVendorId?.toString(),
          productId: config.usbProductId?.toString(),
        );
      case PrinterTransportType.network:
        final host = config.networkHost;
        if (host == null || host.isEmpty) {
          throw StateError('No printer IP address configured');
        }
        return NetworkPrinterTransport(host, port: config.networkPort);
      case PrinterTransportType.windowsRaw:
        final name = config.windowsPrinterName;
        if (name == null || name.isEmpty) {
          throw StateError('No Windows printer selected');
        }
        return WindowsRawPrinterTransport(name);
      case PrinterTransportType.pdfDriver:
        throw StateError(
          'pdfDriver is handled by PrintService, not ThermalPrinterService',
        );
    }
  }

  /// Connects, prints [receipt] and disconnects. [context] is used only if
  /// the receipt needs bitmap rendering (Khmer content) — caller must check
  /// `mounted` before invoking this after any prior `await`.
  ///
  /// Requests the transport's runtime permission (see
  /// `printer_permission.dart`) before ever attempting to connect.
  /// Serialized — see [_printQueue].
  Future<void> printReceipt(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterConfig config, {
    double scaleOffset = 0,
    bool openCashDrawer = false,
  }) {
    return _serialized(
        () => _printReceipt(context, receipt, config, scaleOffset, openCashDrawer));
  }

  Future<void> _printReceipt(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterConfig config,
    double scaleOffset,
    bool openCashDrawer,
  ) async {
    ensurePrinterTransportSupported(config.transportType);
    if (!await ensurePrinterPermission(config.transportType)) {
      throw StateError(
        'Printer permission denied for ${config.transportType.name}',
      );
    }
    final transport = _transportFor(config);
    await timePrintStage('transportConnect', () => transport.connect());
    try {
      final bytes = await timePrintStage(
          'builderBuild',
          () => builder.build(context, receipt, config.paperSize,
              scaleOffset: scaleOffset));
      final payload = openCashDrawer
          ? <int>[...bytes, ...kCashDrawerKickBytes]
          : bytes;
      await timePrintStage('transportWrite', () => transport.write(payload));
    } finally {
      await timePrintStage('transportDisconnect', () => transport.disconnect());
    }
  }

  /// Sends the standard ESC/POS cash drawer kick pulse (`ESC p 0 25 250`) to
  /// the configured thermal printer transport (or Web Serial when running on
  /// Web).
  Future<void> openCashDrawer(PrinterConfig config) {
    return _serialized(() => _openCashDrawer(config));
  }

  Future<void> _openCashDrawer(PrinterConfig config) async {
    if (kIsWeb && config.transportType == PrinterTransportType.pdfDriver) {
      final sent = await WebSerialDrawer.trySendBytes(kCashDrawerKickBytes);
      if (!sent) {
        throw StateError('No browser USB/Serial cash drawer port connected.');
      }
      return;
    }
    if (config.transportType == PrinterTransportType.pdfDriver) {
      throw const PrinterUnsupportedException(
        PrinterTransportType.pdfDriver,
        'OS PDF driver does not support raw ESC/POS cash drawer pulses.',
      );
    }
    ensurePrinterTransportSupported(config.transportType);
    if (!await ensurePrinterPermission(config.transportType)) {
      throw StateError(
        'Printer permission denied for ${config.transportType.name}',
      );
    }
    final transport = _transportFor(config);
    await timePrintStage('drawerConnect', () => transport.connect());
    try {
      await timePrintStage(
          'drawerWrite', () => transport.write(kCashDrawerKickBytes));
    } finally {
      await timePrintStage('drawerDisconnect', () => transport.disconnect());
    }
  }

  /// Prints every receipt in [receipts] over a single connect/disconnect
  /// cycle instead of one per receipt — reconnecting per receipt (Bluetooth
  /// especially) is slow enough to make a large "Print All" batch
  /// impractical. Each receipt still gets its own feed+cut, exactly as
  /// [EscPosReceiptBuilder.build] already appends for a single receipt, so
  /// physical output is identical to calling [printReceipt] N times — only
  /// the connection overhead is batched, not the per-receipt formatting.
  ///
  /// [onProgress], if given, is called with (receipts printed so far, total)
  /// after each receipt is written. [context] must stay mounted for the
  /// whole call (used for Khmer bitmap rendering, same as [printReceipt]).
  ///
  /// Requests the transport's runtime permission once up front, same as
  /// [printReceipt] — no per-receipt permission re-check. Serialized — see
  /// [_printQueue].
  Future<void> printReceipts(
    BuildContext context,
    List<ReceiptViewModel> receipts,
    PrinterConfig config, {
    void Function(int done, int total)? onProgress,
    double scaleOffset = 0,
  }) {
    return _serialized(
      () => _printReceipts(context, receipts, config,
          onProgress: onProgress, scaleOffset: scaleOffset),
    );
  }

  Future<void> _printReceipts(
    BuildContext context,
    List<ReceiptViewModel> receipts,
    PrinterConfig config, {
    void Function(int done, int total)? onProgress,
    double scaleOffset = 0,
  }) async {
    ensurePrinterTransportSupported(config.transportType);
    if (!await ensurePrinterPermission(config.transportType)) {
      throw StateError(
        'Printer permission denied for ${config.transportType.name}',
      );
    }
    final transport = _transportFor(config);
    await timePrintStage('transportConnect', () => transport.connect());
    try {
      await timePrintStage('printReceiptsBatchTotal', () async {
        for (var i = 0; i < receipts.length; i++) {
          if (!context.mounted) return;
          final bytes = await timePrintStage(
              'builderBuild',
              () => builder.build(context, receipts[i], config.paperSize,
                  scaleOffset: scaleOffset));
          await timePrintStage('transportWrite', () => transport.write(bytes));
          onProgress?.call(i + 1, receipts.length);
        }
      });
    } finally {
      await timePrintStage('transportDisconnect', () => transport.disconnect());
    }
  }

  /// Connects, writes pre-built raw ESC/POS [bytes] and disconnects — for
  /// jobs with no [ReceiptViewModel] behind them (e.g. a bare queue-number
  /// ticket; see `PrintService.printWaitingNumberTicket`), which don't go
  /// through [EscPosReceiptBuilder]'s receipt-specific layout.
  /// Serialized — see [_printQueue].
  Future<void> printRaw(List<int> bytes, PrinterConfig config) {
    return _serialized(() => _printRaw(bytes, config));
  }

  Future<void> _printRaw(List<int> bytes, PrinterConfig config) async {
    final transport = _transportFor(config);
    ensurePrinterTransportSupported(config.transportType);
    if (!await ensurePrinterPermission(config.transportType)) {
      throw StateError(
        'Printer permission denied for ${config.transportType.name}',
      );
    }
    await timePrintStage('transportConnect', () => transport.connect());
    try {
      await timePrintStage('transportWrite', () => transport.write(bytes));
    } finally {
      await timePrintStage('transportDisconnect', () => transport.disconnect());
    }
  }
}

final thermalPrinterServiceProvider = Provider<ThermalPrinterService>((ref) {
  return ThermalPrinterService();
});

final printerConfigProvider = FutureProvider<PrinterConfig>((ref) async {
  return ref.read(thermalPrinterServiceProvider).loadConfig();
});
