import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/auth_models.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/my_stores_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/widgets/store_context_badge.dart';
import '../../../core/widgets/store_context_bar.dart';
import '_pos_drawer.dart';

/// What the store bar at the top of a page offers.
enum StoreBarMode {
  /// No bar (the page has its own, or depends on no store).
  none,

  /// A store only: the page works in one store at a time.
  store,

  /// A store, or "All stores" (a read-only consolidated view).
  storeOrAll,
}

/// Tells the drawer which page the [DrawerShell] is showing and lets it swap
/// that page.
class DrawerShellScope extends InheritedWidget {
  const DrawerShellScope({
    super.key,
    required this.route,
    required this.show,
    required this.open,
    required this.setPageBack,
    required super.child,
  });

  /// Route of the page currently shown, e.g. `/report-sales-summary`.
  final String route;
  final void Function(String route) show;

  /// Opens [route] as a sub-page of the current one: the menu icon becomes a
  /// back arrow, and going back returns to the page (state intact) it was
  /// opened from. Use for drill-downs such as Settings -> POS Settings.
  final void Function(String route) open;

  /// Lets the current page claim the back arrow for its own in-page
  /// navigation (e.g. a Settings category open over the category list). Pass
  /// null to release it. Ignored while a sub-page from [open] is on top.
  final void Function(VoidCallback? onBack) setPageBack;

  /// Subscribes [context] to route changes, so tiles re-highlight at once.
  static DrawerShellScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DrawerShellScope>();

  @override
  bool updateShouldNotify(DrawerShellScope oldWidget) =>
      route != oldWidget.route;
}

/// Shared so expanded menu sections (Reports, Items…) survive page changes.
final PageStorageBucket drawerStorageBucket = PageStorageBucket();

/// Hosts the pages opened from the navigation drawer. Picking a destination
/// swaps the page and closes the drawer (expandable group headers only expand;
/// tapping outside the drawer also closes it). The menu icon (drawn over the
/// app bar's leading slot — every screen shares one AppBarTheme, so no screen
/// is edited) or a left-edge swipe brings the drawer back; on a sub-page the
/// icon is a back arrow instead.
///
/// The drawer is drawn here rather than via [Scaffold.drawer] so one overlay
/// can sit over whichever page is showing.
class DrawerShell extends StatefulWidget {
  const DrawerShell({
    super.key,
    required this.initialRoute,
    required this.routes,
  });

  final String initialRoute;
  final Map<String, WidgetBuilder> routes;

  /// The reports whose data can be shown for every store together (their endpoints take no store for an all-stores caller, and a store
  /// when one is sent - the finance reports included since V180).
  static const Set<String> _combinableReports = {
    '/report-sales-summary',
    '/report-sales-by-item',
    '/report-sales-by-category',
    '/report-sales-by-employee',
    '/report-sales-by-payment-type',
    '/report-receipts',
    '/report-sales-by-modifier',
    '/report-discounts',
    '/report-taxes',
    '/report-cogs',
    '/report-daily', // the per-store daily report: its endpoint takes no store for an all-stores caller and groups the stores itself
    '/report-top-products',
    '/report-monthly',
    '/report-stock-movements',
    '/report-z', // the closed-shift list: one row per shift, of one store or of every store
    '/report-profit-loss',
    '/report-income',
    '/report-purchase-cost',
  };

  /// Pages that work in ONE store at a time (sell, open or close a shift, end of day, tables, counts, ...): top management picks which
  /// store, and "All stores" is never offered.
  static const Set<String> _singleStorePages = {
    '/pos',
    '/owner-eod',
    '/report-x', // the X report is the open shift of this register: one store
    '/open-tickets',
    '/tables',
    '/reservations',
    '/shifts',
    '/shift-history',
    '/receipts',
    '/stock-adjustments',
    '/inventory-counts',
    '/store-settings',
  };

  /// Which store choices the top bar offers on [route] - to top management only; nobody else sees the bar. The inventory pages that read
  /// every store have their own filter bar, and the global pages (catalogue, users, suppliers, settings) depend on no store.
  static StoreBarMode storeBarMode(String route) {
    if (_singleStorePages.contains(route)) return StoreBarMode.store;
    // '/home': the Store Dashboard of one store, or the Global Dashboard of every store. ('/devices' has its own store filter.)
    if (_combinableReports.contains(route) || route == '/expenses' || route == '/other-income' || route == '/home') {
      return StoreBarMode.storeOrAll;
    }
    return StoreBarMode.none;
  }

