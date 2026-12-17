import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/auth_provider.dart';
import '../../core/providers/company_provider.dart';
import '../../core/providers/currency_provider.dart';
import '../../core/providers/me_provider.dart';
import '../../core/providers/store_context_provider.dart';
import '../../core/storage/offline_database.dart';
import '../../core/utils/l10n_extensions.dart';
import '../pos/providers/cart_provider.dart';
import '../pos/providers/category_provider.dart';
import '../pos/providers/dining_session_provider.dart';
import '../pos/providers/held_ticket_provider.dart';
import '../pos/providers/product_provider.dart';
import '../pos/providers/receipt_provider.dart';
import '../pos/providers/shift_provider.dart';
import '../pos/providers/table_selection_provider.dart';
import '../pos/screens/drawer_permissions.dart';
import '../pos/screens/held_tickets_page.dart';
import '../pos/screens/receipts_page.dart';
import '../pos/screens/register_page.dart';
import '../home/app_landing.dart';
import '../home/screens/home_dashboard_screen.dart';
import 'more_page.dart';

/// The phone's main navigation: a bottom bar with Home (the Dashboard), Register, Tickets, Receipts and More.
/// Home, Register, Tickets and Receipts are shown by permission (the same map as the POS app's drawer and the More page): a
/// user who cannot sell, such as an accountant, has no till tabs, and one with neither a dashboard nor the till (a system
/// administrator) sees only More. More lists the other areas.
///
/// The app opens on the user's landing tab (see [landingRouteProvider]): managers and owners on Home, cashiers on Register,
/// anyone else on More - the same landing as the POS app.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

enum _Tab { home, register, tickets, receipts, more }

class _AppShellState extends ConsumerState<AppShell> {
  /// The tab picked by the user; null until they pick one (the landing tab is shown).
  _Tab? _current;

  static _Tab _landingTab(String route) => switch (route) {
        AppLanding.home => _Tab.home,
        AppLanding.register => _Tab.register,
        _ => _Tab.more,
      };

  void _open(_Tab tab) {
    // Selling always works in one selected store: leave "All stores" before opening the Register.
    if (tab == _Tab.register && ref.read(allStoresViewProvider)) {
      ref.read(allStoresViewProvider.notifier).state = false;
    }
    setState(() => _current = tab);
    _reloadTab(tab);
  }

  /// The tabs are kept alive (IndexedStack), so each page's own initState load
  /// only ran once at startup. Reload the data a tab shows every time it is
  /// opened - otherwise a ticket just held on Register appears without its
  /// table session (the session list is stale) and new receipts are missing.
  void _reloadTab(_Tab tab) {
    final container = ProviderScope.containerOf(context);
    if (tab == _Tab.tickets) {
      container.read(heldTicketProvider.notifier).loadHeldTickets();
      container.read(diningSessionsProvider.notifier).loadOpenSessions();
    } else if (tab == _Tab.receipts) {
      container
          .read(receiptProvider.notifier)
          .loadActiveShiftSales(paged: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(storeContextProvider.select((c) => c.isReady && c.stores.length < 2), (_, singleStore) {
      if (singleStore && ref.read(allStoresViewProvider)) {
        Future.microtask(() {
          if (mounted) ref.read(allStoresViewProvider.notifier).state = false;
        });
      }
    });
    ref.listen<int?>(selectedStoreIdProvider, (previous, next) {
      if (previous == null || next == null || previous == next) return;
      Future.microtask(() {
        if (!mounted) return;
        ref.read(cartProvider.notifier).clear();
        ref.read(tableSelectionProvider.notifier).select(null);
        ref.read(categoriesProvider.notifier).loadCategories();
        ref.read(productsProvider.notifier).loadProducts(paged: true);
        ref.read(heldTicketProvider.notifier).loadHeldTickets();
        ref.read(diningSessionsProvider.notifier).loadOpenSessions();
        ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true);
        ref.read(shiftProvider.notifier).loadCurrentShift();
        ref.invalidate(companyProfileProvider);
        ref.invalidate(currencyCodeProvider);
        if (!kIsWeb) {
          unawaited(
            ref.read(offlineDatabaseProvider).getCachedSettings(next).then((
              settings,
            ) {
              if (!mounted || settings == null) return;
              if (settings['taxInclusive'] is bool) {
                ref
                    .read(cartProvider.notifier)
                    .syncTaxInclusive(settings['taxInclusive'] as bool);
              }
            }),
          );
        }
      });
    });
    final l10n = context.l10n;
    final user = ref.watch(currentUserProvider);
    final storeFeatures = ref.watch(selectedStoreFeaturesProvider);
    final showDeviceControls = ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
    bool shows(String route) =>
        DrawerPermissions.canOpen(user, route, showPosDeviceControls: showDeviceControls) &&
        storeFeatures.allowsRoute(route);
    final tabs = <_Tab>[
      if (shows('home')) _Tab.home,
      if (shows('pos')) _Tab.register,
      if (shows('open-tickets')) _Tab.tickets,
      if (shows('receipts')) _Tab.receipts,
      _Tab.more,
    ];
    // The user's permissions can change while the app is open (a role edit): never stay on a tab that is gone.
    final landing = _landingTab(ref.watch(landingRouteProvider));
    final picked = _current;
    final current = picked != null && tabs.contains(picked) ? picked : (tabs.contains(landing) ? landing : tabs.first);
    final index = tabs.indexOf(current);
    Widget page(_Tab t) => switch (t) {
          _Tab.home => HomeDashboardScreen(
              onOpenRegister: tabs.contains(_Tab.register) ? () => _open(_Tab.register) : null,
              onOpenTickets: tabs.contains(_Tab.tickets) ? () => _open(_Tab.tickets) : null,
            ),
          _Tab.register => const RegisterPage(),
          _Tab.tickets => HeldTicketsPage(
              onResumed: () => setState(() => _current = _Tab.register)),
          _Tab.receipts => const ReceiptsPage(),
          _Tab.more => const MorePage(),
        };
    NavigationDestination destination(_Tab t) => switch (t) {
          _Tab.home => NavigationDestination(
              icon: const Icon(Icons.space_dashboard_outlined),
              selectedIcon: const Icon(Icons.space_dashboard),
              label: l10n.navHome,
            ),
          _Tab.register => NavigationDestination(
              icon: const Icon(Icons.point_of_sale_outlined),
              selectedIcon: const Icon(Icons.point_of_sale),
              label: l10n.posDrawerRegister,
            ),
          _Tab.tickets => NavigationDestination(
              icon: const Icon(Icons.history_outlined),
              selectedIcon: const Icon(Icons.history),
              label: l10n.mobileNavTickets,
            ),
          _Tab.receipts => NavigationDestination(
              icon: const Icon(Icons.receipt_long_outlined),
              selectedIcon: const Icon(Icons.receipt_long),
              label: l10n.navReceipts,
            ),
          _Tab.more => NavigationDestination(
              icon: const Icon(Icons.menu),
              selectedIcon: const Icon(Icons.menu_open),
              label: l10n.mobileNavMore,
            ),
        };
    return Scaffold(
      body: IndexedStack(index: index, children: [for (final t in tabs) page(t)]),
      // One destination only (More): a bar with a single item adds nothing.
      bottomNavigationBar: tabs.length < 2
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => _open(tabs[i]),
              destinations: [for (final t in tabs) destination(t)],
            ),
    );
  }
}
