import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/main_color_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/lan_address.dart';
import '../../../core/widgets/form_section_skeleton.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'printer_settings_page.dart';
import '../providers/product_provider.dart';
import '../services/settings_service.dart';
import '../widgets/change_password_dialog.dart';
import '../widgets/change_username_dialog.dart';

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
  const SettingsModulesScreen({super.key});

  @override
  ConsumerState<SettingsModulesScreen> createState() =>
      _SettingsModulesScreenState();
}

class _SettingsModulesScreenState extends ConsumerState<SettingsModulesScreen> {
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

  /// The two Tax Mode switches (`itemTaxModeEnabled`/`globalTaxModeEnabled` on
  /// `/api/settings/tax`) — mutually exclusive (never both true), but both can
  /// be false (no tax at all).
  bool _itemTaxModeEnabled = true;
  bool _globalTaxModeEnabled = false;
  late final TextEditingController _globalTaxRateCtl;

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
    _pairingServerCtl = TextEditingController();
    _khrUsdRateCtl = TextEditingController();
    Future.microtask(_load);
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
    _pairingServerCtl.dispose();
    _khrUsdRateCtl.dispose();
    super.dispose();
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final service = ref.read(settingsServiceProvider);
    try {
      final general = await service.getGeneral();
      final company = await service.getCompanyProfile();
      final tax = await service.getTax();
      final printers = await service.getPrinters();
      final paymentMethods = await service.getPaymentMethods();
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
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() => _uploadingLogo = true);
    try {
      final result = await ref
          .read(apiServiceProvider)
          .uploadFile(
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
        _toast(
          '${context.l10n.itemManagementImageUploadFailed}: $e',
          isError: true,
        );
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
        'receiptFooter': _receiptFooterCtl.text.trim(),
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
  /// currency per 1 USD — e.g. 4000 for KHR), name, and symbol. There is
  /// no other UI for this — the currencies list otherwise only exposes an
  /// active/inactive toggle, even though the backend has supported editing
  /// these fields since `PUT /api/settings/currencies/{id}` was added.
  Future<void> _editCurrency(int index) async {
    final l10n = context.l10n;
    final currency = _currencies[index];
    final nameCtl = TextEditingController(text: '${currency['name'] ?? ''}');
    final symbolCtl = TextEditingController(
      text: '${currency['symbol'] ?? ''}',
    );
    final rateCtl = TextEditingController(
      text: '${(currency['exchangeRate'] as num?) ?? ''}',
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${l10n.settingsCurrencies} — ${currency['code']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _textField(nameCtl, l10n.commonName),
            _textField(symbolCtl, l10n.settingsCurrencySymbol),
            _textField(
              rateCtl,
              l10n.settingsExchangeRatePerUsd,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.commonCancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;

    final rate = double.tryParse(rateCtl.text.trim());
    if (rate == null || rate <= 0) {
      _toast(l10n.errorValidation, isError: true);
      return;
    }

    final id = currency['id'];
    final updated = {
      ...currency,
      'name': nameCtl.text.trim(),
      'symbol': symbolCtl.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final savedKhrUsdRate = ref.watch(khrUsdExchangeRateProvider);
    if (!_khrUsdRateSeeded && savedKhrUsdRate != null) {
      _khrUsdRateCtl.text = _fmtKhrUsdRate(savedKhrUsdRate);
      _khrUsdRateSeeded = true;
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsTitle),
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
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(PosTheme.spacingLg),
                children: [
                  _SectionCard(
                    title: l10n.settingsMyAccount,
                    icon: Icons.account_circle_outlined,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.badge_outlined, size: 20),
                        title: Text(l10n.myAccountNameLabel),
                        subtitle: Text(
                          ref.watch(currentUserProvider)?.fullName ?? '—',
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.alternate_email, size: 20),
                        title: const Text('Username'),
                        subtitle: Text(
                          ref.watch(currentUserProvider)?.username != null
                              ? '@${ref.watch(currentUserProvider)!.username}'
                              : '—',
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.email_outlined, size: 20),
                        title: Text(l10n.myAccountEmailLabel),
                        subtitle: Text(
                          ref.watch(currentUserProvider)?.email ?? '—',
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.shield_outlined, size: 20),
                        title: Text(l10n.myAccountRoleLabel),
                        subtitle: Text(
                          ref.watch(currentUserProvider)?.roles.join(', ') ??
                              '—',
                        ),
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
                        ],
                      ),
                    ],
                  ),
                  _SectionCard(
                    title: l10n.settingsGeneral,
                    icon: Icons.tune,
                    children: [
                      _textField(_languageCtl, l10n.settingsDefaultLanguage),
                      _currencyDropdown(),
                      _textField(_receiptFooterCtl, l10n.settingsReceiptFooter),
                      SwitchListTile(
                        value: _requireShiftForSales,
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.settingsRequireShiftForSales),
                        onChanged: (value) =>
                            setState(() => _requireShiftForSales = value),
                      ),
                      SwitchListTile(
                        value: _showKhqr,
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.settingsShowKhqrOnReceipts),
                        onChanged: (value) => setState(() => _showKhqr = value),
                      ),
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
                        value:
                            ref.watch(themeModeProvider).value ==
                            ThemeMode.dark,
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
                              final selected =
                                  ref.watch(mainColorProvider) == color;
                              return Semantics(
                                button: true,
                                selected: selected,
                                label: _mainColorName(l10n, color),
                                child: GestureDetector(
                                  onTap: () => ref
                                      .read(mainColorProvider.notifier)
                                      .setMainColor(color),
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
                                        ? const Icon(
                                            Icons.check,
                                            color: Colors.white,
                                            size: 18,
                                          )
                                        : null,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                      _saveButton(
                        l10n.settingsSaveGeneral,
                        _savingGeneral,
                        _saveGeneral,
                      ),
                    ],
                  ),
                  _SectionCard(
                    title: l10n.settingsCompanyProfile,
                    icon: Icons.storefront_outlined,
                    children: [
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
                            onPressed: _uploadingLogo
                                ? null
                                : _uploadLogoFromDevice,
                            icon: _uploadingLogo
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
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
                      _saveButton(
                        l10n.settingsSaveCompany,
                        _savingCompany,
                        _saveCompany,
                      ),
                    ],
                  ),
                  _SectionCard(
                    title: l10n.settingsTax,
                    icon: Icons.receipt_long_outlined,
                    children: [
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
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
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
                      const SizedBox(height: 8),
                      _saveButton(l10n.settingsSaveTax, _savingTax, _saveTax),
                    ],
                  ),
                  _SectionCard(
                    title: l10n.settingsPrinters,
                    icon: Icons.print_outlined,
                    children: [
                      _textField(_printerFooterCtl, l10n.settingsReceiptFooter),
                      _saveButton(
                        l10n.settingsSavePrinters,
                        _savingPrinters,
                        _savePrinters,
                      ),
                      const Divider(height: PosTheme.spacingXl),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.print_outlined),
                        title: Text(l10n.mobilePrinterTitle),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const PrinterSettingsPage(),
                          ),
                        ),
                      ),
                    ],
                  ),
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
                  _SectionCard(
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
                                  isCash:
                                      entry.value['cash'] == true ||
                                      entry.value['isCash'] == true,
                                  active: entry.value['active'] == true,
                                  onToggle: (value) =>
                                      _togglePaymentMethod(entry.key, value),
                                ),
                              )
                              .toList(),
                  ),
                  _SectionCard(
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
                        onTap: () =>
                            Navigator.of(context).pushNamed('/pos-settings'),
                      ),
                    ],
                  ),
                  _SectionCard(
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
                        onTap: () =>
                            Navigator.of(context).pushNamed('/rewards'),
                      ),
                    ],
                  ),
                  _SectionCard(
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
                                  onTap: () => _editCurrency(entry.key),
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
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 20,
                                        ),
                                        tooltip: l10n.commonEdit,
                                        onPressed: () =>
                                            _editCurrency(entry.key),
                                      ),
                                      Switch(
                                        value: entry.value['active'] == true,
                                        onChanged: (value) =>
                                            _toggleCurrency(entry.key, value),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                  ),
                  _SectionCard(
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
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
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
                  ),
                ],
              ),
            ),
    );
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
    }.toList()..sort();
    final byCode = {
      for (final currency in _currencies) '${currency['code']}': currency,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      child: DropdownButtonFormField<String>(
        isExpanded: true,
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
    String label,
    bool saving,
    Future<void> Function() onPressed,
  ) {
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
            const Icon(Icons.error_outline, color: PosTheme.errorRed, size: 40),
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
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: PosTheme.fontSizeLg,
                    fontWeight: FontWeight.w700,
                    color: PosTheme.textPrimaryOf(context),
                  ),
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
  final ValueChanged<bool> onToggle;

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
          style: TextStyle(fontSize: 11, color: PosTheme.textHintOf(context)),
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
