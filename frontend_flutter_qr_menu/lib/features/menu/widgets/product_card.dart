import 'package:flutter/material.dart';

import '../../../core/models/product.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';

/// A single product tile in the menu grid — image placeholder, localized
/// name, price, and a large-touch-target add button (min ~44px).
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.name,
    required this.formatter,
    required this.onTap,
    required this.cartQty,
  });

  final Product product;
  final String name;
  final MoneyFormatter formatter;
  final VoidCallback onTap;

  /// Total quantity of [product] already in the cart, across all lines —
  /// watched from `cartProvider` by the caller so this rebuilds live on
  /// every cart change, not only after a fresh menu fetch.
  final int cartQty;

  /// Stock actually left to add, after subtracting [cartQty]. `double.infinity`
  /// for an untracked product (never blocked), matching the same
  /// `availableSaleQty - cartQty` rule the staff POS product cards use.
  double get _remainingStock => product.trackInventory
      ? ((product.availableSaleQty ?? 0) - cartQty).clamp(0, double.infinity)
      : double.infinity;

  bool get _hasStock => !product.trackInventory || _remainingStock > 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasStock = _hasStock;
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: hasStock ? onTap : null,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Opacity(
            opacity: hasStock ? 1 : 0.5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Expanded (rather than a fixed AspectRatio) so the image
                // always absorbs exactly the space left over after the text
                // block below — this guarantees the card can never overflow
                // its grid cell regardless of the grid's mainAxisExtent or
                // how long the localized name/price text is.
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _ProductImage(imageUrl: product.imageUrl),
                      if (!hasStock)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.error,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              AppLocalizations.of(context).productCardOutOfStock,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onError,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              formatter.format(product.price),
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (hasStock)
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.add,
                                size: 18,
                                color: theme.colorScheme.onPrimary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductImage extends StatelessWidget {
  const _ProductImage({required this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (imageUrl == null || imageUrl!.isEmpty) {
      return Container(
        color: theme.colorScheme.surfaceContainerHighest,
        child: Icon(
          Icons.restaurant_menu,
          size: 32,
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      );
    }
    return Image.network(
      imageUrl!,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => Container(
        color: theme.colorScheme.surfaceContainerHighest,
        child: Icon(
          Icons.restaurant_menu,
          size: 32,
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}
