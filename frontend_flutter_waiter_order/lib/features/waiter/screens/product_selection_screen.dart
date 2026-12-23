import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/waiter_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/waiter_cart_item.dart';
import '../models/waiter_category.dart';
import '../models/waiter_product.dart';
import '../models/waiter_table.dart';
import '../providers/categories_provider.dart';
import '../providers/products_provider.dart';
import '../providers/waiter_cart_provider.dart';
import '../widgets/product_modifier_sheet.dart';
import 'cart_screen.dart';

/// Step 2 of the ordering flow: pick a category, then a product, for
/// [table] — same "category chips filter one product grid" behavior as
/// the QR customer menu (`frontend_flutter_qr_menu`'s `MenuScreen`) and
/// the POS product grid, reusing the same `GET /api/categories` /
/// `GET /api/products` staff endpoints rather than the public QR ones.
class ProductSelectionScreen extends ConsumerWidget {
  const ProductSelectionScreen({super.key, required this.table});

  final WaiterTable table;

  Future<void> _addProduct(
    final BuildContext context,
    final WidgetRef ref,
    final WaiterProduct product,
  ) async {
    final l10n = AppLocalizations.of(context);
    final cartNotifier = ref.read(waiterCartProvider.notifier);
    final cap = WaiterCartNotifier.stockLimitFor(product);
    final currentQty = cartNotifier.qtyForProduct(product.id);
    if (product.isOutOfStock || (cap != null && currentQty >= cap)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.productStockLimitReached('${cap ?? 0}')),
        ),
      );
      return;
    }
    final lineId = cartNotifier.nextLineId();

    if (product.modifierGroups.isEmpty) {
      final addedFull = cartNotifier.addItem(
        WaiterCartItem(lineId: lineId, product: product, quantity: 1),
      );
      if (!addedFull && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.productStockLimitReached('${cap ?? 0}')),
          ),
        );
      }
      return;
    }

    final item = await showProductModifierSheet(
      context,
      product: product,
      lineId: lineId,
    );
    if (item != null) {
      final addedFull = cartNotifier.addItem(item);
      if (!addedFull && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.productStockLimitReached('${cap ?? 0}')),
          ),
        );
      }
    }
  }

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final productsState = ref.watch(productsProvider);
    final categoriesState = ref.watch(categoriesProvider);
    final selectedCategoryId = ref.watch(selectedCategoryIdProvider);
    final cartItems = ref.watch(waiterCartProvider);
    final cartItemCount = ref.watch(waiterCartItemCountProvider);
    final cartTotal = ref.watch(waiterCartTotalProvider);
    final language = ref.watch(appLanguageProvider);
    final currency = watchCurrency(ref);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.productSelectionTitle(table.label))),
      body: Column(
        children: [
          const _ProductSearchField(),
          categoriesState.maybeWhen(
            data: (final categories) => categories.isEmpty
                ? const SizedBox.shrink()
                : _CategoryChips(
                    categories: categories,
                    selectedCategoryId: selectedCategoryId,
                    language: language,
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
          Expanded(
            child: _ProductResults(
              state: productsState,
              emptyLabel: l10n.productSelectionEmpty,
              onLoadMore: () =>
                  unawaited(ref.read(productsProvider.notifier).loadMore()),
              // Same "big image card" grid POS's ProductCard/
              // product_grid.dart and the QR menu's ProductCard both use
              // — this screen's own doc comment already promised a
              // "product grid" to match them, which the plain ListTile
              // row this replaced never actually delivered.
              itemBuilder: (final context, final product) {
                final cartQty = cartItems
                    .where((final item) => item.product.id == product.id)
                    .fold<int>(0, (final s, final i) => s + i.quantity);
                return _ProductCard(
                  product: product,
                  cartQty: cartQty,
                  outOfStockLabel: l10n.productOutOfStockBadge,
                  name: product.localizedName(language),
                  price: formatAmount(product.price, currency),
                  onTap: () => _addProduct(context, ref, product),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: cartItemCount == 0
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(WaiterTheme.spacingMd),
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (final _) => CartScreen(table: table),
                    ),
                  ),
                  child: Text(
                    '${l10n.productViewCart} ($cartItemCount) — '
                    '${formatAmount(cartTotal, currency)}',
                  ),
                ),
              ),
            ),
    );
  }
}

