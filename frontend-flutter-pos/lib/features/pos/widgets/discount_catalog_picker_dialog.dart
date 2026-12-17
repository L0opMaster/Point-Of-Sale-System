import '../../../core/widgets/dialog_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/l10n_extensions.dart';
import '../models/discount_models.dart';
import '../services/discount_service.dart';

/// Shows the named-discount catalog (active only — an inactive discount
/// isn't offered for new use, though existing sales that already used one
/// keep their own resolved amount/label regardless) and returns the picked
/// [Discount], or `null` on cancel. Mirrors [showRewardPickerDialog]'s
/// dialog-returns-a-result-only, caller-applies-it convention — this widget
/// never touches the cart itself; `cart_totals.dart`'s discount dialog is
/// what actually calls `CartNotifier.applyDiscount` with the result.
Future<Discount?> showDiscountCatalogPickerDialog(BuildContext context) {
  return showDialog<Discount>(
    context: context,
    builder: (_) => const DiscountCatalogPickerDialog(),
  );
}

class DiscountCatalogPickerDialog extends ConsumerWidget {
  const DiscountCatalogPickerDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final discountsAsync = ref.watch(discountsProvider);

    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      title: DialogHeader(
        icon: Icons.local_offer_outlined,
        title: context.l10n.discountPickerTitle,
        onClose: () => Navigator.of(context).pop(),
      ),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SizedBox(
        width: 360,
        height: 360,
        child: discountsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
              child: Text(context.l10n.discountPickerLoadFailed('$error'))),
          data: (discounts) {
            final active = discounts.where((d) => d.active).toList();
            if (active.isEmpty) {
              return Center(child: Text(context.l10n.discountPickerEmpty));
            }
            return ListView.separated(
              itemCount: active.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final discount = active[index];
                final valueLabel = discount.discountType == 'PERCENT'
                    ? '${discount.discountValue.toStringAsFixed(0)}%'
                    : discount.discountValue.toStringAsFixed(2);
                return ListTile(
                  title: Text(discount.nameEn),
                  trailing: Text(
                    '-$valueLabel',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onTap: () => Navigator.of(context).pop(discount),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
      ],
    );
  }
}
