import '../models/auth_models.dart';
import 'permissions.dart';

/// What the Shifts & Cash screens (Current Shift, Cash Events, Shift History, X / Z Report, Registers) offer a user: level 2 (a screen opens with
/// its `_VIEW`) and level 3 (a sensitive button needs its action permission).
///
/// Every rule is a LIST of the permissions the server's guards accept (`ShiftPermissions` on the backend): the granular permission, plus the
/// per-event names the backend still lists (`SHIFT_OPEN`, `SHIFT_CLOSE`, `CASH_EVENT`). The server decides every request (and a variance
/// decision / force close also re-checks the manager's credentials); this only decides what is offered. Permissions only: no role name is consulted.
class ShiftAccess {
  const ShiftAccess._();

  // screens
  static const String currentView = 'SHIFTS_CURRENT_VIEW';
  static const String cashView = 'SHIFTS_CASH_VIEW';
  static const String historyView = 'SHIFTS_HISTORY_VIEW';
  static const String xReportView = 'SHIFTS_XREPORT_VIEW';
  static const String zReportView = 'SHIFTS_ZREPORT_VIEW';
  static const String registersView = 'SHIFTS_REGISTERS_VIEW';

  // actions
  static const String currentOpen = 'SHIFTS_CURRENT_OPEN';
  static const String currentClose = 'SHIFTS_CURRENT_CLOSE';
  static const String currentForceClose = 'SHIFTS_CURRENT_FORCE_CLOSE';
  static const String varianceApprove = 'SHIFTS_VARIANCE_APPROVE';
  static const String cashIn = 'SHIFTS_CASH_IN';
  static const String cashOut = 'SHIFTS_CASH_OUT';
  static const String cashOutOverLimit = 'SHIFTS_CASH_OUT_OVER_LIMIT';
  static const String cashOpenDrawer = 'SHIFTS_CASH_OPEN_DRAWER';
  static const String reportsViewAll = 'SHIFTS_REPORTS_VIEW_ALL';
  static const String zReportDailyClose = 'SHIFTS_ZREPORT_DAILY_CLOSE';
  static const String registersManage = 'SHIFTS_REGISTERS_MANAGE';
  static const String registersBindDevice = 'SHIFTS_REGISTERS_BIND_DEVICE';

  /// Drawer entries (any-of): the screen's `_VIEW` (the current shift also opens for the per-event open / close names the server accepts).
  static const List<String> current = <String>[currentView, 'SHIFT_OPEN', 'SHIFT_CLOSE'];
  static const List<String> history = <String>[historyView];
  static const List<String> xReport = <String>[xReportView];
  static const List<String> zReport = <String>[zReportView];
  static const List<String> registers = <String>[registersView];

  /// action -> the OTHER permissions the backend accepts for the same endpoint (an action not listed takes only its own permission).
  static const Map<String, List<String>> alsoAccepted = <String, List<String>>{
    currentOpen: ['SHIFT_OPEN'],
    currentClose: ['SHIFT_CLOSE'],
    cashIn: ['CASH_EVENT'],
    cashOut: ['CASH_EVENT'],
    cashOpenDrawer: ['CASH_EVENT'],
  };

  /// True when [user] holds [action] or a permission the server also accepts for it.
  static bool can(final User? user, final String action) => Permissions.hasAny(user, <String>[action, ...?alsoAccepted[action]]);

  /// Approve or send back a counted variance (`SHIFTS_VARIANCE_APPROVE`): the pending-approvals section is hidden without it.
  static bool canDecideShifts(final User? user) => can(user, varianceApprove);

  /// True when the user may approve with their OWN e-mail (they hold the variance-approval or the force-close right); anyone else types a
  /// manager's. (Not a role: the manager's credentials are checked against the permission on the server.)
  static bool isManagerOrOwner(final User? user) => canDecideShifts(user) || canForceClose(user);

  /// Force-close: closing a shift another cashier opened (`SHIFTS_CURRENT_FORCE_CLOSE`). The backend re-checks it and a manager's credentials
  /// are still required.
  static bool canForceClose(final User? user) => can(user, currentForceClose);

  /// Open a shift on the bound register / close one's own shift.
  static bool canOpenShift(final User? user) => can(user, currentOpen);
  static bool canCloseOwnShift(final User? user) => can(user, currentClose);

  /// Cash in / paid in, cash out / paid out, open drawer: one right each (the server decides by the event's type).
  static bool canCashIn(final User? user) => can(user, cashIn);
  static bool canCashOut(final User? user) => can(user, cashOut);
  static bool canOpenDrawer(final User? user) => can(user, cashOpenDrawer);

  /// Cash out above the store limit without a manager's approval (and approving another user's).
  static bool canCashOutOverLimit(final User? user) => can(user, cashOutOverLimit);

  /// The store daily close, opened from the Z report list.
  static bool canOpenDailyClose(final User? user) => can(user, zReportDailyClose);

  /// True when the shift was opened by someone other than [user]. Unknown opener = treated as their own
  /// (the plain Close Shift; the backend decides).
  static bool isOthersShift(final User? user, final int? openedById) => user != null && openedById != null && openedById != user.id;
}
