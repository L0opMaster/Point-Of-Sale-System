import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../../../core/providers/language_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/kitchen_ticket.dart';
import '../services/printing/bluetooth_printer_transport.dart';
import '../services/printing/kitchen_ticket_pdf_service.dart';
import '../services/printing/kitchen_ticket_printer_service.dart';
import '../services/printing/printer_permission.dart';
import '../services/printing/printer_profile.dart';
import '../services/printing/usb_printer_channel.dart';
import '../services/printing/usb_printer_picker.dart';

/// Settings → Kitchen Printer: pick the transport (Bluetooth/USB/Network)
/// and address the kitchen ticket printer, and send a test ticket. Same UX
/// shape as `frontend-flutter-pos`'s printer section in
/// `settings_modules_screen.dart` (dropdown transport picker, paired-device
/// picker for Bluetooth, host/port fields for Network), trimmed to just the
/// kitchen printer's own config (this app has no other printer role, unlike
/// the POS app which also drives customer receipts).
class KitchenPrinterSettingsScreen extends ConsumerStatefulWidget {
  const KitchenPrinterSettingsScreen({super.key});

  @override
  ConsumerState<KitchenPrinterSettingsScreen> createState() =>
      _KitchenPrinterSettingsScreenState();
}

class _KitchenPrinterSettingsScreenState
    extends ConsumerState<KitchenPrinterSettingsScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _testPrinting = false;
  int _btRefreshTick = 0;

  PrinterTransportType _transportType = PrinterTransportType.network;
  PrinterPaperSize _paperSize = PrinterPaperSize.mm80;
  String? _bluetoothAddress;
  final _networkHostCtl = TextEditingController();
  final _networkPortCtl = TextEditingController(text: '9100');
  final _usbVendorCtl = TextEditingController();
  final _usbProductCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _networkHostCtl.dispose();
    _networkPortCtl.dispose();
    _usbVendorCtl.dispose();
    _usbProductCtl.dispose();
    super.dispose();
  }

  bool get _networkAvailable => !kIsWeb;
  bool get _bluetoothAvailable =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _usbAvailable => !kIsWeb && UsbPrinterChannel.isSupported;

  List<PrinterTransportType> get _availableTransports => [
        PrinterTransportType.pdfDriver,
        if (_networkAvailable) PrinterTransportType.network,
        if (_bluetoothAvailable) PrinterTransportType.bluetooth,
        if (_usbAvailable) PrinterTransportType.usb,
      ];

  Future<void> _load() async {
    final config =
        await ref.read(kitchenTicketPrinterServiceProvider).loadConfig();
    if (!mounted) return;
    final available = _availableTransports;
    final resolvedType = available.contains(config.transportType)
        ? config.transportType
        : available.first;
    setState(() {
      _transportType = resolvedType;
      _paperSize = config.paperSize;
      _bluetoothAddress = config.bluetoothAddress;
      _networkHostCtl.text = config.networkHost ?? '';
      _networkPortCtl.text = '${config.networkPort}';
      _usbVendorCtl.text = config.usbVendorId?.toString() ?? '';
      _usbProductCtl.text = config.usbProductId?.toString() ?? '';
      _loading = false;
    });
  }

  PrinterConfig _currentConfig() => PrinterConfig(
        transportType: _transportType,
        paperSize: _paperSize,
        bluetoothAddress: _bluetoothAddress,
        usbVendorId: int.tryParse(_usbVendorCtl.text.trim()),
        usbProductId: int.tryParse(_usbProductCtl.text.trim()),
        networkHost: _networkHostCtl.text.trim().isEmpty
            ? null
            : _networkHostCtl.text.trim(),
        networkPort: int.tryParse(_networkPortCtl.text.trim()) ?? 9100,
      );

  void _toast(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? Colors.red.shade700 : null,
    ));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref
          .read(kitchenTicketPrinterServiceProvider)
          .saveConfig(_currentConfig());
      if (mounted) _toast('Kitchen printer settings saved');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Same rationale as `frontend-flutter-pos`'s `_loadBluetoothDevices` —
  /// requests `BLUETOOTH_CONNECT` first since Android 12+'s
  /// `pairedBluetooths()` never resolves without it.
  Future<List<BluetoothInfo>> _loadBluetoothDevices() async {
    final granted =
        await ensurePrinterPermission(PrinterTransportType.bluetooth);
    if (!granted) return const [];
    try {
      return await BluetoothPrinterTransport.pairedDevices()
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return const [];
    }
  }

  /// Sends a synthetic ticket through
  /// `KitchenTicketPrinterService.printTicket` — the ESC/POS thermal path
  /// this app exposes only here (there's no automatic print on ticket
  /// arrival; the "Print Ticket" button on the display board uses a
  /// separate Khmer-safe PDF path instead, see
  /// `kitchen_ticket_pdf_service.dart`) — so "Test print" is how staff
  /// verify the configured transport + [KitchenTicketEscPosBuilder]
  /// actually work before relying on this printer for anything.
  Future<void> _testPrint() async {
    if (_transportType == PrinterTransportType.bluetooth) {
      final granted = await ensurePrinterPermission(_transportType);
      if (!mounted) return;
      if (!granted) {
        _toast('Printer permission denied', isError: true);
        return;
      }
    }
    setState(() => _testPrinting = true);
    try {
      final sample = KitchenTicket(
        id: 0,
        saleNumber: 'TEST-0001',
        tableNumber: '5',
        orderSource: 'WAITER',
        status: 'WAITING',
        createdAt: DateTime.now().toIso8601String(),
        lines: const [
          KitchenTicketLine(
            productNameEn: 'Test Item',
            productNameKm: null,
            quantity: 2,
            modifierSummary: 'Ice Level: Less Ice',
            note: 'Test print — no action needed',
          ),
        ],
      );
      if (_transportType == PrinterTransportType.pdfDriver) {
        // Same PDF pipeline the board's manual "Print Ticket" button uses
        // (see KitchenTicketPdfService's doc comment) — a test print must
        // exercise the actual Khmer-safe bitmap PDF path, not just show a
        // fake success toast.
        final l10n = AppLocalizations.of(context);
        final language = ref.read(appLanguageProvider);
        final bytes = await const KitchenTicketPdfService().buildPdf(
          context,
          sample,
          language: language,
          l10n: l10n,
          paperSize: _paperSize,
        );
        if (!mounted) return;
        await const KitchenTicketPdfService().printPdf(bytes);
      } else {
        await ref
            .read(kitchenTicketPrinterServiceProvider)
            .printTicket(sample, _currentConfig());
      }
      if (mounted) _toast('Test ticket sent to printer');
    } catch (e) {
      if (mounted) _toast('Test print failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _testPrinting = false);
    }
  }

  Widget _textField(TextEditingController controller, String label,
      {TextInputType? keyboardType}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Kitchen Printer')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<PrinterTransportType>(
            initialValue: _availableTransports.contains(_transportType)
                ? _transportType
                : _availableTransports.first,
            decoration: const InputDecoration(
                labelText: 'Connection type', border: OutlineInputBorder()),
            items: [
              const DropdownMenuItem(
                  value: PrinterTransportType.pdfDriver,
                  child: Text('PDF / Driver printer')),
              if (_networkAvailable)
                const DropdownMenuItem(
                    value: PrinterTransportType.network,
                    child: Text('Network (Wi-Fi/Ethernet)')),
              if (_bluetoothAvailable)
                const DropdownMenuItem(
                    value: PrinterTransportType.bluetooth,
                    child: Text('Bluetooth')),
              if (_usbAvailable)
                const DropdownMenuItem(
                    value: PrinterTransportType.usb, child: Text('USB')),
            ],
            onChanged: (value) =>
                setState(() => _transportType = value ?? _transportType),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<PrinterPaperSize>(
            initialValue: _paperSize,
            decoration: const InputDecoration(
                labelText: 'Paper size', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(
                  value: PrinterPaperSize.mm58, child: Text('58mm')),
              DropdownMenuItem(
                  value: PrinterPaperSize.mm80, child: Text('80mm')),
            ],
            onChanged: (value) => setState(() => _paperSize = value ?? _paperSize),
          ),
          const SizedBox(height: 16),
          if (_transportType == PrinterTransportType.bluetooth)
            FutureBuilder<List<BluetoothInfo>>(
              key: ValueKey(_btRefreshTick),
              future: _loadBluetoothDevices(),
              builder: (context, snapshot) {
                final devices = snapshot.data ?? const [];
                final loading =
                    snapshot.connectionState == ConnectionState.waiting;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: devices
                                  .any((d) => d.macAdress == _bluetoothAddress)
                              ? _bluetoothAddress
                              : null,
                          decoration: InputDecoration(
                            labelText: 'Printer device',
                            border: const OutlineInputBorder(),
                            helperText: !loading && devices.isEmpty
                                ? 'No paired printer found — pair it in OS Bluetooth settings, then refresh.'
                                : null,
                          ),
                          items: devices
                              .map((d) => DropdownMenuItem(
                                    value: d.macAdress,
                                    child: Text('${d.name} (${d.macAdress})'),
                                  ))
                              .toList(),
                          onChanged: (value) =>
                              setState(() => _bluetoothAddress = value),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Refresh paired devices',
                        onPressed: () => setState(() => _btRefreshTick++),
                      ),
                    ],
                  ),
                );
              },
            ),
          if (_transportType == PrinterTransportType.usb &&
              UsbPrinterChannel.isSupported)
            UsbPrinterPicker(
              vendorId: int.tryParse(_usbVendorCtl.text.trim()),
              productId: int.tryParse(_usbProductCtl.text.trim()),
              onSelected: (vid, pid) => setState(() {
                _usbVendorCtl.text = '$vid';
                _usbProductCtl.text = '$pid';
              }),
            ),
          if (_transportType == PrinterTransportType.usb &&
              !UsbPrinterChannel.isSupported) ...[
            _textField(_usbVendorCtl, 'Vendor ID',
                keyboardType: TextInputType.number),
            _textField(_usbProductCtl, 'Product ID',
                keyboardType: TextInputType.number),
          ],
          if (_transportType == PrinterTransportType.network) ...[
            _textField(_networkHostCtl, 'Printer IP address'),
            _textField(_networkPortCtl, 'Port',
                keyboardType: TextInputType.number),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: _testPrinting ? null : _testPrint,
                icon: _testPrinting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.print, size: 18),
                label: const Text('Test print'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
