import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';

class SettingsService {
  SettingsService(this._api);

  final ApiService _api;

  /// One store's own settings (`GET /api/settings/stores/{id}`): `{storeId, storeName, fields: {key: {value, inherited, company, effective}}}`.
  /// This is what a store-level user (a branch manager) works with instead of the company-wide endpoints below.
  Future<Map<String, dynamic>> getStoreSettings(int storeId) async {
    return _api.get<Map<String, dynamic>>('/api/settings/stores/$storeId');
  }

  /// Saves [values] for the store (`PUT /api/settings/stores/{id}`); a blank text puts a value back to "inherit".
  Future<Map<String, dynamic>> updateStoreSettings(int storeId, Map<String, dynamic> values) async {
    return _api.put<Map<String, dynamic>>('/api/settings/stores/$storeId', data: {'values': values});
  }

  Future<Map<String, dynamic>> getGeneral() async {
    return _api.get<Map<String, dynamic>>('/api/settings/general');
  }

  Future<Map<String, dynamic>> updateGeneral(
      Map<String, dynamic> request) async {
    return _api.put<Map<String, dynamic>>(
      '/api/settings/general',
      data: request,
    );
  }

  Future<Map<String, dynamic>> getCompanyProfile() async {
    return _api.get<Map<String, dynamic>>('/api/settings/company-profile');
  }

  /// The business identity — name, address, phone — readable by ANY signed-in
  /// user (`isAuthenticated()` on the backend), unlike [getCompanyProfile]
  /// which requires `PERM_SETTINGS_COMPANY_VIEW`.
  ///
  /// This exists because a cashier printing a bill does not hold that
  /// permission: `/settings/company-profile` came back 403, the failure was
  /// swallowed by the caller's `catch`, and every receipt they printed showed
  /// the hardcoded app name with no address or phone — and therefore never
  /// reflected a later business-name change either.
  ///
  /// Same underlying `BusinessSettings` row as [getCompanyProfile]; it just
  /// exposes fewer fields (no website/menuBaseUrl), which is exactly what a
  /// receipt header needs.
  Future<Map<String, dynamic>> getBusinessSettings() async {
    return _api.get<Map<String, dynamic>>('/api/settings/business');
  }

  /// The receipt header of one STORE (name, address, phone, tax-id line, footer): the store's own values where it has them, the company's
  /// otherwise - the same `/api/settings/business` answer, asked for a store.
  Future<Map<String, dynamic>> getStoreBusinessHeader(int storeId) async {
    return _api.get<Map<String, dynamic>>('/api/settings/business',
        queryParameters: <String, dynamic>{'storeId': storeId});
  }

  Future<Map<String, dynamic>> updateCompanyProfile(
    Map<String, dynamic> request,
  ) async {
    return _api.put<Map<String, dynamic>>(
      '/api/settings/company-profile',
      data: request,
    );
  }

  Future<Map<String, dynamic>> getTax() async {
    return _api.get<Map<String, dynamic>>('/api/settings/tax');
  }

  Future<Map<String, dynamic>> updateTax(Map<String, dynamic> request) async {
    return _api.put<Map<String, dynamic>>('/api/settings/tax', data: request);
  }

  Future<Map<String, dynamic>> getPrinters() async {
    return _api.get<Map<String, dynamic>>('/api/settings/printers');
  }

  Future<Map<String, dynamic>> updatePrinters(
    Map<String, dynamic> request,
  ) async {
    return _api.put<Map<String, dynamic>>(
      '/api/settings/printers',
      data: request,
    );
  }

  Future<List<Map<String, dynamic>>> getPaymentMethods() async {
    final response = await _api.get<Map<String, dynamic>>(
      '/api/settings/payment-methods',
    );
    final content = (response['content'] as List<dynamic>? ?? const []);
    return content.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> updatePaymentMethodStatus(
    Object id,
    bool active,
  ) async {
    return _api.patch<Map<String, dynamic>>(
      '/api/settings/payment-methods/$id/status',
      data: {'active': active},
    );
  }

  Future<List<Map<String, dynamic>>> getCurrencies() async {
    final response =
        await _api.get<Map<String, dynamic>>('/api/settings/currencies');
    final content = (response['content'] as List<dynamic>? ?? const []);
    return content.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> updateCurrencyStatus(
    Object id,
    bool active,
  ) async {
    return _api.patch<Map<String, dynamic>>(
      '/api/settings/currencies/$id/status',
      data: {'active': active},
    );
  }

  /// Updates a currency's editable fields — including the exchange rate
  /// (units of this currency per 1 USD, e.g. 4000 for KHR). The backend's
  /// `CurrencyRequest` requires code/name/symbol/exchangeRate together on
  /// every PUT, so callers must send the full record, not just the field
  /// that changed.
  Future<Map<String, dynamic>> updateCurrency(
    Object id,
    Map<String, dynamic> request,
  ) async {
    return _api.put<Map<String, dynamic>>(
      '/api/settings/currencies/$id',
      data: request,
    );
  }

  // ── POS Layout settings (Loyverse-inspired) ───────────────────────────────

  Future<Map<String, dynamic>> getPosLayout() async {
    return _api.get<Map<String, dynamic>>('/api/settings/pos-layout');
  }

  Future<Map<String, dynamic>> updatePosLayout(
      Map<String, dynamic> request) async {
    return _api.put<Map<String, dynamic>>(
      '/api/settings/pos-layout',
      data: request,
    );
  }

  // ── POS operational settings (Loyverse-inspired) ──────────────────────────

  Future<Map<String, dynamic>> getPosSettings() async {
    return _api.get<Map<String, dynamic>>('/api/settings/pos');
  }

  Future<Map<String, dynamic>> updatePosSettings(
      Map<String, dynamic> request) async {
    return _api.put<Map<String, dynamic>>(
      '/api/settings/pos',
      data: request,
    );
  }

  // ── Discount presets ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getDiscountPresets() async {
    return _api.get<Map<String, dynamic>>('/api/settings/discount-presets');
  }

  Future<Map<String, dynamic>> updateDiscountPresets(
      Map<String, dynamic> request) async {
    return _api.put<Map<String, dynamic>>(
      '/api/settings/discount-presets',
      data: request,
    );
  }
}

final settingsServiceProvider = Provider<SettingsService>((ref) {
  return SettingsService(ref.read(apiServiceProvider));
});

/// POS operational settings (sale screen layout, grid columns, etc).
/// Invalidate after `updatePosLayout`/`updatePosSettings` to refresh consumers.
final posSettingsProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  return ref.read(settingsServiceProvider).getPosSettings();
});

/// The "send orders to kitchen" switch from Settings → POS Settings.
///
/// `kitchenSendEnabled` lives on `/api/settings/general` (not
/// [posSettingsProvider]'s `/api/settings/pos`), so it needs its own provider
/// rather than reading general settings inline at every call site.
///
/// When this is **off**, the store has no kitchen display to send to, so every
/// "Send to Kitchen" button is hidden rather than left visible-but-inert — a
/// dead button that silently does nothing when pressed is worse than no button.
///
/// Defaults to `false` (send off) whenever the value can't be read — matching
/// the backend's `BusinessSettings.kitchenSendEnabled` default.
final kitchenSendEnabledProvider = FutureProvider<bool>((ref) async {
  final general = await ref.read(settingsServiceProvider).getGeneral();
  return general['kitchenSendEnabled'] as bool? ?? false;
});
