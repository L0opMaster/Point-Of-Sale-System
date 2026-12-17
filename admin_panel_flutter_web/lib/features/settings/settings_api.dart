// Company and store settings: the endpoints the POS's Settings screens use, ported for the web panel. POS Settings (printers, layout, the
// device's own options) are device-local and deliberately NOT here.
//
// Company (one record for the whole business):
//   GET|PUT /api/settings/company-profile    name, address, phone, website, receipt footer, logo (SETTINGS_COMPANY_VIEW / _MANAGE)
//   GET|PUT /api/settings/general            language, currency, shift rule, KHQR (read: any user; save: SETTINGS_GENERAL_MANAGE)
//   GET|PUT /api/settings/tax                rate and modes (SETTINGS_TAX_VIEW / _MANAGE)
//   GET     /api/settings/currencies, POST, PUT /{id}, PATCH /{id}/status   (SETTINGS_CURRENCIES_VIEW / _MANAGE)
//   GET|PUT /api/settings/company            the company DEFAULTS every store inherits (Top Management; SETTINGS_COMPANY_DEFAULTS_MANAGE to save,
//                                            SETTINGS_LIMITS_MANAGE as well for the approval limits)
// Every PUT above leaves a field that is not sent as it is.
//
// Store (per store, inheriting the company defaults):
//   GET|PUT /api/settings/stores/{storeId}   top management, for the store picked in the App Bar
//   GET|PUT /api/settings/store              a branch manager: their own store (no store sent)
//   each field answers {value, inherited, company, effective}; a PUT sends {values: {key: value}, clear: [key...]} - clear = back to the
//   company value (SETTINGS_STORE_VIEW / _MANAGE; the server authorizes the store again).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// A settings record read as the server's map (company profile, general, tax, company defaults).
final settingsRecordProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, path) async {
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(path);
  return response.data ?? const {};
});

Future<void> putSettings(final AuthService auth, final String path, final Map<String, dynamic> body) =>
    auth.client.put<Map<String, dynamic>>(path, data: body);

// ── Currencies ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class CurrencySetting {
  const CurrencySetting({required this.id, this.code = '', this.name = '', this.symbol = '', this.rate = 1, this.order = 0, this.isDefault = false, this.active = true});

  factory CurrencySetting.fromJson(final Map<String, dynamic> j) => CurrencySetting(
        id: _i(j['id']) ?? 0,
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        symbol: '${j['symbol'] ?? ''}',
        rate: _d(j['exchangeRate']),
        order: _i(j['displayOrder']) ?? 0,
        isDefault: j['defaultCurrency'] == true,
        active: j['active'] != false,
      );

  final int id;
  final String code;
  final String name;
  final String symbol;

  /// Units of this currency per one of the default currency.
  final double rate;
  final int order;
  final bool isDefault;
  final bool active;
}

/// Every currency, active or not: `GET /api/settings/currencies` is a PAGE, read page by page.
final currenciesProvider = FutureProvider.autoDispose<List<CurrencySetting>>((ref) async {
  final client = ref.watch(authServiceProvider).client;
  final List<CurrencySetting> rows = [];
  for (int page = 0; page < 50; page++) {
    final response = await client.get<Map<String, dynamic>>('/api/settings/currencies', queryParameters: {'page': page, 'size': 100});
    final Map<String, dynamic> body = response.data ?? const {};
    final List<dynamic> content = (body['content'] as List<dynamic>?) ?? const [];
    rows.addAll([for (final c in content) if (c is Map<String, dynamic>) CurrencySetting.fromJson(c)]);
    if (body['last'] != false || content.isEmpty) break;
  }
  rows.sort((a, b) => a.order.compareTo(b.order));
  return rows;
});

Future<void> saveCurrency(final AuthService auth, final int? id, final Map<String, dynamic> body) => id == null
    ? auth.client.post<Map<String, dynamic>>('/api/settings/currencies', data: body)
    : auth.client.put<Map<String, dynamic>>('/api/settings/currencies/$id', data: body);

Future<void> setCurrencyActive(final AuthService auth, final int id, final bool active) =>
    auth.client.patch<Map<String, dynamic>>('/api/settings/currencies/$id/status', data: {'active': active});

