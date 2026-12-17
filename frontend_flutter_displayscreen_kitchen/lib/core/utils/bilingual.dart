import '../providers/language_provider.dart';
import '../../features/kitchen/models/kitchen_ticket.dart';

/// Picks the right display string for a bilingual DB field — same helper
/// as the other apps' core/utils/bilingual.dart.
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

extension KitchenTicketLineBilingualName on KitchenTicketLine {
  String localizedName(final AppLanguage language) =>
      resolveBilingual(en: productNameEn, km: productNameKm, language: language);
}
