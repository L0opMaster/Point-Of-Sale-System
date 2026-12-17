// POS screen — Loyverse-inspired clean layout
import 'package:flutter/foundation.dart' hide Category;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/gestures.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/utils/dining_access.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../providers/pos_ui_prefs_provider.dart';
import '../providers/cart_provider.dart';
import '../providers/product_provider.dart';
import '../providers/category_provider.dart';
import '../models/product_models.dart';
import '../models/cart_models.dart';
import '../widgets/product_grid.dart';
import '../widgets/product_modifier_sheet.dart';
import '../widgets/cart_panel.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/widgets/connectivity_status_chip.dart';
import '../../../core/widgets/store_context_badge.dart';
import '../../../core/widgets/store_register_badge.dart';
import '../../../core/widgets/terminal_store_banner.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/dining_session_provider.dart';
import '../providers/table_provider.dart';
import '../providers/table_selection_provider.dart';
import './_pos_drawer.dart';
import '../widgets/phone_scanner_receiver_button.dart';
import '../widgets/customer_display_status_button.dart';
import '../widgets/order_notifications_button.dart';
import '../providers/customer_display_provider.dart';
import '../../../core/config/currency_utils.dart';
import '../../../core/providers/company_provider.dart';

/// Main POS screen with Loyverse-inspired design:
/// - Clean white header with store branding, search, notifications
/// - Horizontal category pills below header
/// - Product grid (main area, scrollable)
/// - Fixed cart sidebar (380px) on the left with totals and Charge button
class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      // Paged: a small first page, more as the grid is scrolled.
      ref.read(productsProvider.notifier).loadProducts(paged: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final prodState = ref.watch(productsProvider);
    final notifier = ref.read(productsProvider.notifier);
    final l10n = context.l10n;

    final String storeCurrency = watchCurrency(ref);
    // The active store changed: nothing of the previous store may stay on the register. The catalog's stock belongs to the store, so it
    // is reloaded whenever a store becomes the active one - the owner's switch, a device moved to another register, "All stores" left,
    // and the first store being applied once the register is open (previous == null) - in this one listener, so a switch loads once.
    // The search box and category chip are reset by their own widgets (_PosAppBarState, _CategoryFilterBarState) on the same change.
    //
    // Deferred to a microtask: this listener can fire while a widget tree is building (the provider is recomputed by whoever reads it
    // first), and the reloads below set the state of other providers - Riverpod refuses that during a build ("Tried to modify a provider
    // while the widget tree was building" / "Concurrent modification during iteration").
    ref.listen<int?>(activeStoreIdProvider, (previous, next) {
      if (next == null || previous == next) return;
      Future.microtask(() {
        if (!mounted) return;
        // Avoid firing a duplicate initial fetch if initState() just started loading.
        if (!(previous == null && ref.read(productsProvider).isLoading)) {
          ref.read(productsProvider.notifier).loadProducts(paged: true);
        }
        // the first store becoming known: nothing of another store is on the register yet
        if (previous == null) return;
        // The cart is emptied (so its items can't be checked out in the new store), and held tickets, dining sessions and tables are
        // reloaded for the new store.
        ref.read(categoriesProvider.notifier).loadCategories();
        ref.read(cartProvider.notifier).clear();
        ref.read(tableSelectionProvider.notifier).select(null);
        final currentUser = ref.read(currentUserProvider);
        final bool diningEnabled = currentUser?.hasModule(ModuleKeys.diningWaiter) ?? true;
        if (diningEnabled) {
          ref.read(heldTicketProvider.notifier).loadHeldTickets();
          if (DiningAccess.can(currentUser, DiningAccess.tablesView)) {
            ref.read(diningSessionsProvider.notifier).loadOpenSessions();
            ref.read(tableProvider.notifier).search();
          }
        }
      });
    });
    // Selling is bound to one store: if "All stores" was left on in the reports, drop back to the selected store. Only while the register
    // is the page on screen: every drawer entry opens its page ON TOP of the register, which stays mounted underneath, and it must not
    // undo an "All stores" chosen on that page (ModalRoute.of also rebuilds this when the register becomes the current page again).
    final onScreen = ModalRoute.of(context)?.isCurrent ?? true;
    if (onScreen && ref.watch(storeContextProvider.select((c) => c.allStores))) {
      Future.microtask(
          () => ref.read(storeContextProvider.notifier).leaveAllStores());
    }
    ref.listen<CartState>(cartProvider, (previous, next) {
      ref.read(customerDisplayProvider.notifier).broadcastCartState(
            next,
            currencySymbol: currencySymbol(storeCurrency),
            storeType: ref.read(activeStoreProvider)?.storeType.apiValue,
          );
    });

    Widget productArea;

    if (prodState.isLoading) {
      productArea = const ProductGridSkeleton();
    } else if (prodState.error != null) {
      productArea = Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: PosTheme.errorRed.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.cloud_off_rounded,
                  color: PosTheme.errorRed, size: 40),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.errorNetwork,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: PosTheme.textPrimaryOf(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.errorSomethingWentWrong,
              style: TextStyle(
                  fontSize: 13, color: PosTheme.textSecondaryOf(context)),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  icon: Icon(
                    Icons.refresh,
                    size: 18,
                    color: PosTheme.textPrimaryOf(context),
                  ),
                  label: Text(l10n.commonRetry),
                  onPressed: () => notifier.loadProducts(paged: true),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.settings, size: 18),
                  label: Text(l10n.navSettings),
                  onPressed: () => Navigator.of(context).pushNamed('/settings'),
                ),
              ],
            ),
          ],
        ),
      );
    } else if (prodState.products.isEmpty) {
      productArea = Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inventory_2_outlined,
                size: 56, color: PosTheme.textHintOf(context)),
            const SizedBox(height: 16),
            Text(
              'No products found',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w500,
                color: PosTheme.textSecondaryOf(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.errorNotFound,
              style: TextStyle(
                  fontSize: 13, color: PosTheme.textSecondaryOf(context)),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l10n.commonRefresh),
              onPressed: () => notifier.loadProducts(paged: true),
            ),
          ],
        ),
      );
    } else {
      productArea = ProductGrid(
        products: prodState.products,
        hasMore: prodState.hasMore,
        isLoadingMore: prodState.isLoadingMore,
        onLoadMore: () => notifier.loadMore(),
        // Tap is handled directly by ProductGrid → addItemFromProduct
        // onProductTap: used as modifier sheet trigger via onQuickAdd
        onProductTap: (prod) async {
          if (!ref.read(activeStoreFeaturesProvider).modifiers) {
            ref.read(cartProvider.notifier).addItemFromProduct(prod);
            return;
          }
          final result = await showModalBottomSheet<CartItem>(
            context: context,
            isScrollControlled: true,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(PosTheme.radiusLarge)),
            ),
            builder: (_) => ProductModifierSheet(product: prod),
          );
          if (result != null) {
            ref.read(cartProvider.notifier).addItem(result);
          }
        },
        // Long-press opens modifier sheet too (for mobile users)
        onProductLongPress: (prod) async {
          if (!ref.read(activeStoreFeaturesProvider).modifiers) {
            ref.read(cartProvider.notifier).addItemFromProduct(prod);
            return;
          }
          final result = await showModalBottomSheet<CartItem>(
            context: context,
            isScrollControlled: true,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(PosTheme.radiusLarge)),
            ),
            builder: (_) => ProductModifierSheet(product: prod),
          );
          if (result != null) {
            ref.read(cartProvider.notifier).addItem(result);
          }
        },
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        if (!ref.read(activeStoreFeaturesProvider).barcodeFirst) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      },
      child: Scaffold(
        // The only text fields on this screen (search/barcode) live in the
        // app bar, which is always pinned above the keyboard — so there's
        // nothing here that the keyboard would ever cover. Without this,
        // Flutter shrinks the whole body (including the fixed-width cart
        // sidebar) to avoid the keyboard, which squeezes the cart panel
        // enough to overflow its content.
        resizeToAvoidBottomInset: false,
        appBar: _PosAppBar(),
        drawer: PosDrawer(),
        body: Column(
          children: [
            // Terminal bound to another store than the one selected: checkout is blocked (see CartTotals / PaymentScreen).
            const TerminalStoreBanner(showSwitchBack: true),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final bool wide = constraints.maxWidth >= 760;
                  final productColumn = Column(
                    children: [
                      const _CategoryFilterBar(),
                      Expanded(child: productArea),
                    ],
                  );
                  if (wide) {
                    return Row(
                      children: [
                        // ── Product area (left / main) ──
                        Expanded(child: productColumn),
                        // ── Cart sidebar (fixed 380px, right side — Loyverse standard) ──
                        Container(
                          width: 380,
                          decoration: BoxDecoration(
                            color: PosTheme.backgroundCardOf(context),
                            border: Border(
                              left: BorderSide(
                                  color: PosTheme.dividerColorOf(context)),
                            ),
                          ),
                          child: const CartPanel(),
                        ),
                      ],
                    );
                  }
                  final cart = ref.watch(cartProvider);
                  return Column(
                    children: [
                      Expanded(child: productColumn),
                      Material(
                        elevation: 8,
                        color: PosTheme.backgroundCardOf(context),
                        child: SafeArea(
                          top: false,
                          child: InkWell(
                            onTap: () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (_) => SizedBox(
                                height:
                                    MediaQuery.sizeOf(context).height * 0.85,
                                child: const CartPanel(),
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(
                                      color: PosTheme.dividerColorOf(context)),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Badge(
                                    label: Text(
                                        '${cart.items.fold<int>(0, (s, i) => s + i.qty)}'),
                                    isLabelVisible: cart.items.isNotEmpty,
                                    child: Icon(Icons.shopping_cart_outlined,
                                        color: PosTheme.primaryGreen),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      formatAmount(
                                          cart.finalTotal, storeCurrency),
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: PosTheme.textPrimaryOf(context),
                                      ),
                                    ),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () => showModalBottomSheet<void>(
                                      context: context,
                                      isScrollControlled: true,
                                      useSafeArea: true,
                                      builder: (_) => SizedBox(
                                        height:
                                            MediaQuery.sizeOf(context).height *
                                                0.85,
                                        child: const CartPanel(),
                                      ),
                                    ),
                                    icon: const Icon(Icons.receipt_long,
                                        size: 18),
                                    label: const Text('Cart'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// App Bar — Loyverse-inspired clean top bar
// ═══════════════════════════════════════════════════════════════════
class _PosAppBar extends ConsumerStatefulWidget implements PreferredSizeWidget {
  @override
  ConsumerState<_PosAppBar> createState() => _PosAppBarState();

  @override
  Size get preferredSize => const Size.fromHeight(64);
}

class _PosAppBarState extends ConsumerState<_PosAppBar> {
  final TextEditingController _searchCtl = TextEditingController();
  final TextEditingController _barcodeCtl = TextEditingController();
  final FocusNode _barcodeFocusNode = FocusNode(debugLabel: 'barcode-input');
  Timer? _searchDebounce;
  bool _barcodeLookupInProgress = false;

  @override
  void initState() {
    super.initState();
    _searchCtl.addListener(_onSearchChanged);

    // Deliberately NOT auto-focused on open: the barcode field used to grab
    // focus (and show an active cursor) the instant POS opened, before the
    // cashier had touched anything. A physical USB/Bluetooth/2.4GHz scanner
    // still works — it just needs the field armed first, either by tapping
    // the field directly or the scanner icon inside it (_focusScannerInput,
    // below), which is also what _submitBarcode re-arms after every scan.
  }

  @override
  void dispose() {
    _searchCtl.removeListener(_onSearchChanged);
    _searchDebounce?.cancel();
    _searchCtl.dispose();
    _barcodeCtl.dispose();
    _barcodeFocusNode.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      final String query = _searchCtl.text.trim();
      ref.read(productsProvider.notifier).searchProducts(query, paged: true);
    });
  }

  Future<void> _submitBarcode() async {
    if (_barcodeLookupInProgress) {
      return;
    }

    final String barcode = _barcodeCtl.text.trim();
    if (barcode.isEmpty) {
      _showBarcodeMessage(context.l10n.posBarcodeHint, isError: true);
      _barcodeFocusNode.requestFocus();
      return;
    }

    setState(() {
      _barcodeLookupInProgress = true;
    });

    final BarcodeAddResult result =
        await ref.read(cartProvider.notifier).addProductByBarcode(barcode);

    if (!mounted) {
      return;
    }

    setState(() {
      _barcodeLookupInProgress = false;
    });

    if (result.added) {
      _barcodeCtl.clear();
    } else {
      // Keep an unsuccessful manually typed value easy to replace.
      _barcodeCtl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _barcodeCtl.text.length,
      );
    }

    _barcodeFocusNode.requestFocus();
    _showBarcodeMessage(result.message, isError: !result.added);
  }

  void _focusScannerInput() {
    _barcodeFocusNode.requestFocus();
    _showBarcodeMessage(context.l10n.posScannerReady);
  }

  void _showBarcodeMessage(String message, {bool isError = false}) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? PosTheme.errorRed : PosTheme.primaryGreen,
          duration: Duration(milliseconds: isError ? 1800 : 900),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    // A different active store reloads the grid unfiltered (see PosScreen), so the search text that no longer applies is cleared with it.
    // clear() fires _onSearchChanged, which would reload the grid a second time: cancel that debounce.
    ref.listen<int?>(activeStoreIdProvider, (previous, next) {
      if (next == null || previous == next) return;
      _searchCtl.clear();
      _searchDebounce?.cancel();
    });
    // This bar is always brand green (see PosTheme.lightTheme/darkTheme
    // appBarTheme) regardless of light/dark mode, so every foreground
    // element here is a fixed white/near-white — not the theme-aware
    // `...Of(context)` colors, which would go dark-on-dark against it.
    final l10n = context.l10n;
    // Live business name from Settings → Company Profile, reactive via
    // companyProfileProvider — falls back to the generic app name while
    // loading/offline/unset so the bar is never blank. See
    // core/providers/company_provider.dart's doc comment for why this
    // updates immediately after a Company Profile save with no reload.
    final companyName =
        watchCompanyName(ref, fallback: '${l10n.appName} ${l10n.navPos}');
    return AppBar(
      elevation: 0,
      toolbarHeight: 64,
      title: SizedBox(
        height: 64,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
              ),
              child: Icon(
                Icons.point_of_sale,
                color: PosTheme.primaryGreen,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 2,
              child: Text(
                companyName,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontSize: 18,
                ),
              ),
            ),
            const SizedBox(width: 20),
            Flexible(
              flex: 3,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: TextField(
                  controller: _searchCtl,
                  decoration: InputDecoration(
                    hintText: l10n.posSearchHint,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(PosTheme.radiusMedium),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    isDense: true,
                  ),
                  style: const TextStyle(fontSize: 14, color: Colors.black87),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 3,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 250),
                child: TextField(
                  key: const Key('barcode_input'),
                  controller: _barcodeCtl,
                  focusNode: _barcodeFocusNode,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submitBarcode(),
                  decoration: InputDecoration(
                    hintText: l10n.posBarcodeHint,
                    prefixIcon: const Icon(Icons.qr_code_scanner, size: 20),
                    suffixIcon: _barcodeLookupInProgress
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            key: const Key('scanner_connect'),
                            tooltip: l10n.posConnectScanner,
                            icon: const Icon(Icons.usb, size: 20),
                            onPressed: _focusScannerInput,
                          ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(PosTheme.radiusMedium),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    isDense: true,
                  ),
                  style: const TextStyle(fontSize: 14, color: Colors.black87),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        // Where this terminal works: the active store and the register it is bound to (read-only).
        const StoreRegisterBadge(),
        const ConnectivityStatusChip(),
        IconButton(
          key: const ValueKey('pos-refresh-button'),
          tooltip: l10n.commonRetry,
          icon: const Icon(Icons.refresh, color: Colors.white),
          onPressed: () {
            ref.read(productsProvider.notifier).loadProducts(paged: true);
            ref.read(categoriesProvider.notifier).loadCategories();
            unawaited(ref.read(permissionSyncProvider).refreshNow(force: true));
          },
        ),
        // New customer/waiter order notifications — badge + list, see
        // order_notifications_provider.dart. Was a "coming soon" stub.
        const OrderNotificationsButton(),
        // Phone scanner icon
        const PhoneScannerReceiverButton(),
        // Customer display pairing icon
        const CustomerDisplayStatusButton(),
        // Hidden unless Settings → POS Settings turns it on.
        if (ref.watch(showLanguageSwitcherProvider))
          Builder(builder: (context) {
            final currentLanguage = ref.watch(appLanguageProvider);
            return PopupMenuButton<AppLanguage>(
              key: const Key('language_switcher'),
              tooltip: l10n.languageLabel,
              icon: const Icon(Icons.language, color: Colors.white),
              initialValue: currentLanguage,
              onSelected: (language) =>
                  ref.read(appLanguageProvider.notifier).setLanguage(language),
              itemBuilder: (context) => [
                _languageMenuItem(
                  context: context,
                  value: AppLanguage.en,
                  label: l10n.languageEnglish,
                  current: currentLanguage,
                ),
                _languageMenuItem(
                  context: context,
                  value: AppLanguage.km,
                  label: l10n.languageKhmer,
                  current: currentLanguage,
                ),
              ],
            );
          }),
        // IconButton(
        //   icon: const Icon(
        //     Icons.settings_outlined,
        //     color: Colors.white,
        //   ),
        //   tooltip: l10n.navSettings,
        //   onPressed: () => Navigator.of(context).pushNamed('/settings'),
        // ),
        Padding(
          padding: const EdgeInsets.only(right: 12, left: 4),
          child: CircleAvatar(
            backgroundColor: Colors.white,
            radius: 16,
            // Initial of the live business name — was a hardcoded 'K',
            // which never reflected the actual Company Profile name.
            child: Text(
              companyName.trim().isEmpty
                  ? '?'
                  : companyName.trim()[0].toUpperCase(),
              style: TextStyle(
                color: PosTheme.primaryGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// One row of the language menu. The row for the language currently in
  /// use gets a SOLID (opaque) main-color background — a persistent "this
  /// is the active selection" indicator, not a hover/press effect — so it
  /// deliberately does NOT reuse `Theme.of(context).hoverColor`/
  /// `.splashColor` (see `pos_theme.dart`'s doc comment on those: they're
  /// tuned as translucent, transient interaction-state overlays shared by
  /// every button/list row in the app, which is too faint for "this is
  /// permanently selected" and would be wrong to make opaque globally,
  /// since that would also solidify every press-and-hold elsewhere).
  ///
  /// `PopupMenuButton.initialValue` already paints a translucent
  /// `Theme.of(context).highlightColor` box behind whichever item
  /// `represents` it (see Flutter's `_PopupMenuState.build` /
  /// `PopupMenuEntry.represents`) — this row's own opaque, full-bleed
  /// background sits on top of that and completely covers it, so nothing
  /// double-tints; `padding: EdgeInsets.zero` on the [PopupMenuItem] itself
  /// is required for "full-bleed": otherwise that padding is unpainted and
  /// would let the translucent layer peek through at the edges.
  PopupMenuItem<AppLanguage> _languageMenuItem({
    required BuildContext context,
    required AppLanguage value,
    required String label,
    required AppLanguage current,
  }) {
    final bool selected = value == current;
    return PopupMenuItem(
      value: value,
      padding: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: selected ? PosTheme.primaryGreen : Colors.transparent,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : PosTheme.textPrimaryOf(context),
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

// // ═══════════════════════════════════════════════════════════════════
// // Category Filter Bar — Horizontal scrollable pills (Loyverse style)
// // ═══════════════════════════════════════════════════════════════════
// class _CategoryFilterBar extends ConsumerStatefulWidget {
//   const _CategoryFilterBar({super.key});

//   @override
//   ConsumerState<_CategoryFilterBar> createState() => _CategoryFilterBarState();
// }

// class _CategoryFilterBarState extends ConsumerState<_CategoryFilterBar> {
//   int? _selectedCategory;

//   void _applyCategory(int? id) {
//     final categoryId = (id == null || id <= 0) ? null : id;
//     ref.read(productsProvider.notifier).filterByCategory(categoryId);
//     setState(() => _selectedCategory = categoryId);
//   }

//   @override
//   Widget build(BuildContext context) {
//     final l10n = context.l10n;
//     final language = ref.watch(appLanguageProvider);
//     final catState = ref.watch(categoriesProvider);
//     final productsState = ref.watch(productsProvider);
//     final products = productsState.products;
//     final apiCats = catState.asData?.value ?? [];

//     final List<Category> baseCats;
//     if (apiCats.isNotEmpty) {
//       baseCats = [];
//       for (final c in apiCats) {
//         baseCats.add(
//           c is Category
//               ? c
//               : Category(
//                   id: (c as dynamic).id as int,
//                   nameEn: (c as dynamic).nameEn ?? 'Cat ${(c as dynamic).id}',
//                   nameKm:
//                       (c as dynamic).nameKm ?? 'កាតេកូរី ${(c as dynamic).id}',
//                   active: true,
//                 ),
//         );
//       }
//     } else {
//       baseCats = <Category>{
//         for (var p in products)
//           Category(
//             id: p.categoryId,
//             nameEn: 'Cat ${p.categoryId}',
//             nameKm: 'កាតេកូរី ${p.categoryId}',
//             active: true,
//           )
//       }.toList();
//     }

//     final usedCats = [
//       Category(
//           id: -1, nameEn: l10n.commonAll, nameKm: l10n.commonAll, active: true),
//       ...baseCats,
//     ];

//     final selectedId = _selectedCategory;

//     return Container(
//       height: 56,
//       decoration: BoxDecoration(
//         color: PosTheme.backgroundCardOf(context),
//         border:
//             Border(bottom: BorderSide(color: PosTheme.dividerColorOf(context))),
//       ),
//       child: ListView.builder(
//         scrollDirection: Axis.horizontal,
//         // shrinkWrap: true,
//         physics: AlwaysScrollableScrollPhysics(),
//         padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
//         itemCount: usedCats.length,
//         itemBuilder: (context, index) {
//           final cat = usedCats[index];
//           final isSelected =
//               (cat.id <= 0 && selectedId == null) || cat.id == selectedId;
//           return Padding(
//             padding: const EdgeInsets.only(right: 8),
//             child: GestureDetector(
//               onTap: () => _applyCategory(cat.id <= 0 ? null : cat.id),
//               child: AnimatedContainer(
//                 duration: const Duration(milliseconds: 200),
//                 padding:
//                     const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
//                 decoration: BoxDecoration(
//                   color: isSelected
//                       ? PosTheme.primaryGreen
//                       : PosTheme.backgroundPageOf(context),
//                   borderRadius: BorderRadius.circular(PosTheme.radiusPill),
//                   border: Border.all(
//                     color: isSelected
//                         ? PosTheme.primaryGreen
//                         : PosTheme.borderColorOf(context),
//                     width: 1,
//                   ),
//                 ),
//                 child: Center(
//                   child: Text(
//                     cat.localizedName(language),
//                     style: TextStyle(
//                       color: isSelected
//                           ? Colors.white
//                           : PosTheme.textSecondaryOf(context),
//                       fontWeight:
//                           isSelected ? FontWeight.w600 : FontWeight.w400,
//                       fontSize: 13,
//                     ),
//                   ),
//                 ),
//               ),
//             ),
//           );
//         },
//       ),
//     );
//   }
// }

// ═══════════════════════════════════════════════════════════════════
// Category Filter Bar — Horizontal scrollable pills
// ═══════════════════════════════════════════════════════════════════

class _CategoryFilterBar extends ConsumerStatefulWidget {
  const _CategoryFilterBar({super.key});

  @override
  ConsumerState<_CategoryFilterBar> createState() => _CategoryFilterBarState();
}

class _CategoryFilterBarState extends ConsumerState<_CategoryFilterBar> {
  int? _selectedCategory;

  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _applyCategory(int? id) {
    final int? categoryId = (id == null || id <= 0) ? null : id;

    ref
        .read(productsProvider.notifier)
        .filterByCategory(categoryId, paged: true);

    setState(() {
      _selectedCategory = categoryId;
    });
  }

  void _handleMouseWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) {
      return;
    }

    if (!_scrollController.hasClients) {
      return;
    }

    final double currentOffset = _scrollController.offset;

    // Mouse wheel normally gives vertical delta.
    // We use that value to move the horizontal category list.
    final double newOffset = currentOffset + event.scrollDelta.dy;

    final double minOffset = _scrollController.position.minScrollExtent;

    final double maxOffset = _scrollController.position.maxScrollExtent;

    _scrollController.animateTo(
      newOffset.clamp(minOffset, maxOffset),
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    // A different active store reloads the grid unfiltered (see PosScreen), so the chip goes back to "All" with it.
    ref.listen<int?>(activeStoreIdProvider, (previous, next) {
      if (next == null || previous == next) return;
      if (_selectedCategory != null) setState(() => _selectedCategory = null);
    });
    final l10n = context.l10n;
    final language = ref.watch(appLanguageProvider);

    final catState = ref.watch(categoriesProvider);
    final productsState = ref.watch(productsProvider);

    final products = productsState.products;
    final apiCats = catState.asData?.value ?? [];

    final List<Category> baseCats;

    if (apiCats.isNotEmpty) {
      baseCats = [];

      for (final category in apiCats) {
        if (category is Category) {
          baseCats.add(category);
        } else {
          final dynamic dynamicCategory = category;

          baseCats.add(
            Category(
              id: dynamicCategory.id as int,
              nameEn: dynamicCategory.nameEn ?? 'Cat ${dynamicCategory.id}',
              nameKm:
                  dynamicCategory.nameKm ?? 'កាតេកូរី ${dynamicCategory.id}',
              active: true,
            ),
          );
        }
      }
    } else {
      // Create categories from products when category API data
      // is unavailable.
      final Map<int, Category> uniqueCategories = {};

      for (final product in products) {
        uniqueCategories[product.categoryId] = Category(
          id: product.categoryId,
          nameEn: 'Cat ${product.categoryId}',
          nameKm: 'កាតេកូរី ${product.categoryId}',
          active: true,
        );
      }

      baseCats = uniqueCategories.values.toList();
    }

    final List<Category> usedCats = [
      Category(
        id: -1,
        nameEn: l10n.commonAll,
        nameKm: l10n.commonAll,
        active: true,
      ),
      ...baseCats,
    ];

    return Container(
      height: 60,
      width: double.infinity,
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        border: Border(
          bottom: BorderSide(
            color: PosTheme.dividerColorOf(context),
          ),
        ),
      ),
      child: Listener(
        onPointerSignal: _handleMouseWheel,
        child: ScrollConfiguration(
          behavior: const MaterialScrollBehavior().copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.stylus,
            },
          ),
          child: Scrollbar(
            controller: _scrollController,
            thumbVisibility: false,
            scrollbarOrientation: ScrollbarOrientation.bottom,
            child: ListView.builder(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 10,
              ),
              itemCount: usedCats.length,
              itemBuilder: (context, index) {
                final Category category = usedCats[index];

                final bool isAllCategory = category.id <= 0;

                final bool isSelected =
                    (isAllCategory && _selectedCategory == null) ||
                        category.id == _selectedCategory;

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _CategoryPill(
                    label: category.localizedName(language),
                    isSelected: isSelected,
                    onTap: () {
                      _applyCategory(
                        isAllCategory ? null : category.id,
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// One category pill in [_CategoryFilterBar].
///
/// Tracks its own hover state and recolors the pill itself, rather than
/// relying on `InkWell.hoverColor`: an InkWell paints its hover/splash on the
/// `Material` *behind* its child, and this pill's fill is an opaque child, so
/// that tint would sit hidden underneath it.
class _CategoryPill extends StatefulWidget {
  const _CategoryPill({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_CategoryPill> createState() => _CategoryPillState();
}

class _CategoryPillState extends State<_CategoryPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bool isSelected = widget.isSelected;

    final Color fill;
    final Color border;
    final Color textColor;
    if (isSelected) {
      // Already the solid main color, so a main-color hover tint would be
      // invisible on itself — darken it instead.
      fill = _hovered
          ? Color.alphaBlend(
              Colors.black.withValues(alpha: 0.08),
              PosTheme.primaryGreen,
            )
          : PosTheme.primaryGreen;
      border = fill;
      textColor = Colors.white;
    } else {
      final Color base = PosTheme.backgroundPageOf(context);
      fill = _hovered
          ? Color.alphaBlend(
              PosTheme.primaryGreen.withValues(alpha: 0.10),
              base,
            )
          : base;
      border =
          _hovered ? PosTheme.primaryGreen : PosTheme.borderColorOf(context);
      textColor =
          _hovered ? PosTheme.primaryGreen : PosTheme.textSecondaryOf(context);
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(PosTheme.radiusPill),
        onTap: widget.onTap,
        onHover: (hovering) => setState(() => _hovered = hovering),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(PosTheme.radiusPill),
            border: Border.all(color: border, width: 1),
          ),
          child: Center(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: textColor,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
