import 'package:flutter/material.dart';

import '../../../core/models/product.dart';

/// The menu's product grid, loading its next page as the customer scrolls
/// near the bottom — ADAPTED from `frontend-flutter-pos/lib/features/pos/
/// widgets/product_grid.dart`'s `ProductGrid`, which pages the same way.
class PagedProductGrid extends StatefulWidget {
  const PagedProductGrid({
    super.key,
    required this.products,
    required this.hasMore,
    required this.isLoadingMore,
    required this.onLoadMore,
    required this.itemBuilder,
  });

  final List<Product> products;

  /// Whether another page may follow [products]; while true the grid ends
  /// with a spinner tile.
  final bool hasMore;
  final bool isLoadingMore;
  final VoidCallback onLoadMore;
  final Widget Function(BuildContext context, Product product) itemBuilder;

  @override
  State<PagedProductGrid> createState() => _PagedProductGridState();
}

class _PagedProductGridState extends State<PagedProductGrid> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadMoreIfShort();
  }

  @override
  void didUpdateWidget(covariant PagedProductGrid oldWidget) {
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
  Widget build(BuildContext context) {
    final itemCount = widget.products.length;
    // One extra tile for the loading indicator while more pages remain.
    final totalCount = widget.hasMore ? itemCount + 1 : itemCount;
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisExtent: 210,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: totalCount,
      itemBuilder: (context, index) {
        if (index >= itemCount) {
          return const Center(child: CircularProgressIndicator());
        }
        return widget.itemBuilder(context, widget.products[index]);
      },
    );
  }
}
