/// POS Settings — Loyverse-inspired POS configuration screen.
///
/// Controls sale screen layout, receipt defaults, cash rounding,
/// discount presets, and kitchen display settings.
/// All changes are persisted to the backend via SettingsService.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/settings_access.dart';
import '../providers/pos_ui_prefs_provider.dart';
import '../services/printing/cash_drawer_commands.dart';
import '../services/printing/cash_drawer_service.dart';
import '../services/printing/web_serial_drawer.dart';
import '../services/settings_service.dart';
import 'drawer_permissions.dart';
import 'drawer_shell.dart';
import 'store_settings_screen.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/form_section_skeleton.dart';

class PosSettingsScreen extends ConsumerStatefulWidget {
  const PosSettingsScreen({super.key});

  @override
  ConsumerState<PosSettingsScreen> createState() => _PosSettingsScreenState();
}

class _PosSettingsScreenState extends ConsumerState<PosSettingsScreen> {
  bool _loading = true;
  String? _error;
  bool _saving = false;

  // POS Layout
  String _saleScreenLayout = 'GRID';
  int _productGridColumns = 4;
  bool _enableFavorites = false;

  // Cash Rounding
  String _cashRoundingMode = 'NONE';
  int _cashRoundingInterval = 0;

  // Receipt
  bool _autoPrintReceipt = false;
  bool _receiptShowCustomer = true;
  bool _receiptShowBarcode = false;

  // Cash drawer (OFF by default, opens on payment button by default)
  bool _cashDrawerEnabled = false;
  String _cashDrawerOpenMode = CashDrawerOpenMode.onPayment.wireValue;
  bool _testingCashDrawer = false;

  // Discount
  bool _requireDiscountReason = false;
  List<Map<String, dynamic>> _discountPresets = [];

  // Security
  bool _requirePinForPos = false;

  // Kitchen Display
  bool _enableKitchenDisplay = false;
  // Lives on /api/settings/general, not /pos — see [kitchenSendEnabledProvider].
  bool _kitchenSendEnabled = false;

  // Stock Alert
  bool _lowStockAlert = true;
  late final TextEditingController _lowStockAlertEmailCtl;

  // Loyalty
  bool _loyaltyEnabled = true;
  late final TextEditingController _loyaltyEarnRateCtl;
  late final TextEditingController _loyaltyMinRedeemPointsCtl;
  bool _loyaltyCombinedRedeemEnabled = true;

  // Profit & Loss Mode
  String _profitCalculationMode = 'COGS';


