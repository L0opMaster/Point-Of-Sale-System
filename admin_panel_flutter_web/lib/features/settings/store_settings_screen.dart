import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/stores/store_theme.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../inventory/inventory_scope.dart' show InventoryStoreBar, inventoryStoreIdProvider;
import 'settings_api.dart';

/// Store Settings (SETTINGS_STORE_VIEW), ported from the POS's `StoreSettingsScreen` for the desktop: one store's receipt identity, local rules
/// and branding, section by section. Every field either follows the company default ("Use company value", the default shown next to it) or
/// has the store's own value; saving needs SETTINGS_STORE_MANAGE (the approval limits SETTINGS_LIMITS_MANAGE too - the server says so).
///
/// Which store: Top Management configure the store picked in the App Bar (on "All stores" they are asked to pick one); a branch manager is
/// locked to their own store (one of theirs, with several). The server authorizes the store again.
class StoreSettingsScreen extends ConsumerWidget {
  const StoreSettingsScreen({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final bool king = ref.watch(canSwitchStoreProvider);
    final int? storeId = ref.watch(inventoryStoreIdProvider);
    final List<StoreRef> mine = ref.watch(myStoresProvider).valueOrNull ?? const [];
    if (king && storeId == null) {
      return const DataView(filters: [InventoryStoreBar()], child: DataViewMessage(key: ValueKey('store-settings-pick'), icon: Icons.storefront_outlined,
          title: 'Pick the store to configure in the bar above', body: 'Store Settings are per store; the company defaults are under Settings.'));
    }
    if (!king && storeId == null && mine.length > 1) {
      return const DataView(filters: [InventoryStoreBar()], child: DataViewMessage(key: ValueKey('store-settings-pick'), icon: Icons.storefront_outlined, title: 'Choose one of your stores'));
    }
    // a branch manager with one store (or none known yet) reads "their" store: the server decides which
    return _StoreSettingsForm(key: ValueKey('store-settings-${storeId ?? 'own'}'), storeId: king || mine.length > 1 ? storeId : null);
  }
}

class _StoreSettingsForm extends ConsumerStatefulWidget {
  const _StoreSettingsForm({super.key, required this.storeId});

  /// null: the caller's own store (`/api/settings/store`).
  final int? storeId;

  @override
  ConsumerState<_StoreSettingsForm> createState() => _StoreSettingsFormState();
}

class _StoreSettingsFormState extends ConsumerState<_StoreSettingsForm> {
  static const Set<String> _approvalLimitKeys = {'discountLimitPercent', 'cashOutLimit', 'refundApprovalLimit'};
  static const Set<String> _positiveWholeKeys = {'unassignedTicketAlertHours', 'heldTicketStaleTimeoutMinutes'};
  static const List<String> _colorPresets = ['#009688', '#1E88E5', '#E53935', '#FB8C00', '#8E24AA', '#263238'];

  static Color? _parseHex(final String raw) {
    final String t = raw.trim();
    if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(t)) return null;
    return Color(int.parse('FF${t.substring(1)}', radix: 16));
  }

  StoreSettings? _source;
  final Map<String, bool> _inherit = {};
  final Map<String, bool> _flags = {};
  final Map<String, TextEditingController> _text = {};
  bool _saving = false;
  String? _error;

  static Iterable<StoreSettingDef> get _defs => storeSettingSections.values.expand((l) => l);

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _take(final StoreSettings s) {
    _source = s;
    for (final d in _defs) {
      final StoreSettingValue v = s.fields[d.key] ?? const StoreSettingValue();
      _inherit[d.key] = v.inherited;
      final Object? shown = v.inherited ? (v.company ?? v.effective) : v.value;
      if (d.kind == SettingKind.flag) {
        _flags[d.key] = shown == true;
      } else {
        (_text[d.key] ??= TextEditingController()).text = shown == null ? '' : '$shown';
      }
    }
  }

