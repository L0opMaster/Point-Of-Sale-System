import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/providers/store_theme_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/settings_access.dart';

enum _Kind { number, whole, flag, text, color }

class _Setting {
  const _Setting(this.key, this.kind);
  final String key;
  final _Kind kind;
}

/// The settings that can differ per store, in the order they are shown. The company has a value for each of them except the tax-id line.
const List<_Setting> _settings = <_Setting>[
  _Setting('discountLimitPercent', _Kind.number),
  _Setting('cashOutLimit', _Kind.number),
  _Setting('refundApprovalLimit', _Kind.number),
  _Setting('unassignedTicketAlertHours', _Kind.whole),
  _Setting('heldTicketStaleTimeoutMinutes', _Kind.whole),
  _Setting('requireShiftForSales', _Kind.flag),
  _Setting('displayName', _Kind.text),
  _Setting('address', _Kind.text),
  _Setting('phone', _Kind.text),
  _Setting('taxIdLine', _Kind.text),
  _Setting('receiptFooter', _Kind.text),
  // store-only: the prefix of the store's own document numbers (the company has none)
  _Setting('invoicePrefix', _Kind.text),
  // store-only: the store's theme colour (the app's primary colour on this store's terminals)
  _Setting('primaryColor', _Kind.color),
];

/// The colours offered in the Theme Color selector (any other "#RRGGBB" can be typed).
const List<(String hex, String key)> _colorPresets = <(String, String)>[
  ('#00897B', 'teal'),
  ('#1E88E5', 'blue'),
  ('#E53935', 'red'),
  ('#FB8C00', 'orange'),
  ('#8E24AA', 'purple'),
  ('#263238', 'dark'),
];

/// Settings at two levels: "Company" (what every store inherits; shown only to a user who may use every store) and "This store: <name>"
/// (this store's own values). Each store field says whether it is inherited from the company or the store's own, and a store value can be
/// cleared back to "use the company value". Empty text means inherit.
class StoreSettingsScreen extends ConsumerStatefulWidget {
  const StoreSettingsScreen({super.key});

  @override
  ConsumerState<StoreSettingsScreen> createState() => _StoreSettingsScreenState();
}

class _StoreSettingsScreenState extends ConsumerState<StoreSettingsScreen> {
  static const Set<String> _heldTicketKeys = <String>{
    'unassignedTicketAlertHours',
    'heldTicketStaleTimeoutMinutes',
  };

  Map<String, dynamic>? _store; // GET /api/settings/store
  Map<String, dynamic>? _company; // GET /api/settings/company ('values')
  String? _error;
  String? _storeError;
  bool _loading = true;
  bool _saving = false;

