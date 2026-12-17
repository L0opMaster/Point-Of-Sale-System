import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/product_models.dart';
import '../providers/cart_provider.dart';
import '../services/settings_service.dart';
import 'product_card.dart';

/// Grid column count used both by [ProductGrid] and [ProductGridSkeleton] —
/// shared so the skeleton's layout matches the real grid it's standing in
/// for, with no visual jump when products arrive.
const int _defaultGridColumns = 4;

/// Resolves the grid layout ([crossAxisCount], [childAspectRatio]) both
/// [ProductGrid] and [ProductGridSkeleton] render with, from the same
/// `posSettingsProvider` values, so the skeleton placeholder lines up
/// exactly with the real grid that replaces it.
({int crossAxisCount, double childAspectRatio}) _gridLayoutOf(
  Map<String, dynamic>? posSettings,
  double width,
) {
  // Phone: the column count follows the screen width, not the desktop
  // `productGridColumns` setting (4 columns would be unreadably small).
  final columns = width < 600 ? 2 : (width < 900 ? 3 : _defaultGridColumns);
  final layout = posSettings?['saleScreenLayout'] as String? ?? 'GRID';
  final crossAxisCount = layout == 'LIST' ? 1 : columns;
  final childAspectRatio = switch (layout) {
    'LIST' => 3.2,
    'COMPACT' => 0.75,
    _ => width < 600 ? 0.8 : 0.95,
  };
  return (crossAxisCount: crossAxisCount, childAspectRatio: childAspectRatio);
}

/// High-performance product grid with item count badges.
class ProductGrid extends ConsumerStatefulWidget {
  final List<Product> products;
  final bool hasMore;
  final bool isLoadingMore;
  final VoidCallback onLoadMore;
  final void Function(Product)? onProductTap;
  final void Function(Product)? onProductLongPress;
  final void Function(Product)? onDelete;

  const ProductGrid({
    super.key,
    required this.products,
    this.hasMore = false,
    this.isLoadingMore = false,
    required this.onLoadMore,
    this.onProductTap,
    this.onProductLongPress,
    this.onDelete,
  });

  @override
  ConsumerState<ProductGrid> createState() => _ProductGridState();
}

class _ProductGridState extends ConsumerState<ProductGrid> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadMoreIfShort();
  }

  @override
  void didUpdateWidget(covariant ProductGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only when the product list actually changed (a page arrived, or a
    // search/filter replaced it) — NOT on every isLoadingMore flip, or a
    // failing request would be retried in a tight loop.
    if (oldWidget.products.length != widget.products.length) {
      _loadMoreIfShort();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// A page that doesn't overflow the viewport leaves nothing to scroll, so
  /// no scroll event would ever ask for the next one — a big screen, or a
  /// grid with many columns, shows a whole first page without scrolling.
  /// Check once layout is done and keep going, page after page, until the
  /// grid overflows (or there is nothing more to load).
  void _loadMoreIfShort() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScroll();
    });
  }

  /// Triggers loadMore when scrolled within 200px of the bottom.
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (currentScroll >= maxScroll - 200 &&
        widget.hasMore &&
        !widget.isLoadingMore) {
      widget.onLoadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final itemCount = widget.products.length;
    // Add one extra item for the loading indicator when paginating
    final totalCount = widget.hasMore ? itemCount + 1 : itemCount;

    final posSettings = ref.watch(posSettingsProvider).valueOrNull;
    final (:crossAxisCount, :childAspectRatio) = _gridLayoutOf(
      posSettings,
      MediaQuery.of(context).size.width,
    );

    return Container(
      color: PosTheme.backgroundPageOf(context),
      child: GridView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        // Cache extent so off-screen items aren't rebuilt from scratch
        cacheExtent: 500,
        // Keep grid children alive during scrolling
        addAutomaticKeepAlives: true,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: childAspectRatio,
        ),
        itemCount: totalCount,
        itemBuilder: (context, index) {
          // Last item is the loading indicator
          if (index >= itemCount) {
            return const _LoadMoreIndicator();
          }

          final product = widget.products[index];
          // Look up how many of this product are in the cart
          final cart = ref.watch(cartProvider);
          final cartQty = cart.items
              .where((i) => i.product.id == product.id)
              .fold(0, (int sum, i) => sum + i.qty);
          return ProductCard(
            key: ValueKey('product_${product.id}_${product.stock}'),
            product: product,
            cartQty: cartQty,
            // Tap → quick-add directly to cart (Loyverse behaviour), even
            // for products with modifier groups. To choose a modifier
            // (e.g. Sugar Level on an Ice Latte), tap "Modifier" on the
            // cart line afterward.
            onTap: (p) => _addToCart(context, ref, p),
            // + icon → same as tap.
            onQuickAdd: (p) => _addToCart(context, ref, p),
            // Long-press → open modifier sheet for customization before
            // adding, for anyone who prefers to pick options up front.
            onLongPress: widget.onProductLongPress ?? widget.onProductTap,
            onDelete: widget.onDelete,
          );
        },
      ),
    );
  }
}

/// Adds [product] to the cart (tap or quick-add — both routes here) and
/// surfaces a SnackBar when [CartNotifier.addItemFromProduct] blocks the
/// add (out of stock, inactive, not sellable) — mirrors how a blocked
/// barcode-scan add is already reported via `pos_screen.dart`'s
/// `_showBarcodeMessage`.
Future<void> _addToCart(
  BuildContext context,
  WidgetRef ref,
  Product product,
) async {
  final CartMutationResult result = await ref
      .read(cartProvider.notifier)
      .addItemFromProduct(product);
  if (result.ok || !context.mounted) {
    return;
  }
  final String text = result.stockCapAvailableQty != null
      ? context.l10n.cartOnlyStockAvailable(result.stockCapAvailableQty!)
      : (result.message ?? '');
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Shimmering placeholder shown in place of [ProductGrid] while the initial
/// product fetch (`ProductsState.isLoading`) is in flight — same grid
/// layout as the real thing (via [_gridLayoutOf]) so there's no size/column
/// jump the moment products arrive, just real cards fading in where the
/// bones were.
class ProductGridSkeleton extends ConsumerWidget {
  const ProductGridSkeleton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final posSettings = ref.watch(posSettingsProvider).valueOrNull;
    final (:crossAxisCount, :childAspectRatio) = _gridLayoutOf(
      posSettings,
      MediaQuery.of(context).size.width,
    );

    return Container(
      color: PosTheme.backgroundPageOf(context),
      child: Skeletonizer(
        enabled: true,
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: childAspectRatio,
          ),
          // Enough tiles to fill the screen without scrolling; extras are
          // simply clipped by the Container/Scaffold around this grid.
          itemCount: crossAxisCount * 5,
          itemBuilder: (context, index) => const _SkeletonProductCard(),
        ),
      ),
    );
  }
}

/// Bone-shaped stand-in for [ProductCard] — image area, category accent
/// stripe, name line, price line — so [ProductGridSkeleton] reads as "product
/// cards loading" rather than a generic shimmer block.
class _SkeletonProductCard extends StatelessWidget {
  const _SkeletonProductCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(child: Bone()),
          Container(height: 3, color: PosTheme.dividerColorOf(context)),
          const Padding(
            padding: EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Bone.text(width: 90, fontSize: 20),
                SizedBox(height: 8),
                Bone.text(width: 50, fontSize: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact loading indicator shown at the bottom of the grid when loading more.
class _LoadMoreIndicator extends StatelessWidget {
  const _LoadMoreIndicator();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: PosTheme.backgroundPageOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: PosTheme.primaryGreen,
            ),
          ),
        ),
      ),
    );
  }
}