  @override
  void initState() {
    super.initState();
    _lowStockAlertEmailCtl = TextEditingController();
    _loyaltyEarnRateCtl = TextEditingController();
    _loyaltyMinRedeemPointsCtl = TextEditingController();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _lowStockAlertEmailCtl.dispose();
    _loyaltyEarnRateCtl.dispose();
    _loyaltyMinRedeemPointsCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final service = ref.read(settingsServiceProvider);
      final pos = await service.getPosSettings();
      final discount = await service.getDiscountPresets();
      final general = await service.getGeneral();
      _kitchenSendEnabled = general['kitchenSendEnabled'] as bool? ?? false;

      _saleScreenLayout = pos['saleScreenLayout'] as String? ?? 'GRID';
      _productGridColumns = pos['productGridColumns'] as int? ?? 4;
      _enableFavorites = pos['enableFavorites'] as bool? ?? false;
      _cashRoundingMode = pos['cashRoundingMode'] as String? ?? 'NONE';
      _cashRoundingInterval = pos['cashRoundingInterval'] as int? ?? 0;
      _autoPrintReceipt = pos['autoPrintReceipt'] as bool? ?? false;
      _receiptShowCustomer = pos['receiptShowCustomer'] as bool? ?? true;
      _receiptShowBarcode = pos['receiptShowBarcode'] as bool? ?? false;
      _cashDrawerEnabled = pos['cashDrawerEnabled'] as bool? ?? false;
      _cashDrawerOpenMode =
          CashDrawerOpenMode.fromWire(pos['cashDrawerOpenMode']).wireValue;
      _requireDiscountReason = pos['requireDiscountReason'] as bool? ?? false;
      _requirePinForPos = pos['requirePinForPos'] as bool? ?? false;
      _enableKitchenDisplay = pos['enableKitchenDisplay'] as bool? ?? false;
      _lowStockAlert = pos['lowStockAlert'] as bool? ?? true;
      _lowStockAlertEmailCtl.text = pos['lowStockAlertEmail'] as String? ?? '';
      _loyaltyEnabled = pos['loyaltyEnabled'] as bool? ?? true;
      _loyaltyEarnRateCtl.text =
          ((pos['loyaltyEarnRate'] as num?)?.toInt() ?? 1000).toString();
      _loyaltyMinRedeemPointsCtl.text =
          ((pos['loyaltyMinRedeemPoints'] as num?)?.toInt() ?? 0).toString();
      _loyaltyCombinedRedeemEnabled =
          pos['loyaltyCombinedRedeemEnabled'] as bool? ?? true;
      _profitCalculationMode =
          (pos['profitCalculationMode'] as String? ?? 'COGS').toUpperCase() ==
                  'PURCHASES'
              ? 'PURCHASES'
              : 'COGS';

      if (discount['presets'] is List) {
        _discountPresets =
            List<Map<String, dynamic>>.from(discount['presets'] as List);
      }

      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  /// 10.00 -> "10", 400000.00 -> "400000", 2.5 -> "2.5".
  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final service = ref.read(settingsServiceProvider);
      final user = ref.read(currentUserProvider);
      final canSecurity = SettingsAccess.canChangePosSecurity(user);
      final canLoyalty = SettingsAccess.canChangeLoyalty(user);
      final canGeneral = SettingsAccess.canManageGeneral(user);
      // The fields behind their own permission are left out of the payload without it (the server refuses a changed one with 403).
      await service.updatePosSettings({
        'saleScreenLayout': _saleScreenLayout,
        'productGridColumns': _productGridColumns,
        'enableFavorites': _enableFavorites,
        'cashRoundingMode': _cashRoundingMode,
        'cashRoundingInterval': _cashRoundingInterval,
        'autoPrintReceipt': _autoPrintReceipt,
        'receiptShowCustomer': _receiptShowCustomer,
        'receiptShowBarcode': _receiptShowBarcode,
        'cashDrawerEnabled': _cashDrawerEnabled,
        'cashDrawerOpenMode': _cashDrawerOpenMode,
        if (canSecurity) 'requireDiscountReason': _requireDiscountReason,
        if (canSecurity) 'requirePinForPos': _requirePinForPos,
        'enableKitchenDisplay': _enableKitchenDisplay,
        'lowStockAlert': _lowStockAlert,
        'lowStockAlertEmail': _lowStockAlertEmailCtl.text.trim(),
        if (canLoyalty) 'loyaltyEnabled': _loyaltyEnabled,
        if (canLoyalty) 'loyaltyEarnRate': int.tryParse(_loyaltyEarnRateCtl.text.trim()) ?? 1000,
        if (canLoyalty)
          'loyaltyMinRedeemPoints':
              int.tryParse(_loyaltyMinRedeemPointsCtl.text.trim()) ?? 0,
        if (canLoyalty) 'loyaltyCombinedRedeemEnabled': _loyaltyCombinedRedeemEnabled,
        'profitCalculationMode': _profitCalculationMode,
      });
      // the kitchen send switch is a GENERAL setting (PUT /api/settings/general): only for who may change those
      if (canGeneral) await service.updateGeneral({'kitchenSendEnabled': _kitchenSendEnabled});
      ref.invalidate(posSettingsProvider);
      ref.invalidate(kitchenSendEnabledProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.posSettingsScreenSaved)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.posSettingsScreenSaveFailed(e.toString()),
            ),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// A card whose fields the user may not change: visible, but not focusable or editable.
  Widget _lock(bool locked, Widget card) => locked
      ? ExcludeFocus(child: IgnorePointer(child: Opacity(opacity: 0.6, child: card)))
      : card;

