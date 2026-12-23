// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Waiter';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonOk => 'OK';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonBack => 'Back';

  @override
  String get commonLoading => 'Loading...';

  @override
  String get commonNote => 'Note';

  @override
  String get commonRequired => 'Required';

  @override
  String get commonOptional => 'Optional';

  @override
  String get loginTitle => 'Waiter Login';

  @override
  String get loginEmailLabel => 'Email';

  @override
  String get loginPasswordLabel => 'Password';

  @override
  String get loginButton => 'Log In';

  @override
  String get loginFailed => 'Login failed. Please check your credentials.';

  @override
  String get homeTitle => 'Waiter';

  @override
  String homeWelcome(String name) {
    return 'Welcome, $name';
  }

  @override
  String get homeLogout => 'Log out';

  @override
  String get homeAccountSettings => 'Account settings';

  @override
  String get homeCreateNewOrder => 'Create New Order';

  @override
  String get homeCreateNewOrderSubtitle => 'Pick a table and start an order';

  @override
  String get homeTables => 'Tables';

  @override
  String get homeTablesSubtitle => 'View table status';

  @override
  String get homeOrderTickets => 'Order Tickets';

  @override
  String get homeOrderTicketsSubtitle => 'See all active orders';

  @override
  String get homeOrdersByStatus => 'Orders by Status';

  @override
  String get homeOrdersByStatusSubtitle => 'Filter orders by kitchen status';

  @override
  String get tableSelectionTitle => 'Select Table';

  @override
  String get tableSelectionEmpty => 'No tables found';

  @override
  String get tableStatusAvailable => 'Available';

  @override
  String get tableStatusOccupied => 'Occupied';

  @override
  String get tableStatusReserved => 'Reserved';

  @override
  String get tableStatusOutOfOrder => 'Out of order';

  @override
  String get tableActiveSessionTitle => 'Table already has an open order';

  @override
  String tableActiveSessionMessage(
    Object table,
    Object count,
    Object ticketNumber,
    Object total,
  ) {
    return '$table has $count order(s) already placed for this ticket ($ticketNumber), totaling $total. Your new order will be added to the same ticket.';
  }

  @override
  String get tableActiveSessionContinue => 'Add Order';

  @override
  String get categoryAll => 'All';

  @override
  String productSelectionTitle(String table) {
    return 'Table $table';
  }

  @override
  String get productSearchHint => 'Search products';

  @override
  String get productSelectionEmpty => 'No products found';

  @override
  String get productViewCart => 'View Cart';

  @override
  String get modifierSheetTitle => 'Choose Options';

  @override
  String get modifierQuantity => 'Quantity';

  @override
  String get modifierNoteHint => 'Add a note (optional)';

  @override
  String get modifierAddToCart => 'Add to Cart';

  @override
  String get modifierSheetApplyToAll => 'Apply to all';

  @override
  String get modifierSheetCustomizeEach => 'Customize each';

  @override
  String modifierSheetUnitNumber(Object number) {
    return 'Unit $number';
  }

  @override
  String get modifierSheetLineTotal => 'Line Total';

  @override
  String get cartTitle => 'Cart';

  @override
  String get cartEmpty => 'Your cart is empty';

  @override
  String get cartTotal => 'Total';

  @override
  String get cartSubtotal => 'Subtotal';

  @override
  String get cartTax => 'Tax';

  @override
  String get cartSubmitOrder => 'Submit Order';

  @override
  String get cartOrderSubmittedTitle => 'Order Submitted';

  @override
  String cartOrderSubmittedMessage(String number) {
    return 'Order $number sent to the kitchen for review.';
  }

  @override
  String get orderStatusTitle => 'Order Status';

  @override
  String get orderStatusBackToTables => 'Back to Table Selection';

  @override
  String get orderStatusWaitingForAcceptance =>
      'Submitted — waiting for staff to accept';

  @override
  String get statusSubmitted => 'Submitted';

  @override
  String get statusAccepted => 'Accepted';

  @override
  String get statusWaiting => 'Waiting';

  @override
  String get statusCooking => 'Cooking';

  @override
  String get statusFinished => 'Ready';

  @override
  String get statusCustomerReceived => 'Delivered';

  @override
  String get statusCancelled => 'Cancelled';

  @override
  String get statusRejected => 'Rejected';

  @override
  String get orderStatusRejectedHint =>
      'The kitchen could not accept this order. Please try submitting it again.';

  @override
  String get statusUnknown => 'Unknown';

  @override
  String get customerReceivedButton => 'Customer Received';

  @override
  String get customerReceivedConfirmed =>
      'Marked as delivered to the customer.';

  @override
  String get ticketListTitle => 'Order Tickets';

  @override
  String get ticketListEmpty => 'No orders in this status';

  @override
  String get ticketFilterAll => 'All';

  @override
  String ticketOrderNumber(String number) {
    return 'Order $number';
  }

  @override
  String ticketTable(String table) {
    return 'Table $table';
  }

  @override
  String get ticketNoTable => 'Takeaway';

  @override
  String ticketQuantityShort(String qty) {
    return 'x$qty';
  }

  @override
  String get languageEnglish => 'English';

  @override
  String get languageKhmer => 'Khmer';

  @override
  String get accountSettingsTitle => 'Account';

  @override
  String get myAccountNameLabel => 'Name';

  @override
  String get myAccountEmailLabel => 'Email';

  @override
  String get myAccountRoleLabel => 'Role';

  @override
  String get changePasswordSectionTitle => 'Change Password';

  @override
  String get changePasswordCurrentLabel => 'Current Password';

  @override
  String get changePasswordNewLabel => 'New Password';

  @override
  String get changePasswordConfirmLabel => 'Confirm New Password';

  @override
  String get changePasswordMismatch => 'New passwords do not match';

  @override
  String get changePasswordSuccess => 'Password changed successfully';

  @override
  String get changePasswordSubmitButton => 'Update Password';

  @override
  String get deviceGateAwaitingTitle => 'Waiting for assignment';

  @override
  String get deviceGateAwaitingBody =>
      'Waiting for a system administrator to assign this device to a branch.';

  @override
  String deviceGateDeviceId(String id) {
    return 'Device ID: $id';
  }

  @override
  String get deviceGateLoadFailedTitle => 'Could not check this device';

  @override
  String get deviceGateLoadFailedBody => 'Check the connection and try again.';

  @override
  String get deviceGateRefresh => 'Refresh';

  @override
  String get deviceGateLogout => 'Sign out';

  @override
  String get deviceRevokedTitle => 'Device Revoked';

  @override
  String get deviceRevokedBody =>
      'This device was removed, so it can no longer sign in. Ask a system administrator to reinstate it.';

  @override
  String get enrollPromptTitle => 'Enroll this device';

  @override
  String get enrollPromptNotEnrolled =>
      'This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here.';

  @override
  String get enrollPromptSecretInvalid =>
      'This device could not prove its identity: its device secret is missing or no longer valid. Ask a system administrator for a new enrollment code and type it here.';

  @override
  String get enrollCodeLabel => 'Enrollment code';

  @override
  String get enrollSubmit => 'Enroll and sign in';

  @override
  String get enrollCodeInvalid =>
      'That code is not valid (unknown, already used or expired).';

  @override
  String get deviceGateCopyId => 'Copy Device ID';

  @override
  String get deviceGateIdCopied => 'Device ID copied';

  @override
  String get loginEmailOrUsernameLabel => 'Username or Email';

  @override
  String get waiterModuleDisabledTitle => 'Dining & Waiter Module Disabled';

  @override
  String get waiterModuleDisabledBody =>
      'Contact your system vendor to enable the Dining & Waiter module.';

  @override
  String get waiterRefreshStatus => 'Refresh Status';

  @override
  String get productOutOfStockBadge => '86 / Out';

  @override
  String productStockLimitReached(String qty) {
    return 'Only $qty available in stock';
  }

  @override
  String get accountUsernameLabel => 'Username';

  @override
  String get accountChangeUsernameTitle => 'Change Username';

  @override
  String get accountNewUsernameLabel => 'New Username';

  @override
  String get accountUsernameHelper =>
      '3-50 chars: lowercase letters, numbers, . _ -';

  @override
  String get accountUpdateUsernameButton => 'Update Username';

  @override
  String get accountUsernameRequired =>
      'Enter your new username and current password.';

  @override
  String accountUsernameUpdated(String username) {
    return 'Username updated to @$username';
  }

  @override
  String get accountReloginPrompt => 'Please sign in again.';
}