  final Map<String, TextEditingController> _storeCtl = {};
  final Map<String, TextEditingController> _companyCtl = {};
  final Map<String, bool> _storeFlag = {};
  final Map<String, bool> _companyFlag = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    for (final c in [..._storeCtl.values, ..._companyCtl.values]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _plain(Object? v) {
    if (v == null) return '';
    if (v is num && v == v.roundToDouble()) return v.toInt().toString();
    return '$v';
  }

  Map<String, dynamic> _fields() => ((_store?['fields'] as Map?) ?? const {}).cast<String, dynamic>();

  /// The company section: the company defaults permission AND the all-stores scope (the server's top-management rule for these values).
  bool get _canEditCompany =>
      ref.read(storePolicyProvider).allStoresAccess && SettingsAccess.canChangeCompanyDefaults(ref.read(currentUserProvider));

  /// This store's own values: SETTINGS_STORE_MANAGE.
  bool get _canEditStore => SettingsAccess.canManageStore(ref.read(currentUserProvider));

  /// The three approval limits need SETTINGS_LIMITS_MANAGE on top of the permission of the section they are in.
  bool get _canEditLimits => SettingsAccess.canChangeLimits(ref.read(currentUserProvider));

  static const Set<String> _limitKeys = <String>{'discountLimitPercent', 'cashOutLimit', 'refundApprovalLimit'};

  /// Visible but not editable: a field the user may not change (the server would refuse it with 403).
  Widget _lock(bool locked, Widget child) => locked ? ExcludeFocus(child: IgnorePointer(child: Opacity(opacity: 0.6, child: child))) : child;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _storeError = null;
    });
    final api = ref.read(apiServiceProvider);
    final int? storeId = StoreScopedReads.currentStoreId;

    // Load store settings and company defaults independently so top management
    // viewing "All stores" can still edit Company defaults even when no single
    // store is picked yet.
    try {
      _store = await api.get<Map<String, dynamic>>(
        '/api/settings/store',
        queryParameters:
            storeId == null ? null : <String, dynamic>{'storeId': storeId},
      );
    } catch (e) {
      _store = null;
      _storeError = e is ApiException ? e.message : '$e';
    }

    if (_canEditCompany) {
      try {
        final company =
            await api.get<Map<String, dynamic>>('/api/settings/company');
        _company =
            ((company['values'] as Map?) ?? const {}).cast<String, dynamic>();
      } catch (e) {
        _company = null;
        _error = e is ApiException ? e.message : '$e';
      }
    }

    _fill();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  String _storeErrorDisplay(BuildContext context) {
    final l10n = context.l10n;
    final err = _storeError;
    if (err == null || err.isEmpty) return l10n.storeSettingsLoadFailed;
    final lower = err.toLowerCase();
    if (lower.contains('choose a store') ||
        lower.contains('select a store') ||
        lower.contains('storeid')) {
      return l10n.storeSettingsChooseStore;
    }
    return err;
  }

  void _fill() {
    final fields = _fields();
    for (final s in _settings) {
      final f = (fields[s.key] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      if (s.kind == _Kind.flag) {
        _storeFlag[s.key] = (f['effective'] as bool?) ?? true;
      } else {
        // an inherited value is shown in the box (greyed by the status line), the store's own value is the box's text
        (_storeCtl[s.key] ??= TextEditingController()).text = f['inherited'] == true ? '' : _plain(f['value']);
      }
      if (_company != null && _company!.containsKey(s.key)) {
        if (s.kind == _Kind.flag) {
          _companyFlag[s.key] = (_company![s.key] as bool?) ?? true;
        } else {
          (_companyCtl[s.key] ??= TextEditingController()).text = _plain(_company![s.key]);
        }
      }
    }
  }

  String _label(BuildContext context, String key) {
    final l = context.l10n;
    switch (key) {
      case 'discountLimitPercent':
        return l.storeSettingDiscountLimit;
      case 'cashOutLimit':
        return l.storeSettingCashOutLimit;
      case 'refundApprovalLimit':
        return l.storeSettingRefundLimit;
      case 'unassignedTicketAlertHours':
        return l.storeSettingAlertHours;
      case 'heldTicketStaleTimeoutMinutes':
        return l.storeSettingStaleTimeout;
      case 'requireShiftForSales':
        return l.storeSettingRequireShift;
      case 'displayName':
        return l.storeSettingDisplayName;
      case 'address':
        return l.storeSettingAddress;
      case 'phone':
        return l.storeSettingPhone;
      case 'taxIdLine':
        return l.storeSettingTaxIdLine;
      case 'invoicePrefix':
        return l.storeSettingInvoicePrefix;
      case 'primaryColor':
        return l.storeSettingThemeColor;
      default:
        return l.storeSettingFooter;
    }
  }

  String _show(BuildContext context, Object? v) {
    if (v is bool) return v ? context.l10n.storeSettingsOn : context.l10n.storeSettingsOff;
    return _plain(v);
  }

  /// "Company value: X", or "Not set" for a setting the company has no value for (the tax-id line, the document number prefix).
  String _inheritedText(BuildContext context, String key, Object? company) {
    final empty = company == null || (company is String && company.trim().isEmpty);
    if (!empty) return context.l10n.storeSettingsInherited(_show(context, company));
    return key == 'invoicePrefix' ? context.l10n.storeSettingsNotSetPrefix : context.l10n.storeSettingsNotSet;
  }

  Object? _parse(_Setting s, String text) {
    final t = text.trim();
    switch (s.kind) {
      case _Kind.number:
        return num.parse(t);
      case _Kind.whole:
        return int.parse(t);
      case _Kind.color:
        final color = parseHexColor(t);
        if (color == null) throw const FormatException('color');
        return colorToHex(color);
      default:
        return t;
    }
  }

  String _presetName(BuildContext context, String key) {
    final l = context.l10n;
    switch (key) {
      case 'teal':
        return l.storeSettingColorTeal;
      case 'blue':
        return l.storeSettingColorBlue;
      case 'red':
        return l.storeSettingColorRed;
      case 'orange':
        return l.storeSettingColorOrange;
      case 'purple':
        return l.storeSettingColorPurple;
      default:
        return l.storeSettingColorDark;
    }
  }

  /// Theme Color: a dropdown of preset colours, plus a hex box for any other. Both edit the same text (empty = the app's default colour).
  Widget _colorEditor(_Setting s, String label) {
    final controller = _storeCtl[s.key] ??= TextEditingController();
    final current = controller.text.trim().toUpperCase();
    final isPreset = _colorPresets.any((p) => p.$1 == current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('store-setting-color-preset-$current'),
          initialValue: isPreset ? current : 'custom',
          isExpanded: true,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          items: [
            for (final (hex, key) in _colorPresets)
              DropdownMenuItem(
                value: hex,
                child: Row(children: [
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                        color: parseHexColor(hex), shape: BoxShape.circle, border: Border.all(color: Colors.black26)),
                  ),
                  const SizedBox(width: 10),
                  Text(_presetName(context, key)),
                ]),
              ),
            DropdownMenuItem(value: 'custom', child: Text(context.l10n.storeSettingColorCustom)),
          ],
          onChanged: (v) {
            if (v == null || v == 'custom') return;
            setState(() => controller.text = v);
          },
        ),
        const SizedBox(height: 8),
        TextField(
          key: ValueKey('store-setting-${s.key}'),
          controller: controller,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: context.l10n.storeSettingColorHint,
            border: const OutlineInputBorder(),
            prefixIcon: Padding(
              padding: const EdgeInsets.all(12),
              child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                      color: parseHexColor(controller.text) ?? Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black26))),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _saveStore() async {
    final fields = _fields();
    final values = <String, Object?>{};
    final clear = <String>[];
    try {
      for (final s in _settings) {
        if (_limitKeys.contains(s.key) && !_canEditLimits) continue; // not theirs to change (and never sent: the server would refuse the call)
        final f = (fields[s.key] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
        if (s.kind == _Kind.flag) {
          final now = _storeFlag[s.key] ?? true;
          if (now != ((f['effective'] as bool?) ?? true)) values[s.key] = now;
          continue;
        }
        final text = _storeCtl[s.key]?.text.trim() ?? '';
        final own = f['inherited'] == true ? '' : _plain(f['value']);
        if (text == own) continue;
        if (text.isEmpty) {
          clear.add(s.key); // emptied: inherit again
        } else {
          values[s.key] = _parse(s, text);
        }
      }
    } on FormatException catch (e) {
      setState(() => _error = e.message == 'color' ? context.l10n.storeSettingColorInvalid : context.l10n.storeSettingsLoadFailed);
      return;
    }
    await _send('/api/settings/store', <String, Object?>{'values': values, if (clear.isNotEmpty) 'clear': clear}, store: true);
  }

  Future<void> _clearOne(String key) async {
    await _send('/api/settings/store', <String, Object?>{'values': <String, Object?>{}, 'clear': <String>[key]}, store: true);
  }

  Future<void> _saveCompany() async {
    final values = <String, Object?>{};
    try {
      for (final s in _settings) {
        if (_limitKeys.contains(s.key) && !_canEditLimits) continue;
        if (_company == null || !_company!.containsKey(s.key)) continue;
        if (s.kind == _Kind.flag) {
          final now = _companyFlag[s.key] ?? true;
          if (now != ((_company![s.key] as bool?) ?? true)) values[s.key] = now;
          continue;
        }
        final text = _companyCtl[s.key]?.text.trim() ?? '';
        if (text == _plain(_company![s.key]) || text.isEmpty) continue;
        values[s.key] = _parse(s, text);
      }
    } on FormatException {
      setState(() => _error = context.l10n.storeSettingsLoadFailed);
      return;
    }
    await _send('/api/settings/company', <String, Object?>{'values': values}, store: false);
  }

  Future<void> _send(String path, Map<String, Object?> body, {required bool store}) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final api = ref.read(apiServiceProvider);
      final int? storeId = StoreScopedReads.currentStoreId;
      final result = await api.put<Map<String, dynamic>>(path, data: body,
          queryParameters: store && storeId != null ? <String, dynamic>{'storeId': storeId} : null);
      if (store) {
        _store = result;
        // this screen edits the store the app is working in: its colour applies at once (and is cached for the next start)
        final colour = ((result['fields'] as Map?)?['primaryColor'] as Map?)?['value'];
        unawaited(ref.read(storeThemeColorProvider.notifier).apply(parseHexColor(colour is String ? colour : null)));
      } else {
        // the company answer is its values; the stores that inherit them now show the new value
        _company = ((result['values'] as Map?) ?? _company ?? const {}).cast<String, dynamic>();
        await _load();
        if (!mounted) return;
      }
      _fill();
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.storeSettingsSaved)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _saving = false;
      });
    }
  }

  Widget _section(String title, String? hint, List<Widget> children, Widget saveButton, {Key? key}) {
    return Container(
      key: key,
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
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          if (hint != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(hint, style: const TextStyle(fontSize: 12))),
          const SizedBox(height: 12),
          ...children,
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: saveButton),
        ],
      ),
    );
  }

  Widget _companyField(_Setting s) {
    if (_company == null || !_company!.containsKey(s.key)) return const SizedBox.shrink();
    final label = _label(context, s.key);
    final bool limitLocked = _limitKeys.contains(s.key) && !_canEditLimits;
    if (s.kind == _Kind.flag) {
      return _lock(
        limitLocked,
        SwitchListTile(
          key: ValueKey('company-setting-${s.key}'),
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: _companyFlag[s.key] ?? true,
          onChanged: (v) => setState(() => _companyFlag[s.key] = v),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _lock(
          limitLocked,
          TextField(
            key: ValueKey('company-setting-${s.key}'),
            controller: _companyCtl[s.key],
            keyboardType: s.kind == _Kind.text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          ),
        ),
        if (limitLocked) _noPermissionHint('company-setting-locked-${s.key}'),
      ]),
    );
  }

  Widget _noPermissionHint(String key) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(context.l10n.settingsNoPermissionToChange,
            key: ValueKey(key), style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
      );

  Widget _storeField(_Setting s) {
    final bool limitLocked = _limitKeys.contains(s.key) && !_canEditLimits;
    final f = (_fields()[s.key] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final inherited = f['inherited'] == true;
    final label = _label(context, s.key);
    final status = Row(
      key: ValueKey('store-setting-status-${s.key}'),
      children: [
        Expanded(
          child: Text(
            inherited ? _inheritedText(context, s.key, f['company']) : context.l10n.storeSettingsOwn,
            style: TextStyle(fontSize: 12, color: inherited ? PosTheme.textSecondaryOf(context) : PosTheme.primaryGreenDark),
          ),
        ),
        if (!inherited)
          TextButton(
            key: ValueKey('store-setting-clear-${s.key}'),
            onPressed: _saving ? null : () => _clearOne(s.key),
            child: Text(context.l10n.storeSettingsUseCompany),
          ),
      ],
    );
    final Widget editor = s.kind == _Kind.color
        ? _colorEditor(s, label)
        : s.kind == _Kind.flag
        ? SwitchListTile(
            key: ValueKey('store-setting-${s.key}'),
            contentPadding: EdgeInsets.zero,
            title: Text(label),
            value: _storeFlag[s.key] ?? true,
            onChanged: (v) => setState(() => _storeFlag[s.key] = v),
          )
        : TextField(
            key: ValueKey('store-setting-${s.key}'),
            controller: _storeCtl[s.key],
            keyboardType: s.kind == _Kind.text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: label,
              hintText: inherited ? _show(context, f['company']) : null,
              helperText: s.key == 'invoicePrefix' ? context.l10n.storeSettingInvoicePrefixHint : null,
              border: const OutlineInputBorder(),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _lock(!_canEditStore || limitLocked, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [editor, status])),
        if (limitLocked && _canEditStore) _noPermissionHint('store-setting-locked-${s.key}'),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bool showHeldTicketSettings =
        ref.watch(activeStoreFeaturesProvider).openTickets;
    final List<_Setting> visibleStoreSettings = <_Setting>[
      for (final s in _settings)
        if (showHeldTicketSettings || !_heldTicketKeys.contains(s.key)) s,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.storeSettingsTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_store == null && (!(_canEditCompany && _company != null)))
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_storeErrorDisplay(context),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: Text(l10n.commonRetry)),
                    ]),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_error != null)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(_error!,
                              style:
                                  const TextStyle(color: PosTheme.errorRed))),
                    if (_canEditCompany && _company != null)
                      _section(
                        l10n.storeSettingsCompanySection,
                        l10n.storeSettingsCompanyHint,
                        [for (final s in _settings) _companyField(s)],
                        FilledButton(
                            key: const ValueKey('company-settings-save'),
                            onPressed: _saving || !_canEditCompany
                                ? null
                                : _saveCompany,
                            child: Text(l10n.storeSettingsSave)),
                        key: const ValueKey('company-settings-section'),
                      ),
                    if (_store != null)
                      _section(
                        l10n.storeSettingsThisStore(
                            '${_store!['storeName'] ?? ''}'),
                        null,
                        [for (final s in visibleStoreSettings) _storeField(s)],
                        FilledButton(
                            key: const ValueKey('store-settings-save'),
                            onPressed:
                                _saving || !_canEditStore ? null : _saveStore,
                            child: Text(l10n.storeSettingsSave)),
                        key: const ValueKey('store-settings-section'),
                      )
                    else if (_storeError != null)
                      Card(
                        key: const ValueKey('store-settings-unavailable'),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              const Icon(Icons.storefront_outlined,
                                  color: PosTheme.warningAmber),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Text(_storeErrorDisplay(context))),
                              TextButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh, size: 18),
                                label: Text(l10n.commonRetry),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
