import '../models/auth_models.dart';
import 'permissions.dart';
import 'pos_access.dart';

/// What the Dining & Tickets screens (Tables, Reservations, Held Tickets, Kitchen) offer a user: level 2 (a screen opens with its `_VIEW`) and
/// level 3 (a sensitive button needs its action permission).
///
/// Every rule is a LIST of the permissions the server's guards accept: the granular permission, plus the few older names the backend still
/// lists (`RESERVATION_VIEW`, `HELD_TICKET_RELEASE`, the void rights). The server decides every request; this only decides what is offered.
///
/// "Void" of a held ticket is deliberately NOT gated here: without the right the button stays so the manager-approval dialog can run. Only what
/// has no approval path is hidden (the buttons below). Pay Later of a table bill is the Register's [PosAccess.canPayLater].
class DiningAccess {
  const DiningAccess._();

  // screens
  static const String tablesView = 'DINING_TABLES_VIEW';
  static const String reservationsView = 'DINING_RESERVATIONS_VIEW';
  static const String ticketsView = 'DINING_TICKETS_VIEW';
  static const String kitchenView = 'DINING_KITCHEN_VIEW';

  // actions
  static const String tablesEdit = 'DINING_TABLES_EDIT';
  static const String tablesDelete = 'DINING_TABLES_DELETE';
  static const String tablesQr = 'DINING_TABLES_QR';
  static const String tablesQrRegenerate = 'DINING_TABLES_QR_REGENERATE';
  static const String tablesAssignStore = 'DINING_TABLES_ASSIGN_STORE';
  static const String reservationsCreate = 'DINING_RESERVATIONS_CREATE';
  static const String reservationsArrive = 'DINING_RESERVATIONS_ARRIVE';
  static const String reservationsCancel = 'DINING_RESERVATIONS_CANCEL';
  static const String ticketsRelease = 'DINING_TICKETS_RELEASE';
  static const String ticketsVoid = 'DINING_TICKETS_VOID';
  static const String ticketsMove = 'DINING_TICKETS_MOVE';
  static const String ticketsSplitMerge = 'DINING_TICKETS_SPLIT_MERGE';
  static const String ticketsCloseSession = 'DINING_TICKETS_CLOSE_SESSION';
  static const String kitchenSend = 'DINING_KITCHEN_SEND';
  static const String kitchenOperate = 'DINING_KITCHEN_OPERATE';
  static const String kitchenCancel = 'DINING_KITCHEN_CANCEL';
  static const String kitchenDeliver = 'DINING_KITCHEN_DELIVER';

  /// Drawer entries (any-of): the screen's `_VIEW`; "Add Table" and "Needs a store" are opened by their action.
  static const List<String> tables = <String>[tablesView];
  static const List<String> addTable = <String>[tablesEdit];
  static const List<String> needsStore = <String>[tablesAssignStore];
  static const List<String> reservations = <String>[reservationsView, 'RESERVATION_VIEW'];
  static const List<String> tickets = <String>[ticketsView, ...PosAccess.register];

  /// action -> the OTHER permissions the backend accepts for the same endpoint (an action not listed takes only its own permission).
  static const Map<String, List<String>> alsoAccepted = <String, List<String>>{
    ticketsRelease: ['HELD_TICKET_RELEASE'],
    ticketsVoid: ['VOID_SALE', 'POS_RECEIPTS_VOID'],
  };

  /// True when [user] holds [action] or a permission the server also accepts for it.
  static bool can(final User? user, final String action) => Permissions.hasAny(user, <String>[action, ...?alsoAccepted[action]]);

  static bool canEditTables(final User? user) => can(user, tablesEdit);
  static bool canDeleteTables(final User? user) => can(user, tablesDelete);
  static bool canShowTableQr(final User? user) => can(user, tablesQr);
  static bool canRegenerateTableQr(final User? user) => can(user, tablesQrRegenerate);
  static bool canAssignTableStore(final User? user) => can(user, tablesAssignStore);
  static bool canCreateReservation(final User? user) => can(user, reservationsCreate);

  /// Arrive, seat and complete: the guest's visit.
  static bool canArriveReservation(final User? user) => can(user, reservationsArrive);

  /// Cancel and no-show: giving the booking up.
  static bool canCancelReservation(final User? user) => can(user, reservationsCancel);
  static bool canReleaseStuckTickets(final User? user) => can(user, ticketsRelease);

  /// Move a table's bill to another table (and assign a ticket).
  static bool canMoveTicket(final User? user) => can(user, ticketsMove);

  /// "Send to Kitchen": `DINING_KITCHEN_SEND`.
  static bool canSendToKitchen(final User? user) => can(user, kitchenSend);
}
