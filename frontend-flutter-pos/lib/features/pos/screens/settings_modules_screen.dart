import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/main_color_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/my_stores_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/printing/windows_receipt_fit.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/customers_access.dart';
import '../../../core/utils/lan_address.dart';
import '../../../core/utils/register_access.dart';
import '../../../core/utils/settings_access.dart';
import '../../../core/widgets/form_section_skeleton.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'print_test_screen.dart';
import '../providers/product_provider.dart';
import '../services/print_service.dart';
import '../services/printing/bluetooth_printer_transport.dart';
import '../services/printing/cash_drawer_service.dart';
import '../services/printing/web_serial_drawer.dart';
import '../services/printing/printer_permission.dart';
import '../services/printing/printer_platform_support.dart';
import '../services/printing/printer_profile.dart';
import '../services/printing/receipt_bitmap_renderer.dart';
import '../services/printing/receipt_view_model.dart';
import '../services/printing/thermal_printer_service.dart';
import '../services/printing/usb_printer_channel.dart';
import '../services/printing/usb_printer_picker.dart';
import '../services/settings_service.dart';
import '../widgets/change_password_dialog.dart';
import '../widgets/change_username_dialog.dart';
import 'audit_log_screen.dart';
import '../widgets/currency_edit_dialog.dart';
import 'drawer_shell.dart';

/// Accessibility label for a main-color swatch — kMainColorOptions is a
/// fixed, ordered palette (see main_color_provider.dart), so matching by
/// index here is safe and doesn't need per-color hex-based lookup logic.
String _mainColorName(AppLocalizations l10n, Color color) {
  final index = kMainColorOptions.indexOf(color);
  switch (index) {
    case 0:
      return l10n.settingsMainColorGreen;
    case 1:
      return l10n.settingsMainColorBlue;
    case 2:
      return l10n.settingsMainColorPurple;
    case 3:
      return l10n.settingsMainColorOrange;
    case 4:
      return l10n.settingsMainColorRed;
    case 5:
      return l10n.settingsMainColorTeal;
    default:
      return l10n.settingsMainColor;
  }
}

class SettingsModulesScreen extends ConsumerStatefulWidget {
  const SettingsModulesScreen({super.key, this.deviceOnly = false});

  /// True for "My account & device": only the person's own account, language/appearance and this device's printer; nothing of
  /// the store's settings is loaded or shown (they need a category view on the Settings menu).
  final bool deviceOnly;

  @override
  ConsumerState<SettingsModulesScreen> createState() =>
      _SettingsModulesScreenState();
}

class _SettingsModulesScreenState extends ConsumerState<SettingsModulesScreen> {
  // ── Store-level view (a branch manager / any non-king) ──
  // They never touch the company-wide settings: everything here is read and saved through `/api/settings/stores/{activeStoreId}`.
  late final TextEditingController _taxIdLineCtl = TextEditingController();
  String _storeName = '';

  /// A king (owner, system administrator, or anyone with every store) manages the company-wide settings; everyone else is a "general".
  bool get _isKing => ref.read(hasGlobalStoreAccessProvider);

  /// The store a general works in: the store the app is on (device register, or the one they picked), else their only store. A branch
  /// manager on a device with no register of its own has nothing "picked" - the picker is only for people with several stores - so
  /// without the last step a one-store manager was told "no store is assigned" although they belong to one.
  int? get _storeId {
    final current = ref.read(activeStoreIdProvider) ?? StoreScopedReads.currentStoreId;
    if (current != null) return current;
    final mine = ref.read(myStoresProvider).valueOrNull;
    return mine != null && mine.length == 1 ? mine.single.id : null;
  }

  /// The category page currently shown on narrow screens (null = the list).
  _SettingsCategory? _openCategory;

  /// Opens a drill-down page (POS Settings, Stores & Registers, ...). Inside
  /// the drawer shell it is stacked on top of Settings with a back arrow that
  /// returns here (the open category is kept); elsewhere it is a plain push.
  void _openSubPage(String route) {
    final shell = DrawerShellScope.maybeOf(context);
    if (shell != null) {
      shell.open(route);
    } else {
      Navigator.of(context).pushNamed(route);
    }
  }

  /// Opens/closes a category. On narrow screens the shell's app-bar arrow is
  /// pointed at "back to the category list" while one is open — the shell draws
  /// its own menu/back button over this screen's app bar, hiding [BackButton].
  void _setCategory(_SettingsCategory? category) {
    setState(() => _openCategory = category);
    final narrow = MediaQuery.sizeOf(context).width < _wideBreakpoint;
    DrawerShellScope.maybeOf(context)?.setPageBack(
      category != null && narrow ? () => _setCategory(null) : null,
    );
  }

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _paymentMethods = const [];
  List<Map<String, dynamic>> _currencies = const [];

  bool _savingGeneral = false;
  bool _savingCompany = false;
  bool _savingTax = false;
  bool _savingPrinters = false;

  late final TextEditingController _languageCtl;
  String? _selectedCurrencyCode;
  late final TextEditingController _receiptFooterCtl;
  late final TextEditingController _businessNameCtl;
  late final TextEditingController _addressCtl;
  late final TextEditingController _logoUrlCtl;
  bool _uploadingLogo = false;
  late final TextEditingController _phoneCtl;
  late final TextEditingController _websiteCtl;
  late final TextEditingController _menuBaseUrlCtl;
  late final TextEditingController _printerFooterCtl;

  bool _requireShiftForSales = false;
  bool _showKhqr = false;

  /// False when the user may not read the general settings: the company profile then must not send the (never loaded) receipt footer.
  bool _generalLoaded = true;

  /// The two Tax Mode switches (`itemTaxModeEnabled`/`globalTaxModeEnabled` on
  /// `/api/settings/tax`) — mutually exclusive (never both true), but both can
  /// be false (no tax at all).
  bool _itemTaxModeEnabled = true;
  bool _globalTaxModeEnabled = false;
  late final TextEditingController _globalTaxRateCtl;

  // ── Direct thermal printer config (device-local, separate from the
  // backend-persisted `printers` settings above — see PrinterConfig) ──
  PrinterTransportType _transportType = PrinterTransportType.pdfDriver;
  PrinterPaperSize _paperSize = PrinterPaperSize.mm80;
  late final TextEditingController _marginLeftCtl;
  late final TextEditingController _marginRightCtl;
  String? _bluetoothAddress;
  String? _windowsPrinterName;

  // Bumped to re-run [_loadBluetoothDevices] (e.g. after the user pairs a
  // thermal printer in OS Bluetooth settings and taps refresh) — the
  // `print_bluetooth_thermal` plugin only lists *paired* devices (no live
  // scan API), so a manual refresh is the way to pick up a newly-paired
  // printer without leaving this screen.
  int _btRefreshTick = 0;
  late final TextEditingController _networkHostCtl;
  late final TextEditingController _networkPortCtl;
  late final TextEditingController _usbVendorCtl;
  late final TextEditingController _usbProductCtl;
  bool _savingThermalConfig = false;
  bool _testPrinting = false;
  bool _testingCashDrawer = false;

  // ── Pairing server address override (device-local, separate from
  // everything above — see lan_address.dart's PairingServerOverride) ──
  late final TextEditingController _pairingServerCtl;
  bool _savingPairingServer = false;

  // ── Display exchange rate (device-local, SharedPreferences-only — see
  // khr_usd_exchange_rate_provider.dart. Never sent to the backend, never
  // attached to a Sale; purely feeds the informational "Exchange rate"
  // block on a KHR receipt/bill.) ──
  late final TextEditingController _khrUsdRateCtl;
  bool _savingKhrUsdRate = false;
  bool _khrUsdRateSeeded = false;

  @override
  void initState() {
    super.initState();
    _languageCtl = TextEditingController();
    _receiptFooterCtl = TextEditingController();
    _businessNameCtl = TextEditingController();
    _addressCtl = TextEditingController();
    _logoUrlCtl = TextEditingController();
    _phoneCtl = TextEditingController();
    _websiteCtl = TextEditingController();
    _menuBaseUrlCtl = TextEditingController();
    _printerFooterCtl = TextEditingController();
    _globalTaxRateCtl = TextEditingController(text: '0');
    _marginLeftCtl = TextEditingController(text: '4.0');
    _marginRightCtl = TextEditingController(text: '4.0');
    _networkHostCtl = TextEditingController();
    _networkPortCtl = TextEditingController(text: '9100');
    _usbVendorCtl = TextEditingController();
    _usbProductCtl = TextEditingController();
    _pairingServerCtl = TextEditingController();
    _khrUsdRateCtl = TextEditingController();
    if (widget.deviceOnly) {
      _loading = false;
      Future.microtask(_loadThermalConfig);
      return;
    }
    Future.microtask(_load);
    Future.microtask(_loadThermalConfig);
    Future.microtask(_loadPairingServer);
  }

