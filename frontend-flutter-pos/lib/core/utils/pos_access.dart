import '../models/auth_models.dart';
import 'permissions.dart';
import 'receipt_date_format.dart';

/// What the POS Register, Receipts and Order Audit screens offer a user (the 3 levels of the POS permissions).
///
/// Every rule is a LIST of the permissions the server's guards accept (`PosPermissions` on the backend). A user qualifies with ANY name in
/// the list. The approval actions (void, refund, discount, price override) still list their old action name next to the granular one, as the
/// server does. The server decides every request; this only decides what is offered.
///
/// Void, refund, restore, discount and price override are deliberately NOT gated here: a user without the right still sees the button so
/// the manager-approval dialog can run. Only what has no approval path (Pay Later, the all-stores view, reprinting an old receipt) is hidden.
class PosAccess {
  const PosAccess._();

  static const String registerView = 'POS_REGISTER_VIEW';
  static const String registerSell = 'POS_REGISTER_SELL';
  static const String registerPay = 'POS_REGISTER_PAY';
  static const String registerPayLater = 'POS_REGISTER_PAY_LATER';
  static const String registerDiscount = 'POS_REGISTER_DISCOUNT';
  static const String registerDiscountOverLimit = 'POS_REGISTER_DISCOUNT_OVER_LIMIT';
  static const String registerPriceOverride = 'POS_REGISTER_PRICE_OVERRIDE';
  static const String receiptsView = 'POS_RECEIPTS_VIEW';
  static const String receiptsViewAll = 'POS_RECEIPTS_VIEW_ALL';
  static const String receiptsReprintAny = 'POS_RECEIPTS_REPRINT_ANY';
  static const String receiptsRefund = 'POS_RECEIPTS_REFUND';
  static const String receiptsRefundApprove = 'POS_RECEIPTS_REFUND_APPROVE';
  static const String receiptsVoid = 'POS_RECEIPTS_VOID';
  static const String receiptsRestore = 'POS_RECEIPTS_RESTORE';
  static const String orderAuditView = 'POS_ORDER_AUDIT_VIEW';

  /// The screens: Register (and Held Tickets), Receipts, Order Audit.
  static const List<String> register = <String>[registerView];

  /// The Receipts screen also opens for whoever may see every store's receipts or reprint any of them.
  static const List<String> receipts = <String>[receiptsView, receiptsViewAll, receiptsReprintAny];
  static const List<String> orderAudit = <String>[orderAuditView, 'ORDER_AUDIT_VIEW'];

  /// Actions with no approval path: the button is hidden without them.
  static const List<String> payLater = <String>[registerPayLater];
  static const List<String> viewAllStores = <String>[receiptsViewAll];
  static const List<String> reprintAny = <String>[receiptsReprintAny];

  /// Actions that ask a manager when the user lacks the right (their buttons stay visible). Same lists as the server.
  static const List<String> discount = <String>[registerDiscount, 'DISCOUNT_APPLY'];
  static const List<String> discountOverLimit = <String>[registerDiscountOverLimit, 'DISCOUNT_OVER_LIMIT'];
  static const List<String> priceOverride = <String>[registerPriceOverride, 'PRICE_OVERRIDE'];
  static const List<String> voidSale = <String>[receiptsVoid, 'VOID_SALE'];
  static const List<String> restore = <String>[receiptsRestore, 'VOID_SALE'];
  static const List<String> refund = <String>[receiptsRefund, 'POS_REFUND'];
  static const List<String> refundApprove = <String>[receiptsRefundApprove, 'POS_REFUND'];

  static bool canOpenRegister(final User? user) => Permissions.hasAny(user, register);
  static bool canOpenReceipts(final User? user) => Permissions.hasAny(user, receipts);
  static bool canOpenOrderAudit(final User? user) => Permissions.hasAny(user, orderAudit);

  /// "Pay Later" (sell on credit) has no manager-approval path, so it is hidden without `POS_REGISTER_PAY_LATER`.
  static bool canPayLater(final User? user) => Permissions.hasAny(user, payLater);

  /// The receipts of every store: `POS_RECEIPTS_VIEW_ALL`. Everyone else sees their own store.
  static bool canViewAllStores(final User? user) => Permissions.hasAny(user, viewAllStores);

  /// Reprint any date: `POS_RECEIPTS_REPRINT_ANY`. Everyone else may reprint only the current shift / business day.
  static bool canReprintAny(final User? user) => Permissions.hasAny(user, reprintAny);

  /// May [user] offer a print / PDF / e-mail of a receipt created at [createdAt] (the backend's ISO timestamp)? Yes with the reprint-any right;
  /// otherwise only for a receipt of the current shift ([inActiveShift]) or of today - what the server's reprint limit lets through.
  /// An unknown or unparseable date counts as today (the server does the same for a sale without a date).
  static bool canReprint(
    final User? user,
    final String? createdAt, {
    final bool inActiveShift = false,
    final DateTime? now,
  }) {
    if (inActiveShift || canReprintAny(user)) return true;
    final DateTime? created = parseBackendTimestamp(createdAt);
    if (created == null) return true;
    final DateTime today = now ?? DateTime.now();
    return created.year == today.year && created.month == today.month && created.day == today.day;
  }
}
