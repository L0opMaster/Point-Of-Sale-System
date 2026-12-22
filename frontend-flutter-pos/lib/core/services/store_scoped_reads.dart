// The store the app is working in, added to the READ requests the backend scopes by store (reports, receipts, shift lists,
// purchasing lists) so each screen shows - and the server authorizes - that store only.
//
// Where the store comes from: the POS device's register (device -> register -> store), else the store the user picked.
// It is a request, never proof: the backend checks it again. Nothing here guesses a store: with none known, nothing is added
// and the server falls back to the caller's own store (or, for a caller with several stores, asks them to choose).
import 'package:dio/dio.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

class StoreScopedReads {
  StoreScopedReads._();

  /// The store of the register this device is bound to (set from `GET /api/devices/current`); null when unbound.
  static int? deviceStoreId;

  /// The store the user picked (a user with several stores and no device store); null until picked.
  static int? chosenStoreId;

  /// The store an OWNER chose in the top-bar switcher; it wins over the device's store and the picked one. Null for every
  /// other user (they are locked to their own store).
  static int? switcherStoreId;

  /// An OWNER looking at the reports of EVERY store together ("All stores" in the switcher). Only the reports and finance
  /// summaries obey it - every other read keeps the selected store.
  static bool allStoresView = false;

  /// The store to send: the owner's switcher choice, else the device's, else the picked one.
  static int? get currentStoreId => switcherStoreId ?? deviceStoreId ?? chosenStoreId;

  static void reset() {
    deviceStoreId = null;
    chosenStoreId = null;
    switcherStoreId = null;
    allStoresView = false;
  }

  static const Set<String> _lists = <String>{
    '/api/pos/sales',
    '/api/pos/sales/active-shift',
    // the register's catalog: its stock is the selected store's (without this the server falls back to the device's store)
    '/api/products/pos-catalog',
    // the register's search / category filter / barcode lookup (and the item list): its stock is the selected store's too, not every store's added up
    '/api/products',
    // Settings -> Devices: the devices bound to the selected store (top management's "All stores" lists every one, unbound phones included)
    '/api/devices',
    '/api/tables',
    '/api/tables/active',
    '/api/tables/stats',
    '/api/pos/reservations',
    '/api/pos/dining-sessions/open',
    '/api/pos/open-tickets',
    '/api/pos/held-tickets',
    '/api/pos/predefined-tickets',
    '/api/pos/predefined-tickets/occupancy',
    '/api/shifts',
    '/api/shifts/active',
    '/api/shifts/current',
    '/api/shifts/history',
    '/api/shifts/pending-approval',
    '/api/shifts/x-report/current',
    '/api/purchase-orders',
    '/api/purchase-returns',
    '/api/purchase-rfqs',
    '/api/goods-receipts',
    '/api/purchases',
    '/api/supplier-invoices',
    // step 11: the Z Report list, the supplier / customer balance summaries and the finance month totals follow the store too
    '/api/shifts/z-report/history',
    // phase 3: the store daily close, the expense / other-income lists and the stock list follow the store too
    '/api/shifts/daily-close',
    '/api/owner/eod',
    '/api/expenses',
    '/api/other-incomes',
    '/api/inventory/stocks',
    '/api/finance/ap-summary',
    '/api/finance/ar-summary',
    '/api/finance/ap-ledger',
    '/api/expenses/summary',
    '/api/other-incomes/summary',
    '/api/daily-purchases',
    '/api/daily-purchases/summary',
  };

  /// The reports whose rows belong to a store.
  static const Set<String> _reports = <String>{
    '/api/reports/daily',
    '/api/reports/sales',
    '/api/reports/sales-summary',
    '/api/reports/sales-by-item',
    '/api/reports/sales-by-modifier',
    '/api/reports/discounts',
    '/api/reports/tax-report',
    '/api/reports/purchase-summary',
    '/api/reports/payment-in-out',
    '/api/reports/cogs',
    '/api/reports/tax',
    '/api/reports/monthly',
    '/api/reports/top-products',
    '/api/reports/payment-mix',
    '/api/reports/cashier-performance',
    '/api/reports/category-performance',
    '/api/reports/stock-movements',
    // finance reports: the backend scopes their rows by store (V180), so they follow the selected store / "All stores" like the rest
    '/api/reports/profit-loss',
    '/api/reports/income',
    '/api/reports/purchase-cost',
  };

  /// The lists that may also be read for every store together (top management's "All stores").
  static const Set<String> _alsoCombinable = <String>{
    '/api/devices',
    '/api/shifts/daily-close',
    '/api/owner/eod',
    '/api/expenses',
    '/api/other-incomes',
  };

  /// What to add is decided the same way in every staff app ([StoreScopeRules] in `packages/pos_core_commons`); the endpoints are this
  /// app's own.
  static const StoreScopeRules _rules = StoreScopeRules(lists: _lists, reports: _reports, alsoCombinable: _alsoCombinable);

  /// True for a GET of one of the store-scoped lists / reports.
  static bool appliesTo(String method, String path) => _rules.appliesTo(method, path);

  /// The reads that can be shown for every store together: the store-scoped reports and the finance summaries.
  static bool isCombinable(String path) => _rules.isCombinable(path);

  /// Adds `storeId` to [options] when it applies, a store is known and the caller did not already choose one (or asked for every store).
  static void addTo(RequestOptions options) {
    final id = _rules.storeIdToAdd(
      method: options.method,
      path: options.path,
      queryParameters: options.queryParameters,
      storeId: currentStoreId,
      allStoresView: allStoresView,
    );
    if (id != null) options.queryParameters['storeId'] = id;
  }
}
