import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../../core/format/currency.dart' show currencyCodeProvider;
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'settings_api.dart';

/// Company Settings - the settings of the whole business, ported from the POS's Settings modules for the desktop: the company profile,
/// general parameters, taxes, the defaults every store inherits, and the currencies, as cards side by side. Each card reads and saves its
/// own endpoint with its own rights (a card the user may only view is read-only; one they may not view is left out). POS Settings - printers,
/// layout, the device's own options - stay on the device.
class CompanySettingsScreen extends ConsumerWidget {
  const CompanySettingsScreen({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool allStores = ref.watch(canSwitchStoreProvider);
    bool any(final List<String> p) => me?.canAny(p) ?? false;
    final cards = <Widget>[
      if (any(const ['SETTINGS_COMPANY_VIEW', 'SETTINGS_COMPANY_MANAGE']))
        _RecordCard(
          id: 'profile',
          title: 'Company profile',
          icon: Icons.business,
          path: '/api/settings/company-profile',
          canSave: allStores && any(const ['SETTINGS_COMPANY_MANAGE']),
          fullSubmit: true,
          fields: const [
            _F('businessName', 'Business name', SettingKind.text),
            _F('phone', 'Phone', SettingKind.text),
            _F('address', 'Address', SettingKind.text),
            _F('website', 'Website', SettingKind.text),
            _F('logoUrl', 'Logo URL', SettingKind.text),
            _F('receiptFooter', 'Receipt footer', SettingKind.text),
          ],
        ),
      if (any(const ['SETTINGS_GENERAL_VIEW', 'SETTINGS_GENERAL_MANAGE']))
        _RecordCard(
          id: 'general',
          title: 'General',
          icon: Icons.tune,
          path: '/api/settings/general',
          canSave: allStores && any(const ['SETTINGS_GENERAL_MANAGE']),
          fields: const [
            _F('defaultLanguage', 'Default language', SettingKind.text, choices: {'en': 'English', 'km': 'Khmer'}),
            _F('currency', 'Main currency (code)', SettingKind.text),
            _F('requireShiftForSales', 'Sales need an open shift', SettingKind.flag),
            _F('showKhqr', 'Show the KHQR code on receipts', SettingKind.flag),
          ],
        ),
      if (any(const ['SETTINGS_TAX_VIEW', 'SETTINGS_TAX_MANAGE']))
        _RecordCard(
          id: 'tax',
          title: 'Taxes',
          icon: Icons.request_quote_outlined,
          path: '/api/settings/tax',
          canSave: allStores && any(const ['SETTINGS_TAX_MANAGE']),
          fields: const [
            _F('taxEnabled', 'Charge tax', SettingKind.flag),
            _F('taxRate', 'Tax rate (%)', SettingKind.number, isPercentFraction: true),
            _F('showTax', 'Show tax on receipts', SettingKind.flag),
            _F('globalTaxModeEnabled', 'One rate for the whole sale', SettingKind.flag),
            _F('itemTaxModeEnabled', 'A rate per item', SettingKind.flag),
          ],
        ),
      // the defaults are Top Management's (the server refuses anyone without all-stores access)
      if (allStores && any(const ['SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE', 'SETTINGS_COMPANY_DEFAULTS_MANAGE']))
        _RecordCard(
          id: 'defaults',
          title: 'Store defaults',
          subtitle: 'What every store uses unless its Store Settings say otherwise',
          icon: Icons.rule,
          path: '/api/settings/company',
          wrap: 'values',
          canSave: any(const ['SETTINGS_COMPANY_DEFAULTS_MANAGE']),
          lockedKeys: any(const ['SETTINGS_LIMITS_MANAGE']) ? const {} : const {'discountLimitPercent', 'cashOutLimit', 'refundApprovalLimit'},
          fields: [for (final d in companyDefaultSettings) _F(d.key, d.label, d.kind)],
        ),
      if (any(const ['SETTINGS_CURRENCIES_VIEW', 'SETTINGS_CURRENCIES_MANAGE'])) _CurrenciesCard(canManage: allStores && any(const ['SETTINGS_CURRENCIES_MANAGE'])),
    ];
    if (cards.isEmpty) {
      return const DataView(filters: [], child: DataViewMessage(icon: Icons.lock_outline, title: 'No company setting you may view'));
    }
    return LayoutBuilder(
      builder: (context, c) {
        final double width = c.maxWidth >= 1200 ? (c.maxWidth - 40 - 16) / 2 : c.maxWidth - 40;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Wrap(spacing: 16, runSpacing: 16, children: [for (final w in cards) SizedBox(width: width, child: w)]),
        );
      },
    );
  }
}

class _F {
  const _F(this.key, this.label, this.kind, {this.choices, this.isPercentFraction = false});