  @override
  void dispose() {
    _languageCtl.dispose();
    _receiptFooterCtl.dispose();
    _businessNameCtl.dispose();
    _addressCtl.dispose();
    _logoUrlCtl.dispose();
    _phoneCtl.dispose();
    _websiteCtl.dispose();
    _menuBaseUrlCtl.dispose();
    _printerFooterCtl.dispose();
    _globalTaxRateCtl.dispose();
    _marginLeftCtl.dispose();
    _marginRightCtl.dispose();
    _networkHostCtl.dispose();
    _networkPortCtl.dispose();
    _usbVendorCtl.dispose();
    _usbProductCtl.dispose();
    _taxIdLineCtl.dispose();
    _pairingServerCtl.dispose();
    _khrUsdRateCtl.dispose();
    super.dispose();
  }

  Future<void> _loadThermalConfig() async {
    final config = await ref.read(thermalPrinterServiceProvider).loadConfig();
    if (!mounted) return;
    setState(() {
      _transportType = config.transportType;
      _paperSize = config.paperSize;
      _marginLeftCtl.text = _fmtMargin(config.marginLeft);
      _marginRightCtl.text = _fmtMargin(config.marginRight);
      _bluetoothAddress = config.bluetoothAddress;
      _windowsPrinterName = config.windowsPrinterName;
      _networkHostCtl.text = config.networkHost ?? '';
      _networkPortCtl.text = '${config.networkPort}';
      _usbVendorCtl.text = config.usbVendorId?.toString() ?? '';
      _usbProductCtl.text = config.usbProductId?.toString() ?? '';
    });
  }

