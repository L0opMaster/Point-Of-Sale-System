import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../inventory/widgets/store_picker_field.dart';
import '../../../core/utils/permissions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/catalog_access.dart';
import '../../../core/models/auth_models.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../../core/widgets/pos_filter_dropdown.dart';
import '../../inventory/providers/inventory_store_provider.dart';
import '../providers/category_provider.dart';
import '../providers/product_provider.dart';
import '../models/modifier_models.dart';
import '../models/product_models.dart';
import '../models/unit_models.dart';
import '../services/category_service.dart';
import '../services/demo_product_service.dart';
import '../services/modifier_service.dart';
import '../services/unit_service.dart';
import '../utils/item_list_options.dart';
import '../../../core/widgets/dialog_header.dart';

/// Full end-to-end Item management screen — follows the same list UI as
/// Employees: inline ADD button, checkbox multi-select + bulk delete,
/// search box, and client-side pagination.
///
/// - Lists all products with search & category filter
/// - Create / Edit / Delete products
/// - Syncs with backend API via ProductService
class ItemManagementScreen extends ConsumerStatefulWidget {
  const ItemManagementScreen({super.key});

  @override
  ConsumerState<ItemManagementScreen> createState() =>
      _ItemManagementScreenState();
}

class _ItemManagementScreenState extends ConsumerState<ItemManagementScreen> {
  static const int _pageSize = 6;

  final TextEditingController _searchCtl = TextEditingController();
  int? _filterCategoryId;
  int _currentPage = 0;

  /// Which items are listed (all / active / inactive) and how they're
  /// ordered. Both act on the loaded list on the client, on top of search —
  /// so counts and paging follow them. The sort opens as "All": price, then
  /// stock, then name.
  ItemStatusFilter _statusFilter = ItemStatusFilter.all;
  ItemSort _sort = ItemSort.all;

  // Selected product IDs remain selected when changing pages.
  final Set<int> _selectedProductIds = {};