  final String key;
  final String label;
  final SettingKind kind;

  /// A fixed set of values (value -> label).
  final Map<String, String>? choices;

  /// Backend stores a fraction (e.g. `0.10` for 10%) while the UI edits a percentage (`0..100`).
  final bool isPercentFraction;
}

/// One settings record: its fields in a two-column grid and a Save that sends only what changed (every PUT keeps a field not sent).
class _RecordCard extends ConsumerStatefulWidget {
  const _RecordCard({required this.id, required this.title, required this.icon, required this.path, required this.fields, required this.canSave, this.wrap, this.subtitle, this.lockedKeys = const {}, this.fullSubmit = false});

  final String id;
  final String title;
  final String? subtitle;
  final IconData icon;
  final String path;
  final List<_F> fields;
  final bool canSave;
  final Set<String> lockedKeys;
  final bool fullSubmit;

  /// The record sits under this key ({values: {...}}), read and sent so.
  final String? wrap;

  @override
  ConsumerState<_RecordCard> createState() => _RecordCardState();
}

class _RecordCardState extends ConsumerState<_RecordCard> {
  Map<String, Object?>? _loaded;

  /// The record [_loaded] was taken from: a fresh read (after a save) is taken again, the same one is not.
  Map<String, dynamic>? _source;
  final Map<String, Object?> _edits = {};
  final Map<String, TextEditingController> _text = {};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  static String _formatPercent(num fraction) {
    final double pct = (fraction * 100).toDouble();
    return pct == pct.roundToDouble() ? '${pct.round()}' : pct.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  void _take(final Map<String, dynamic> record) {
    final Map<String, dynamic> m = widget.wrap == null ? record : (record[widget.wrap] is Map<String, dynamic> ? record[widget.wrap] as Map<String, dynamic> : const {});
    _loaded = {
      for (final f in widget.fields)
        f.key: (f.isPercentFraction && m[f.key] is num) ? _formatPercent(m[f.key] as num) : m[f.key],
    };
    _edits.clear();
    for (final f in widget.fields) {
      if (f.kind != SettingKind.flag && f.choices == null) {
        final Object? display = _loaded![f.key];
        (_text[f.key] ??= TextEditingController()).text = display == null ? '' : '$display';
      }
    }
  }

  Object? _current(final _F f) => _edits.containsKey(f.key) ? _edits[f.key] : _loaded?[f.key];

  Future<void> _save() async {
    final Map<String, Object?> changed = {};
    for (final f in widget.fields) {
      Object? v;
      if (f.kind == SettingKind.flag || f.choices != null) {
        if (!_edits.containsKey(f.key)) continue;
        v = _edits[f.key];
      } else {
        final String t = _text[f.key]!.text.trim();
        if (t == '${_loaded?[f.key] ?? ''}') continue;
        if (f.kind == SettingKind.number || f.kind == SettingKind.whole) {
          final num? n = f.kind == SettingKind.whole ? int.tryParse(t) : double.tryParse(t);
          if (n == null || n < 0) return setState(() => _error = '${f.label}: enter a number of zero or more.');
          if (f.isPercentFraction) {
            if (n > 100) return setState(() => _error = '${f.label}: enter a percentage between 0 and 100.');
            v = n / 100.0;
          } else {
            v = n;
          }
        } else {
          v = t;
        }
      }
      changed[f.key] = v;
    }
    if (changed.isEmpty) return setState(() => _error = 'Nothing changed.');
    final Map<String, Object?> payload = widget.fullSubmit
        ? <String, Object?>{
            for (final MapEntry(:key, :value) in (_source ?? const <String, dynamic>{}).entries)
              if (key != 'id') key: value,
            for (final f in widget.fields)
              f.key: changed.containsKey(f.key)
                  ? changed[f.key]
                  : (f.kind != SettingKind.flag && f.choices == null ? _text[f.key]!.text.trim() : _current(f)),
          }
        : changed;
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await putSettings(ref.read(authServiceProvider), widget.path, widget.wrap == null ? payload : {widget.wrap!: payload});
      ref.invalidate(settingsRecordProvider(widget.path));
      if (widget.path == '/api/settings/general') {
        ref.invalidate(currencyCodeProvider);
      }
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('${widget.title} saved')));
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<Map<String, dynamic>> record = ref.watch(settingsRecordProvider(widget.path));
    return FormSection(
      key: ValueKey('settings-card-${widget.id}'),
      title: widget.title,
      icon: widget.icon,
      trailing: widget.canSave
          ? FilledButton.icon(
              key: ValueKey('settings-save-${widget.id}'),
              onPressed: _saving || !record.hasValue ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Save'),
            )
          : const Chip(label: Text('View only')),
      child: record.when(
        loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => Row(
          children: [
            Expanded(child: Text(apiErrorText(e), style: TextStyle(color: Theme.of(context).colorScheme.error))),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () => ref.invalidate(settingsRecordProvider(widget.path)),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Retry'),
            ),
          ],
        ),
        data: (r) {
          if (!identical(r, _source)) {
            _source = r;
            _take(r);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (widget.subtitle != null) ...[Text(widget.subtitle!, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)), const SizedBox(height: 12)],
            FieldGrid(children: [
              for (final f in widget.fields)
                if (f.kind == SettingKind.flag)
                  SwitchListTile(
                    key: ValueKey('setting-${widget.id}-${f.key}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(f.label),
                    value: _current(f) == true,
                    onChanged: widget.canSave
                        ? (v) => setState(() {
                              _edits[f.key] = v;
                              // Keep taxEnabled, globalTaxModeEnabled and itemTaxModeEnabled consistent (matches POS).
                              if (f.key == 'taxEnabled') {
                                if (!v) {
                                  _edits['globalTaxModeEnabled'] = false;
                                  _edits['itemTaxModeEnabled'] = false;
                                } else if (_current(const _F('globalTaxModeEnabled', '', SettingKind.flag)) != true &&
                                    _current(const _F('itemTaxModeEnabled', '', SettingKind.flag)) != true) {
                                  _edits['itemTaxModeEnabled'] = true;
                                }
                              } else if (v && f.key == 'globalTaxModeEnabled') {
                                _edits['itemTaxModeEnabled'] = false;
                                _edits['taxEnabled'] = true;
                              } else if (v && f.key == 'itemTaxModeEnabled') {
                                _edits['globalTaxModeEnabled'] = false;
                                _edits['taxEnabled'] = true;
                              } else if (!v && (f.key == 'globalTaxModeEnabled' || f.key == 'itemTaxModeEnabled')) {
                                final String otherKey = f.key == 'globalTaxModeEnabled' ? 'itemTaxModeEnabled' : 'globalTaxModeEnabled';
                                if (_current(_F(otherKey, '', SettingKind.flag)) != true) {
                                  _edits['taxEnabled'] = false;
                                }
                              }
                            })
                        : null,
                  )
                else if (f.choices != null)
                  DropdownButtonFormField<String>(
                    key: ValueKey('setting-${widget.id}-${f.key}'),
                    initialValue: f.choices!.containsKey(_current(f)) ? _current(f) as String : null,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: f.label, border: const OutlineInputBorder()),
                    items: [for (final MapEntry(:key, :value) in f.choices!.entries) DropdownMenuItem(value: key, child: Text(value))],
                    onChanged: widget.canSave ? (v) => setState(() => _edits[f.key] = v) : null,
                  )
                else
                  TextField(
                    key: ValueKey('setting-${widget.id}-${f.key}'),
                    controller: _text[f.key],
                    enabled: widget.canSave && !widget.lockedKeys.contains(f.key),
                    keyboardType: f.kind == SettingKind.text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: f.label,
                      helperText: widget.canSave && widget.lockedKeys.contains(f.key) ? 'Requires Approval Limits permission' : null,
                      border: const OutlineInputBorder(),
                    ),
                  ),
            ]),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, key: ValueKey('settings-error-${widget.id}'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ]);
        },
      ),
    );
  }
}