  Future<void> _save() async {
    final bool canEditLimits = ref.read(currentUserProvider)?.can('SETTINGS_LIMITS_MANAGE') ?? false;
    final Map<String, Object?> values = {};
    final List<String> clear = [];
    for (final d in _defs) {
      if (_approvalLimitKeys.contains(d.key) && !canEditLimits) continue;
      final StoreSettingValue was = _source!.fields[d.key] ?? const StoreSettingValue();
      if (_inherit[d.key] == true) {
        if (!was.inherited) clear.add(d.key);
        continue;
      }
      Object? v;
      switch (d.kind) {
        case SettingKind.flag:
          v = _flags[d.key] ?? false;
        case SettingKind.number || SettingKind.whole:
          final String t = _text[d.key]!.text.trim();
          final num? n = d.kind == SettingKind.whole ? int.tryParse(t) : double.tryParse(t);
          final int min = _positiveWholeKeys.contains(d.key) ? 1 : 0;
          if (n == null || n < min) {
            return setState(() => _error = '${d.label}: enter a number of ${min == 1 ? 'one' : 'zero'} or more.');
          }
          v = n;
        case SettingKind.color:
          final String t = _text[d.key]!.text.trim();
          if (t.isNotEmpty && !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(t)) return setState(() => _error = '${d.label}: use #RRGGBB, or leave it empty.');
          v = t;
        case SettingKind.text:
          v = _text[d.key]!.text.trim();
      }
      if (!was.inherited && '${was.value ?? ''}' == '$v') continue; // unchanged
      values[d.key] = v;
    }
    if (values.isEmpty && clear.isEmpty) return setState(() => _error = 'Nothing changed.');
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await saveStoreSettings(ref.read(authServiceProvider), widget.storeId, values: values, clear: clear);
      ref.invalidate(storeSettingsProvider(widget.storeId));
      // a new theme colour paints at once
      await ref.read(storeThemeColorProvider.notifier).reload();
      messenger.showSnackBar(SnackBar(content: Text('${_source?.storeName ?? 'Store'} settings saved')));
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(final StoreSettingDef d, final StoreSettingValue v, final bool canEdit, {required final bool canEditLimits}) {
    final bool limitLocked = _approvalLimitKeys.contains(d.key) && !canEditLimits;
    final bool editable = canEdit && !limitLocked;
    final bool inherit = _inherit[d.key] ?? true;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String? helpText = limitLocked && canEdit ? 'Requires Approval Limits permission' : d.help;
    final Widget input = d.kind == SettingKind.flag
        ? SwitchListTile(
            key: ValueKey('store-setting-${d.key}'),
            contentPadding: EdgeInsets.zero,
            title: Text(d.label),
            value: _flags[d.key] ?? false,
            onChanged: editable && !inherit ? (x) => setState(() => _flags[d.key] = x) : null,
          )
        : TextField(
            key: ValueKey('store-setting-${d.key}'),
            controller: _text[d.key],
            enabled: editable && !inherit,
            onChanged: d.kind == SettingKind.color ? (_) => setState(() {}) : null,
            keyboardType: d.kind == SettingKind.number || d.kind == SettingKind.whole ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
            decoration: InputDecoration(
              labelText: d.label,
              helperText: helpText,
              border: const OutlineInputBorder(),
              prefixIcon: d.kind == SettingKind.color
                  ? Padding(
                      padding: const EdgeInsets.all(10),
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: _parseHex(_text[d.key]?.text ?? '') ?? scheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.outline),
                        ),
                      ),
                    )
                  : null,
            ),
          );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      input,
      if (d.kind == SettingKind.color && editable) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hex in _colorPresets)
              Tooltip(
                message: hex,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() {
                    _inherit[d.key] = false;
                    _text[d.key]!.text = hex;
                  }),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: _parseHex(hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: (!inherit && (_text[d.key]?.text.trim().toUpperCase() == hex)) ? 2.5 : 1,
                        color: (!inherit && (_text[d.key]?.text.trim().toUpperCase() == hex)) ? scheme.onSurface : scheme.outlineVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
      CheckboxListTile(
        key: ValueKey('store-inherit-${d.key}'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(d.companyDefault
            ? 'Use company value${v.company == null ? '' : ': ${v.company}'}'
            : 'Not set for this store (${d.help ?? 'the default'})'),
        value: inherit,
        onChanged: editable
            ? (x) => setState(() {
                  _inherit[d.key] = x ?? true;
                  if (x == true) {
                    final Object c = d.companyDefault ? (v.company ?? '') : '';
                    if (d.kind == SettingKind.flag) {
                      _flags[d.key] = c == true;
                    } else {
                      _text[d.key]!.text = '$c';
                    }
                  }
                })
            : null,
      ),
      if (!inherit && d.companyDefault) Text('Store value', style: TextStyle(fontSize: 12, color: scheme.primary)),
    ]);
  }

  @override
  Widget build(final BuildContext context) {
    final bool canEdit = ref.watch(currentUserProvider)?.can('SETTINGS_STORE_MANAGE') ?? false;
    final bool canEditLimits = ref.watch(currentUserProvider)?.can('SETTINGS_LIMITS_MANAGE') ?? false;
    final AsyncValue<StoreSettings> settings = ref.watch(storeSettingsProvider(widget.storeId));
    return settings.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => DataView(filters: const [InventoryStoreBar()],
          child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the store settings', body: apiErrorText(e), onRetry: () => ref.invalidate(storeSettingsProvider(widget.storeId)))),
      data: (s) {
        if (!identical(s, _source)) _take(s);
        return FormPage(
          title: 'Store settings · ${s.storeName ?? 'your store'}',
          // top-level page: single Reset button instead of duplicate Back + Cancel
          backLabel: 'Reset',
          showBackButton: false,
          cancelLabel: 'Reset',
          onBack: () => setState(() {
            _source = null;
            _error = null;
          }),
          onSave: canEdit ? _save : null,
          saving: _saving,
          error: _error,
          main: [
            for (final name in ['Receipt', 'Local rules'])
              FormSection(
                key: ValueKey('store-section-$name'),
                title: name,
                icon: name == 'Receipt' ? Icons.receipt_long_outlined : Icons.rule,
                child: FieldGrid(children: [for (final d in storeSettingSections[name]!) _field(d, s.fields[d.key] ?? const StoreSettingValue(), canEdit, canEditLimits: canEditLimits)]),
              ),
          ],
          side: [
            FormSection(
              title: 'Store',
              icon: Icons.storefront_outlined,
              child: ref.watch(canSwitchStoreProvider)
                  ? Text('Configuring ${s.storeName ?? '#${s.storeId}'}. Pick another store in the bar above.', key: const ValueKey('store-settings-target'))
                  : InputDecorator(
                      key: const ValueKey('store-settings-locked'),
                      decoration: const InputDecoration(labelText: 'Store', border: OutlineInputBorder(), prefixIcon: Icon(Icons.lock_outline, size: 18)),
                      child: Text(s.storeName ?? 'Your store'),
                    ),
            ),
            FormSection(
              title: 'Branding',
              icon: Icons.palette_outlined,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final d in storeSettingSections['Branding']!) _field(d, s.fields[d.key] ?? const StoreSettingValue(), canEdit, canEditLimits: canEditLimits),
              ]),
            ),
          ],
        );
      },
    );
  }
}
