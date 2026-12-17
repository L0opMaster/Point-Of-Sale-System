import '../providers/language_provider.dart';
import '../../features/waiter/models/waiter_category.dart';
import '../../features/waiter/models/waiter_product.dart';
import '../../features/waiter/models/waiter_ticket.dart';

/// Picks the right display string for a bilingual DB field — same helper
/// as frontend-flutter-pos's core/utils/bilingual.dart. Pass `km: null` for
/// a field that doesn't have a Khmer value yet and it falls back to [en]
/// regardless of [language].
String resolveBilingual({
  required String en,
  String? km,
  required AppLanguage language,
}) {
  if (language == AppLanguage.km && km != null && km.trim().isNotEmpty) {
    return km;
  }
  return en;
}

extension WaiterProductBilingualName on WaiterProduct {
  String localizedName(AppLanguage language) =>
      resolveBilingual(en: nameEn, km: nameKm, language: language);

  String? localizedCategoryName(AppLanguage language) => categoryNameEn == null
      ? null
      : resolveBilingual(
          en: categoryNameEn!,
          km: categoryNameKm,
          language: language,
        );
}

extension WaiterCategoryBilingualName on WaiterCategory {
  String localizedName(AppLanguage language) =>
      resolveBilingual(en: nameEn, km: nameKm, language: language);
}

extension WaiterModifierGroupBilingualName on WaiterModifierGroup {
  String localizedName(AppLanguage language) =>
      resolveBilingual(en: nameEn, km: nameKm, language: language);
}

extension WaiterModifierOptionBilingualName on WaiterModifierOption {
  String localizedName(AppLanguage language) =>
      resolveBilingual(en: nameEn, km: nameKm, language: language);
}

extension WaiterTicketLineBilingualName on WaiterTicketLine {
  String localizedName(AppLanguage language) =>
      resolveBilingual(en: productNameEn, km: productNameKm, language: language);
}