  String _fmtMargin(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  double _parseMargin(String text) {
    final v = double.tryParse(text.trim());
    return (v == null || v < 0 || v > 20) ? 4.0 : v;
  }

  Future<void> _saveThermalConfig() async {
    final l10n = context.l10n;
    setState(() => _savingThermalConfig = true);
    try {
      final config = PrinterConfig(
        transportType: _transportType,
        paperSize: _paperSize,
        marginLeft: _parseMargin(_marginLeftCtl.text),
        marginRight: _parseMargin(_marginRightCtl.text),
        bluetoothAddress: _bluetoothAddress,
        usbVendorId: int.tryParse(_usbVendorCtl.text.trim()),
        usbProductId: int.tryParse(_usbProductCtl.text.trim()),
        networkHost: _networkHostCtl.text.trim().isEmpty
            ? null
            : _networkHostCtl.text.trim(),
        networkPort: int.tryParse(_networkPortCtl.text.trim()) ?? 9100,
        windowsPrinterName: _windowsPrinterName,
      );
      await ref.read(thermalPrinterServiceProvider).saveConfig(config);
      _toast(l10n.settingsPrinters);
    } finally {
      if (mounted) setState(() => _savingThermalConfig = false);
    }
  }

  Future<void> _loadPairingServer() async {
    final saved = await PairingServerOverride.load();
    if (!mounted) return;
    setState(() => _pairingServerCtl.text = saved ?? '');
  }

  Future<void> _savePairingServer() async {
    final l10n = context.l10n;
    setState(() => _savingPairingServer = true);
    try {
      await PairingServerOverride.save(_pairingServerCtl.text);
      if (mounted) _toast(l10n.settingsSavePairing);
    } finally {
      if (mounted) setState(() => _savingPairingServer = false);
    }
  }

  static String _fmtKhrUsdRate(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _saveKhrUsdRate() async {
    final l10n = context.l10n;
    final text = _khrUsdRateCtl.text.trim();
    final rate = text.isEmpty ? null : double.tryParse(text);
    if (text.isNotEmpty && (rate == null || rate <= 0)) {
      _toast(l10n.errorValidation, isError: true);
      return;
    }
    setState(() => _savingKhrUsdRate = true);
    try {
      await ref.read(khrUsdExchangeRateProvider.notifier).setRate(rate);
      if (mounted) _toast(l10n.commonSave);
    } finally {
      if (mounted) setState(() => _savingKhrUsdRate = false);
    }
  }

  /// Loads the device's paired Bluetooth printers for the Settings dropdown.
  /// Requests the `BLUETOOTH_CONNECT` runtime permission first — on Android
  /// 12+, `print_bluetooth_thermal`'s `pairedBluetooths()` never resolves at
  /// all without it (the plugin's Android implementation returns from
  /// `onMethodCall` without ever calling `result.success(...)`), which would
  /// otherwise leave this dropdown stuck empty with no explanation.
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

  Future<void> _testPrint() async {
    final l10n = context.l10n;
    final language = ref.read(appLanguageProvider);
    if (!isPrinterTransportSupported(_transportType)) {
      try {
        ensurePrinterTransportSupported(_transportType);
      } on PrinterUnsupportedException catch (e) {
        _toast(
            e.transport == PrinterTransportType.bluetooth ? l10n.printerBluetoothUnsupportedWindows : e.message,
            isError: true);
      }
      return;
    }
    if (_transportType == PrinterTransportType.bluetooth) {
      final granted = await ensurePrinterPermission(_transportType);
      if (!mounted) return;
      if (!granted) {
        _toast(l10n.printerPrintFailed, isError: true);
        return;
      }
    }
    setState(() => _testPrinting = true);
    try {
      final config = PrinterConfig(
        transportType: _transportType,
        paperSize: _paperSize,
        marginLeft: _parseMargin(_marginLeftCtl.text),
        marginRight: _parseMargin(_marginRightCtl.text),
        bluetoothAddress: _bluetoothAddress,
        usbVendorId: int.tryParse(_usbVendorCtl.text.trim()),
        usbProductId: int.tryParse(_usbProductCtl.text.trim()),
        networkHost: _networkHostCtl.text.trim().isEmpty
            ? null
            : _networkHostCtl.text.trim(),
        networkPort: int.tryParse(_networkPortCtl.text.trim()) ?? 9100,
        windowsPrinterName: _windowsPrinterName,
      );
      final sample = _sampleReceipt(language, l10n);
      if (config.transportType == PrinterTransportType.pdfDriver) {
        // Same PrintService.buildReceiptPdf every real receipt renders
        // through — a test print must exercise the actual PDF pipeline
        // (Khmer font, layout, ...), not just show a fake success toast.
        // Goes via printReceiptOnWindows so the test print is laid out for
        // the page the driver really prints on (see windows_receipt_fit.dart)
        // and therefore reproduces — and verifies — the width a real receipt
        // gets, instead of clipping the right-hand column.
        final windowsResult = await printReceiptOnWindows(
          name: 'receipt_test',
          headPrintableWidthPoints:
              printableReceiptWidthForPaper(config.paperSize.printableWidthMm),
          buildBytes: (pageFormat) => ref
              .read(printServiceProvider)
              .buildReceiptPdf(sample, config.paperSize,
                  context: context,
                  marginLeft: pageFormat.marginLeft / PdfPageFormat.mm,
                  marginRight: pageFormat.marginRight / PdfPageFormat.mm,
                  forWindowsDriver: true),
        );
        if (windowsResult == null) {
          final pdfBytes = await ref
              .read(printServiceProvider)
              .buildReceiptPdf(sample, config.paperSize, context: context);
          await Printing.layoutPdf(
            onLayout: (format) async => pdfBytes,
            name: 'receipt_test',
          );
        }
      } else {
        if (!mounted) return;
        await ref
            .read(thermalPrinterServiceProvider)
            .printReceipt(context, sample, config);
      }
      if (mounted) _toast(l10n.printerPrintSuccess);
    } catch (e) {
      if (mounted) {
        final message = e is ApiException
            ? e.message
            : e is PrinterUnsupportedException
                ? e.message
                : e is ReceiptRenderException
                ? e.message
                : l10n.printerPrintFailed;
        _toast(message, isError: true);
      }
    } finally {
      if (mounted) setState(() => _testPrinting = false);
    }
  }

  ReceiptViewModel _sampleReceipt(AppLanguage language, AppLocalizations l10n) {
    return ReceiptViewModel(
      language: language,
      businessName: l10n.appName,
      invoiceNumber: 'TEST-0001',
      date: '01/01/2026',
      time: '12:00:00',
      lines: [
        ReceiptLineViewModel(
          name: language.isKhmer ? 'ទំនិញសាកល្បង' : 'Test Item',
          qty: 1,
          unitPrice: 1.00,
          lineTotal: 1.00,
        ),
      ],
      subtotal: 1.00,
      total: 1.00,
      paidAmount: 1.00,
      currencyCode: 'KHR',
      footer: l10n.receiptThankYou,
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final service = ref.read(settingsServiceProvider);
    if (!_isKing) {
      await _loadStore(service);
      return;
    }
    try {
      // Each category is read only with its own view permission : a read the server would refuse with 403 must not
      // turn the whole screen into an error. The currencies list is open to every signed-in user.
      final user = ref.read(currentUserProvider);
      _generalLoaded = SettingsAccess.canViewGeneral(user);
      final general = _generalLoaded ? await service.getGeneral() : const <String, dynamic>{};
      final company = SettingsAccess.canViewCompany(user) ? await service.getCompanyProfile() : const <String, dynamic>{};
      final tax = SettingsAccess.canViewTax(user) ? await service.getTax() : const <String, dynamic>{};
      final printers = SettingsAccess.canViewPrinters(user) ? await service.getPrinters() : const <String, dynamic>{};
      final paymentMethods = SettingsAccess.canViewPaymentMethods(user)
          ? await service.getPaymentMethods()
          : const <Map<String, dynamic>>[];
      final currencies = await service.getCurrencies();

      _languageCtl.text = '${general['defaultLanguage'] ?? ''}';
      _selectedCurrencyCode = (general['currency'] as String?)?.toUpperCase();
      _receiptFooterCtl.text = '${general['receiptFooter'] ?? ''}';
      _businessNameCtl.text = '${company['businessName'] ?? ''}';
      _addressCtl.text = '${company['address'] ?? ''}';
      _logoUrlCtl.text = '${company['logoUrl'] ?? ''}';
      _phoneCtl.text = '${company['phone'] ?? ''}';
      _websiteCtl.text = '${company['website'] ?? ''}';
      _menuBaseUrlCtl.text = '${company['menuBaseUrl'] ?? ''}';
      _printerFooterCtl.text = '${printers['invoiceFooter'] ?? ''}';
      _requireShiftForSales = general['requireShiftForSales'] as bool? ?? false;
      _showKhqr = general['showKhqr'] as bool? ?? false;
      // itemTaxModeEnabled/globalTaxModeEnabled are the current fields; an
      // older backend only ever sends the legacy taxEnabled/showTax alias,
      // which meant "per-item, on" — map that the same way the backend does.
      final legacyOn =
          tax['taxEnabled'] as bool? ?? tax['showTax'] as bool? ?? true;
      _itemTaxModeEnabled = tax['itemTaxModeEnabled'] as bool? ?? legacyOn;
      _globalTaxModeEnabled = tax['globalTaxModeEnabled'] as bool? ?? false;
      final globalRate = (tax['taxRate'] as num?)?.toDouble() ?? 0;
      _globalTaxRateCtl.text = (globalRate * 100).toStringAsFixed(2);
      _paymentMethods = List<Map<String, dynamic>>.from(paymentMethods);
      _currencies = List<Map<String, dynamic>>.from(currencies);
      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : e.toString();
      });
    }
  }

  /// A general's load: only their store's own settings. None of the company-wide endpoints is called.
  Future<void> _loadStore(SettingsService service) async {
    if (!SettingsAccess.canViewStore(ref.read(currentUserProvider))) {
      // no store values to read (the store endpoints need SETTINGS_STORE_VIEW): the categories that remain are links and device settings
      if (mounted) setState(() => _loading = false);
      return;
    }
    // their stores may still be loading: the only-store fallback needs them
    try {
      await ref.read(myStoresProvider.future);
    } catch (_) {
      // no list: whatever store the app already knows is used
    }
    if (!mounted) return;
    final id = _storeId;
    if (id == null) {
      setState(() {
        _loading = false;
        _error = context.l10n.settingsNoStoreForSettings;
      });
      return;
    }
    try {
      final store = await service.getStoreSettings(id);
      final fields = ((store['fields'] as Map?) ?? const {}).cast<String, dynamic>();
      // the store's own value ('' while it still inherits the company's)
      String text(String key) {
        final f = (fields[key] as Map?)?.cast<String, dynamic>() ?? const {};
        final own = f['value'];
        return own == null ? '' : '$own';
      }

      _storeName = '${store['storeName'] ?? ''}';
      _businessNameCtl.text = text('displayName');
      _addressCtl.text = text('address');
      _phoneCtl.text = text('phone');
      _taxIdLineCtl.text = text('taxIdLine');
      _printerFooterCtl.text = text('receiptFooter');
      final shift = (fields['requireShiftForSales'] as Map?)?['effective'];
      _requireShiftForSales = shift is bool ? shift : true;
      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : e.toString();
      });
    }
  }

  /// A general's save: [values] go to THEIR store only (`PUT /api/settings/stores/{activeStoreId}`).
  Future<void> _saveStoreValues(Map<String, dynamic> values, void Function(bool) saving) async {
    final l10n = context.l10n;
    final id = _storeId;
    if (id == null) {
      _toast(l10n.settingsNoStoreForSettings, isError: true);
      return;
    }
    setState(() => saving(true));
    try {
      await ref.read(settingsServiceProvider).updateStoreSettings(id, values);
      _toast(l10n.storeSettingsSaved);
    } catch (e) {
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    } finally {
      if (mounted) setState(() => saving(false));
    }
  }

  Future<void> _saveStoreShift() => _saveStoreValues({'requireShiftForSales': _requireShiftForSales}, (v) => _savingGeneral = v);

  Future<void> _saveStoreProfile() => _saveStoreValues({
        'displayName': _businessNameCtl.text.trim(),
        'address': _addressCtl.text.trim(),
        'phone': _phoneCtl.text.trim(),
        'taxIdLine': _taxIdLineCtl.text.trim(),
      }, (v) => _savingCompany = v);

  Future<void> _saveStoreFooter() => _saveStoreValues({'receiptFooter': _printerFooterCtl.text.trim()}, (v) => _savingPrinters = v);

  Future<void> _saveGeneral() async {
    final l10n = context.l10n;
    if (_selectedCurrencyCode == null || _selectedCurrencyCode!.isEmpty) {
      _toast(l10n.errorValidation, isError: true);
      return;
    }
    final service = ref.read(settingsServiceProvider);
    setState(() => _savingGeneral = true);
    try {
      await service.updateGeneral({
        'defaultLanguage': _languageCtl.text.trim(),
        'currency': _selectedCurrencyCode,
        'receiptFooter': _receiptFooterCtl.text.trim(),
        'showKhqr': _showKhqr,
        'requireShiftForSales': _requireShiftForSales,
      });
      ref.invalidate(currencyCodeProvider);
      _toast(l10n.settingsSaveGeneral);
    } catch (e) {
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    } finally {
      if (mounted) setState(() => _savingGeneral = false);
    }
  }

  /// Same flow as a product's image: pick from the gallery, upload to
  /// `POST /api/media/upload`, keep the returned URL in [_logoUrlCtl]. It is
  /// saved with the rest of the company profile.
  Future<void> _uploadLogoFromDevice() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null || !mounted) return;
    setState(() => _uploadingLogo = true);
    try {
      final result = await ref.read(apiServiceProvider).uploadFile(
            '/api/media/upload',
            bytes: await picked.readAsBytes(),
            filename: picked.name,
          );
      final url = result['url'] as String?;
      if (url != null && url.isNotEmpty && mounted) {
        setState(() => _logoUrlCtl.text = url);
      }
    } catch (e) {
      if (mounted) {
        _toast('${context.l10n.itemManagementImageUploadFailed}: $e',
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  Future<void> _saveCompany() async {
    final l10n = context.l10n;
    if (_businessNameCtl.text.trim().isEmpty) {
      _toast(l10n.formPleaseEnterValue, isError: true);
      return;
    }
    final service = ref.read(settingsServiceProvider);
    setState(() => _savingCompany = true);
    try {
      await service.updateCompanyProfile({
        'businessName': _businessNameCtl.text.trim(),
        'logoUrl': _logoUrlCtl.text.trim(),
        'address': _addressCtl.text.trim(),
        'phone': _phoneCtl.text.trim(),
        'website': _websiteCtl.text.trim(),
        if (_generalLoaded) 'receiptFooter': _receiptFooterCtl.text.trim(),
        'menuBaseUrl': _menuBaseUrlCtl.text.trim(),
      });
      // Only reached on a successful save — every screen watching
      // companyProfileProvider (POS AppBar, POS drawer) picks up the new
      // name immediately, no reload. A failed save never reaches this
      // line, so stale/invalid data is never pushed to shared state.
      ref.invalidate(companyProfileProvider);
      _toast(l10n.settingsCompanyProfile);
    } catch (e) {
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    } finally {
      if (mounted) setState(() => _savingCompany = false);
    }
  }

  /// Saves the shop's Tax Mode: Item Tax (each product's own Taxable switch
  /// and rate — set on the product, see item_management_screen.dart) or
  /// Global Tax (one flat rate below, for every product). The two are
  /// mutually exclusive — [_setItemTaxMode]/[_setGlobalTaxMode] already keep
  /// them that way locally; both can be off (no tax at all). Only affects
  /// sales made from now on, never completed ones.
  Future<void> _saveTax() async {
    final l10n = context.l10n;
    final percent = double.tryParse(_globalTaxRateCtl.text.trim());
    if (_globalTaxModeEnabled &&
        (percent == null || percent < 0 || percent > 100)) {
      _toast(l10n.formInvalidValue, isError: true);
      return;
    }
    final service = ref.read(settingsServiceProvider);
    setState(() => _savingTax = true);
    try {
      await service.updateTax({
        'itemTaxModeEnabled': _itemTaxModeEnabled,
        'globalTaxModeEnabled': _globalTaxModeEnabled,
        if (percent != null) 'taxRate': percent / 100,
      });
      // Every product's effective rate depends on the mode, so reload the
      // catalog now rather than waiting for the backend's refresh signal.
      unawaited(ref.read(productsProvider.notifier).refresh());
      _toast(l10n.settingsTax);
    } catch (e) {
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    } finally {
      if (mounted) setState(() => _savingTax = false);
    }
  }

  Future<void> _savePrinters() async {
    final l10n = context.l10n;
    final service = ref.read(settingsServiceProvider);
    setState(() => _savingPrinters = true);
    try {
      await service.updatePrinters({
        'invoiceFooter': _printerFooterCtl.text.trim(),
      });
      _toast(l10n.settingsPrinters);
    } catch (e) {
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    } finally {
      if (mounted) setState(() => _savingPrinters = false);
    }
  }

  Future<void> _togglePaymentMethod(int index, bool active) async {
    final l10n = context.l10n;
    final method = _paymentMethods[index];
    final id = method['id'];
    setState(() {
      _paymentMethods = List<Map<String, dynamic>>.from(_paymentMethods);
      _paymentMethods[index] = {...method, 'active': active};
    });
    try {
      final service = ref.read(settingsServiceProvider);
      await service.updatePaymentMethodStatus(id, active);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _paymentMethods = List<Map<String, dynamic>>.from(_paymentMethods);
        _paymentMethods[index] = method;
      });
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    }
  }

  Future<void> _toggleCurrency(int index, bool active) async {
    final l10n = context.l10n;
    final currency = _currencies[index];
    final id = currency['id'];
    setState(() {
      _currencies = List<Map<String, dynamic>>.from(_currencies);
      _currencies[index] = {...currency, 'active': active};
    });
    try {
      final service = ref.read(settingsServiceProvider);
      await service.updateCurrencyStatus(id, active);
      // Checkout's currency-tender buttons (and anywhere else that reads
      // the active currency list, e.g. dining-session bill payment) cache
      // this via tenderCurrenciesProvider — without invalidating it here,
      // toggling a currency active/inactive silently does nothing anywhere
      // else in the app until the whole app restarts. Same invalidation
      // the exchange-rate edit dialog already does below.
      ref.invalidate(tenderCurrenciesProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _currencies = List<Map<String, dynamic>>.from(_currencies);
        _currencies[index] = currency;
      });
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    }
  }

  /// Opens a dialog to edit a currency's exchange rate (units of that
  /// currency per 1 USD — e.g. 4000 for KHR), name, and symbol (the rate is
  /// read-only without SETTINGS_CURRENCIES_RATE_MANAGE). There is
  /// no other UI for this — the currencies list otherwise only exposes an
  /// active/inactive toggle, even though the backend has supported editing
  /// these fields since `PUT /api/settings/currencies/{id}` was added.
  Future<void> _editCurrency(int index) async {
    final l10n = context.l10n;
    final currency = _currencies[index];
    final edit = await showDialog<CurrencyEdit>(
      context: context,
      builder: (ctx) => CurrencyEditDialog(
        currency: currency,
        canEditRate: SettingsAccess.canChangeExchangeRate(ref.read(currentUserProvider)),
      ),
    );
    if (edit == null || !mounted) return;

    final rate = double.tryParse(edit.rateText);
    if (rate == null || rate <= 0) {
      _toast(l10n.errorValidation, isError: true);
      return;
    }

    final id = currency['id'];
    final updated = {
      ...currency,
      'name': edit.name,
      'symbol': edit.symbol,
      'exchangeRate': rate,
    };
    setState(() {
      _currencies = List<Map<String, dynamic>>.from(_currencies);
      _currencies[index] = updated;
    });
    try {
      final service = ref.read(settingsServiceProvider);
      await service.updateCurrency(id, {
        'code': currency['code'],
        'name': updated['name'],
        'symbol': updated['symbol'],
        'exchangeRate': rate,
        'displayOrder': currency['displayOrder'] ?? 0,
        'defaultCurrency': currency['defaultCurrency'] ?? false,
        'active': currency['active'] ?? true,
      });
      // The rate that matters for NEW receipts is whatever Settings has
      // right now — refresh the cached provider so the rest of the app
      // (payment screen, receipt preview) picks it up immediately instead
      // of waiting for its own next unrelated reload.
      ref.invalidate(tenderCurrenciesProvider);
      if (mounted) _toast(l10n.settingsSaveGeneral);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _currencies = List<Map<String, dynamic>>.from(_currencies);
        _currencies[index] = currency;
      });
      _toast(e is ApiException ? e.message : l10n.errorGeneric, isError: true);
    }
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? PosTheme.errorRed : null,
      ),
    );
  }

  /// Name, e-mail, role and "change my password": the signed-in person's own account (no store setting in it).
  Widget _accountCard(AppLocalizations l10n) {
    return _SectionCard(
      title: l10n.settingsMyAccount,
      icon: Icons.account_circle_outlined,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.badge_outlined, size: 20),
          title: Text(l10n.myAccountNameLabel),
          subtitle: Text(ref.watch(currentUserProvider)?.fullName ?? '—'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.alternate_email, size: 20),
          title: const Text('Username'),
          subtitle: Text(ref.watch(currentUserProvider)?.username != null
              ? '@${ref.watch(currentUserProvider)!.username}'
              : '—'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.email_outlined, size: 20),
          title: Text(l10n.myAccountEmailLabel),
          subtitle: Text(ref.watch(currentUserProvider)?.email ?? '—'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.shield_outlined, size: 20),
          title: Text(l10n.myAccountRoleLabel),
          subtitle:
              Text(ref.watch(currentUserProvider)?.roles.join(', ') ?? '—'),
        ),
        const SizedBox(height: PosTheme.spacingSm),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => showChangeUsernameDialog(context, ref),
              icon: const Icon(Icons.alternate_email, size: 18),
              label: const Text('Change Username'),
            ),
            OutlinedButton.icon(
              onPressed: () => showChangePasswordDialog(context, ref),
              icon: const Icon(Icons.lock_outline, size: 18),
              label: Text(l10n.myAccountChangePasswordButton),
            ),
            if ((ref.watch(currentUserProvider)?.hasModule(ModuleKeys.auditLogs) ?? false) &&
                PermissionNames.holds(ref.watch(currentUserProvider)?.permissions ?? const [], 'AUDIT_LOGS_VIEW'))
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AuditLogScreen()),
                ),
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('Activity Audit Log'),
              ),
          ],
        ),
      ],
    );
  }

  /// Language, dark mode and main color: personal choices of this device, available to everyone.
  List<Widget> _personalPreferenceTiles(AppLocalizations l10n) {
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.language, size: 20),
        title: Text(l10n.settingsLanguage),
        trailing: SegmentedButton<AppLanguage>(
          segments: [
            ButtonSegment(
              value: AppLanguage.en,
              label: Text(l10n.languageEnglish),
            ),
            ButtonSegment(
              value: AppLanguage.km,
              label: Text(l10n.languageKhmer),
            ),
          ],
          selected: {ref.watch(appLanguageProvider)},
          onSelectionChanged: (selection) => ref
              .read(appLanguageProvider.notifier)
              .setLanguage(selection.first),
        ),
      ),
      SwitchListTile(
        value: ref.watch(themeModeProvider).value == ThemeMode.dark,
        contentPadding: EdgeInsets.zero,
        secondary: Icon(
          ref.watch(themeModeProvider).value == ThemeMode.dark
              ? Icons.dark_mode
              : Icons.light_mode,
          size: 20,
        ),
        title: Text(l10n.settingsDarkMode),
        onChanged: (value) {
          ref.read(themeModeProvider.notifier).toggle();
        },
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.palette_outlined, size: 20),
        title: Text(l10n.settingsMainColor),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            children: kMainColorOptions.map((color) {
              final selected = ref.watch(mainColorProvider) == color;
              return Semantics(
                button: true,
                selected: selected,
                label: _mainColorName(l10n, color),
                child: GestureDetector(
                  onTap: () =>
                      ref.read(mainColorProvider.notifier).setMainColor(color),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? PosTheme.textPrimaryOf(context)
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? const Icon(Icons.check, color: Colors.white, size: 18)
                        : null,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    ];
  }

  /// "My account & device": what every signed-in user may set for themselves and this device - their account and password,
  /// language and appearance, and this device's printer. Store settings (company, tax, limits, roles, modules) stay behind
  /// a Settings category view.
  Widget _deviceOnlyScaffold(AppLocalizations l10n) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n.myAccountDeviceTitle)),
      body: ListView(
        key: const ValueKey('my-account-device'),
        padding: const EdgeInsets.all(PosTheme.spacingLg),
        children: [
          _accountCard(l10n),
          _SectionCard(
            title: l10n.myAccountDevicePreferences,
            icon: Icons.palette_outlined,
            children: _personalPreferenceTiles(l10n),
          ),
          _SectionCard(
            title: l10n.myAccountDevicePrinter,
            icon: Icons.print_outlined,
            children: [_thermalPrinterSection(l10n)],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (widget.deviceOnly) return _deviceOnlyScaffold(l10n);
    final savedKhrUsdRate = ref.watch(khrUsdExchangeRateProvider);
    if (!_khrUsdRateSeeded && savedKhrUsdRate != null) {
      _khrUsdRateCtl.text = _fmtKhrUsdRate(savedKhrUsdRate);
      _khrUsdRateSeeded = true;
    }
    // On narrow screens an open category replaces the list, so back (app bar
    // arrow or system) returns to the list before leaving Settings.
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final category = wide ? null : _openCategory;
    return PopScope(
      // Inside the drawer shell, the shell owns system back (see _setCategory).
      canPop: category == null || DrawerShellScope.maybeOf(context) != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setCategory(null);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(category == null
              ? l10n.settingsTitle
              : _categoryTitle(l10n, category)),
          // With its own back button the title sits after it: the shell's inset is for pages without one.
          titleSpacing: category == null ? null : NavigationToolbar.kMiddleSpacing,
          leading: category == null
              ? null
              : BackButton(
                  onPressed: () => _setCategory(null)),
          actions: [
            IconButton(
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
              tooltip: l10n.commonRefresh,
            ),
          ],
        ),
        body: _loading
            ? const FormSectionSkeleton(sectionCount: 4)
            : _error != null
                ? _ErrorView(message: _error!, onRetry: _load)
                : _categoryHub(l10n, _categorySections(l10n)),
      ),
    );
  }

  /// The settings sections grouped by category (see [_SettingsCategory]); each
  /// group is shown on its own page by [_categoryHub]. The widgets themselves
  /// are unchanged from the old single scrolling page.
  Map<_SettingsCategory, List<Widget>> _categorySections(AppLocalizations l10n) {
    final all = _kingSections(l10n);
    final sections = ref.watch(hasGlobalStoreAccessProvider) ? all : _storeSections(l10n, all);
    // a category with nothing the user may see is not offered at all (no tile)
    return {for (final e in sections.entries) if (e.value.isNotEmpty) e.key: e.value};
  }

  /// The card of a hub category, only when the user may see it.
  List<Widget> _if(bool allowed, Widget card) => allowed ? [card] : const <Widget>[];

  /// A form's editable fields: without [allowed] they stay visible but cannot be focused or changed (the server refuses the write anyway).
  List<Widget> _gated(bool allowed, List<Widget> children) => allowed
      ? children
      : [
          ExcludeFocus(
            child: IgnorePointer(
              child: Opacity(opacity: 0.6, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
            ),
          ),
        ];

  /// A save button only for who may save; everyone else reads why the fields are locked.
  Widget _saveOrHint(AppLocalizations l10n, bool allowed, Widget button) => allowed
      ? button
      : Padding(
          padding: const EdgeInsets.only(top: PosTheme.spacingSm),
          child: Text(l10n.settingsNoPermissionToChange, key: const ValueKey('settings-read-only-hint'), style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
        );

  /// What a general (branch manager) sees: their own account, personal preferences, their store's operations (shift rule, profile,
  /// receipt footer), printers / hardware and the pairing address. The company-wide sections - company profile, tax, payment methods,
  /// currencies, exchange rate, POS settings, stores & registers, rewards - are not offered at all.
  Map<_SettingsCategory, List<Widget>> _storeSections(
      AppLocalizations l10n, Map<_SettingsCategory, List<Widget>> all) {
    final hint = Padding(
      key: const ValueKey('store-only-hint'),
      padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      child: Text(l10n.settingsStoreOnlyHint(_storeName),
          style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
    );
    final user = ref.watch(currentUserProvider);
    final viewStore = SettingsAccess.canViewStore(user);
    final manageStore = SettingsAccess.canManageStore(user);
    final showDeviceControls = ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
    final terminalsEnabled = user?.hasModule(ModuleKeys.selfServiceTerminals) ?? false;
    final canViewRegisters = RegisterAccess.canViewRegisters(user);
    final deviceTiles = <Widget>[
      if (showDeviceControls && terminalsEnabled && canViewRegisters)
        ListTile(
          key: const ValueKey('settings-register-device'),
          contentPadding: EdgeInsets.zero,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: PosTheme.primaryGreen.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.devices_other_outlined, color: PosTheme.primaryGreen, size: 20),
          ),
          title: Text(l10n.registerDeviceTitle),
          subtitle: Text(l10n.registerDeviceSettingsSubtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openSubPage('/register-device'),
        ),
      if (showDeviceControls && terminalsEnabled && canViewRegisters)
        _devicesTile(l10n),
    ];
    return {
      _SettingsCategory.account: all[_SettingsCategory.account]!,
      _SettingsCategory.general: _if(viewStore,
        _SectionCard(
          title: l10n.settingsGeneral,
          icon: Icons.tune,
          children: [
            hint,
            ..._gated(manageStore, [
              SwitchListTile(
                key: const ValueKey('store-require-shift'),
                value: _requireShiftForSales,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsRequireShiftForSales),
                onChanged: (value) => setState(() => _requireShiftForSales = value),
              ),
            ]),
            ..._personalPreferenceTiles(l10n),
            _saveOrHint(l10n, manageStore, _saveButton(l10n.storeSettingsSave, _savingGeneral, _saveStoreShift)),
          ],
        ),
      ),
      _SettingsCategory.business: _if(viewStore,
        _SectionCard(
          title: l10n.settingsStoreProfile,
          icon: Icons.storefront_outlined,
          children: [
            hint,
            ..._gated(manageStore, [
              _textField(_businessNameCtl, l10n.storeSettingDisplayName),
              _textField(_addressCtl, l10n.storeSettingAddress),
              _textField(_phoneCtl, l10n.storeSettingPhone, keyboardType: TextInputType.phone),
              _textField(_taxIdLineCtl, l10n.storeSettingTaxIdLine),
            ]),
            _saveOrHint(l10n, manageStore, _saveButton(l10n.storeSettingsSave, _savingCompany, _saveStoreProfile)),
          ],
        ),
      ),
      _SettingsCategory.hardware: [
        _SectionCard(
          title: l10n.settingsPrinters,
          icon: Icons.print_outlined,
          children: [
            // the receipt footer is a store value; this device's own printer below is always offered
            if (viewStore) ...[
              hint,
              ..._gated(manageStore, [_textField(_printerFooterCtl, l10n.settingsReceiptFooter)]),
              _saveOrHint(l10n, manageStore, _saveButton(l10n.storeSettingsSave, _savingPrinters, _saveStoreFooter)),
              const Divider(height: PosTheme.spacingXl),
            ],
            _thermalPrinterSection(l10n),
          ],
        ),
      ],
      _SettingsCategory.network: all[_SettingsCategory.network]!,
      _SettingsCategory.pos: [
        ..._if(deviceTiles.isNotEmpty, _SectionCard(
          title: l10n.registerDeviceTitle,
          icon: Icons.point_of_sale_outlined,
          children: deviceTiles,
        )),
      ],
    };
  }

  /// Settings -> Devices (the connected devices: names, status, terminate). Shown wherever the registers are.
  Widget _devicesTile(AppLocalizations l10n) => ListTile(
        key: const ValueKey('settings-devices'),
        contentPadding: EdgeInsets.zero,
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: PosTheme.primaryGreen.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(Icons.phonelink_setup_outlined, color: PosTheme.primaryGreen, size: 20),
        ),
        title: Text(l10n.deviceMgmtTitle),
        subtitle: Text(l10n.deviceMgmtSettingsSubtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openSubPage('/devices'),
      );

  Map<_SettingsCategory, List<Widget>> _kingSections(
      AppLocalizations l10n) {
    final user = ref.watch(currentUserProvider);
    final manageGeneral = SettingsAccess.canManageGeneral(user);
    final manageCompany = SettingsAccess.canManageCompany(user);
    final manageTax = SettingsAccess.canManageTax(user);
    final managePayments = SettingsAccess.canManagePaymentMethods(user);
    final manageCurrencies = SettingsAccess.canManageCurrencies(user);
    final managePrinters = SettingsAccess.canManagePrinters(user);
    final showDeviceControls = ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
    final terminalsEnabled = user?.hasModule(ModuleKeys.selfServiceTerminals) ?? false;
    final branchesEnabled = user?.hasModule(ModuleKeys.selfServiceBranches) ?? false;
    final canViewRegisters = RegisterAccess.canViewRegisters(user);
    final kingDeviceTiles = <Widget>[
      if (showDeviceControls && terminalsEnabled && canViewRegisters)
        ListTile(
          key: const ValueKey('settings-register-device'),
          contentPadding: EdgeInsets.zero,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: PosTheme.primaryGreen.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.devices_other_outlined,
              color: PosTheme.primaryGreen,
              size: 20,
            ),
          ),
          title: Text(l10n.registerDeviceTitle),
          subtitle: Text(l10n.registerDeviceSettingsSubtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openSubPage('/register-device'),
        ),
      if (canViewRegisters && ((showDeviceControls && terminalsEnabled) || branchesEnabled))
        ListTile(
          key: const ValueKey('settings-stores-registers'),
          contentPadding: EdgeInsets.zero,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: PosTheme.primaryGreen.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.add_business_outlined,
              color: PosTheme.primaryGreen,
              size: 20,
            ),
          ),
          title: Text(l10n.storesRegistersTitle),
          subtitle: Text(l10n.storesRegistersSettingsSubtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openSubPage('/stores-registers'),
        ),
      if (showDeviceControls && terminalsEnabled && canViewRegisters)
        _devicesTile(l10n),
    ];
    return {
      _SettingsCategory.account: [
        _accountCard(l10n),
      ],
      _SettingsCategory.general: _if(
        SettingsAccess.canViewGeneral(user),
        _SectionCard(
          title: l10n.settingsGeneral,
          icon: Icons.tune,
          children: [
            ..._gated(manageGeneral, [
              _textField(_languageCtl, l10n.settingsDefaultLanguage),
              _currencyDropdown(),
              _textField(_receiptFooterCtl, l10n.settingsReceiptFooter),
              SwitchListTile(
                value: _requireShiftForSales,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsRequireShiftForSales),
                onChanged: (value) => setState(
                  () => _requireShiftForSales = value,
                ),
              ),
              SwitchListTile(
                value: _showKhqr,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.settingsShowKhqrOnReceipts),
                onChanged: (value) => setState(() => _showKhqr = value),
              ),
            ]),
            ..._personalPreferenceTiles(l10n),
            _saveOrHint(
              l10n,
              manageGeneral,
              _saveButton(
                l10n.settingsSaveGeneral,
                _savingGeneral,
                _saveGeneral,
              ),
            ),
          ],
        ),
      ),
      _SettingsCategory.business: [
        ..._if(SettingsAccess.canViewCompany(user), _SectionCard(
          title: l10n.settingsCompanyProfile,
          icon: Icons.storefront_outlined,
          children: [
            ..._gated(manageCompany, [
            _textField(_businessNameCtl, l10n.formName),
            Row(
              children: [
                Expanded(
                  child: _textField(
                    _logoUrlCtl,
                    l10n.itemManagementImageUrlLabel,
                    keyboardType: TextInputType.url,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: l10n.itemManagementUploadImage,
                  onPressed: _uploadingLogo ? null : _uploadLogoFromDevice,
                  icon: _uploadingLogo
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload, size: 20),
                ),
              ],
            ),
            _textField(_addressCtl, l10n.formAddress),
            _textField(
              _phoneCtl,
              l10n.formPhone,
              keyboardType: TextInputType.phone,
            ),
            _textField(
              _websiteCtl,
              l10n.formWebsite,
              keyboardType: TextInputType.url,
            ),
            _textField(
              _menuBaseUrlCtl,
              l10n.formMenuUrl,
              keyboardType: TextInputType.url,
              hintText: l10n.formMenuUrlHint,
            ),
            ]),
            _saveOrHint(
              l10n,
              manageCompany,
              _saveButton(
                l10n.settingsSaveCompany,
                _savingCompany,
                _saveCompany,
              ),
            ),
          ],
        )),
        ..._if(SettingsAccess.canViewTax(user), _SectionCard(
          title: l10n.settingsTax,
          icon: Icons.receipt_long_outlined,
          children: [
            ..._gated(manageTax, [
            // Two switches that behave as a single either/or
            // choice — turning one on turns the other off — plus
            // a third state (both off) where no tax is charged
            // at all. Each product's own Taxable switch/rate
            // (item_management_screen.dart) only matters while
            // Item Tax is on; the rate field below only matters
            // while Global Tax is on.
            SwitchListTile(
              value: _itemTaxModeEnabled,
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.settingsItemTaxTitle),
              subtitle: Text(l10n.settingsItemTaxHint),
              onChanged: (value) => setState(() {
                _itemTaxModeEnabled = value;
                if (value) _globalTaxModeEnabled = false;
              }),
            ),
            SwitchListTile(
              value: _globalTaxModeEnabled,
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.settingsGlobalTaxRateTitle),
              subtitle: Text(l10n.settingsGlobalTaxRateHint),
              onChanged: (value) => setState(() {
                _globalTaxModeEnabled = value;
                if (value) _itemTaxModeEnabled = false;
              }),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _globalTaxRateCtl,
              enabled: _globalTaxModeEnabled,
              decoration: InputDecoration(
                labelText: l10n.settingsGlobalTaxRateLabel,
                suffixText: '%',
                border: const OutlineInputBorder(),
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            if (!_itemTaxModeEnabled && !_globalTaxModeEnabled) ...[
              const SizedBox(height: 8),
              Text(
                l10n.settingsTaxModeBothOffHint,
                style: TextStyle(
                  fontSize: 12,
                  color: PosTheme.textSecondaryOf(context),
                ),
              ),
            ],
            ]),
            const SizedBox(height: 8),
            _saveOrHint(l10n, manageTax, _saveButton(l10n.settingsSaveTax, _savingTax, _saveTax)),
          ],
        )),
      ],
      _SettingsCategory.payments: [
        ..._if(SettingsAccess.canViewPaymentMethods(user), _SectionCard(
          title: l10n.settingsPaymentMethods,
          icon: Icons.payments_outlined,
          children: _paymentMethods.isEmpty
              ? [_emptyState(l10n.commonNone)]
              : _paymentMethods
                  .asMap()
                  .entries
                  .map(
                    (entry) => _PaymentMethodTile(
                      name: '${entry.value['name']}',
                      code: '${entry.value['code']}',
                      isCash: entry.value['cash'] == true ||
                          entry.value['isCash'] == true,
                      active: entry.value['active'] == true,
                      onToggle: managePayments
                          ? (value) => _togglePaymentMethod(
                                entry.key,
                                value,
                              )
                          : null,
                    ),
                  )
                  .toList(),
        )),
        ..._if(SettingsAccess.canViewCurrencies(user), _SectionCard(
          title: l10n.settingsCurrencies,
          icon: Icons.currency_exchange,
          children: _currencies.isEmpty
              ? [_emptyState(l10n.commonNone)]
              : _currencies
                  .asMap()
                  .entries
                  .map(
                    (entry) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: manageCurrencies ? () => _editCurrency(entry.key) : null,
                      title: Text(
                        '${entry.value['code']} ${entry.value['symbol'] ?? ''}',
                      ),
                      subtitle: Text(
                        '${entry.value['name']}'
                        ' · 1 USD = ${entry.value['exchangeRate'] ?? '—'}'
                        '${entry.value['defaultCurrency'] == true ? ' · ${l10n.commonActive}' : ''}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: ValueKey('currency-edit-${entry.value['code']}'),
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            tooltip: l10n.commonEdit,
                            onPressed: manageCurrencies ? () => _editCurrency(entry.key) : null,
                          ),
                          Switch(
                            value: entry.value['active'] == true,
                            onChanged: manageCurrencies
                                ? (value) => _toggleCurrency(entry.key, value)
                                : null,
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
        )),
        ..._if(SettingsAccess.canViewCurrencies(user), _SectionCard(
          title: l10n.settingsDisplayExchangeRate,
          icon: Icons.sync_alt,
          children: [
            Text(
              l10n.settingsDisplayExchangeRateHelp,
              style: TextStyle(
                fontSize: 12,
                color: PosTheme.textSecondaryOf(context),
              ),
            ),
            const SizedBox(height: PosTheme.spacingMd),
            _textField(
              _khrUsdRateCtl,
              l10n.settingsExchangeRatePerUsd,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
            ),
            _saveButton(
              l10n.commonSave,
              _savingKhrUsdRate,
              _saveKhrUsdRate,
            ),
          ],
        )),
      ],
      _SettingsCategory.hardware: _if(
        SettingsAccess.canViewPrinters(user),
        _SectionCard(
          title: l10n.settingsPrinters,
          icon: Icons.print_outlined,
          children: [
            ..._gated(managePrinters, [_textField(_printerFooterCtl, l10n.settingsReceiptFooter)]),
            _saveOrHint(
              l10n,
              managePrinters,
              _saveButton(
                l10n.settingsSavePrinters,
                _savingPrinters,
                _savePrinters,
              ),
            ),
            const Divider(height: PosTheme.spacingXl),
            _thermalPrinterSection(l10n),
          ],
        ),
      ),
      _SettingsCategory.network: [
        _SectionCard(
          title: l10n.settingsPairing,
          icon: Icons.wifi_tethering,
          children: [
            Text(
              l10n.settingsPairingServerAddressHelp,
              style: TextStyle(
                fontSize: 12,
                color: PosTheme.textSecondaryOf(context),
              ),
            ),
            const SizedBox(height: PosTheme.spacingMd),
            _textField(
              _pairingServerCtl,
              l10n.settingsPairingServerAddress,
              keyboardType: TextInputType.url,
              hintText: l10n.settingsPairingServerAddressHint,
            ),
            _saveButton(
              l10n.settingsSavePairing,
              _savingPairingServer,
              _savePairingServer,
            ),
          ],
        ),
      ],
      _SettingsCategory.pos: [
        ..._if(SettingsAccess.canViewPos(user), _SectionCard(
          title: l10n.settingsPosSettings,
          icon: Icons.point_of_sale,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: PosTheme.primaryGreen.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.grid_view,
                  color: PosTheme.primaryGreen,
                  size: 20,
                ),
              ),
              title: Text(l10n.settingsPosSettings),
              subtitle: Text(l10n.settingsReceiptFooter),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openSubPage('/pos-settings'),
            ),
          ],
        )),
        ..._if(kingDeviceTiles.isNotEmpty, _SectionCard(
          title: l10n.registerDeviceTitle,
          icon: Icons.point_of_sale_outlined,
          children: kingDeviceTiles,
        )),
        ..._if(CustomersAccess.canViewRewards(user), _SectionCard(
          title: l10n.rewardsManagementTitle,
          icon: Icons.card_giftcard_outlined,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: PosTheme.primaryGreen.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.card_giftcard_outlined,
                  color: PosTheme.primaryGreen,
                  size: 20,
                ),
              ),
              title: Text(l10n.rewardsManagementTitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openSubPage('/rewards'),
            ),
          ],
        )),
      ],
    };
  }

  // ── Category hub ─────────────────────────────────────────────────────────

  static const _wideBreakpoint = 900.0;

  IconData _categoryIcon(_SettingsCategory c) => switch (c) {
        _SettingsCategory.account => Icons.person_outline,
        _SettingsCategory.general => Icons.tune,
        _SettingsCategory.business => Icons.storefront_outlined,
        _SettingsCategory.payments => Icons.payments_outlined,
        _SettingsCategory.hardware => Icons.print_outlined,
        _SettingsCategory.network => Icons.wifi_tethering,
        _SettingsCategory.pos => Icons.point_of_sale,
      };

  String _categoryTitle(AppLocalizations l10n, _SettingsCategory c) =>
      !ref.read(hasGlobalStoreAccessProvider) && c == _SettingsCategory.business
          ? l10n.settingsCatStoreProfileTitle
          : _kingCategoryTitle(l10n, c);

  String _kingCategoryTitle(AppLocalizations l10n, _SettingsCategory c) =>
      switch (c) {
        _SettingsCategory.account => l10n.settingsCatAccountTitle,
        _SettingsCategory.general => l10n.settingsCatGeneralTitle,
        _SettingsCategory.business => l10n.settingsCatBusinessTitle,
        _SettingsCategory.payments => l10n.settingsCatPaymentsTitle,
        _SettingsCategory.hardware => l10n.settingsCatHardwareTitle,
        _SettingsCategory.network => l10n.settingsCatNetworkTitle,
        _SettingsCategory.pos => l10n.settingsCatPosTitle,
      };

  String _categorySubtitle(AppLocalizations l10n, _SettingsCategory c) =>
      !ref.read(hasGlobalStoreAccessProvider) && c == _SettingsCategory.business
          ? l10n.settingsCatStoreProfileSubtitle
          : _kingCategorySubtitle(l10n, c);

  String _kingCategorySubtitle(AppLocalizations l10n, _SettingsCategory c) =>
      switch (c) {
        _SettingsCategory.account => l10n.settingsCatAccountSubtitle,
        _SettingsCategory.general => l10n.settingsCatGeneralSubtitle,
        _SettingsCategory.business => l10n.settingsCatBusinessSubtitle,
        _SettingsCategory.payments => l10n.settingsCatPaymentsSubtitle,
        _SettingsCategory.hardware => l10n.settingsCatHardwareSubtitle,
        _SettingsCategory.network => l10n.settingsCatNetworkSubtitle,
        _SettingsCategory.pos => l10n.settingsCatPosSubtitle,
      };

  /// Narrow screens: the category list, tapping a tile opens that category's
  /// page in place (system back returns to the list). Wide screens (tablet
  /// landscape / desktop): list on the left, selected category on the right.
  Widget _categoryHub(
    AppLocalizations l10n,
    Map<_SettingsCategory, List<Widget>> sections,
  ) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= _wideBreakpoint;
      final selected =
          _openCategory ?? (wide ? sections.keys.first : null);

      Widget list() => ListView(
            padding: const EdgeInsets.all(PosTheme.spacingLg),
            children: [
              for (final c in _SettingsCategory.values.where(sections.containsKey))
                _CategoryTile(
                  key: ValueKey('settings-category-${c.name}'),
                  icon: _categoryIcon(c),
                  title: _categoryTitle(l10n, c),
                  subtitle: _categorySubtitle(l10n, c),
                  selected: wide && c == selected,
                  onTap: () => _setCategory(c),
                ),
            ],
          );

      Widget detail(_SettingsCategory c) => RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              key: ValueKey('settings-detail-${c.name}'),
              padding: const EdgeInsets.all(PosTheme.spacingLg),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: sections[c] ?? const [],
                    ),
                  ),
                ),
              ],
            ),
          );

      if (wide) {
        return Row(
          children: [
            SizedBox(width: 340, child: list()),
            VerticalDivider(width: 1, color: PosTheme.borderColorOf(context)),
            Expanded(child: detail(selected!)),
          ],
        );
      }
      return selected == null ? list() : detail(selected);
    });
  }

  Widget _emptyState(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PosTheme.spacingMd),
      child: Text(
        message,
        style: TextStyle(color: PosTheme.textSecondaryOf(context)),
      ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    String? suffixText,
    String? hintText,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        decoration: InputDecoration(
          labelText: label,
          suffixText: suffixText,
          hintText: hintText,
        ),
      ),
    );
  }

  /// Picker for [PrinterTransportType.windowsRaw]: the printers Windows has
  /// installed, plus the saved one even if it is not currently listed.
  Widget _windowsPrinterPicker(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      child: FutureBuilder<List<Printer>>(
        future: Printing.listPrinters(),
        builder: (context, snapshot) {
          final names = <String>{
            if (_windowsPrinterName != null && _windowsPrinterName!.isNotEmpty)
              _windowsPrinterName!,
            ...?snapshot.data?.map((p) => p.name),
          }.toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _windowsPrinterName,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.printerWindowsPrinterName,
                  helperText: names.isEmpty &&
                          snapshot.connectionState == ConnectionState.done
                      ? l10n.printerWindowsNoPrinters
                      : null,
                ),
                items: [
                  for (final name in names)
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: (value) =>
                    setState(() => _windowsPrinterName = value),
              ),
              const SizedBox(height: PosTheme.spacingSm),
              Text(l10n.printerWindowsRawHint,
                  style: TextStyle(
                      fontSize: 12, color: PosTheme.textSecondaryOf(context))),
            ],
          );
        },
      ),
    );
  }

  /// Direct thermal printer configuration (req. 10-13): which transport to
  /// use for raw ESC/POS printing — Bluetooth, USB or Network — plus paper
  /// width. Kept separate from the backend `printers` fields above, which
  /// only describe a document label/footer, not a live connection.
  Widget _thermalPrinterSection(AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<PrinterTransportType>(
          initialValue: _transportType,
          decoration: InputDecoration(labelText: l10n.printerTransportType),
          items: [
            DropdownMenuItem(
              value: PrinterTransportType.pdfDriver,
              child: Text(l10n.printerPdfDriver),
            ),
            // Not offered where the platform cannot do it (Windows); kept visible when already chosen so a saved
            // setting is never silently hidden - it then shows the explanation below instead of a device picker.
            if (isPrinterTransportSupported(PrinterTransportType.bluetooth) ||
                _transportType == PrinterTransportType.bluetooth)
              DropdownMenuItem(
                value: PrinterTransportType.bluetooth,
                child: Text(l10n.printerBluetooth),
              ),
            DropdownMenuItem(
              value: PrinterTransportType.usb,
              child: Text(l10n.printerUsb),
            ),
            DropdownMenuItem(
              value: PrinterTransportType.network,
              child: Text(l10n.printerNetwork),
            ),
            // Windows spooler only; kept visible when already chosen so a saved
            // setting is never silently hidden.
            if (isWindowsReceiptPlatform ||
                _transportType == PrinterTransportType.windowsRaw)
              DropdownMenuItem(
                value: PrinterTransportType.windowsRaw,
                child: Text(l10n.printerWindowsRaw),
              ),
          ],
          onChanged: (value) =>
              setState(() => _transportType = value ?? _transportType),
        ),
        const SizedBox(height: PosTheme.spacingMd),
        DropdownButtonFormField<PrinterPaperSize>(
          initialValue: _paperSize,
          decoration: InputDecoration(labelText: l10n.printerPaperSize),
          items: [
            DropdownMenuItem(
              value: PrinterPaperSize.mm58,
              child: Text(l10n.printerPaper58mm),
            ),
            DropdownMenuItem(
              value: PrinterPaperSize.mm80,
              child: Text(l10n.printerPaper80mm),
            ),
          ],
          onChanged: (value) =>
              setState(() => _paperSize = value ?? _paperSize),
        ),
        const SizedBox(height: PosTheme.spacingMd),
        // Printable left/right margin (mm) — applied to the receipt PDF/driver
        // page so a store can tune how much of the paper the receipt uses
        // without a code change.
        Row(
          children: [
            Expanded(
              child: _textField(
                _marginLeftCtl,
                'Left margin (mm)',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
            const SizedBox(width: PosTheme.spacingMd),
            Expanded(
              child: _textField(
                _marginRightCtl,
                'Right margin (mm)',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: PosTheme.spacingMd),
        if (_transportType == PrinterTransportType.bluetooth &&
            !isPrinterTransportSupported(PrinterTransportType.bluetooth))
          Padding(
            padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
            child: Text(
              l10n.printerBluetoothUnsupportedWindows,
              key: const ValueKey('printer-bluetooth-unsupported'),
              style: const TextStyle(color: PosTheme.errorRed),
            ),
          )
        else if (_transportType == PrinterTransportType.bluetooth)
          FutureBuilder<List<BluetoothInfo>>(
            key: ValueKey(_btRefreshTick),
            future: _loadBluetoothDevices(),
            builder: (context, snapshot) {
              final devices = snapshot.data ?? const [];
              final loading =
                  snapshot.connectionState == ConnectionState.waiting;
              return Padding(
                padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            devices.any((d) => d.macAdress == _bluetoothAddress)
                                ? _bluetoothAddress
                                : null,
                        decoration: InputDecoration(
                          labelText: l10n.printerSelectDevice,
                          helperText: !loading && devices.isEmpty
                              ? 'No paired printer found — pair it in OS Bluetooth settings, then tap refresh.'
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
        if (_transportType == PrinterTransportType.windowsRaw)
          _windowsPrinterPicker(l10n),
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
          _textField(_networkHostCtl, l10n.printerIpAddress),
          _textField(_networkPortCtl, l10n.printerPort,
              keyboardType: TextInputType.number),
        ],
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: PosTheme.spacingSm,
            runSpacing: PosTheme.spacingSm,
            children: [
              if (kDebugMode)
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const PrintTestScreen()),
                  ),
                  icon: const Icon(Icons.science_outlined, size: 18),
                  label: const Text('Print test suite'),
                ),
              OutlinedButton.icon(
                onPressed: _testPrinting ? null : _testPrint,
                icon: _testPrinting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.print, size: 18),
                label: Text(l10n.printerTestPrint),
              ),
              OutlinedButton.icon(
                onPressed: _testingCashDrawer
                    ? null
                    : () async {
                        setState(() => _testingCashDrawer = true);
                        try {
                          await ref.read(cashDrawerServiceProvider).testOpen();
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l10n.cashDrawerTestSuccess)),
                          );
                        } catch (e) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('$e')),
                          );
                        } finally {
                          if (mounted) {
                            setState(() => _testingCashDrawer = false);
                          }
                        }
                      },
                icon: _testingCashDrawer
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.point_of_sale, size: 18),
                label: Text(l10n.cashDrawerTestOpen),
              ),
              if (kIsWeb && WebSerialDrawer.isSupported)
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await WebSerialDrawer.requestPort();
                    if (!mounted || !ok) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text(l10n.cashDrawerWebSerialConnected)),
                    );
                  },
                  icon: const Icon(Icons.usb, size: 18),
                  label: Text(l10n.cashDrawerConnectWebSerial),
                ),
              _saveButton(
                  l10n.commonSave, _savingThermalConfig, _saveThermalConfig),
            ],
          ),
        ),
      ],
    );
  }

  /// The currency picker for General settings. Options come from the
  /// Currencies section below (active currencies); the currently selected
  /// code is always included even if it isn't in that list, so a legacy
  /// value never disappears from the field.
  Widget _currencyDropdown() {
    final options = <String>{
      for (final currency in _currencies)
        if (currency['active'] == true) '${currency['code']}',
      if (_selectedCurrencyCode != null && _selectedCurrencyCode!.isNotEmpty)
        _selectedCurrencyCode!,
    }.toList()
      ..sort();
    final byCode = {
      for (final currency in _currencies) '${currency['code']}': currency,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      child: DropdownButtonFormField<String>(
        initialValue: options.contains(_selectedCurrencyCode)
            ? _selectedCurrencyCode
            : null,
        decoration: InputDecoration(labelText: context.l10n.settingsCurrencies),
        items: options
            .map(
              (code) => DropdownMenuItem(
                value: code,
                child: Text(
                  byCode[code] != null
                      ? '$code · ${byCode[code]!['name']} (${byCode[code]!['symbol'] ?? ''})'
                      : code,
                ),
              ),
            )
            .toList(),
        onChanged: (value) => setState(() => _selectedCurrencyCode = value),
      ),
    );
  }

  Widget _saveButton(
      String label, bool saving, Future<void> Function() onPressed) {
    return Align(
      alignment: Alignment.centerRight,
      child: ElevatedButton(
        onPressed: saving ? null : onPressed,
        child: saving
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(label),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(PosTheme.spacingXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              color: PosTheme.errorRed,
              size: 40,
            ),
            const SizedBox(height: PosTheme.spacingMd),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: PosTheme.textSecondaryOf(context)),
            ),
            const SizedBox(height: PosTheme.spacingLg),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(context.l10n.commonRetry),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: PosTheme.spacingLg),
      padding: const EdgeInsets.all(PosTheme.spacingLg),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
        boxShadow: PosTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: PosTheme.primaryGreenDark),
              const SizedBox(width: PosTheme.spacingSm),
              Text(
                title,
                style: TextStyle(
                  fontSize: PosTheme.fontSizeLg,
                  fontWeight: FontWeight.w700,
                  color: PosTheme.textPrimaryOf(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: PosTheme.spacingMd),
          ...children,
        ],
      ),
    );
  }
}