  Widget _noPermissionHint() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(context.l10n.settingsNoPermissionToChange,
            key: const ValueKey('pos-settings-no-permission'),
            style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
      );

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final canManage = SettingsAccess.canManagePos(user);
    final canOpenStoreSettings = DrawerPermissions.canOpen(user, 'store-settings');
    // security and loyalty fields need their own permission on top of the POS one (the Save button is the POS one)
    final lockSecurity = !canManage || !SettingsAccess.canChangePosSecurity(user);
    final lockLoyalty = !canManage || !SettingsAccess.canChangeLoyalty(user);
    final lockKitchenSend = !SettingsAccess.canManageGeneral(user);
    void openStoreSettings() {
      final shell = DrawerShellScope.maybeOf(context);
      if (shell != null) {
        shell.open('/store-settings');
      } else {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const StoreSettingsScreen(),
          ),
        );
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.settingsPosSettings),
        actions: [
          if (canOpenStoreSettings)
            IconButton(
              key: const ValueKey('open-store-settings'),
              icon: const Icon(Icons.storefront_outlined),
              tooltip: context.l10n.storeSettingsTitle,
              onPressed: openStoreSettings,
            ),
          if (_saving)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              key: const ValueKey('pos-settings-save-icon'),
              icon: const Icon(Icons.save),
              onPressed: canManage ? _save : null,
              tooltip: context.l10n.posSettingsScreenSaveAllTooltip,
            ),
        ],
      ),
      body: _loading
          ? const FormSectionSkeleton()
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline,
                          color: PosTheme.errorRed, size: 40),
                      const SizedBox(height: 12),
                      Text(_error!),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: Text(context.l10n.commonRetry),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // ── Sale Screen Layout ──
                    _lock(!canManage, _SectionCard(
                      title: context.l10n.posSettingsScreenSaleScreen,
                      icon: Icons.grid_view,
                      children: [
                        _dropdownField(
                          context.l10n.posSettingsScreenDefaultLayout,
                          _saleScreenLayout,
                          ['GRID', 'LIST', 'COMPACT'],
                          (v) => setState(() => _saleScreenLayout = v!),
                        ),
                        _dropdownField(
                          context.l10n.posSettingsScreenColumns,
                          _productGridColumns.toString(),
                          ['3', '4', '5', '6'],
                          (v) => setState(
                              () => _productGridColumns = int.parse(v!)),
                        ),
                        SwitchListTile(
                          value: _enableFavorites,
                          contentPadding: EdgeInsets.zero,
                          title:
                              Text(context.l10n.posSettingsScreenEnableFavorites),
                          subtitle: Text(
                              context.l10n.posSettingsScreenPinFavoriteProducts),
                          onChanged: (v) =>
                              setState(() => _enableFavorites = v),
                        ),
                      ],
                    )),
                    // ── Cash Rounding ──
                    _lock(!canManage, _SectionCard(
                      title: context.l10n.posSettingsScreenCashRounding,
                      icon: Icons.monetization_on_outlined,
                      children: [
                        _dropdownField(
                          context.l10n.posSettingsScreenRoundingMode,
                          _cashRoundingMode,
                          ['NONE', 'ROUND_UP', 'ROUND_DOWN', 'ROUND_NEAREST'],
                          (v) => setState(() => _cashRoundingMode = v!),
                        ),
                        if (_cashRoundingMode != 'NONE')
                          _dropdownField(
                            context.l10n.posSettingsScreenRoundingInterval,
                            _cashRoundingInterval.toString(),
                            ['50', '100', '500'],
                            (v) => setState(
                                () => _cashRoundingInterval = int.parse(v!)),
                          ),
                      ],
                    )),
                    // ── Receipt ──
                    _lock(!canManage, _SectionCard(
                      title: context.l10n.receiptTitle,
                      icon: Icons.receipt_long,
                      children: [
                        SwitchListTile(
                          value: _autoPrintReceipt,
                          contentPadding: EdgeInsets.zero,
                          title: Text(context.l10n.posSettingsScreenAutoPrint),
                          onChanged: (v) =>
                              setState(() => _autoPrintReceipt = v),
                        ),
                        SwitchListTile(
                          value: _receiptShowCustomer,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              context.l10n.posSettingsScreenShowCustomerInfo),
                          onChanged: (v) =>
                              setState(() => _receiptShowCustomer = v),
                        ),
                        SwitchListTile(
                          value: _receiptShowBarcode,
                          contentPadding: EdgeInsets.zero,
                          title:
                              Text(context.l10n.posSettingsScreenShowBarcodes),
                          onChanged: (v) =>
                              setState(() => _receiptShowBarcode = v),
                        ),
                      ],
                    )),
                    // ── Cash Drawer ──
                    _lock(!canManage, _SectionCard(
                      key: const ValueKey('pos-settings-cash-drawer-card'),
                      title: context.l10n.cashDrawerSectionTitle,
                      icon: Icons.point_of_sale,
                      children: [
                        SwitchListTile(
                          key: const ValueKey('pos-settings-cash-drawer-switch'),
                          value: _cashDrawerEnabled,
                          contentPadding: EdgeInsets.zero,
                          title: Text(context.l10n.cashDrawerEnableTitle),
                          subtitle:
                              Text(context.l10n.cashDrawerEnableSubtitle),
                          onChanged: (v) =>
                              setState(() => _cashDrawerEnabled = v),
                        ),
                        if (_cashDrawerEnabled) ...[
                          const Divider(height: 16),
                          Text(
                            context.l10n.cashDrawerOpenTimingLabel,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          RadioGroup<String>(
                            groupValue: _cashDrawerOpenMode,
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _cashDrawerOpenMode = v);
                              }
                            },
                            child: Column(
                              children: [
                                RadioListTile<String>(
                                  key: const ValueKey(
                                      'pos-settings-cash-drawer-on-payment'),
                                  value: CashDrawerOpenMode.onPayment.wireValue,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(context
                                      .l10n.cashDrawerOpenOnPaymentTitle),
                                  subtitle: Text(context
                                      .l10n.cashDrawerOpenOnPaymentSubtitle),
                                ),
                                RadioListTile<String>(
                                  key: const ValueKey(
                                      'pos-settings-cash-drawer-on-print'),
                                  value: CashDrawerOpenMode.onPrint.wireValue,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                      context.l10n.cashDrawerOpenOnPrintTitle),
                                  subtitle: Text(context
                                      .l10n.cashDrawerOpenOnPrintSubtitle),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            context.l10n.cashDrawerCashOnlyNote,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: PosTheme.textSecondaryOf(context)),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (kIsWeb && WebSerialDrawer.isSupported)
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final messenger =
                                        ScaffoldMessenger.of(context);
                                    final msg = context
                                        .l10n.cashDrawerWebSerialConnected;
                                    final ok =
                                        await WebSerialDrawer.requestPort();
                                    if (!mounted || !ok) return;
                                    messenger.showSnackBar(
                                      SnackBar(content: Text(msg)),
                                    );
                                  },
                                  icon: const Icon(Icons.usb, size: 18),
                                  label: Text(context
                                      .l10n.cashDrawerConnectWebSerial),
                                ),
                              OutlinedButton.icon(
                                key: const ValueKey(
                                    'pos-settings-cash-drawer-test-button'),
                                onPressed: _testingCashDrawer
                                    ? null
                                    : () async {
                                        final messenger =
                                            ScaffoldMessenger.of(context);
                                        final successMsg =
                                            context.l10n.cashDrawerTestSuccess;
                                        setState(
                                            () => _testingCashDrawer = true);
                                        try {
                                          await ref
                                              .read(cashDrawerServiceProvider)
                                              .testOpen();
                                          if (!mounted) return;
                                          messenger.showSnackBar(
                                            SnackBar(content: Text(successMsg)),
                                          );
                                        } catch (e) {
                                          if (!mounted) return;
                                          messenger.showSnackBar(
                                            SnackBar(content: Text('$e')),
                                          );
                                        } finally {
                                          if (mounted) {
                                            setState(() =>
                                                _testingCashDrawer = false);
                                          }
                                        }
                                      },
                                icon: _testingCashDrawer
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.open_in_new, size: 18),
                                label: Text(context.l10n.cashDrawerTestOpen),
                              ),
                            ],
                          ),
                        ],
                      ],
                    )),
                    // ── Discount ──
                    _lock(lockSecurity, _SectionCard(
                      key: const ValueKey('pos-settings-discount-card'),
                      title: context.l10n.posSettingsScreenDiscount,
                      icon: Icons.sell_outlined,
                      children: [
                        if (lockSecurity && canManage) _noPermissionHint(),
                        SwitchListTile(
                          value: _requireDiscountReason,
                          contentPadding: EdgeInsets.zero,
                          title: Text(context
                              .l10n.posSettingsScreenRequireDiscountReason),
                          onChanged: (v) =>
                              setState(() => _requireDiscountReason = v),
                        ),
                        if (_discountPresets.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              context.l10n.posSettingsScreenQuickPresets(
                                _discountPresets
                                    .map((d) => d['label'])
                                    .join(', '),
                              ),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: PosTheme.textSecondaryOf(context)),
                            ),
                          ),
                      ],
                    )),
                    // ── Security ──
                    _lock(lockSecurity, _SectionCard(
                      key: const ValueKey('pos-settings-security-card'),
                      title: context.l10n.posSettingsScreenSecurity,
                      icon: Icons.lock_outline,
                      children: [
                        if (lockSecurity && canManage) _noPermissionHint(),
                        SwitchListTile(
                          value: _requirePinForPos,
                          contentPadding: EdgeInsets.zero,
                          title:
                              Text(context.l10n.posSettingsScreenRequirePin),
                          subtitle:
                              Text(context.l10n.posSettingsScreenPinSubtitle),
                          onChanged: (v) =>
                              setState(() => _requirePinForPos = v),
                        ),
                      ],
                    )),
                    // ── Table Sessions ──
                    // The one section here that is *not* backend-backed: it is
                    // a per-terminal display preference, saved the moment it is
                    // toggled (see pos_ui_prefs_provider.dart) and therefore
                    // not part of this screen's "Save" payload.
                    // ── Display (device-local, saved immediately) ──
                    _SectionCard(
                      title: context.l10n.posSettingsScreenDisplay,
                      icon: Icons.visibility_outlined,
                      children: [
                        SwitchListTile(
                          value: ref.watch(showLanguageSwitcherProvider),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              context.l10n.posSettingsScreenShowLanguageButton),
                          subtitle: Text(context
                              .l10n.posSettingsScreenShowLanguageButtonHint),
                          onChanged: (v) => ref
                              .read(showLanguageSwitcherProvider.notifier)
                              .set(v),
                        ),
                      ],
                    ),
                    _SectionCard(
                      title: context.l10n.posSettingsScreenTableSessions,
                      icon: Icons.table_restaurant_outlined,
                      children: [
                        SwitchListTile(
                          value: ref.watch(showTableSessionNewOrderProvider),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              context.l10n.posSettingsScreenShowNewOrderButton),
                          subtitle: Text(context
                              .l10n.posSettingsScreenShowNewOrderButtonHint),
                          onChanged: (v) => ref
                              .read(showTableSessionNewOrderProvider.notifier)
                              .set(v),
                        ),
                      ],
                    ),
                    // ── Limits live in "Company & store settings" ──
                    if (canOpenStoreSettings)
                      _SectionCard(
                        title: context.l10n.storeSettingsTitle,
                        icon: Icons.admin_panel_settings_outlined,
                        children: [
                          Text(context.l10n.settingsLimitsMoved, style: const TextStyle(fontSize: 12)),
                          ListTile(
                            key: const ValueKey('settings-limits-link'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.storefront_outlined),
                            title: Text(context.l10n.storeSettingsTitle),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: openStoreSettings,
                          ),
                        ],
                      ),
                    // ── Kitchen Display ──
                    _lock(!canManage, _SectionCard(
                      title: context.l10n.posSettingsScreenKitchenDisplay,
                      icon: Icons.dining_outlined,
                      children: [
                        SwitchListTile(
                          key: const ValueKey('pos-settings-kitchen-send'),
                          value: _kitchenSendEnabled,
                          contentPadding: EdgeInsets.zero,
                          title: Text(context.l10n.settingsKitchenSendTitle),
                          subtitle: Text(context.l10n.settingsKitchenSendHint),
                          // a general setting: only for who may change those (PUT /api/settings/general)
                          onChanged: lockKitchenSend
                              ? null
                              : (v) => setState(() => _kitchenSendEnabled = v),
                        ),
                        SwitchListTile(
                          value: _enableKitchenDisplay,
                          contentPadding: EdgeInsets.zero,
                          title: Text(context
                              .l10n.posSettingsScreenEnableKitchenDisplay),
                          subtitle: Text(
                              context.l10n.posSettingsScreenKitchenSubtitle),
                          onChanged: (v) =>
                              setState(() => _enableKitchenDisplay = v),
                        ),
                      ],
                    )),
                    // ── Stock Alerts ──
                    _lock(!canManage, _SectionCard(
                      title: context.l10n.posSettingsScreenStockAlerts,
                      icon: Icons.inventory_2_outlined,
                      children: [
                        SwitchListTile(
                          value: _lowStockAlert,
                          contentPadding: EdgeInsets.zero,
                          title:
                              Text(context.l10n.posSettingsScreenLowStockAlert),
                          onChanged: (v) => setState(() => _lowStockAlert = v),
                        ),
                        if (_lowStockAlert)
                          _textField(_lowStockAlertEmailCtl,
                              context.l10n.posSettingsScreenAlertEmailLabel,
                              keyboardType: TextInputType.emailAddress),
                      ],
                    )),
                    // ── Loyalty ──
                    _lock(lockLoyalty, _SectionCard(
                      key: const ValueKey('pos-settings-loyalty-card'),
                      title: context.l10n.posSettingsScreenLoyalty,
                      icon: Icons.card_giftcard_outlined,
                      children: [
                        if (lockLoyalty && canManage) _noPermissionHint(),
                        SwitchListTile(
                          value: _loyaltyEnabled,
                          contentPadding: EdgeInsets.zero,
                          title:
                              Text(context.l10n.posSettingsScreenLoyaltyEnabled),
                          subtitle: Text(context
                              .l10n.posSettingsScreenLoyaltyEnabledSubtitle),
                          onChanged: (v) => setState(() => _loyaltyEnabled = v),
                        ),
                        if (_loyaltyEnabled) ...[
                          _textField(_loyaltyEarnRateCtl,
                              context.l10n.posSettingsScreenLoyaltyEarnRateLabel,
                              keyboardType: TextInputType.number),
                          _textField(
                              _loyaltyMinRedeemPointsCtl,
                              context
                                  .l10n.posSettingsScreenLoyaltyMinRedeemLabel,
                              keyboardType: TextInputType.number),
                          SwitchListTile(
                            value: _loyaltyCombinedRedeemEnabled,
                            contentPadding: EdgeInsets.zero,
                            title: Text(context.l10n
                                .posSettingsScreenLoyaltyCombinedRedeemLabel),
                            subtitle: Text(context.l10n
                                .posSettingsScreenLoyaltyCombinedRedeemSubtitle),
                            onChanged: (v) => setState(
                                () => _loyaltyCombinedRedeemEnabled = v),
                          ),
                        ],
                      ],
                    )),
                    // ── Profit & Loss ──
                    _SectionCard(
                      key: const ValueKey('pos-settings-profit-mode-card'),
                      title: context.l10n.posSettingsProfitModeTitle,
                      icon: Icons.trending_up_outlined,
                      children: [
                        DropdownButtonFormField<String>(
                          key: const ValueKey('pos-settings-profit-mode'),
                          initialValue: _profitCalculationMode,
                          decoration: InputDecoration(
                            labelText: context.l10n.profitModeLabel,
                            helperText:
                                context.l10n.posSettingsProfitModeSubtitle,
                            helperMaxLines: 2,
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'COGS',
                              child: Text(context.l10n.profitModeCogs),
                            ),
                            DropdownMenuItem(
                              value: 'PURCHASES',
                              child: Text(context.l10n.profitModePurchases),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _profitCalculationMode = v);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        key: const ValueKey('pos-settings-save'),
                        onPressed: _saving || !canManage ? null : _save,
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save),
                        label: Text(_saving
                            ? context.l10n.posSettingsScreenSaving
                            : context.l10n.posSettingsScreenSaveAll),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PosTheme.primaryGreen,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
    bool enabled = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        enabled: enabled,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _dropdownField(
    String label,
    String value,
    List<String> options,
    ValueChanged<String?> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        value: value,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: options
            .map((o) => DropdownMenuItem(value: o, child: Text(o)))
            .toList(),
        onChanged: onChanged,
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    super.key,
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
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: PosTheme.primaryGreenDark),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: PosTheme.textPrimaryOf(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}
