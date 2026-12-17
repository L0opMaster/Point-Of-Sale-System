import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/utils/l10n_extensions.dart';

enum _Kind { number, whole, flag, text }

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

  bool get _canEditCompany => ref.read(storePolicyProvider).allStoresAccess;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _storeError = null;
    });
    final api = ref.read(apiServiceProvider);
    final int? storeId = StoreScopedReads.currentStoreId;
    // Load store and company settings independently so a missing single store never blocks company defaults.
    try {
      _store = await api.get<Map<String, dynamic>>('/api/settings/store',
          queryParameters: storeId == null ? null : <String, dynamic>{'storeId': storeId});
    } catch (e) {
      _store = null;
      _storeError = '$e';
    }
    if (_canEditCompany) {
      try {
        final company = await api.get<Map<String, dynamic>>('/api/settings/company');
        _company = ((company['values'] as Map?) ?? const {}).cast<String, dynamic>();
      } catch (e) {
        _company = null;
        _error = '$e';
      }
    }
    _fill();
    if (!mounted) return;
    setState(() => _loading = false);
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
      default:
        return t;
    }
  }

  Future<void> _saveStore() async {
    final fields = _fields();
    final values = <String, Object?>{};
    final clear = <String>[];
    try {
      for (final s in _settings) {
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
    } on FormatException {
      setState(() => _error = context.l10n.storeSettingsLoadFailed);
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
    if (s.kind == _Kind.flag) {
      return SwitchListTile(
        key: ValueKey('company-setting-${s.key}'),
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: _companyFlag[s.key] ?? true,
        onChanged: (v) => setState(() => _companyFlag[s.key] = v),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: ValueKey('company-setting-${s.key}'),
        controller: _companyCtl[s.key],
        keyboardType: s.kind == _Kind.text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
  }

  Widget _storeField(_Setting s) {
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
    final Widget editor = s.kind == _Kind.flag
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
    return Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [editor, status]));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.storeSettingsTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_store == null && !(_canEditCompany && _company != null))
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text((_storeError ?? _error) == null ? l10n.storeSettingsLoadFailed : l10n.storeSettingsChooseStore, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: Text(l10n.commonRetry)),
                    ]),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: PosTheme.errorRed))),
                    if (_canEditCompany && _company != null)
                      _section(
                        l10n.storeSettingsCompanySection,
                        l10n.storeSettingsCompanyHint,
                        [for (final s in _settings) _companyField(s)],
                        FilledButton(key: const ValueKey('company-settings-save'), onPressed: _saving ? null : _saveCompany, child: Text(l10n.storeSettingsSave)),
                        key: const ValueKey('company-settings-section'),
                      ),
                    if (_store != null)
                      _section(
                        l10n.storeSettingsThisStore('${_store!['storeName'] ?? ''}'),
                        null,
                        [for (final s in _settings) _storeField(s)],
                        FilledButton(key: const ValueKey('store-settings-save'), onPressed: _saving ? null : _saveStore, child: Text(l10n.storeSettingsSave)),
                        key: const ValueKey('store-settings-section'),
                      )
                    else if (_storeError != null)
                      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(l10n.storeSettingsChooseStore)),
                  ],
                ),
    );
  }
}
