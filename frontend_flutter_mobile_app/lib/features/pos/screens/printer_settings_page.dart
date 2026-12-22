import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/print_font_scale_control.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../services/printing/bluetooth_printer_transport.dart';
import '../services/printing/printer_permission.dart';
import '../services/printing/printer_profile.dart';
import '../services/printing/sample_receipt.dart';
import '../services/printing/thermal_printer_service.dart';
import '../services/printing/usb_printer_channel.dart';
import '../services/printing/usb_printer_picker.dart';

/// Settings → Printers for a phone: choose Bluetooth (Android only), Wi-Fi or
/// the system print dialog, pick the paper width, save, and print a test.
class PrinterSettingsPage extends ConsumerStatefulWidget {
  const PrinterSettingsPage({super.key});

  @override
  ConsumerState<PrinterSettingsPage> createState() =>
      _PrinterSettingsPageState();
}

class _PrinterSettingsPageState extends ConsumerState<PrinterSettingsPage> {
  PrinterTransportType _type = PrinterTransportType.pdfDriver;
  PrinterPaperSize _paper = PrinterPaperSize.mm80;
  String? _btAddress;
  String? _btName;
  final _host = TextEditingController();
  final _port = TextEditingController(text: '9100');
  int? _usbVendorId;
  int? _usbProductId;
  bool _reverseFeed = false;

  List<BluetoothInfo> _paired = const [];
  bool _loadingPaired = false;
  String? _pairedMessage;
  bool _loaded = false;
  bool _busy = false;

  /// Classic Bluetooth SPP printers are supported on Android only.
  bool get _bluetoothAvailable =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Direct raw TCP sockets are unavailable in Web browsers.
  bool get _networkAvailable => !kIsWeb;