class _CurrenciesCard extends ConsumerWidget {
  const _CurrenciesCard({required this.canManage});

  final bool canManage;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final bool canEditRate = ref.watch(currentUserProvider)?.can('SETTINGS_CURRENCIES_RATE_MANAGE') ?? false;
    Future<void> edit([final CurrencySetting? c]) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? saved = await showDialog<bool>(context: context, builder: (_) => _CurrencyDialog(currency: c));
      if (saved != true) return;
      ref.invalidate(currenciesProvider);
      messenger.showSnackBar(SnackBar(content: Text(c == null ? 'Currency added' : 'Currency saved')));
    }

    Future<void> toggle(final CurrencySetting c, final bool v) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await setCurrencyActive(ref.read(authServiceProvider), c.id, v);
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
      ref.invalidate(currenciesProvider);
    }

    return FormSection(
      key: const ValueKey('settings-card-currencies'),
      title: 'Currencies',
      icon: Icons.currency_exchange,
      trailing: canManage && canEditRate
          ? FilledButton.icon(key: const ValueKey('currency-add'), onPressed: edit, icon: const Icon(Icons.add, size: 18), label: const Text('Add currency'))
          : canManage
              ? const Chip(label: Text('Add requires rate permission'))
              : const Chip(label: Text('View only')),
      child: ref.watch(currenciesProvider).when(
            loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Row(
              children: [
                Expanded(child: Text(apiErrorText(e), style: TextStyle(color: Theme.of(context).colorScheme.error))),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: () => ref.invalidate(currenciesProvider),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
            data: (all) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                key: const ValueKey('currencies-table'),
                horizontalMargin: 0,
                columns: [
                  if (canManage) const DataColumn(label: Text('')),
                  const DataColumn(label: Text('Code')),
                  const DataColumn(label: Text('Name')),
                  const DataColumn(label: Text('Symbol')),
                  const DataColumn(label: Text('Rate'), numeric: true),
                  const DataColumn(label: Text('Default')),
                  const DataColumn(label: Text('Active')),
                ],
                rows: [
                  for (final c in all)
                    DataRow(cells: [
                      if (canManage)
                        DataCell(IconButton(key: ValueKey('currency-edit-${c.id}'), tooltip: 'Edit ${c.code}', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => edit(c))),
                      DataCell(Text(c.code, style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(c.name)),
                      DataCell(Text(c.symbol)),
                      DataCell(Text('${c.rate}', key: ValueKey('currency-rate-${c.id}'))),
                      DataCell(c.isDefault ? const Icon(Icons.star, size: 18) : const SizedBox.shrink()),
                      DataCell(Switch(key: ValueKey('currency-active-${c.id}'), value: c.active, onChanged: canManage && !c.isDefault ? (v) => toggle(c, v) : null)),
                    ]),
                ],
              ),
            ),
          ),
    );
  }
}

