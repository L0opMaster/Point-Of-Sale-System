import 'dart:async';

import 'package:flutter/material.dart';

import 'usb_printer_channel.dart';

/// Android USB-OTG printer picker for Settings → Printers: lists the printers
/// the OS currently sees, re-scans on plug/unplug, and has a "Check
/// connection" button that triggers Android's USB permission prompt up front
/// and reports the outcome in plain words.
///
/// Stateless about the saved config — the parent owns [vendorId]/[productId]
/// and is told via [onSelected] when the user picks a device. Only build this
/// when [UsbPrinterChannel.isSupported].
class UsbPrinterPicker extends StatefulWidget {
  const UsbPrinterPicker({
    super.key,
    required this.vendorId,
    required this.productId,
    required this.onSelected,
  });

  final int? vendorId;
  final int? productId;
  final void Function(int vendorId, int productId) onSelected;

  @override
  State<UsbPrinterPicker> createState() => _UsbPrinterPickerState();
}

class _UsbPrinterPickerState extends State<UsbPrinterPicker> {
  int _tick = 0;
  StreamSubscription<UsbPrinterEvent>? _sub;
  String? _status;
  bool _statusIsError = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _sub = UsbPrinterChannel.events().listen((e) {
      if (!mounted) return;
      setState(() {
        _tick++;
        _status = e.attached
            ? 'USB printer plugged in: ${e.device.name} (${e.device.idLabel})'
            : 'USB printer unplugged: ${e.device.name}';
        _statusIsError = !e.attached;
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<List<UsbPrinterDevice>> _load() async {
    try {
      return await UsbPrinterChannel.list();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _status =
          'Connecting… approve the Android USB permission prompt if shown.';
      _statusIsError = false;
    });
    try {
      await UsbPrinterChannel.connect(
        vendorId: widget.vendorId,
        productId: widget.productId,
      );
      await UsbPrinterChannel.disconnect();
      if (!mounted) return;
      setState(() {
        _status = 'USB printer connected — permission granted.';
        _statusIsError = false;
        _tick++;
      });
    } on UsbPrinterException catch (e) {
      if (!mounted) return;
      setState(() {
        _status = e.code == 'PERMISSION_DENIED'
            ? 'USB permission denied. Tap "Check connection" and choose OK.'
            : e.message;
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<List<UsbPrinterDevice>>(
      key: ValueKey(_tick),
      future: _load(),
      builder: (context, snapshot) {
        final devices = snapshot.data ?? const <UsbPrinterDevice>[];
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final vid = widget.vendorId;
        final pid = widget.productId;
        final selected = devices
            .where((d) => d.vendorId == vid && d.productId == pid)
            .firstOrNull;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: selected?.idLabel,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'USB printer (OTG)',
                        helperText: !loading && devices.isEmpty
                            ? 'No USB printer detected — connect it with an OTG cable, then tap refresh.'
                            : (vid != null && selected == null
                                ? 'Saved printer $vid:$pid is not connected.'
                                : null),
                        helperMaxLines: 2,
                      ),
                      items: devices
                          .map((d) => DropdownMenuItem(
                                value: d.idLabel,
                                child: Text(
                                  '${d.name} (${d.idLabel})'
                                  '${d.hasPermission ? '' : ' • needs permission'}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (value) {
                        final d = devices
                            .where((e) => e.idLabel == value)
                            .firstOrNull;
                        if (d == null) return;
                        setState(() => _status = null);
                        widget.onSelected(d.vendorId, d.productId);
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Refresh USB devices',
                    onPressed: () => setState(() => _tick++),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: _checking || devices.isEmpty ? null : _check,
                    icon: _checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.usb, size: 18),
                    label: const Text('Check connection'),
                  ),
                  if (_status != null)
                    Text(
                      _status!,
                      style: TextStyle(
                        color: _statusIsError ? scheme.error : scheme.primary,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
