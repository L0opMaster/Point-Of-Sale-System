import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/kitchen_ticket.dart';
import 'bluetooth_printer_transport.dart';
import 'kitchen_ticket_escpos_builder.dart';
import 'network_printer_transport.dart';
import 'printer_permission.dart';
import 'printer_profile.dart';
import 'printer_transport.dart';
import 'usb_printer_transport.dart';

const _printerConfigPrefKey = 'kitchen_thermal_printer_config';

/// Persists the selected kitchen printer transport/paper-size (Settings →
/// Kitchen Printer) and drives an ESC/POS kitchen-ticket print job end to
/// end: connect the configured transport, build the ticket bytes (see
/// [KitchenTicketEscPosBuilder]), write them, disconnect.
///
/// Modeled directly on `frontend-flutter-pos`'s `ThermalPrinterService` —
/// same connect→build→write→disconnect shape and the same serialized
/// print-job queue (so two tickets arriving close together never interleave
/// bytes on the physical printer) — trimmed to what a kitchen ticket needs:
/// no `BuildContext`/bitmap path (see [KitchenTicketEscPosBuilder]'s doc
/// comment), no batching (kitchen tickets print one at a time as they're
/// created, not in a user-picked batch). `PrinterTransportType.pdfDriver`
/// is deliberately NOT handled here (see `_transportFor`) — it needs a
/// `BuildContext` for the Khmer-safe bitmap pipeline, so it's handled one
/// layer up, in `KitchenTicketPdfService`, the same place the board's
/// manual "Print Ticket" button already uses it.
class KitchenTicketPrinterService {
  KitchenTicketPrinterService({
    this.builder = const KitchenTicketEscPosBuilder(),
  });

  final KitchenTicketEscPosBuilder builder;

  /// Serializes print jobs so two tickets created moments apart never
  /// interleave bytes on the physical printer — same rationale as
  /// `ThermalPrinterService._printQueue`.
  Future<void> _printQueue = Future.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final run = _printQueue.then((_) => action());
    _printQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<PrinterConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_printerConfigPrefKey);
    if (raw == null) return PrinterConfig.defaultConfig;
    try {
      return PrinterConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return PrinterConfig.defaultConfig;
    }
  }

  Future<void> saveConfig(PrinterConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_printerConfigPrefKey, jsonEncode(config.toJson()));
  }

  PrinterTransport _transportFor(PrinterConfig config) {
    switch (config.transportType) {
      case PrinterTransportType.pdfDriver:
        throw StateError(
          'pdfDriver is handled by KitchenTicketPdfService, not '
          'KitchenTicketPrinterService',
        );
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
    }
  }

  /// Connects, prints [ticket] and disconnects. Requests the transport's
  /// runtime permission before ever attempting to connect. Serialized — see
  /// [_printQueue].
  ///
  /// Duplicate-print protection lives one layer up, in
  /// `KitchenTicketsNotifier` (it needs to guard against a replayed
  /// `KITCHEN_TICKET_CREATED` event, which this method has no visibility
  /// into) — this method itself has no idea whether it's being asked to
  /// print the same ticket twice, and always just prints what it's given.
  Future<void> printTicket(
    KitchenTicket ticket,
    PrinterConfig config, {
    img.Image? bitmapImage,
  }) {
    return _serialized(
      () => _printTicket(ticket, config, bitmapImage: bitmapImage),
    );
  }

  Future<void> _printTicket(
    KitchenTicket ticket,
    PrinterConfig config, {
    img.Image? bitmapImage,
  }) async {
    if (!await ensurePrinterPermission(config.transportType)) {
      throw StateError(
        'Printer permission denied for ${config.transportType.name}',
      );
    }
    final transport = _transportFor(config);
    await transport.connect();
    try {
      final bytes = bitmapImage != null
          ? await builder.buildFromBitmap(bitmapImage, config.paperSize)
          : await builder.build(ticket, config.paperSize);
      await transport.write(bytes);
    } finally {
      await transport.disconnect();
    }
  }
}

final kitchenTicketPrinterServiceProvider =
    Provider<KitchenTicketPrinterService>((ref) {
  return KitchenTicketPrinterService();
});