  /// USB-OTG host mode is Android-only.
  bool get _usbAvailable => !kIsWeb && UsbPrinterChannel.isSupported;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config = await ref.read(thermalPrinterServiceProvider).loadConfig();
    if (!mounted) return;
    setState(() {
      final fallbackType = _networkAvailable
          ? PrinterTransportType.network
          : PrinterTransportType.pdfDriver;
      _type =
          config.transportType == PrinterTransportType.bluetooth &&
              !_bluetoothAvailable
          ? fallbackType
          : config.transportType == PrinterTransportType.usb && !_usbAvailable
          ? fallbackType
          : config.transportType == PrinterTransportType.network &&
                !_networkAvailable
          ? PrinterTransportType.pdfDriver
          : config.transportType;
      _paper = config.paperSize;
      _btAddress = config.bluetoothAddress;
      _btName = config.bluetoothName;
      _host.text = config.networkHost ?? '';
      _port.text = '${config.networkPort}';
      _usbVendorId = config.usbVendorId;
      _usbProductId = config.usbProductId;
      _reverseFeed = config.reverseFeedDots > 0;
      _loaded = true;
    });
    if (_type == PrinterTransportType.bluetooth) _refreshPaired();
  }

  PrinterConfig get _config => PrinterConfig(
    transportType: _type,
    paperSize: _paper,
    bluetoothAddress: _btAddress,
    bluetoothName: _btName,
    networkHost: _host.text.trim().isEmpty ? null : _host.text.trim(),
    networkPort: int.tryParse(_port.text.trim()) ?? 9100,
    usbVendorId: _usbVendorId,
    usbProductId: _usbProductId,
    // 96 dots is about 12 mm, the value the desktop app uses.
    reverseFeedDots: _reverseFeed ? 96 : 0,
  );

  Future<void> _refreshPaired() async {
    final l10n = context.l10n;
    setState(() {
      _loadingPaired = true;
      _pairedMessage = null;
    });
    try {
      if (!await ensurePrinterPermission(PrinterTransportType.bluetooth)) {
        if (mounted) {
          setState(() => _pairedMessage = l10n.mobilePrinterPermissionDenied);
        }
        return;
      }
      final devices = await BluetoothPrinterTransport.pairedDevices();
      if (mounted) {
        setState(() {
          _paired = devices;
          if (devices.isEmpty) _pairedMessage = l10n.mobilePrinterNoPaired;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _pairedMessage = e.toString());
    } finally {
      if (mounted) setState(() => _loadingPaired = false);
    }
  }

  /// A TCP connect is enough: any printer with a raw port accepts it.
  Future<void> _testConnection() async {
    if (kIsWeb) return;
    final l10n = context.l10n;
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 9100;
    if (host.isEmpty) return;
    setState(() => _busy = true);
    var ok = false;
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 4),
      );
      socket.destroy();
      ok = true;
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? l10n.mobilePrinterConnectOk : l10n.mobilePrinterConnectFailed,
        ),
        backgroundColor: ok ? null : PosTheme.errorRed,
      ),
    );
  }

  Future<void> _save() async {
    await ref.read(thermalPrinterServiceProvider).saveConfig(_config);
    ref.invalidate(printerConfigProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.mobilePrinterSaved)));
  }

  Future<void> _printTest(SampleContent content) async {
    final l10n = context.l10n;
    final config = _config;
    if (config.transportType == PrinterTransportType.pdfDriver) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.mobilePrinterNeedThermal)));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(thermalPrinterServiceProvider)
          .printReceipt(
            context,
            sampleReceipt(content),
            config,
            scaleOffset: ref.read(printFontScaleOffsetProvider),
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.mobilePrinterTestSent)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.mobilePrinterTestFailed('$e')),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (!_loaded) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.mobilePrinterTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.mobilePrinterTitle)),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              l10n.mobilePrinterType,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            SegmentedButton<PrinterTransportType>(
              showSelectedIcon: false,
              segments: [
                if (_bluetoothAvailable)
                  ButtonSegment(
                    value: PrinterTransportType.bluetooth,
                    icon: const Icon(Icons.bluetooth),
                    label: Text(l10n.mobilePrinterBluetooth),
                  ),
                if (_usbAvailable)
                  const ButtonSegment(
                    value: PrinterTransportType.usb,
                    icon: Icon(Icons.usb),
                    label: Text('USB'),
                  ),
                if (_networkAvailable)
                  ButtonSegment(
                    value: PrinterTransportType.network,
                    icon: const Icon(Icons.wifi),
                    label: Text(l10n.mobilePrinterWifi),
                  ),
                ButtonSegment(
                  value: PrinterTransportType.pdfDriver,
                  icon: const Icon(Icons.print_outlined),
                  label: Text(l10n.mobilePrinterSystem),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (s) {
                setState(() => _type = s.first);
                if (_type == PrinterTransportType.bluetooth &&
                    _paired.isEmpty) {
                  _refreshPaired();
                }
              },
            ),
            if (!_bluetoothAvailable) ...[
              const SizedBox(height: 8),
              Text(
                l10n.mobilePrinterIosNoBluetooth,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            if (_type == PrinterTransportType.bluetooth) ..._bluetooth(l10n),
            if (_type == PrinterTransportType.usb && _usbAvailable)
              UsbPrinterPicker(
                vendorId: _usbVendorId,
                productId: _usbProductId,
                onSelected: (vid, pid) => setState(() {
                  _usbVendorId = vid;
                  _usbProductId = pid;
                }),
              ),
            if (_type == PrinterTransportType.network) ..._wifi(l10n),
            if (_type == PrinterTransportType.pdfDriver)
              Text(l10n.mobilePrinterSystemHint),
            if (_type != PrinterTransportType.pdfDriver) ...[
              const SizedBox(height: 20),
              Text(
                l10n.mobilePrinterPaper,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SegmentedButton<PrinterPaperSize>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: PrinterPaperSize.mm58,
                    label: Text('58 mm'),
                  ),
                  ButtonSegment(
                    value: PrinterPaperSize.mm80,
                    label: Text('80 mm'),
                  ),
                ],
                selected: {_paper},
                onSelectionChanged: (s) => setState(() => _paper = s.first),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.mobilePrinterFontSize,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const PrintFontScaleControl(),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(l10n.mobilePrinterAdvanced),
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _reverseFeed,
                    onChanged: (v) => setState(() => _reverseFeed = v),
                    title: Text(l10n.mobilePrinterReverseFeed),
                    subtitle: Text(l10n.mobilePrinterReverseFeedHint),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: PosTheme.primaryGreen,
              ),
              child: Text(l10n.mobilePrinterSave),
            ),
            const SizedBox(height: 10),
            PopupMenuButton<SampleContent>(
              onSelected: _printTest,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: SampleContent.english,
                  child: Text('English'),
                ),
                PopupMenuItem(value: SampleContent.khmer, child: Text('ខ្មែរ')),
                PopupMenuItem(
                  value: SampleContent.mixed,
                  child: Text('English + ខ្មែរ'),
                ),
              ],
              child: AbsorbPointer(
                child: OutlinedButton.icon(
                  onPressed: () {},
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.receipt_long_outlined),
                  label: Text(l10n.mobilePrinterPrintTest),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _bluetooth(AppLocalizations l10n) => [
    Text(
      l10n.mobilePrinterPairHint,
      style: Theme.of(context).textTheme.bodySmall,
    ),
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _loadingPaired ? null : _refreshPaired,
        icon: const Icon(Icons.refresh, size: 18),
        label: Text(l10n.mobilePrinterRefresh),
      ),
    ),
    if (_loadingPaired)
      const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      )
    else if (_pairedMessage != null && _paired.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(_pairedMessage!),
      )
    else
      for (final d in _paired)
        RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          value: d.macAdress,
          groupValue: _btAddress,
          title: Text(d.name),
          subtitle: Text(d.macAdress),
          onChanged: (v) => setState(() {
            _btAddress = v;
            _btName = d.name;
          }),
        ),
    if (_btAddress != null && !_paired.any((d) => d.macAdress == _btAddress))
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.bluetooth_connected),
        title: Text(_btName ?? _btAddress!),
        subtitle: Text(_btAddress!),
      ),
  ];

  List<Widget> _wifi(AppLocalizations l10n) => [
    TextField(
      controller: _host,
      keyboardType: TextInputType.url,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: l10n.mobilePrinterIp,
        hintText: '192.168.1.50',
        border: const OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _port,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: l10n.mobilePrinterPort,
        border: const OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton(
        onPressed: _testConnection,
        child: Text(l10n.mobileTestConnection),
      ),
    ),
  ];
}
