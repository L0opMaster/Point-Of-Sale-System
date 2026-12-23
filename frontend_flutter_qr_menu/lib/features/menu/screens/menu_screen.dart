import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/cart_provider.dart';
import '../../../core/providers/catalog_events_provider.dart';
import '../../../core/providers/catalog_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/table_session_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../product/widgets/product_detail_sheet.dart';
import '../../table/widgets/status_message_view.dart';
import '../../table/widgets/table_header.dart';
import '../widgets/cart_bottom_bar.dart';
import '../widgets/category_chips.dart';
import '../widgets/paged_product_grid.dart';
import '../widgets/product_card.dart';

/// `/table/:token/menu` — table header, search, category chips, product
/// grid, and a bottom cart bar. The main hub screen of the app.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(cartProvider.notifier).bindTable(widget.token);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = ref.watch(tableSessionProvider);
    final info = session.info;

    if (info == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final formatter = MoneyFormatter(
      currencyCode: info.currencyCode,
      currencySymbol: info.currencySymbol,
    );
    final categoriesAsync = ref.watch(categoriesProvider);
    final productsState = ref.watch(menuProductsProvider);
    final cart = ref.watch(cartProvider);
    // Keeps the /ws/catalog connection alive for as long as this screen is
    // mounted — connect/disconnect itself is driven by table-session
    // status inside the provider (see catalog_events_provider.dart), not
    // by this watch.
    ref.watch(catalogEventsProvider);
    final isKhmer = ref.watch(appLanguageProvider).isKhmer;

    return Scaffold(
      appBar: TableHeader(info: info),
      body: SafeArea(
        top: false,
        child: categoriesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _buildErrorStatus(
            error: error,
            l10n: l10n,
            onRetry: () {
              ref.invalidate(categoriesProvider);
              unawaited(ref.read(menuProductsProvider.notifier).load());
            },
          ),
          data: (categories) {
            return Column(
              children: [
                if (!info.canOrder)
                  Container(
                    width: double.infinity,
                    color: theme.colorScheme.errorContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Text(
                      l10n.tableCannotOrderBanner,
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                if (info.storeName?.isNotEmpty == true)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        l10n.branchLabel(info.storeName!),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: SizedBox(
                    height: 46,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          ref.read(menuSearchQueryProvider.notifier).state =
                              value,
                      decoration: InputDecoration(
                        hintText: l10n.menuSearchHint,
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerHighest,
                        contentPadding: EdgeInsets.zero,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                if (categories.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: CategoryChips(categories: categories),
                  ),
                Expanded(
                  child: _buildProducts(
                    l10n,
                    theme,
                    productsState,
                    cart,
                    formatter,
                    isKhmer,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: cart.isEmpty
          ? null
          : CartBottomBar(
              itemCount: cart.itemCount,
              total: cart.total,
              formatter: formatter,
              onViewCart: () => context.go('/table/${widget.token}/cart'),
            ),
    );
  }

  Widget _buildErrorStatus({
    required Object? error,
    required AppLocalizations l10n,
    required VoidCallback onRetry,
  }) {
    final bool isDisabled = error is ApiException &&
        !error.isNetworkError &&
        (error.statusCode == 403 ||
            error.code == 'MODULE_DISABLED' ||
            error.code == 'FEATURE_DISABLED' ||
            error.statusCode == 400);
    return StatusMessageView(
      icon: isDisabled ? Icons.extension_off_outlined : Icons.wifi_off,
      title: isDisabled
          ? l10n.tableModuleDisabledTitle
          : l10n.tableNetworkErrorTitle,
      subtitle: isDisabled
          ? (error.message.isNotEmpty
              ? error.message
              : l10n.tableModuleDisabledSubtitle)
          : l10n.errorNetwork,
      onRetry: onRetry,
      retryLabel: l10n.commonRetry,
    );
  }

  /// The results area: a spinner while the first page loads, a retry view
  /// if it failed, an empty message, or the paged product grid.
  Widget _buildProducts(
    AppLocalizations l10n,
    ThemeData theme,
    MenuProductsState productsState,
    CartState cart,
    MoneyFormatter formatter,
    bool isKhmer,
  ) {
    if (productsState.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (productsState.error != null && productsState.products.isEmpty) {
      return _buildErrorStatus(
        error: productsState.error,
        l10n: l10n,
        onRetry: () => unawaited(ref.read(menuProductsProvider.notifier).load()),
      );
    }
    if (productsState.products.isEmpty) {
      final filtered =
          ref.read(menuSearchQueryProvider).trim().isNotEmpty ||
          ref.read(selectedCategoryIdProvider) != null;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            filtered ? l10n.menuNoResults : l10n.menuEmpty,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return PagedProductGrid(
      products: productsState.products,
      hasMore: productsState.hasMore,
      isLoadingMore: productsState.isLoadingMore,
      onLoadMore: () =>
          unawaited(ref.read(menuProductsProvider.notifier).loadMore()),
      itemBuilder: (context, product) {
        final cartQty = cart.items
            .where((i) => i.product.id == product.id)
            .fold(0, (sum, i) => sum + i.quantity);
        return ProductCard(
          product: product,
          name: product.nameFor(isKhmer: isKhmer),
          formatter: formatter,
          cartQty: cartQty,
          onTap: () => showProductDetailSheet(
            context,
            product: product,
            formatter: formatter,
          ),
        );
      },
    );
  }
}