/// What the results area shows for the current [WaiterProductsState]:
/// a spinner while the first page loads, the error if it failed, an empty
/// message, or the scrolling grid.
class _ProductResults extends StatelessWidget {
  const _ProductResults({
    required this.state,
    required this.emptyLabel,
    required this.onLoadMore,
    required this.itemBuilder,
  });

  final WaiterProductsState state;
  final String emptyLabel;
  final VoidCallback onLoadMore;
  final Widget Function(BuildContext context, WaiterProduct product)
      itemBuilder;

  @override
  Widget build(final BuildContext context) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.products.isEmpty) {
      return Center(child: Text('${state.error}'));
    }
    if (state.products.isEmpty) {
      return Center(child: Text(emptyLabel));
    }
    return _ProductGrid(
      products: state.products,
      hasMore: state.hasMore,
      isLoadingMore: state.isLoadingMore,
      onLoadMore: onLoadMore,
      itemBuilder: itemBuilder,
    );
  }
}

/// The product grid, loading its next page as the waiter scrolls near the
/// bottom — ADAPTED from `frontend-flutter-pos/lib/features/pos/widgets/
/// product_grid.dart`'s `ProductGrid`, which pages the same way.
class _ProductGrid extends StatefulWidget {
  const _ProductGrid({
    required this.products,
    required this.hasMore,
    required this.isLoadingMore,
    required this.onLoadMore,
    required this.itemBuilder,
  });

  final List<WaiterProduct> products;
  final bool hasMore;
  final bool isLoadingMore;
  final VoidCallback onLoadMore;
  final Widget Function(BuildContext context, WaiterProduct product)
      itemBuilder;

  @override
  State<_ProductGrid> createState() => _ProductGridState();
}

class _ProductGridState extends State<_ProductGrid> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadMoreIfShort();
  }

  @override
  void didUpdateWidget(covariant final _ProductGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only when the product list actually changed (a page arrived) — NOT on
    // every isLoadingMore flip, or a failing request would be retried in a
    // tight loop.
    if (oldWidget.products.length != widget.products.length) {
      _loadMoreIfShort();
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  /// A page that doesn't overflow the viewport leaves nothing to scroll, so
  /// no scroll event would ever ask for the next one — a tablet, or a grid
  /// with many columns, shows a whole first page without scrolling. Check
  /// once layout is done and keep going, page after page, until the grid
  /// overflows (or there is nothing more to load).
  void _loadMoreIfShort() {
    WidgetsBinding.instance.addPostFrameCallback((final _) {
      if (mounted) _onScroll();
    });
  }

  /// Triggers loadMore when scrolled within 200px of the bottom.
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200 &&
        widget.hasMore &&
        !widget.isLoadingMore) {
      widget.onLoadMore();
    }
  }

  @override
  Widget build(final BuildContext context) {
    final itemCount = widget.products.length;
    // One extra tile for the loading indicator while more pages remain.
    final totalCount = widget.hasMore ? itemCount + 1 : itemCount;
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(
        WaiterTheme.spacingMd,
        WaiterTheme.spacingSm,
        WaiterTheme.spacingMd,
        80,
      ),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisExtent: 210,
        crossAxisSpacing: WaiterTheme.spacingMd,
        mainAxisSpacing: WaiterTheme.spacingMd,
      ),
      itemCount: totalCount,
      itemBuilder: (final context, final index) {
        if (index >= itemCount) {
          return const Center(child: CircularProgressIndicator());
        }
        return widget.itemBuilder(context, widget.products[index]);
      },
    );
  }
}

/// Filters the product grid by name as the cashier types — see
/// [searchQueryProvider]. A `TextEditingController`-owning widget of its
/// own (rather than living inline in [ProductSelectionScreen]'s stateless
/// `build`) so the field keeps its own cursor/focus across rebuilds
/// triggered by unrelated state (cart changes, category taps, ...).
class _ProductSearchField extends ConsumerStatefulWidget {
  const _ProductSearchField();