// ── Store settings ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────

enum SettingKind { text, number, whole, flag, color }

/// One per-store setting (the server's SettingKey). [companyDefault] false: the company has no value - the store alone decides.
class StoreSettingDef {
  const StoreSettingDef(this.key, this.label, this.kind, {this.companyDefault = true, this.help});

  final String key;
  final String label;
  final SettingKind kind;
  final bool companyDefault;
  final String? help;
}

/// The store settings by section, as the POS's Store Settings screen lists them.
const Map<String, List<StoreSettingDef>> storeSettingSections = {
  'Receipt': [
    StoreSettingDef('displayName', 'Name on the receipt', SettingKind.text),
    StoreSettingDef('address', 'Address', SettingKind.text),
    StoreSettingDef('phone', 'Phone', SettingKind.text),
    StoreSettingDef('taxIdLine', 'Tax ID line', SettingKind.text, companyDefault: false),
    StoreSettingDef('receiptFooter', 'Receipt footer', SettingKind.text),
    StoreSettingDef('invoicePrefix', 'Document number prefix', SettingKind.text, companyDefault: false, help: 'Empty: the standard numbering'),
  ],
  'Local rules': [
    StoreSettingDef('discountLimitPercent', 'Discount limit (%)', SettingKind.number, help: 'Above it a manager approves'),
    StoreSettingDef('cashOutLimit', 'Cash-out limit', SettingKind.number),
    StoreSettingDef('refundApprovalLimit', 'Refund approval limit', SettingKind.number),
    StoreSettingDef('unassignedTicketAlertHours', 'Unassigned ticket alert (hours)', SettingKind.whole),
    StoreSettingDef('heldTicketStaleTimeoutMinutes', 'Held ticket goes stale after (minutes)', SettingKind.whole),
    StoreSettingDef('requireShiftForSales', 'Sales need an open shift', SettingKind.flag),
  ],
  'Branding': [
    StoreSettingDef('primaryColor', 'Theme colour (#RRGGBB)', SettingKind.color, companyDefault: false, help: 'Empty: the app\'s default colour'),
  ],
};

/// The company DEFAULTS a store inherits: the rule settings (the receipt identity lives in the company profile).
List<StoreSettingDef> get companyDefaultSettings => storeSettingSections['Local rules']!;

class StoreSettingValue {
  const StoreSettingValue({this.value, this.inherited = true, this.company, this.effective});

  factory StoreSettingValue.fromJson(final Map<String, dynamic> j) =>
      StoreSettingValue(value: j['value'], inherited: j['inherited'] != false, company: j['company'], effective: j['effective']);

  /// The store's own value (null when it inherits).
  final Object? value;
  final bool inherited;
  final Object? company;
  final Object? effective;
}

class StoreSettings {
  const StoreSettings({required this.storeId, this.storeName, this.fields = const {}});

  final int storeId;
  final String? storeName;
  final Map<String, StoreSettingValue> fields;
}

/// One store's settings: a store id (top management) or null (a branch manager's own store).
final storeSettingsProvider = FutureProvider.autoDispose.family<StoreSettings, int?>((ref, storeId) async {
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(storeId == null ? '/api/settings/store' : '/api/settings/stores/$storeId');
  final Map<String, dynamic> j = response.data ?? const {};
  final Map<String, dynamic> fields = j['fields'] is Map<String, dynamic> ? j['fields'] as Map<String, dynamic> : const {};
  return StoreSettings(
    storeId: _i(j['storeId']) ?? storeId ?? 0,
    storeName: j['storeName'] as String?,
    fields: {for (final MapEntry(:key, :value) in fields.entries) if (value is Map<String, dynamic>) key: StoreSettingValue.fromJson(value)},
  );
});

Future<void> saveStoreSettings(final AuthService auth, final int? storeId, {required Map<String, Object?> values, required List<String> clear}) =>
    auth.client.put<Map<String, dynamic>>(storeId == null ? '/api/settings/store' : '/api/settings/stores/$storeId',
        data: {'values': values, if (clear.isNotEmpty) 'clear': clear});
