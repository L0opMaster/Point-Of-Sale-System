import '../models/auth_models.dart';
import 'permissions.dart';

/// What the Reports screens offer a user: level 2 (a report category opens with its `_VIEW`) and level 3 (the Print / PDF / CSV / Download buttons
/// need the category's `_EXPORT`).
///
/// Every rule is the granular permission the server's guards on `ReportController` (V196) accept; the inventory reports also take
/// `INV_SUMMARY_VIEW`, as the server does. The profit and cost reports need `REPORTS_PROFIT_VIEW`.
///
/// The server decides every request. The files the server itself produces (the CSV and PDF endpoints) need the export permission there too; the
/// Print / PDF / CSV buttons of the app are built on the device from data already loaded, so for those this gate is the only one - it is the
/// "what is offered" rule, not a security boundary. Permissions only: no role name is consulted.
class ReportsAccess {
  const ReportsAccess._();

  // categories
  static const String salesView = 'REPORTS_SALES_VIEW';
  static const String staffView = 'REPORTS_STAFF_VIEW';
  static const String dailyView = 'REPORTS_DAILY_VIEW';
  static const String taxesView = 'REPORTS_TAXES_VIEW';
  static const String inventoryView = 'REPORTS_INVENTORY_VIEW';
  static const String financeView = 'REPORTS_FINANCE_VIEW';
  static const String profitView = 'REPORTS_PROFIT_VIEW';
  static const String auditView = 'REPORTS_AUDIT_VIEW';

  // exports
  static const String salesExport = 'REPORTS_SALES_EXPORT';
  static const String dailyExport = 'REPORTS_DAILY_EXPORT';
  static const String inventoryExport = 'REPORTS_INVENTORY_EXPORT';
  static const String profitExport = 'REPORTS_PROFIT_EXPORT';

  /// Any-of lists (the drawer's rules use the same shape).
  static const List<String> sales = <String>[salesView];
  static const List<String> staff = <String>[staffView];
  static const List<String> daily = <String>[dailyView];
  static const List<String> taxes = <String>[taxesView];
  static const List<String> inventory = <String>[inventoryView, 'INV_SUMMARY_VIEW'];
  static const List<String> finance = <String>[financeView];
  static const List<String> audit = <String>[auditView];
  static const List<String> profit = <String>[profitView];

  static const List<String> salesExports = <String>[salesExport];
  static const List<String> dailyExports = <String>[dailyExport];
  static const List<String> inventoryExports = <String>[inventoryExport, 'INV_SUMMARY_VIEW'];
  static const List<String> profitExports = <String>[profitExport];

  /// The Reports Hub entry (any-of): any report category view.
  static const List<String> hub = <String>[
    salesView, staffView, dailyView, taxesView, inventoryView, financeView, profitView, auditView,
  ];

  static bool canOpenHub(final User? user) => Permissions.hasAny(user, hub);

  static bool canViewSales(final User? user) => Permissions.hasAny(user, sales);
  static bool canViewStaff(final User? user) => Permissions.hasAny(user, staff);
  static bool canViewDaily(final User? user) => Permissions.hasAny(user, daily);
  static bool canViewTaxes(final User? user) => Permissions.hasAny(user, taxes);
  static bool canViewInventory(final User? user) => Permissions.hasAny(user, inventory);
  static bool canViewFinance(final User? user) => Permissions.hasAny(user, finance);
  static bool canViewAudit(final User? user) => Permissions.hasAny(user, audit);

  /// Profit & loss, COGS, purchase cost: `REPORTS_PROFIT_VIEW`.
  static bool canViewProfit(final User? user) => Permissions.hasAny(user, profit);

  // exports: the Print / PDF / CSV / Download buttons of each report family
  static bool canExportSales(final User? user) => Permissions.hasAny(user, salesExports);
  static bool canExportDaily(final User? user) => Permissions.hasAny(user, dailyExports);
  static bool canExportInventory(final User? user) => Permissions.hasAny(user, inventoryExports);

  /// `REPORTS_PROFIT_EXPORT`.
  static bool canExportProfit(final User? user) => Permissions.hasAny(user, profitExports);
}