  /// Receipts of ANOTHER store are the "view all stores" right (`POS_RECEIPTS_VIEW_ALL`): without it the Receipts page has no
  /// store switcher (the server shows such a caller their own store only). Every other page is unaffected.
  static bool storeSwitcherAllowed(String route, User? user) => route != '/receipts' || PosAccess.canViewAllStores(user);

  /// Pages that can show every store together (the combinable reports, expenses / income). Anywhere else "All stores" is left.
  static bool allowsAllStores(String route) => storeBarMode(route) == StoreBarMode.storeOrAll;

  @override
  State<DrawerShell> createState() => _DrawerShellState();
}

class _DrawerShellState extends State<DrawerShell>
    with SingleTickerProviderStateMixin {
  static const double _drawerWidth = 304;

  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    value: 0,
  );

  /// Pages shown so far, bottom to top; the last one is visible. A drawer pick
  /// replaces it with a single entry, [DrawerShellScope.open] pushes onto it.
  late final List<String> _stack = [widget.initialRoute];
  final ValueNotifier<VoidCallback?> _pageBack = ValueNotifier(null);

  String get _route => _stack.last;

  @override
  void dispose() {
    _pageBack.dispose();
    _open.dispose();
    super.dispose();
  }

  /// What the back arrow / system back does now, or null when there is nothing
  /// to go back to (the menu icon shows and back leaves the shell).
  VoidCallback? get _back {
    if (_stack.length > 1) return () => setState(_stack.removeLast);
    return _pageBack.value;
  }

  @override
  Widget build(BuildContext context) {
    return DrawerShellScope(
      route: _route,
      show: (route) {
        if (!widget.routes.containsKey(route)) return;
        _pageBack.value = null;
        _open.reverse();
        setState(() => _stack
          ..clear()
          ..add(route));
      },
      open: (route) {
        if (!widget.routes.containsKey(route)) return;
        setState(() => _stack.add(route));
      },
      setPageBack: (onBack) => _pageBack.value = onBack,
      child: ValueListenableBuilder<VoidCallback?>(
        valueListenable: _pageBack,
        builder: (context, _, __) => PopScope(
          canPop: _back == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back?.call();
          },
          child: _scaffold(context),
        ),
      ),
    );
  }

  Widget _scaffold(BuildContext context) {
    // A store switch reloads every page (see the epoch key below). The drawer header no longer shows the store; top management picks it
    // with the filter bar on the inventory pages.
    return Consumer(
      builder: (context, ref, _) {
        final epoch = ref.watch(storeContextProvider.select((c) => c.epoch));
        // Top management starts on their first store (or recovers from a deleted/stale remembered store or single-store allStores).
        if (ref.watch(canSwitchStoreProvider)) {
          final stores = ref.watch(myStoresProvider).valueOrNull;
          final ctx = ref.watch(storeContextProvider);
          final bool needsDefault = stores != null &&
              stores.isNotEmpty &&
              (stores.length == 1
                  ? (ctx.allStores || ctx.selectedId != stores.single.id)
                  : (!ctx.allStores && (ctx.selectedId == null || !stores.any((s) => s.id == ctx.selectedId))));
          if (needsDefault) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) ref.read(storeContextProvider.notifier).ensureDefault(stores);
            });
          }
        } else {
          final stores = ref.watch(myStoresProvider).valueOrNull;
          final chosen = StoreScopedReads.chosenStoreId;
          if (stores != null && chosen != null && !stores.any((s) => s.id == chosen)) {
            StoreScopedReads.chosenStoreId = null;
          }
        }
        // "All stores" is only for report screens: leaving them returns to the one selected store.
        final allowAll = DrawerShell.allowsAllStores(_route);
        if (!allowAll && ref.watch(storeContextProvider.select((c) => c.allStores))) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) ref.read(storeContextProvider.notifier).leaveAllStores();
          });
        }
        // The store bar: top management with multiple stores only (single-store accounts hide store bars/badges).
        final hasMultipleStores = ref.watch(hasMultipleStoresProvider);
        final barMode = hasMultipleStores &&
                ref.watch(canSwitchStoreProvider) &&
                DrawerShell.storeSwitcherAllowed(_route, ref.watch(currentUserProvider))
            ? DrawerShell.storeBarMode(_route)
            : StoreBarMode.none;
        // Someone who cannot switch (a branch manager, a cashier) is locked to one store: a slim read-only strip names it on every page.
        final lockedStore = ref.watch(lockedStoreNameProvider);
        return _scaffoldBody(context, epoch: epoch, barMode: barMode, lockedStore: lockedStore);
      },
    );
  }

  /// The height of the store bar below the status bar.
  static const double _storeBarHeight = 40;

  /// The height of the strip that names the store a locked user works in.
  static const double _lockedStoreBarHeight = 32;

  Widget _scaffoldBody(BuildContext context, {required int epoch, required StoreBarMode barMode, String? lockedStore}) {
    final theme = Theme.of(context);
    final bar = theme.appBarTheme;
    final back = _back;
    final inset = MediaQuery.paddingOf(context).top;
    final barColor = bar.backgroundColor ?? theme.colorScheme.primary;
    final barForeground = bar.foregroundColor ?? Colors.white;
    final showSwitcherBar = barMode != StoreBarMode.none;
    final showLockedBar = !showSwitcherBar && lockedStore != null;
    final showStoreBar = showSwitcherBar || showLockedBar;
    // With the store bar the pages start below it, and it takes over the status-bar inset.
    final pageTop = showStoreBar ? inset + (showLockedBar ? _lockedStoreBarHeight : _storeBarHeight) : 0.0;
    final menuTop = showStoreBar ? pageTop : inset;
    // The menu icon below covers the app bar's leading slot. A pushed shell's pages get an implied back button there, which keeps their titles
    // clear of it; as the navigator's root (LandingRoot) there is nothing to go back to, so they would start under the icon without this.
    final hasImpliedLeading = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final pageTheme = hasImpliedLeading
        ? theme
        : theme.copyWith(appBarTheme: bar.copyWith(titleSpacing: kToolbarHeight + NavigationToolbar.kMiddleSpacing));
    return Scaffold(
      // expand: with only positioned children a Stack shrinks to 0x0 under
      // the Scaffold's loose body constraints, which blanks the whole page.
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Every stacked page stays built (only the top one is shown) so a
          // page returned to keeps its state.
          Positioned(
            top: pageTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: showStoreBar,
              child: Theme(
                data: pageTheme,
                child: KeyedSubtree(
                  key: ValueKey(epoch),
                  child: IndexedStack(
                    index: _stack.length - 1,
                    children: [
                      for (var i = 0; i < _stack.length; i++)
                        KeyedSubtree(
                          key: ValueKey(i == 0 ? _stack[i] : '$i:${_stack[i]}'),
                          child: Builder(builder: widget.routes[_stack[i]]!),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (showStoreBar)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: pageTop,
              // The same strip as the inventory pages' store filter. "All stores" only where the page can show every store together; the
              // one-store pages (register, end of day, ...) are never offered it. Nobody without store switching gets this bar; they get the locked-store strip instead.
              child: Material(
                key: ValueKey(showLockedBar ? 'shell-locked-store-bar' : 'shell-store-bar'),
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Padding(
                  padding: EdgeInsets.only(top: inset),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: showLockedBar
                        ? const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: StoreContextBadge(foreground: Colors.black87),
                          )
                        : StoreContextBar(allowAllStores: barMode == StoreBarMode.storeOrAll),
                  ),
                ),
              ),
            ),
          Positioned(
            top: menuTop,
            left: 0,
            width: kToolbarHeight,
            height: kToolbarHeight,
            child: Material(
              color: barColor,
              child: IconButton(
                tooltip: back != null
                    ? MaterialLocalizations.of(context).backButtonTooltip
                    : MaterialLocalizations.of(context).openAppDrawerTooltip,
                icon: Icon(back != null ? Icons.arrow_back : Icons.menu),
                color: barForeground,
                onPressed: back ?? _open.forward,
              ),
            ),
          ),
          // Left-edge swipe opens the drawer.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 24,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: (d) {
                if (d.delta.dx > 0) _open.forward();
              },
            ),
          ),
          AnimatedBuilder(
            animation: _open,
            builder: (context, _) {
              if (_open.isDismissed) return const SizedBox.shrink();
              return Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: _open.reverse,
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: 0.54 * _open.value,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: -_drawerWidth * (1 - _open.value),
                    width: _drawerWidth,
                    child: const PosDrawer(),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