  bool _hasLoadedOnce = false;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await _loadAll();
      if (mounted) setState(() => _hasLoadedOnce = true);
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtl.dispose();
    super.dispose();
  }

  /// The product provider paginates from the backend in chunks (for the POS
  /// grid's infinite scroll). The admin list needs the *full* matching set
  /// up front so it can paginate client-side like the Employees screen.
  Future<void> _loadAll({String? query}) async {
    final notifier = ref.read(productsProvider.notifier);
    await notifier.loadProducts(query: query, categoryId: _filterCategoryId);
    await _loadRemainingPages();
  }

  /// Pages in the rest of the matching set, one request after the other, and **stops at the first failure**: a failed
  /// page is reported in `ProductState.loadMoreError` (shown with a Retry button) and is never asked for again by
  /// itself. This used to be `while (hasMore) await loadMore()`, which re-requested a failing page forever.
  /// There is deliberately no automatic retry, so there is no back-off to tune: only the user's Retry asks again.
  Future<void> _loadRemainingPages() async {
    final notifier = ref.read(productsProvider.notifier);
    while (mounted && ref.read(productsProvider).hasMore) {
      if (!await notifier.loadMore()) break;
    }
  }

  Future<void> _refresh() async {
    await _loadAll(
        query: _searchCtl.text.trim().isEmpty ? null : _searchCtl.text.trim());
  }

  void _search(String query) {
    setState(() => _currentPage = 0);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _loadAll(query: query.trim().isEmpty ? null : query.trim());
    });
  }

  Future<void> _openCreateItem() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const ProductFormScreen(isEdit: false),
      ),
    );
    if (result == true) {
      await _refresh();
      if (mounted) setState(() => _currentPage = 0);
    }
  }

  Future<void> _openEditItem(Product product) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProductFormScreen(isEdit: true, product: product),
      ),
    );
    if (result == true) await _refresh();
  }

  void _toggleProduct(int productId, bool selected) {
    setState(() {
      if (selected) {
        _selectedProductIds.add(productId);
      } else {
        _selectedProductIds.remove(productId);
      }
    });
  }

  void _toggleCurrentPage(List<Product> pageProducts) {
    final pageIds = pageProducts.map((p) => p.id).toSet();
    final allPageItemsSelected =
        pageIds.isNotEmpty && pageIds.every(_selectedProductIds.contains);

    setState(() {
      if (allPageItemsSelected) {
        _selectedProductIds.removeAll(pageIds);
      } else {
        _selectedProductIds.addAll(pageIds);
      }
    });
  }

  Future<void> _deleteSelectedProducts() async {
    if (_selectedProductIds.isEmpty) return;

    final numberSelected = _selectedProductIds.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return HeaderedAlertDialog(
          title: Text(dialogContext.l10n.itemManagementDeleteItemsTitle),
          content: Text(
            dialogContext.l10n.itemManagementDeleteItemsMessage(numberSelected),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogContext.l10n.commonCancel.toUpperCase()),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogContext.l10n.commonDelete.toUpperCase(),
                  style: const TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    final idsToDelete = _selectedProductIds.toList();

    try {
      for (final productId in idsToDelete) {
        await ref.read(productsProvider.notifier).deleteProduct(productId);
      }

      if (!mounted) return;

      final remaining = ref.read(productsProvider).products;
      final totalPages =
          remaining.isEmpty ? 1 : (remaining.length / _pageSize).ceil();

      setState(() {
        _selectedProductIds.clear();
        if (_currentPage >= totalPages) {
          _currentPage = totalPages - 1;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n
              .itemManagementItemsDeletedSuccess(idsToDelete.length)),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(context.l10n.itemManagementFailedToDeleteItems('$e'))),
      );
    }
  }

  void _setStatusFilter(ItemStatusFilter filter) {
    setState(() {
      _statusFilter = filter;
      _currentPage = 0;
    });
  }

  void _setCategoryFilter(int? categoryId) {
    if (_filterCategoryId == categoryId) return;
    setState(() {
      _filterCategoryId = categoryId;
      _currentPage = 0;
    });
    _loadAll(
      query: _searchCtl.text.trim().isEmpty ? null : _searchCtl.text.trim(),
    );
  }

  void _setSort(ItemSort sort) {
    setState(() {
      _sort = sort;
      _currentPage = 0;
    });
  }

  Widget _buildCategoryFilter() {
    final l10n = context.l10n;
    final language = ref.watch(appLanguageProvider);
    final categories =
        ref.watch(categoriesProvider).valueOrNull ?? const <Category>[];
    final selectedId = _filterCategoryId != null &&
            categories.any((c) => c.id == _filterCategoryId)
        ? _filterCategoryId
        : null;
    return PosFilterDropdown<int>(
      key: const ValueKey('item-category-filter'),
      value: selectedId,
      allLabel: l10n.itemManagementCategoryFilterAll,
      allIcon: Icons.category_outlined,
      options: [
        for (final cat in categories)
          PosFilterOption<int>(
            value: cat.id,
            label: cat.localizedName(language),
          ),
      ],
      onChanged: _setCategoryFilter,
    );
  }

  /// Dropdown on the toolbar row that narrows the list to active or inactive
  /// items — the same control as the Tables screen's status filter.
  Widget _buildStatusFilter() {
    final l10n = context.l10n;
    return PosFilterDropdown<ItemStatusFilter>(
      // `all` is the dropdown's own "no filter" entry (value null).
      value: _statusFilter == ItemStatusFilter.all ? null : _statusFilter,
      allLabel: l10n.itemManagementStatusFilterAll,
      options: [
        PosFilterOption(
          value: ItemStatusFilter.active,
          label: l10n.commonActive,
          color: PosTheme.successGreen,
        ),
        PosFilterOption(
          value: ItemStatusFilter.inactive,
          label: l10n.commonInactive,
          color: PosTheme.errorRed,
        ),
      ],
      onChanged: (filter) => _setStatusFilter(filter ?? ItemStatusFilter.all),
    );
  }

  /// The sort switches under the toolbar: All, Price, Stock, Name. They are
  /// independent on/off chips; "All" is just a shortcut for all three on
  /// (see [ItemSort]).
  Widget _buildSortRow() {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 0, 30, 20),
      // Full width, so the line starts at the same left edge as the ADD ITEM
      // button (the card's Column would otherwise center a shrink-wrapped
      // Wrap).
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Text(
                l10n.itemManagementSortByLabel,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Colors.black54,
                ),
              ),
            ),
            PosFilterChip(
              label: l10n.commonAll,
              selected: _sort.isAll,
              onTap: () => _setSort(_sort.toggleAll()),
            ),
            PosFilterChip(
              label: l10n.itemManagementSortPrice,
              selected: _sort.price,
              onTap: () => _setSort(_sort.copyWith(price: !_sort.price)),
            ),
            PosFilterChip(
              label: l10n.itemManagementSortStock,
              selected: _sort.stock,
              onTap: () => _setSort(_sort.copyWith(stock: !_sort.stock)),
            ),
            PosFilterChip(
              label: l10n.itemManagementSortName,
              selected: _sort.name,
              onTap: () => _setSort(_sort.copyWith(name: !_sort.name)),
            ),
            const SizedBox(width: 4),
            _buildCategoryFilter(),
          ],
        ),
      ),
    );
  }

  User? _user;

  /// May the signed-in user press this action's button? (see CatalogAccess)
  bool _can(String action) => CatalogAccess.can(_user, action);

  @override
  Widget build(BuildContext context) {
    _user = ref.watch(currentUserProvider);
    final state = ref.watch(productsProvider);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.navItems),
          elevation: 0.5,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: context.l10n.commonRefresh,
              onPressed: _refresh,
            ),
          ],
        ),
        body: SafeArea(child: Builder(builder: (context) {
          if (!_hasLoadedOnce) {
            if (state.isLoading) {
              return const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              );
            }
            if (state.error != null) {
              return _buildErrorState(state.error!);
            }
          }

          final isFiltered =
              _searchCtl.text.trim().isNotEmpty || _filterCategoryId != null;

          // A failed load with nothing to show is an error, whether or not a search is typed.
          if (!state.isLoading && state.products.isEmpty && state.error != null) {
            return _buildErrorState(state.error!);
          }

          if (!state.isLoading && !isFiltered && state.products.isEmpty) {
            if (state.error != null) {
              return _buildErrorState(state.error!);
            }
            return _buildEmptyState();
          }

          final list = _buildItemList(state.products, loading: state.isLoading);
          if (state.loadMoreError == null) return list;
          return Column(
            children: [
              _buildLoadMoreError(state.loadMoreError!),
              Expanded(child: list),
            ],
          );
        })),
      ),
    );
  }

  /// Shown in place of the whole item list on first load (`!_hasLoadedOnce`
  /// while `state.isLoading`) — same Card/toolbar chrome as [_buildItemList]
  /// (so the header/search bar don't jump into existence once data
  /// arrives), with [_SkeletonItemRow]s standing in for the not-yet-loaded
  /// product rows.
  Widget _buildSkeletonList() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(28),
      children: [
        Card(
          color: Colors.white,
          elevation: 3,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(30, 28, 30, 22),
                child: Row(
                  children: [
                    Visibility(visible: _can(CatalogAccess.itemsCreate), child: ElevatedButton.icon(
                      onPressed: _openCreateItem,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: PosTheme.primaryGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(160, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: Text(
                        context.l10n.itemManagementAddItem.toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    )),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _buildStatusFilter(),
                          SizedBox(
                            width: 260,
                            height: 42,
                            child: TextField(
                              enabled: false,
                              decoration: InputDecoration(
                                hintText: context.l10n.itemManagementSearchHint,
                                prefixIcon: const Icon(Icons.search, size: 20),
                                filled: true,
                                fillColor: PosTheme.backgroundPage,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                      PosTheme.radiusMedium),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 0,
                                  horizontal: 12,
                                ),
                                isDense: true,
                              ),
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _buildSortRow(),
              const Divider(height: 1),
              Skeletonizer(
                enabled: true,
                child: Column(
                  children: List.generate(8, (_) => const _SkeletonItemRow()),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildItemList(List<Product> loadedProducts, {required bool loading}) {
    // Active/Inactive narrows the loaded list, then the sort orders it — so
    // the counts, the paging and "select all on this page" all follow both.
    final filteredByCategory = _filterCategoryId == null
        ? loadedProducts
        : loadedProducts
            .where((p) => p.categoryId == _filterCategoryId)
            .toList();
    final allProducts = _sort.apply(
      _statusFilter.apply(filteredByCategory),
      ref.watch(appLanguageProvider),
    );
    final totalItems = allProducts.length;
    final totalPages = math.max(1, (totalItems / _pageSize).ceil());
    final safeCurrentPage = math.min(_currentPage, totalPages - 1);

    final startIndex = safeCurrentPage * _pageSize;
    final endIndex = math.min(startIndex + _pageSize, totalItems);
    final pageProducts = allProducts.sublist(startIndex, endIndex);

    final pageIds = pageProducts.map((p) => p.id).toSet();
    final allPageItemsSelected =
        pageIds.isNotEmpty && pageIds.every(_selectedProductIds.contains);
    final somePageItemsSelected = pageIds.any(_selectedProductIds.contains);

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(28),
        children: [
          Card(
            color: Colors.white,
            elevation: 3,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 28, 30, 22),
                  child: Row(
                    children: [
                      Visibility(visible: _can(CatalogAccess.itemsCreate), child: ElevatedButton.icon(
                        onPressed: _openCreateItem,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PosTheme.primaryGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(160, 50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        icon: const Icon(Icons.add),
                        label: Text(
                          context.l10n.itemManagementAddItem.toUpperCase(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      )),
                      const SizedBox(width: 12),
                      Visibility(visible: _can(CatalogAccess.itemsDelete), child: IconButton(
                        tooltip: context
                            .l10n.itemManagementDeleteSelectedItemsTooltip,
                        onPressed: _selectedProductIds.isEmpty
                            ? null
                            : _deleteSelectedProducts,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(50, 50),
                          foregroundColor: Colors.red,
                          disabledForegroundColor: Colors.grey.shade400,
                          side: BorderSide(
                            color: _selectedProductIds.isEmpty
                                ? Colors.grey.shade300
                                : Colors.red,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        icon: const Icon(Icons.delete_outline),
                      )),
                      if (_selectedProductIds.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        Text(
                          context.l10n.itemManagementSelectedCount(
                              _selectedProductIds.length),
                          style: const TextStyle(
                            fontWeight: FontWeight.w500,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                      const SizedBox(width: 12),
                      Expanded(
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _buildStatusFilter(),
                            SizedBox(
                              width: 260,
                              height: 42,
                              child: TextField(
                                controller: _searchCtl,
                                onChanged: _search,
                                decoration: InputDecoration(
                                  hintText:
                                      context.l10n.itemManagementSearchHint,
                                  prefixIcon:
                                      const Icon(Icons.search, size: 20),
                                  suffixIcon: _searchCtl.text.isNotEmpty
                                      ? IconButton(
                                          icon:
                                              const Icon(Icons.clear, size: 18),
                                          onPressed: () {
                                            _searchCtl.clear();
                                            _search('');
                                          },
                                        )
                                      : null,
                                  filled: true,
                                  fillColor: PosTheme.backgroundPage,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                        PosTheme.radiusMedium),
                                    borderSide: BorderSide.none,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 0,
                                    horizontal: 12,
                                  ),
                                  isDense: true,
                                ),
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _buildSortRow(),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 18,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 42,
                        child: Checkbox(
                          tristate: true,
                          value: allPageItemsSelected
                              ? true
                              : somePageItemsSelected
                                  ? null
                                  : false,
                          onChanged: (_) => _toggleCurrentPage(pageProducts),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.l10n.navItems,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                      Text(
                        context.l10n.itemManagementShowingCount(
                            pageProducts.length, totalItems),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (pageProducts.isEmpty)
                  _buildNoResultsRow(loading: loading)
                else
                  ...pageProducts.map(_buildItemRow),
                if (pageProducts.isNotEmpty)
                  _buildPaginationControls(
                    currentPage: safeCurrentPage,
                    totalPages: totalPages,
                    totalItems: totalItems,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoResultsRow({required bool loading}) {
    if (loading) {
      return Skeletonizer(
        enabled: true,
        child: Column(
          children: List.generate(6, (_) => const _SkeletonItemRow()),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 44, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              context.l10n.itemManagementNoItemsFound,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemRow(Product product) {
    final p = product;
    final selected = _selectedProductIds.contains(p.id);

    final subtitleParts = [
      if (p.sku.isNotEmpty) '${context.l10n.formSku}: ${p.sku}',
      if (p.categoryNameEn != null) p.categoryNameEn!,
    ];
    final subtitle = subtitleParts.isEmpty
        ? context.l10n.itemManagementNoCategorySet
        : subtitleParts.join(' • ');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
          child: Row(
            children: [
              SizedBox(
                width: 42,
                child: Checkbox(
                  value: selected,
                  onChanged: (value) => _toggleProduct(p.id, value ?? false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: _can(CatalogAccess.itemsEdit) ? () => _openEditItem(p) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: PosTheme.primaryGreen,
                            borderRadius: BorderRadius.circular(24),
                            image: p.imageUrl != null && p.imageUrl!.isNotEmpty
                                ? DecorationImage(
                                    image: NetworkImage(p.imageUrl!),
                                    fit: BoxFit.cover,
                                  )
                                : null,
                          ),
                          child: (p.imageUrl == null || p.imageUrl!.isEmpty)
                              ? const Icon(Icons.inventory_2,
                                  color: Colors.white)
                              : null,
                        ),
                        const SizedBox(width: 22),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.localizedName(ref.watch(appLanguageProvider)),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: Colors.black54,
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatAmount(p.price, watchCurrency(ref)),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: PosTheme.primaryGreen,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: p.active
                          ? PosTheme.successGreen.withValues(alpha: 0.12)
                          : PosTheme.errorRed.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      p.active
                          ? context.l10n.commonActive.toUpperCase()
                          : context.l10n.commonInactive.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.active
                            ? PosTheme.successGreen
                            : PosTheme.errorRed,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildPaginationControls({
    required int currentPage,
    required int totalPages,
    required int totalItems,
  }) {
    final firstItem = totalItems == 0 ? 0 : currentPage * _pageSize + 1;
    final lastItem = math.min((currentPage + 1) * _pageSize, totalItems);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            context.l10n
                .itemManagementRangeOfTotal(firstItem, lastItem, totalItems),
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(width: 20),
          IconButton(
            tooltip: context.l10n.itemManagementFirstPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = 0),
            icon: const Icon(Icons.first_page),
          ),
          IconButton(
            tooltip: context.l10n.itemManagementPreviousPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = currentPage - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 100),
            alignment: Alignment.center,
            child: Text(
              context.l10n
                  .itemManagementPageOfPages(currentPage + 1, totalPages),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          IconButton(
            tooltip: context.l10n.itemManagementNextPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = currentPage + 1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: context.l10n.itemManagementLastPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = totalPages - 1),
            icon: const Icon(Icons.last_page),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: Card(
              color: Colors.white,
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 40,
                  vertical: 45,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 105,
                      height: 105,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.inventory_2_outlined,
                        size: 52,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      context.l10n.navItems,
                      style: const TextStyle(
                          fontSize: 30, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      context.l10n.itemManagementEmptyStateDescription,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(fontSize: 18, color: Colors.black54),
                    ),
                    const SizedBox(height: 28),
                    Visibility(visible: _can(CatalogAccess.itemsCreate), child: ElevatedButton.icon(
                      onPressed: _openCreateItem,
                      style: ElevatedButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: const Size(165, 54),
                      ),
                      icon: const Icon(Icons.add),
                      label: Text(
                        context.l10n.itemManagementAddItem.toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    )),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A later page failed: the products loaded so far stay on screen; the user decides when to ask again.
  Widget _buildLoadMoreError(String error) {
    return Material(
      color: Colors.red.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.red),
            const SizedBox(width: 12),
            Expanded(child: Text(error, maxLines: 2, overflow: TextOverflow.ellipsis)),
            TextButton(
              onPressed: _loadRemainingPages,
              child: Text(context.l10n.commonRetry.toUpperCase()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.red),
            const SizedBox(height: 16),
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _refresh,
              child: Text(context.l10n.commonRetry.toUpperCase()),
            ),
          ],
        ),
      ),
    );
  }
}

/// Product types selectable from the form — limited to the ones
/// ProductService.validateProduct accepts with no other linked data
/// (VARIANT_PARENT/VARIANT need a parent product, BUNDLE needs a bundle
/// mode + components — this form has no UI for either, so offering them
/// here would let a save fail with a confusing backend validation error).
const List<String> _productTypeOptions = [
  'SALE_ITEM',
  'STOCK_ITEM',
  'SERVICE',
  'INGREDIENT',
  'CONVERSION_ONLY',
];

String _productTypeLabel(BuildContext context, String type) {
  switch (type) {
    case 'STOCK_ITEM':
      return context.l10n.itemManagementProductTypeStockItem;
    case 'SERVICE':
      return context.l10n.itemManagementProductTypeService;
    case 'INGREDIENT':
      return context.l10n.itemManagementProductTypeIngredient;
    case 'CONVERSION_ONLY':
      return context.l10n.itemManagementProductTypeConversionOnly;
    case 'SALE_ITEM':
    default:
      return context.l10n.itemManagementProductTypeSaleItem;
  }
}

/// Bone-shaped stand-in for [_ItemManagementScreenState._buildItemRow] —
/// checkbox gutter, circular image, name/subtitle lines, price + status
/// badge — shown (via [Skeletonizer]) while the product list is loading.
class _SkeletonItemRow extends StatelessWidget {
  const _SkeletonItemRow();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 28, vertical: 18),
          child: Row(
            children: [
              SizedBox(width: 42, child: Bone.icon(size: 20)),
              SizedBox(width: 12),
              Bone.circle(size: 48),
              SizedBox(width: 22),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Bone.text(width: 160, fontSize: 16),
                    SizedBox(height: 5),
                    Bone.text(width: 100, fontSize: 14),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Bone.text(width: 60, fontSize: 15),
                  SizedBox(height: 4),
                  Bone(
                    width: 64,
                    height: 20,
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                ],
              ),
            ],
          ),
        ),
        Divider(height: 1),
      ],
    );
  }
}

/// Full-screen form for creating or editing a product.
/// Integrates with backend API via ProductService.
class ProductFormScreen extends ConsumerStatefulWidget {
  final bool isEdit;
  final Product? product;

  const ProductFormScreen({
    required this.isEdit,
    this.product,
  });

  @override
  ConsumerState<ProductFormScreen> createState() => ProductFormScreenState();
}

class ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameEnCtl;
  late final TextEditingController _nameKmCtl;
  late final TextEditingController _skuCtl;
  late final TextEditingController _barcodeCtl;
  late final TextEditingController _priceCtl;
  late final TextEditingController _costCtl;
  /// The cost on record. Only [_adjustCost] changes it while editing; a save sends it back unchanged.
  late double _currentCost;
  late final TextEditingController _taxRateCtl;
  late final TextEditingController _initialStockCtl;
  late final TextEditingController _lowStockCtl;
  late final TextEditingController _imageUrlCtl;
  late final TextEditingController _descriptionCtl;
  bool _uploadingImage = false;
  bool _generatingSku = false;
  bool _generatingBarcode = false;

  bool _active = true;
  bool _sellable = true;
  bool _purchasable = false;
  bool _trackInventory = false;

  /// This item's own Taxable switch. OFF keeps the rate on file but the item is
  /// never taxed; it sits beneath the shop's Global Tax master switch.
  bool _taxEnabled = false;
  int _categoryId = 0;
  String _productType = 'SALE_ITEM';
  bool _saving = false;
  List<Category> _categories = [];

  // ── Units ──
  // null means "use the store default (EACH)" — matches
  // ProductService.resolveUnit's backend fallback, so leaving these unset
  // is a valid, intentional choice, not a validation error.
  int? _saleUnitId;
  int? _purchaseUnitId;
  int? _stockUnitId;
  List<Unit> _units = [];

  // ── Modifiers ──
  // A modifier GROUP (e.g. "Size", "Toppings") is applied to a product with
  // a switch here; the customer picks individual OPTIONS from that group
  // when the product is added to the cart (see ProductModifierSheet).
  List<ModifierGroupResponse> _modifierGroups = [];
  bool _loadingModifiers = true;
  late Set<int> _initialModifierGroupIds;
  late Set<int> _selectedModifierGroupIds;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _initialModifierGroupIds =
        p?.modifierGroups.map((g) => g.id).toSet() ?? <int>{};
    _selectedModifierGroupIds = {..._initialModifierGroupIds};
    _loadModifierGroups();
    _nameEnCtl = TextEditingController(text: p?.nameEn ?? '');
    _nameKmCtl = TextEditingController(text: p?.nameKm ?? '');
    _skuCtl = TextEditingController(text: p?.sku ?? '');
    _barcodeCtl = TextEditingController(text: p?.barcode ?? '');
    _priceCtl = TextEditingController(
        text: p != null ? p.price.toStringAsFixed(2) : '');
    _costCtl = TextEditingController(
        text: p != null && !p.costUnset ? p.cost.toStringAsFixed(2) : '');
    _currentCost = p?.cost ?? 0;
    // Shown/entered as a percentage (e.g. "8"), stored as a fraction (0.08)
    // — matches the convention the old store-wide Settings → Tax field used.
    _taxRateCtl = TextEditingController(
        text: p != null ? (p.taxRate * 100).toStringAsFixed(2) : '');
    _initialStockCtl = TextEditingController(
        text: p != null ? p.stock.toInt().toString() : '0');
    _lowStockCtl = TextEditingController(
        text: p != null ? p.lowStockThreshold.toInt().toString() : '5');
    _imageUrlCtl = TextEditingController(text: p?.imageUrl ?? '');
    _descriptionCtl = TextEditingController(text: p?.description ?? '');
    if (p != null) {
      _active = p.active;
      _sellable = p.sellable;
      _purchasable = p.purchasable;
      _trackInventory = p.trackInventory;
      _taxEnabled = p.taxEnabled;
      _categoryId = p.categoryId;
      _productType = p.productType;
      _saleUnitId = p.saleUnitId;
      _purchaseUnitId = p.purchaseUnitId;
      _stockUnitId = p.stockUnitId;
    }
    // Load categories
    Future.microtask(() async {
      try {
        final service = ref.read(categoryServiceProvider);
        final cats = await service.list();
        if (mounted) {
          setState(() {
            _categories = cats.where((c) => c.active).toList();
          });
        }
      } catch (_) {}
    });
    // Load units (for the Sale/Purchase/Stock unit dropdowns).
    Future.microtask(() async {
      try {
        final units = await ref.read(unitServiceProvider).list(active: true);
        if (mounted) setState(() => _units = units);
      } catch (_) {}
    });
  }

  int? _safeUnitValue(int? id) =>
      id != null && _units.any((u) => u.id == id) ? id : null;

  Future<void> _loadModifierGroups() async {
    try {
      final groups = await ref.read(modifierServiceProvider).getGroups();
      if (mounted) {
        setState(() {
          _modifierGroups = groups;
          _loadingModifiers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingModifiers = false);
    }
  }

  @override
  void dispose() {
    _nameEnCtl.dispose();
    _nameKmCtl.dispose();
    _skuCtl.dispose();
    _barcodeCtl.dispose();
    _priceCtl.dispose();
    _costCtl.dispose();
    _taxRateCtl.dispose();
    _initialStockCtl.dispose();
    _lowStockCtl.dispose();
    _imageUrlCtl.dispose();
    _descriptionCtl.dispose();
    super.dispose();
  }

  /// Pick an image: show dialog with URL entry or upload from file.
  Future<void> _pickImage(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final urlCtl = TextEditingController();
        return HeaderedAlertDialog(
          title: Text(ctx.l10n.itemManagementProductImageTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlCtl,
                decoration: InputDecoration(
                  labelText: ctx.l10n.itemManagementImageUrlLabel,
                  hintText: 'https://...',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.link, size: 18),
                  label: Text(ctx.l10n.itemManagementUseUrl),
                  onPressed: () {
                    final url = urlCtl.text.trim();
                    if (url.isNotEmpty) Navigator.of(ctx).pop(url);
                  },
                ),
              ),
              const Divider(height: 24),
              Text(ctx.l10n.itemManagementOrUploadFromDevice,
                  style:
                      TextStyle(fontSize: 12, color: PosTheme.textSecondary)),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: Text(ctx.l10n.itemManagementUploadImage),
                  // Closes the dialog first, then the actual device picker
                  // + upload runs against this screen's own state below —
                  // the dialog's own BuildContext is gone the moment a
                  // system picker sheet takes over.
                  onPressed: () =>
                      Navigator.of(ctx).pop('__upload_from_device__'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: Text(ctx.l10n.commonCancel),
            ),
          ],
        );
      },
    );

    if (result == null) return;
    if (result == '__upload_from_device__') {
      await _uploadImageFromDevice();
      return;
    }
    setState(() => _imageUrlCtl.text = result);
  }

  /// Opens the device's photo gallery, uploads the chosen image to the
  /// existing `POST /api/media/upload` endpoint, and fills [_imageUrlCtl]
  /// with the URL the backend returns — same `{url, path}` response shape
  /// `ApiService.uploadFile` was already built for.
  Future<void> _uploadImageFromDevice() async {
    final XFile? picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null || !mounted) return;

    setState(() => _uploadingImage = true);
    try {
      final bytes = await picked.readAsBytes();
      final result = await ref.read(apiServiceProvider).uploadFile(
            '/api/media/upload',
            bytes: bytes,
            filename: picked.name,
          );
      final url = result['url'] as String?;
      if (!mounted) return;
      if (url != null && url.isNotEmpty) {
        setState(() => _imageUrlCtl.text = url);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('${context.l10n.itemManagementImageUploadFailed}: $e')),
      );
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  /// Fills [_skuCtl] with a fresh, backend-verified-unique SKU — see the
  /// Generate icon next to the SKU field. Overwrites whatever was already
  /// typed, same as tapping "Generate QR code" replaces a table's existing
  /// token (the established pattern this mirrors) rather than appending.
  Future<void> _generateSku() async {
    setState(() => _generatingSku = true);
    try {
      final sku = await ref.read(productServiceProvider).generateSku();
      if (!mounted) return;
      setState(() => _skuCtl.text = sku);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('${context.l10n.itemManagementGenerateFailed}: $e')),
      );
    } finally {
      if (mounted) setState(() => _generatingSku = false);
    }
  }

  /// Barcode counterpart to [_generateSku].
  Future<void> _generateBarcode() async {
    setState(() => _generatingBarcode = true);
    try {
      final barcode = await ref.read(productServiceProvider).generateBarcode();
      if (!mounted) return;
      setState(() => _barcodeCtl.text = barcode);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('${context.l10n.itemManagementGenerateFailed}: $e')),
      );
    } finally {
      if (mounted) setState(() => _generatingBarcode = false);
    }
  }

  /// The only way to change the cost of an EXISTING product. The Cost field is read-only while editing because a normal save never
  /// writes the cost (goods receipts own it, as a weighted average). The server requires the permission a product edit needs
  /// (CATALOG_ITEMS_COST_ADJUST) and keeps the reason in the audit log.
  Future<void> _adjustCost() async {
    final product = widget.product;
    if (product == null) return;
    final l10n = context.l10n;
    final costCtl = TextEditingController();
    final reasonCtl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final newCost = await showDialog<double>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        title: Text(l10n.itemManagementAdjustCostTitle),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.itemManagementAdjustCostCurrent(_currentCost.toStringAsFixed(2))),
              const SizedBox(height: 12),
              TextFormField(
                controller: costCtl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: l10n.itemManagementAdjustCostNewLabel,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.isEmpty) return l10n.commonRequired;
                  // what the backend accepts: zero or more, at most 2 decimals
                  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) return l10n.itemManagementInvalidNumber;
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: reasonCtl,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: l10n.itemManagementAdjustCostReasonLabel,
                  hintText: l10n.itemManagementAdjustCostReasonHint,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => (v ?? '').trim().isEmpty ? l10n.commonRequired : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(dialogContext).pop(double.parse(costCtl.text.trim()));
            },
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
    final reason = reasonCtl.text.trim();
    if (newCost == null || !mounted) return;
    try {
      final updated = await ref.read(productServiceProvider).adjustCost(product.id, newCost, reason);
      if (!mounted) return;
      setState(() {
        _currentCost = updated.cost;
        _costCtl.text = updated.cost.toStringAsFixed(2);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.itemManagementAdjustCostDone(updated.cost.toStringAsFixed(2))),
          backgroundColor: PosTheme.successGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final forbidden = e is ApiException && e.statusCode == 403;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(forbidden
              ? context.l10n.itemManagementAdjustCostForbidden
              : context.l10n.itemManagementFailedToSave('$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    // Validate required fields (backend @NotBlank / @NotNull)
    if (_skuCtl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.itemManagementSkuRequired),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }
    if (_barcodeCtl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.itemManagementBarcodeRequired),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }
    if (_nameKmCtl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.itemManagementKhmerNameRequired),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }
    if (_categoryId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.itemManagementPleaseSelectCategory),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      final service = ref.read(productServiceProvider);
      final price = double.tryParse(_priceCtl.text) ?? 0;
      final rawCostText = _costCtl.text.trim();
      final double? parsedCost =
          rawCostText.isEmpty ? null : double.tryParse(rawCostText);
      // Blank is fine while Taxable is off (a rate can stay on file unused).
      final taxRatePercent = double.tryParse(_taxRateCtl.text.trim()) ?? 0;
      // a new item the user may not stock opens with no stock at all (the field is hidden, and the server would ignore it anyway)
      final stock = (!widget.isEdit && !_showsOpeningStock) ? 0 : (int.tryParse(_initialStockCtl.text) ?? 0);
      // Opening stock of a NEW product goes to this device's store (device -> register -> store); never a guessed store.
      final openingStoreId = (widget.isEdit || !_showsOpeningStock) ? null : ref.read(inventoryStoreIdProvider);
      if (!widget.isEdit && _trackInventory && stock > 0 && openingStoreId == null) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(ref.read(inventoryStoreProvider) is InventoryStorePick
                  ? context.l10n.storePickerMessage
                  : context.l10n.inventoryStoreUnboundMessage),
              backgroundColor: PosTheme.errorRed),
        );
        return;
      }

      final product = Product(
        id: widget.product?.id ?? 0,
        sku: _skuCtl.text.trim(),
        barcode: _barcodeCtl.text.trim(),
        nameEn: _nameEnCtl.text.trim(),
        nameKm: _nameKmCtl.text.trim(),
        imageUrl:
            _imageUrlCtl.text.trim().isEmpty ? null : _imageUrlCtl.text.trim(),
        description: _descriptionCtl.text.trim().isEmpty
            ? null
            : _descriptionCtl.text.trim(),
        // Editing never changes the cost (the server ignores it anyway): send the one on record.
        cost: widget.isEdit ? _currentCost : (parsedCost ?? 0),
        costUnset: widget.isEdit
            ? (widget.product?.costUnset ?? false)
            : parsedCost == null,
        price: price,
        taxRate: taxRatePercent / 100,
        taxEnabled: _taxEnabled,
        active: _active,
        sellable: _sellable,
        purchasable: _purchasable,
        trackInventory: _trackInventory,
        productType: _productType,
        lowStockThreshold: (int.tryParse(_lowStockCtl.text) ?? 5).toDouble(),
        categoryId: _categoryId,
        stock: stock.toDouble(),
        openingStockStoreId: openingStoreId,
        // This form has no UI for parent/variant — carry the existing
        // product's values through unchanged rather than dropping them,
        // which previously reset them to null (clearing the parent link)
        // on every edit.
        parentProductId: widget.product?.parentProductId,
        variantLabel: widget.product?.variantLabel,
        saleUnitId: _saleUnitId,
        purchaseUnitId: _purchaseUnitId,
        stockUnitId: _stockUnitId,
      );

      final saved = widget.isEdit
          ? await service.updateProduct(product)
          : await service.createProduct(product);

      await _syncModifierGroups(saved.id);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.isEdit
                ? context.l10n.itemManagementItemUpdated(product.nameEn)
                : context.l10n.itemManagementItemCreated(product.nameEn)),
            backgroundColor: PosTheme.successGreen,
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.itemManagementFailedToSave('$e')),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Applies any modifier-switch changes to the saved product. `updateGroupProducts`
  /// replaces a whole group's product list, so each changed group's current list is
  /// read first and this product's id is added to or removed from it.
  ///
  /// The product itself has already been saved by the time this runs, so a
  /// failure here is reported as a non-fatal warning rather than failing the
  /// whole save.
  Future<void> _syncModifierGroups(int productId) async {
    final added =
        _selectedModifierGroupIds.difference(_initialModifierGroupIds);
    final removed =
        _initialModifierGroupIds.difference(_selectedModifierGroupIds);
    if (added.isEmpty && removed.isEmpty) return;

    final service = ref.read(modifierServiceProvider);
    try {
      for (final groupId in {...added, ...removed}) {
        final currentIds = (await service.getGroupProducts(groupId)).toSet();
        if (added.contains(groupId)) {
          currentIds.add(productId);
        } else {
          currentIds.remove(productId);
        }
        await service.updateGroupProducts(
          groupId: groupId,
          productIds: currentIds.toList(),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.itemManagementModifiersNotUpdated('$e')),
            backgroundColor: PosTheme.warningAmber,
          ),
        );
      }
    }
  }

  /// "Store: <name>" under Initial Stock of a new product: where the opening stock will go (this device's store).
  String? _openingStoreHelper() {
    if (widget.isEdit) return null;
    final store = ref.watch(inventoryStoreProvider);
    if (store is! InventoryStoreReady) return null;
    final name = store.storeName?.trim();
    return name == null || name.isEmpty ? null : context.l10n.inventoryStoreBanner(name);
  }

  User? _user;

  /// May the signed-in user press this action's button? (see CatalogAccess)
  bool _can(String action) => CatalogAccess.can(_user, action);

  /// Opening stock (and its store) is offered on a NEW item only to someone who may write stock.
  bool get _showsOpeningStock => widget.isEdit || CatalogAccess.canWriteOpeningStock(_user);

  @override
  Widget build(BuildContext context) {
    _user = ref.watch(currentUserProvider);
    final isEdit = widget.isEdit;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit
            ? context.l10n.itemManagementEditItemTitle
            : context.l10n.itemManagementNewItemTitle),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(context.l10n.commonSave,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, color: Colors.white)),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ── Basic Info ──
            _sectionHeader(context.l10n.itemManagementSectionBasicInfo),
            const SizedBox(height: 8),
            TextFormField(
              controller: _nameEnCtl,
              decoration: InputDecoration(
                labelText: '${context.l10n.formNameEn} *',
                border: const OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? context.l10n.commonRequired
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameKmCtl,
              decoration: InputDecoration(
                labelText: '${context.l10n.formNameKm} *',
                border: const OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? context.l10n.commonRequired
                  : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _skuCtl,
                    decoration: InputDecoration(
                      labelText: '${context.l10n.formSku} *',
                      border: const OutlineInputBorder(),
                      suffixIcon: _generatingSku
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : IconButton(
                              icon: const Icon(Icons.auto_awesome, size: 20),
                              tooltip:
                                  context.l10n.itemManagementGenerateSkuTooltip,
                              onPressed: _generateSku,
                            ),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? context.l10n.commonRequired
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _barcodeCtl,
                    decoration: InputDecoration(
                      labelText: '${context.l10n.formBarcode} *',
                      border: const OutlineInputBorder(),
                      suffixIcon: _generatingBarcode
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : IconButton(
                              icon: const Icon(Icons.auto_awesome, size: 20),
                              tooltip: context
                                  .l10n.itemManagementGenerateBarcodeTooltip,
                              onPressed: _generateBarcode,
                            ),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? context.l10n.commonRequired
                        : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ── Category (Loyverse-style dropdown) ──
            _sectionHeader(context.l10n.formCategory),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: _categoryId > 0 ? _categoryId : null,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: context.l10n.itemManagementSelectCategoryHint,
              ),
              items: _categories
                  .map((cat) => DropdownMenuItem(
                        value: cat.id,
                        child: Text(
                            cat.localizedName(ref.watch(appLanguageProvider))),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _categoryId = v);
              },
              validator: (v) =>
                  (v == null || v <= 0) ? context.l10n.commonRequired : null,
            ),
            const SizedBox(height: 16),

            // ── Product Type ──
            _sectionHeader(context.l10n.itemManagementProductTypeLabel),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _productType,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: _productTypeOptions
                  .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(_productTypeLabel(context, t)),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _productType = v);
              },
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.itemManagementProductTypeSubtitle,
              style:
                  const TextStyle(fontSize: 12, color: PosTheme.textSecondary),
            ),
            const SizedBox(height: 16),

            // ── Description (Loyverse-style) ──
            _sectionHeader(
                context.l10n.itemManagementSectionDescriptionOptional),
            const SizedBox(height: 8),
            TextFormField(
              controller: _descriptionCtl,
              decoration: InputDecoration(
                hintText: context.l10n.itemManagementDescriptionHint,
                border: const OutlineInputBorder(),
              ),
              maxLines: 2,
              maxLength: 255,
            ),
            const SizedBox(height: 16),

            // ── Pricing ──
            _sectionHeader(context.l10n.itemManagementSectionPricing),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _priceCtl,
                    decoration: InputDecoration(
                      labelText: context.l10n.itemManagementSellPriceLabel,
                      prefixText: '${currencySymbol(watchCurrency(ref))} ',
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return context.l10n.commonRequired;
                      }
                      if (double.tryParse(v.trim()) == null) {
                        return context.l10n.itemManagementInvalidNumber;
                      }
                      return null;
                    },
                  ),
                ),
                // Cost is shown only to those who hold COST_VIEW (the server leaves it out of the response for everyone else).
                if (ref.can('COST_VIEW')) const SizedBox(width: 12),
                if (ref.can('COST_VIEW'))
                Expanded(
                  child: TextFormField(
                    controller: _costCtl,
                    // While editing the cost is set by purchases; the Adjust cost action below is the deliberate way to correct it.
                    readOnly: widget.isEdit,
                    decoration: InputDecoration(
                      labelText: context.l10n.formCost,
                      hintText: (widget.isEdit && (widget.product?.costUnset ?? false))
                          ? context.l10n.itemManagementCostNotSet
                          : null,
                      helperText: widget.isEdit
                          ? context.l10n.itemManagementCostReadOnlyHint
                          : context.l10n.itemManagementCostOptionalHint,
                      helperMaxLines: 3,
                      prefixText: '${currencySymbol(watchCurrency(ref))} ',
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ],
            ),
            if (widget.isEdit && ref.can('COST_VIEW') && _can(CatalogAccess.itemsCostAdjust))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _adjustCost,
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text(context.l10n.itemManagementAdjustCost),
                ),
              ),
            const SizedBox(height: 12),
            // Every item has its own Taxable switch and its own rate — there is
            // no store-wide rate. The rate is only required (and only used)
            // while Taxable is on; turning Taxable off keeps whatever rate is
            // typed here on file. The shop's Global Tax switch (Settings → Tax)
            // sits above both: with it off nothing is taxed.
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.l10n.itemManagementTaxable),
              subtitle: Text(context.l10n.itemManagementTaxableHint),
              value: _taxEnabled,
              onChanged: (v) => setState(() => _taxEnabled = v),
            ),
            TextFormField(
              controller: _taxRateCtl,
              enabled: _taxEnabled,
              decoration: InputDecoration(
                labelText: context.l10n.settingsTaxRateLabel,
                suffixText: '%',
                border: const OutlineInputBorder(),
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              validator: (v) {
                if (!_taxEnabled && (v == null || v.trim().isEmpty)) {
                  return null;
                }
                if (v == null || v.trim().isEmpty) {
                  return context.l10n.commonRequired;
                }
                final parsed = double.tryParse(v.trim());
                if (parsed == null) {
                  return context.l10n.itemManagementInvalidNumber;
                }
                if (parsed < 0 || parsed > 100) {
                  return context.l10n.itemManagementInvalidNumber;
                }
                return null;
              },
            ),
            const SizedBox(height: 16),

            // ── Units ──
            // Leaving a dropdown unset (null) is a valid choice — the
            // backend resolves it to the store's default unit ("EACH"),
            // it's not a validation error.
            //
            // `initialValue` must be null or match exactly one item in
            // `items`, or DropdownButtonFormField throws — which would
            // happen on the very first frame (units haven't finished
            // loading yet) or if a product's unit was since deactivated.
            // _safeUnitValue only shows a selection once it can actually be
            // rendered; the real _saleUnitId/etc. is still what gets saved.
            _sectionHeader(context.l10n.itemManagementSectionUnits),
            const SizedBox(height: 8),
            DropdownButtonFormField<int?>(
              initialValue: _safeUnitValue(_saleUnitId),
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.l10n.itemManagementSaleUnitLabel,
                hintText: context.l10n.itemManagementUnitDefaultOption,
                border: const OutlineInputBorder(),
              ),
              items: _units
                  .map((u) => DropdownMenuItem<int?>(
                        value: u.id,
                        child: Text('${u.nameEn} (${u.code})',
                            overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _saleUnitId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _safeUnitValue(_purchaseUnitId),
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.l10n.itemManagementPurchaseUnitLabel,
                hintText: context.l10n.itemManagementUnitDefaultOption,
                border: const OutlineInputBorder(),
              ),
              items: _units
                  .map((u) => DropdownMenuItem<int?>(
                        value: u.id,
                        child: Text('${u.nameEn} (${u.code})',
                            overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _purchaseUnitId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _safeUnitValue(_stockUnitId),
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.l10n.itemManagementStockUnitLabel,
                hintText: context.l10n.itemManagementUnitDefaultOption,
                border: const OutlineInputBorder(),
              ),
              items: _units
                  .map((u) => DropdownMenuItem<int?>(
                        value: u.id,
                        child: Text('${u.nameEn} (${u.code})',
                            overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _stockUnitId = v),
            ),
            const SizedBox(height: 16),

            // ── Inventory ──
            _sectionHeader(context.l10n.itemManagementSectionInventory),
            const SizedBox(height: 8),
            SwitchListTile(
              value: _trackInventory,
              contentPadding: EdgeInsets.zero,
              title: Text(context.l10n.itemManagementTrackInventoryTitle),
              subtitle:
                  Text(context.l10n.itemManagementManageStockQuantitySubtitle),
              onChanged: (v) => setState(() {
                _trackInventory = v;
                // The backend only allows a Purchase Order line for a
                // product that is BOTH purchasable AND inventory-tracked
                // (PurchasingWorkflowService) — turning tracking off would
                // otherwise leave a stale, hidden "purchasable = true"
                // that the PO screen can no longer show a control for.
                if (!v) _purchasable = false;
              }),
            ),
            if (_trackInventory) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  // A NEW item's opening stock is a stock movement: without a stock permission the server ignores it (and the store), so
                  // the form does not offer either. Editing an item shows its current stock as before.
                  if (_showsOpeningStock) ...[
                    Expanded(
                      child: TextFormField(
                        controller: _initialStockCtl,
                        decoration: InputDecoration(
                          labelText: context.l10n.itemManagementInitialStockLabel,
                          // where a new product's opening stock will go: this device's store
                          helperText: _openingStoreHelper(),
                          border: const OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: TextFormField(
                      controller: _lowStockCtl,
                      decoration: InputDecoration(
                        labelText:
                            context.l10n.itemManagementLowStockAlertLabel,
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              if (!widget.isEdit && _showsOpeningStock) const StorePickerField(),
              const SizedBox(height: 8),
              SwitchListTile(
                value: _purchasable,
                contentPadding: EdgeInsets.zero,
                title: Text(context.l10n.itemManagementPurchasableTitle),
                subtitle: Text(context.l10n.itemManagementPurchasableSubtitle),
                onChanged: (v) => setState(() => _purchasable = v),
              ),
            ],
            const SizedBox(height: 16),

            // ── Status ──
            _sectionHeader(context.l10n.itemManagementSectionStatus),
            const SizedBox(height: 8),
            SwitchListTile(
              value: _active,
              contentPadding: EdgeInsets.zero,
              title: Text(context.l10n.commonActive),
              subtitle:
                  Text(context.l10n.itemManagementProductAvailableSubtitle),
              onChanged: (v) => setState(() => _active = v),
            ),
            SwitchListTile(
              value: _sellable,
              contentPadding: EdgeInsets.zero,
              title: Text(context.l10n.itemManagementSellableTitle),
              subtitle: Text(context.l10n.itemManagementCanBeSoldInPosSubtitle),
              onChanged: (v) => setState(() => _sellable = v),
            ),
            const SizedBox(height: 16),

            // ── Modifiers ──
            _sectionHeader(context.l10n.itemManagementSectionModifiers),
            const SizedBox(height: 8),
            if (_loadingModifiers)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_modifierGroups.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  context.l10n.itemManagementNoModifiersYet,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
              )
            else
              ..._modifierGroups.map((group) {
                final lang = ref.watch(appLanguageProvider);
                final name = group.localizedName(lang);
                final optionNames = group.options.isEmpty
                    ? context.l10n.itemManagementNoOptions
                    : group.options
                        .map((o) => o.localizedName(lang))
                        .join(', ');
                return SwitchListTile(
                  value: _selectedModifierGroupIds.contains(group.id),
                  contentPadding: EdgeInsets.zero,
                  title: Text(name),
                  subtitle: Text(optionNames,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  onChanged: (v) => setState(() {
                    if (v) {
                      _selectedModifierGroupIds.add(group.id);
                    } else {
                      _selectedModifierGroupIds.remove(group.id);
                    }
                  }),
                );
              }),
            const SizedBox(height: 16),

            // ── Image ──
            _sectionHeader(context.l10n.itemManagementSectionImage),
            const SizedBox(height: 8),
            // Image preview
            if (_imageUrlCtl.text.isNotEmpty)
              Container(
                height: 120,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                  image: DecorationImage(
                    image: NetworkImage(_imageUrlCtl.text),
                    fit: BoxFit.cover,
                    onError: (_, __) {},
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _imageUrlCtl,
                    decoration: InputDecoration(
                      labelText: context.l10n.itemManagementImageUrlLabel,
                      hintText: 'https://example.com/image.jpg',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                // Upload button
                SizedBox(
                  height: 48,
                  width: 48,
                  child: ElevatedButton(
                    onPressed:
                        _uploadingImage ? null : () => _pickImage(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PosTheme.backgroundPage,
                      foregroundColor: PosTheme.textPrimary,
                      side: BorderSide(color: PosTheme.borderColor),
                      elevation: 0,
                      padding: EdgeInsets.zero,
                    ),
                    child: _uploadingImage
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload, size: 20),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),

            // ── Save button ──
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save),
                label: Text(_saving
                    ? context.l10n.itemManagementSavingEllipsis
                    : (isEdit
                        ? context.l10n.itemManagementUpdateItem
                        : context.l10n.itemManagementCreateItem)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.primaryGreen,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 14,
        color: PosTheme.textSecondary,
      ),
    );
  }
}