/// A styled payment method tile matching Loyverse / POS screen icons.
class _PaymentMethodTile extends StatelessWidget {
  const _PaymentMethodTile({
    required this.name,
    required this.code,
    required this.isCash,
    required this.active,
    required this.onToggle,
  });

  final String name;
  final String code;
  final bool isCash;
  final bool active;
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) {
    final iconData = _iconForCode(code);
    final color = _colorForCode(code);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: active ? Colors.white : PosTheme.backgroundPageOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(
          color: active
              ? PosTheme.borderColorOf(context)
              : PosTheme.dividerColorOf(context),
        ),
      ),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: active ? color.withOpacity(0.12) : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          ),
          child: Icon(
            iconData,
            color: active ? color : PosTheme.textHintOf(context),
            size: 20,
          ),
        ),
        title: Text(
          name,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            color: active
                ? PosTheme.textPrimaryOf(context)
                : PosTheme.textHintOf(context),
          ),
        ),
        subtitle: Text(
          code,
          style: TextStyle(
            fontSize: 11,
            color: PosTheme.textHintOf(context),
          ),
        ),
        trailing: Switch(
          value: active,
          activeColor: PosTheme.primaryGreen,
          onChanged: onToggle,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        ),
      ),
    );
  }

  static IconData _iconForCode(String code) {
    switch (code.toUpperCase()) {
      case 'CASH':
        return Icons.money;
      case 'CARD':
        return Icons.credit_card;
      case 'ABA':
        return Icons.phone_android;
      case 'KHQR':
        return Icons.qr_code;
      case 'BANK_TRANSFER':
        return Icons.account_balance;
      case 'WING':
        return Icons.phone_iphone;
      case 'ACLEDA':
        return Icons.account_balance;
      case 'CHECK':
        return Icons.receipt;
      case 'MOBILE_WALLET':
        return Icons.mobile_friendly;
      default:
        return Icons.payment;
    }
  }

  static Color _colorForCode(String code) {
    switch (code.toUpperCase()) {
      case 'CASH':
        return const Color(0xFF4CAF50);
      case 'CARD':
        return const Color(0xFF2196F3);
      case 'ABA':
        return const Color(0xFFE91E63);
      case 'KHQR':
        return const Color(0xFF9C27B0);
      case 'BANK_TRANSFER':
        return const Color(0xFF607D8B);
      case 'WING':
        return const Color(0xFFFF5722);
      case 'ACLEDA':
        return const Color(0xFF795548);
      case 'CHECK':
        return const Color(0xFFFF9800);
      case 'MOBILE_WALLET':
        return const Color(0xFF00BCD4);
      default:
        return const Color(0xFF9E9E9E);
    }
  }
}

enum _SettingsCategory {
  account,
  general,
  business,
  payments,
  hardware,
  network,
  pos
}

/// A category row on the settings hub: icon, title, one-line description and a
/// chevron. [selected] highlights the active row in the wide master-detail layout.
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(
          color: selected
              ? PosTheme.primaryGreen
              : PosTheme.borderColorOf(context),
          width: selected ? 1.5 : 1,
        ),
        boxShadow: PosTheme.cardShadow,
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PosTheme.radiusMedium)),
        contentPadding: const EdgeInsets.symmetric(
            horizontal: PosTheme.spacingLg, vertical: PosTheme.spacingXs),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: PosTheme.primaryGreen.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: PosTheme.primaryGreen, size: 22),
        ),
        title: Text(
          title,
          style: TextStyle(
            fontSize: PosTheme.fontSizeLg,
            fontWeight: FontWeight.w700,
            color: PosTheme.textPrimaryOf(context),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: PosTheme.textSecondaryOf(context)),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
