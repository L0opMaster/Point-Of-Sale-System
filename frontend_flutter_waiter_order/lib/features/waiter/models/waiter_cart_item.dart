import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import 'waiter_product.dart';

/// One modifier chosen for a cart line — e.g. "Ice Level: No Ice". Carries
/// [groupId] (not just the option) because the backend's
/// `modifierSelections` request shape is `{groupId, optionId}` pairs (see
/// `QrPublicDtos.ModifierSelectionRequest`, reused for waiter orders).
/// Keeps both [groupNameEn]/[groupNameKm] (rather than one pre-resolved
/// display string) so [WaiterCartItem.modifierSummary] can render in
/// whichever language is active when the cart/receipt is shown, not just
/// whichever was active when the selection was made.
class WaiterModifierSelection {
  const WaiterModifierSelection({
    required this.groupId,
    required this.groupNameEn,
    required this.groupNameKm,
    required this.option,
  });

  final int groupId;
  final String groupNameEn;
  final String? groupNameKm;
  final WaiterModifierOption option;

  String localizedGroupName(final AppLanguage language) =>
      resolveBilingual(en: groupNameEn, km: groupNameKm, language: language);

  Map<String, dynamic> toRequestJson() =>
      <String, dynamic>{'groupId': groupId, 'optionId': option.id};
}

/// One line in the waiter's in-progress cart for a table, before it's
/// submitted. [lineId] identifies this specific line (not the product) —
/// the same product can appear as two separate lines with different
/// modifier selections or notes.
class WaiterCartItem {
  WaiterCartItem({
    required this.lineId,
    required this.product,
    required this.quantity,
    this.note,
    this.selections = const [],
  });

  final String lineId;
  final WaiterProduct product;
  int quantity;
  String? note;
  List<WaiterModifierSelection> selections;

  double get unitPrice => product.price +
      selections.fold<double>(0, (final sum, final s) => sum + s.option.priceDelta);

  double get lineTotal => unitPrice * quantity;

  String modifierSummary(final AppLanguage language) => selections
      .map((final s) =>
          '${s.localizedGroupName(language)}: ${s.option.localizedName(language)}')
      .join(', ');

  /// Identity key for merging cart lines: two [WaiterCartItem]s with the
  /// same [selectionKey] represent the exact same purchase (same product,
  /// same modifier combination, same note) and can be safely combined into
  /// one line with a summed [quantity] instead of staying as separate
  /// lines. Mirrors `frontend-flutter-pos`'s `CartItem.selectionKey` (same
  /// "sort the group:option pairs so selection order never matters, then
  /// join product id + modifiers + note" shape), adapted to this app's
  /// field names (`selections`/`groupId`/`option.id` here vs.
  /// `selectedModifiers`/`groupId`/`optionId` there) — no per-unit
  /// discount concept exists in this app, so unlike the POS version this
  /// key has no discount component.
  ///
  /// Used by `WaiterCartNotifier._mergeIntoLines` (see
  /// waiter_cart_provider.dart) to decide whether adding a unit joins an
  /// existing line or starts a new one — this is what lets "Ice Latte x 2,
  /// Sugar 50% for both" stay one line while "Ice Latte, cup 1 Sugar 50% /
  /// cup 2 Sugar 100%" becomes two.
  String get selectionKey {
    final ids = selections
        .map((final s) => '${s.groupId}:${s.option.id}')
        .toList()
      ..sort();
    return '${product.id}|${ids.join(',')}|${note ?? ''}';
  }

  /// Creates a copy of this cart item with the given fields updated.
  WaiterCartItem copyWith({
    final String? lineId,
    final WaiterProduct? product,
    final int? quantity,
    final String? note,
    final List<WaiterModifierSelection>? selections,
  }) =>
      WaiterCartItem(
        lineId: lineId ?? this.lineId,
        product: product ?? this.product,
        quantity: quantity ?? this.quantity,
        note: note ?? this.note,
        selections: selections ?? this.selections,
      );

  Map<String, dynamic> toRequestJson() => <String, dynamic>{
        'productId': product.id,
        'quantity': quantity,
        if (note != null && note!.isNotEmpty) 'note': note,
        if (selections.isNotEmpty)
          'modifierSelections':
              selections.map((final s) => s.toRequestJson()).toList(),
      };
}
