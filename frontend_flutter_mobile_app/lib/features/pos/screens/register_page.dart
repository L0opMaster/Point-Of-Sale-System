import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/store_context_provider.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/connectivity_status_chip.dart';
import '../models/cart_models.dart';
import '../models/product_models.dart';
import '../providers/cart_provider.dart';
import '../providers/category_provider.dart';
import '../providers/order_notifications_provider.dart';
import '../providers/product_provider.dart';
import '../widgets/category_tabs.dart';
import '../widgets/product_grid.dart';
import '../widgets/product_modifier_sheet.dart';
import 'barcode_scan_page.dart';
import 'cart_page.dart';

/// Phone Register: search + scan on top, category chips, a 2-column product
/// grid, and a cart bar at the bottom that opens [CartPage].
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _searchCtl = TextEditingController();
  Timer? _debounce;
  int? _categoryId;

  @override
  void initState() {
    super.initState();
    // Paged: a small first page, more as the grid is scrolled.
    Future.microtask(
      () => ref.read(productsProvider.notifier).loadProducts(paged: true),
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      ref
          .read(productsProvider.notifier)
          .searchProducts(query.trim(), paged: true);
    });
  }

  void _reload() {
    ref.read(categoriesProvider.notifier).loadCategories();
    ref.read(productsProvider.notifier).loadProducts(paged: true);
  }

  void _applyCategory(int? id) {
    setState(() => _categoryId = id);
    ref
        .read(productsProvider.notifier)
        .filterByCategory(id != null && id > 0 ? id : null, paged: true);
  }

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: error ? PosTheme.errorRed : PosTheme.primaryGreen,
        ),
      );
  }

  Future<void> _scan() async {
    final code = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const BarcodeScanPage()));
    if (code == null || !mounted) return;
    final result = await ref
        .read(cartProvider.notifier)
        .addProductByBarcode(code);
    if (!mounted) return;
    _toast(result.message, error: !result.added);
  }

  Future<void> _onProductTap(Product product) async {
    final features = ref.read(selectedStoreFeaturesProvider);
    if (!features.modifiers || product.modifierGroups.isEmpty) {
      final res = await ref.read(cartProvider.notifier).addItemFromProduct(product);
      if (!mounted) return;
      if (!res.ok) {
        final msg = res.stockCapAvailableQty != null
            ? context.l10n.cartOnlyStockAvailable('${res.stockCapAvailableQty}')
            : (res.message ?? context.l10n.errorValidation);
        _toast(msg, error: true);
      }
      return;
    }
    await _pickModifiers(product);
  }

  /// Long-press: choose modifiers before adding.
  Future<void> _pickModifiers(Product product) async {
    final result = await showModalBottomSheet<CartItem>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(PosTheme.radiusLarge),
        ),
      ),
      builder: (_) => ProductModifierSheet(product: product),
    );
    if (result != null) {
      final res = await ref.read(cartProvider.notifier).addItem(result);
      if (!mounted) return;
      if (!res.ok) {
        final msg = res.stockCapAvailableQty != null
            ? context.l10n.cartOnlyStockAvailable('${res.stockCapAvailableQty}')
            : (res.message ?? context.l10n.errorValidation);
        _toast(msg, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final prod = ref.watch(productsProvider);
    final categories = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final features = ref.watch(selectedStoreFeaturesProvider);

    final Widget body;
    if (prod.isLoading && prod.products.isEmpty) {
      body = const ProductGridSkeleton();
    } else if (prod.products.isEmpty) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(prod.error ?? l10n.errorNotFound, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l10n.commonRefresh),
              onPressed: () =>
                  ref.read(productsProvider.notifier).loadProducts(paged: true),
            ),
          ],
        ),
      );
    } else {
      body = ProductGrid(
        products: prod.products,
        hasMore: prod.hasMore,
        isLoadingMore: prod.isLoadingMore,
        onLoadMore: () => ref.read(productsProvider.notifier).loadMore(),
        onProductTap: _onProductTap,
        onProductLongPress: features.modifiers ? _pickModifiers : null,
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: TextField(
          controller: _searchCtl,
          onChanged: _onSearchChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: l10n.posSearchHint,
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            border: const OutlineInputBorder(),
            suffixIcon: _searchCtl.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _searchCtl.clear();
                      _onSearchChanged('');
                      setState(() {});
                    },
                  ),
          ),
        ),
        actions: [
          if (!kIsWeb)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Center(child: ConnectivityStatusChip()),
            ),
          IconButton(
            key: const ValueKey('mobile-register-refresh-button'),
            tooltip: l10n.commonRetry,
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          if ((ref.watch(currentUserProvider)?.hasModule(ModuleKeys.diningWaiter) ?? true) ||
              (ref.watch(currentUserProvider)?.hasModule(ModuleKeys.qrMenu) ?? true))
            const _NotificationBell(),
          IconButton(
            tooltip: l10n.posBarcodeHint,
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: _scan,
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: CategoryTabs(
              categories: categories,
              selectedId: _categoryId,
              onSelected: _applyCategory,
            ),
          ),
          Expanded(child: body),
        ],
      ),
      bottomNavigationBar: const _CartBar(),
    );
  }
}

/// "3 items · 12,000" strip that opens the cart. Hidden when the cart is empty.
class _CartBar extends ConsumerWidget {
  const _CartBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    if (cart.items.isEmpty) return const SizedBox.shrink();
    final currency = watchCurrency(ref);
    final count = cart.items.fold<int>(0, (sum, i) => sum + i.qty);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            backgroundColor: PosTheme.primaryGreen,
          ),
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const CartPage())),
          child: Row(
            children: [
              const Icon(Icons.shopping_cart_outlined),
              const SizedBox(width: 8),
              Text('${context.l10n.posCart} · $count'),
              const Spacer(),
              Text(
                formatAmount(cart.finalTotal, currency),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bell with the unread count of new customer/waiter orders. Opens a list.
class _NotificationBell extends ConsumerWidget {
  const _NotificationBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(orderNotificationsProvider);
    return IconButton(
      tooltip: context.l10n.posNotifications,
      icon: Badge(
        isLabelVisible: state.unreadCount > 0,
        label: Text('${state.unreadCount}'),
        child: const Icon(Icons.notifications_outlined),
      ),
      onPressed: () {
        ref.read(orderNotificationsProvider.notifier).markAllRead();
        showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (_) => const _NotificationList(),
        );
      },
    );
  }
}

class _NotificationList extends ConsumerWidget {
  const _NotificationList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final items = ref.watch(orderNotificationsProvider).notifications;
    if (items.isEmpty) {
      return SizedBox(
        height: 160,
        child: Center(child: Text(l10n.orderNotificationsEmpty)),
      );
    }
    return ListView(
      shrinkWrap: true,
      children: [
        for (final n in items)
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text(
              '${l10n.orderNotificationsTableLabel} ${n.tableNumber} · ${n.saleNumber}',
            ),
            subtitle: n.orderSource == null ? null : Text(n.orderSource!),
          ),
      ],
    );
  }
}
