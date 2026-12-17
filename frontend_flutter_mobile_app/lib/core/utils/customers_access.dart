import '../models/auth_models.dart';
import 'permissions.dart';

/// What the Customers & Loyalty screens offer a user: level 2 (a screen opens with its `_VIEW`) and level 3 (a sensitive field or button needs
/// its action permission).
///
/// Every rule is a LIST of the granular permissions the server's guards accept (`CustomerPermissions` and the `@PreAuthorize` lists on the
/// backend). The server decides every request (a changed credit limit or hold is refused without its right); this only decides what is
/// offered. Permissions only: no role name is consulted.
class CustomersAccess {
  const CustomersAccess._();

  // screens
  static const String listView = 'CUSTOMERS_LIST_VIEW';
  static const String creditView = 'CUSTOMERS_CREDIT_VIEW';
  static const String loyaltyView = 'CUSTOMERS_LOYALTY_VIEW';
  static const String rewardsView = 'CUSTOMERS_REWARDS_VIEW';

  // actions
  static const String listCreate = 'CUSTOMERS_LIST_CREATE';
  static const String listEdit = 'CUSTOMERS_LIST_EDIT';
  static const String listDelete = 'CUSTOMERS_LIST_DELETE';
  static const String creditLimitManage = 'CUSTOMERS_CREDIT_LIMIT_MANAGE';
  static const String creditHoldManage = 'CUSTOMERS_CREDIT_HOLD_MANAGE';
  static const String creditCollect = 'CUSTOMERS_CREDIT_COLLECT';
  static const String creditOpeningBalance = 'CUSTOMERS_CREDIT_OPENING_BALANCE';
  static const String creditAdjust = 'CUSTOMERS_CREDIT_ADJUST';
  static const String loyaltyAdjustPoints = 'CUSTOMERS_LOYALTY_ADJUST_POINTS';
  static const String rewardsManage = 'CUSTOMERS_REWARDS_MANAGE';

  /// Drawer entries (any-of): Customers (the list) and Add Customer.
  static const List<String> list = <String>[listView];
  static const List<String> create = <String>[listCreate];

  /// The Rewards screen (reached from Settings > POS): its view.
  static const List<String> rewards = <String>[rewardsView];

  /// Buttons and fields (any-of).
  static const List<String> edit = <String>[listEdit];
  static const List<String> delete = <String>[listDelete];
  static const List<String> creditLimit = <String>[creditLimitManage];
  static const List<String> creditHold = <String>[creditHoldManage];
  static const List<String> collect = <String>[creditCollect];
  static const List<String> manageRewards = <String>[rewardsManage];

  static bool canOpenList(final User? user) => Permissions.hasAny(user, list);
  static bool canCreate(final User? user) => Permissions.hasAny(user, create);
  static bool canViewRewards(final User? user) => Permissions.hasAny(user, rewards);

  /// Edit a customer's details (the credit fields have their own rights below).
  static bool canEdit(final User? user) => Permissions.hasAny(user, edit);

  /// Delete customers (the selection checkboxes and the delete button of the list).
  static bool canDelete(final User? user) => Permissions.hasAny(user, delete);

  /// Change a customer's credit limit (0 = unlimited): the field is read-only without it.
  static bool canChangeCreditLimit(final User? user) => Permissions.hasAny(user, creditLimit);

  /// Put a customer on credit hold or release it: the switch is read-only without it.
  static bool canChangeCreditHold(final User? user) => Permissions.hasAny(user, creditHold);

  /// Collect a payment against a customer's credit, or repay a credit sale.
  static bool canCollect(final User? user) => Permissions.hasAny(user, collect);

  /// Create / edit rewards and switch them active or inactive.
  static bool canManageRewards(final User? user) => Permissions.hasAny(user, manageRewards);
}