class _CurrencyDialog extends ConsumerStatefulWidget {
  const _CurrencyDialog({this.currency});

  final CurrencySetting? currency;

  @override
  ConsumerState<_CurrencyDialog> createState() => _CurrencyDialogState();
}

class _CurrencyDialogState extends ConsumerState<_CurrencyDialog> {
  late final TextEditingController _code = TextEditingController(text: widget.currency?.code ?? '');
  late final TextEditingController _name = TextEditingController(text: widget.currency?.name ?? '');
  late final TextEditingController _symbol = TextEditingController(text: widget.currency?.symbol ?? '');
  late final TextEditingController _rate = TextEditingController(text: widget.currency == null ? '1' : '${widget.currency!.rate}');
  late final TextEditingController _order = TextEditingController(text: '${widget.currency?.order ?? 0}');
  late bool _default = widget.currency?.isDefault ?? false;
  late bool _active = widget.currency?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_code, _name, _symbol, _rate, _order]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final double? rate = double.tryParse(_rate.text.trim());
    final int? order = int.tryParse(_order.text.trim());
    final String? problem = [_code, _name, _symbol].any((c) => c.text.trim().isEmpty)
        ? 'Code, name and symbol are required.'
        : (rate == null || rate <= 0)
            ? 'The exchange rate must be above zero.'
            : order == null
                ? 'The display order is a whole number.'
                : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await saveCurrency(ref.read(authServiceProvider), widget.currency?.id, {
        'code': _code.text.trim().toUpperCase(),
        'name': _name.text.trim(),
        'symbol': _symbol.text.trim(),
        'exchangeRate': rate,
        'displayOrder': order,
        'defaultCurrency': _default,
        'active': _active,
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final bool canEditRate = ref.watch(currentUserProvider)?.can('SETTINGS_CURRENCIES_RATE_MANAGE') ?? false;
    InputDecoration deco(final String label, {final String? helperText}) =>
        InputDecoration(labelText: label, helperText: helperText, border: const OutlineInputBorder());
    return HeaderedAlertDialog(
      closeEnabled: !_busy,
      key: const ValueKey('currency-dialog'),
      title: Text(widget.currency == null ? 'New currency' : 'Edit ${widget.currency!.code}'),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 64).clamp(320, 600),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FieldGrid(children: [
            TextField(key: const ValueKey('currency-code'), controller: _code, decoration: deco('Code * (e.g. USD)')),
            TextField(key: const ValueKey('currency-name'), controller: _name, decoration: deco('Name *')),
            TextField(key: const ValueKey('currency-symbol'), controller: _symbol, decoration: deco('Symbol *')),
            TextField(
              key: const ValueKey('currency-rate'),
              controller: _rate,
              enabled: canEditRate,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: deco('Exchange rate *', helperText: canEditRate ? null : 'Requires Exchange Rate permission'),
            ),
            TextField(key: const ValueKey('currency-order'), controller: _order, keyboardType: TextInputType.number, decoration: deco('Display order')),
            SwitchListTile(key: const ValueKey('currency-default'), title: const Text('Default currency'), value: _default, onChanged: (v) => setState(() => _default = v)),
            SwitchListTile(key: const ValueKey('currency-active'), title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
          ]),
          if (_error != null) ...[const SizedBox(height: 12), Text(_error!, key: const ValueKey('currency-error'), style: TextStyle(color: Theme.of(context).colorScheme.error))],
        ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('currency-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