  @override
  ConsumerState<_ProductSearchField> createState() =>
      _ProductSearchFieldState();
}

class _ProductSearchFieldState extends ConsumerState<_ProductSearchField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: ref.read(searchQueryProvider));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    ref.read(searchQueryProvider.notifier).state = '';
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final hasQuery = ref.watch(searchQueryProvider).isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WaiterTheme.spacingLg,
        WaiterTheme.spacingSm,
        WaiterTheme.spacingLg,
        0,
      ),
      child: TextField(
        controller: _controller,
        onChanged: (final value) =>
            ref.read(searchQueryProvider.notifier).state = value,
        decoration: InputDecoration(
          hintText: l10n.productSearchHint,
          isDense: true,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: hasQuery
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: _clear,
                )
              : null,
        ),
      ),
    );
  }
}

/// ADAPTED from `frontend-flutter-pos/lib/features/pos/widgets/
/// product_card.dart`'s `ProductCard` (also matches the QR menu's own
/// `ProductCard`) — same "big image area over name/price" shape, minus the
/// stock/low-stock/cart-qty badges: `WaiterProduct` deliberately carries no
/// stock fields (see that model's own doc comment), so there's nothing here
/// for those badges to read.
class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.cartQty,
    required this.outOfStockLabel,
    required this.name,
    required this.price,
    required this.onTap,
  });

  final WaiterProduct product;
  final int cartQty;
  final String outOfStockLabel;
  final String name;
  final String price;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cap = WaiterCartNotifier.stockLimitFor(product);
    final isOutOfStock = product.isOutOfStock || (cap != null && cap - cartQty <= 0);
    final colorScheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: isOutOfStock ? 0.55 : 1.0,
      child: Material(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(WaiterTheme.radiusMedium),
        child: InkWell(
          borderRadius: BorderRadius.circular(WaiterTheme.radiusMedium),
          onTap: isOutOfStock ? null : onTap,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(WaiterTheme.radiusMedium),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Expanded (not a fixed AspectRatio) so the image always
                // absorbs exactly the space left over after the text block
                // below, same reasoning as the QR menu's ProductCard.
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _ProductImage(imageUrl: product.imageUrl),
                      if (isOutOfStock)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red.shade700,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              outOfStockLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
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
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: WaiterTheme.fontSizeSm,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        price,
                        style: TextStyle(
                          fontSize: WaiterTheme.fontSizeMd,
                          fontWeight: FontWeight.w800,
                          color: isOutOfStock
                              ? colorScheme.onSurfaceVariant
                              : WaiterTheme.primaryGreen,
                        ),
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

/// A product with no photo (or one that fails to load) falls back to a
/// plain placeholder icon rather than leaving a blank tile.
class _ProductImage extends StatelessWidget {
  const _ProductImage({required this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    if (imageUrl == null || imageUrl!.isEmpty) return _placeholder(context);
    return Image.network(
      imageUrl!,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : _placeholder(context),
      errorBuilder: (context, error, stackTrace) => _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      color: colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.fastfood_outlined,
        size: 32,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _CategoryChips extends ConsumerWidget {
  const _CategoryChips({
    required this.categories,
    required this.selectedCategoryId,
    required this.language,
  });

  final List<WaiterCategory> categories;
  final int? selectedCategoryId;
  final AppLanguage language;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: WaiterTheme.spacingLg,
          vertical: WaiterTheme.spacingSm,
        ),
        itemCount: categories.length + 1,
        separatorBuilder: (final _, final _) =>
            const SizedBox(width: WaiterTheme.spacingSm),
        itemBuilder: (final context, final index) {
          if (index == 0) {
            return PosFilterChip(
              label: l10n.categoryAll,
              selected: selectedCategoryId == null,
              onTap: () =>
                  ref.read(selectedCategoryIdProvider.notifier).state = null,
            );
          }
          final category = categories[index - 1];
          return PosFilterChip(
            label: category.localizedName(language),
            selected: selectedCategoryId == category.id,
            onTap: () =>
                ref.read(selectedCategoryIdProvider.notifier).state =
                    category.id,
          );
        },
      ),
    );
  }
}
