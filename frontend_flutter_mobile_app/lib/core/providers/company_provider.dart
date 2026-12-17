import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/pos/services/settings_service.dart';
import '../services/api_service.dart';
import '../services/store_scoped_reads.dart';
import '../storage/offline_database.dart';

/// The store's company profile (business name, address, phone, receipt
/// footer) — fetched once per app session and cached, mirroring
/// `currencyCodeProvider`'s pattern (core/providers/currency_provider.dart),
/// so every consumer (POS AppBar, POS drawer, Settings screen) reads the same
/// value instead of each independently re-fetching and drifting apart.
///
/// ## Why this tries two endpoints
///
/// The obvious source, `/api/settings/company-profile`, requires
/// `PERM_SETTINGS_MANAGE` — a permission a **cashier does not have**. Reading
/// only that endpoint meant a cashier's bill/receipt fell back to the
/// hardcoded app name with no address or phone, and so never reflected a later
/// business-name change: the request 403'd, the failure was swallowed, and the
/// fallback was printed instead.
///
/// So the manage-only endpoint is tried first (it carries the most fields —
/// website, menuBaseUrl), and on ANY failure this falls back to
/// `/api/settings/business`, which needs only `isAuthenticated()` and returns
/// the same name/address/phone. An admin still gets the richer response; a
/// cashier gets a correct one.
///
/// After a successful save, `settings_modules_screen.dart`'s `_saveCompany()`
/// calls `ref.invalidate(companyProfileProvider)` — the same
/// invalidate-after-save pattern `_saveGeneral()` already uses for
/// `currencyCodeProvider` — so every watcher picks up the new value
/// immediately, with no full page/browser reload. If the save fails, invalidate
/// is never reached, so this provider (and therefore every screen watching it)
/// keeps showing the last-known-good profile.
/// The company profile with the header of the STORE this app works in laid over it (its own name, address, phone, tax-id line and
/// footer where it has them): every receipt, bill and report header then shows the store's, not the company's. Skipped when the store is
/// not known (the company values stay) and on any failure. The company profile EDIT form does not use this provider, so a store value
/// can never be saved back as the company's.
Future<Map<String, dynamic>> _withStoreHeader(SettingsService service, Map<String, dynamic> profile) async {
  final int? storeId = StoreScopedReads.currentStoreId;
  if (storeId == null) return profile;
  try {
    final header = await service.getStoreBusinessHeader(storeId);
    final merged = Map<String, dynamic>.from(profile);
    for (final key in const <String>['businessName', 'address', 'phone', 'receiptFooter']) {
      final v = header[key];
      if (v is String && v.trim().isNotEmpty) merged[key] = v;
    }
    final taxId = header['taxIdLine'];
    merged['taxIdLine'] = taxId is String && taxId.trim().isNotEmpty ? taxId : null;
    return merged;
  } catch (_) {
    return profile;
  }
}

final companyProfileProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) async {
  final service = ref.read(settingsServiceProvider);
  try {
    return await _withStoreHeader(service, await service.getCompanyProfile());
  } on NetworkUnavailableException {
    final cached = await _offlineCompanyProfileFallback(
      ref.read(offlineDatabaseProvider),
    );
    if (cached != null) return cached;
    rethrow;
  } on ApiException catch (e) {
    // ONLY a permission denial falls back. A cashier genuinely cannot read the
    // manage-only endpoint (403, or 401 for an expired token), and without the
    // fallback their receipt header printed the hardcoded app name with no
    // address or phone — and so never followed a later business-name change.
    //
    // Every other failure (500, timeout, socket) is rethrown on purpose: this
    // provider's contract is that a *failed refetch* surfaces as an error, so
    // `watchCompanyName`'s `valueOrNull` keeps the last-known-good name on
    // screen instead of blanking it. Swallowing those here would replace a
    // good name with a fallback one on a transient blip.
    if (e.statusCode != 401 && e.statusCode != 403) rethrow;
    try {
      return await _withStoreHeader(
        service,
        await service.getBusinessSettings(),
      );
    } on NetworkUnavailableException {
      final cached = await _offlineCompanyProfileFallback(
        ref.read(offlineDatabaseProvider),
      );
      if (cached != null) return cached;
      rethrow;
    }
  }
});

Future<Map<String, dynamic>?> _offlineCompanyProfileFallback(
  OfflineDatabase db,
) async {
  try {
    final storeId =
        StoreScopedReads.currentStoreId ??
        int.tryParse(await db.getMetadata('last_bootstrap_store_id') ?? '');
    if (storeId == null || storeId <= 0) return null;
    final s = await db.getCachedSettings(storeId);
    if (s == null) return null;
    return <String, dynamic>{
      if (s['businessName'] != null) 'businessName': s['businessName'],
      if (s['businessAddress'] != null) 'address': s['businessAddress'],
      if (s['businessPhone'] != null) 'phone': s['businessPhone'],
      if (s['receiptFooter'] != null) 'receiptFooter': s['receiptFooter'],
      if (s['taxId'] != null) 'taxIdLine': s['taxId'],
      if (s['receiptLogoUrl'] != null) 'logoUrl': s['receiptLogoUrl'],
    };
  } catch (_) {
    return null;
  }
}

/// Convenience helper for read-only display widgets (POS AppBar, POS
/// drawer header): the live business name, or [fallback] while the first
/// load is in flight, on error with no prior successful value, or if the
/// business name hasn't been set yet. Uses `valueOrNull` (not `.when()`)
/// so that invalidating the provider after a save briefly re-enters a
/// loading state without visibly flashing back to [fallback] — the last
/// successfully-fetched name stays on screen until the new one arrives.
String watchCompanyName(WidgetRef ref, {required String fallback}) {
  final company = ref.watch(companyProfileProvider).valueOrNull;
  final name = (company?['businessName'] as String?)?.trim();
  return (name == null || name.isEmpty) ? fallback : name;
}
