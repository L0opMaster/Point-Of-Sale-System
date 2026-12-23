import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_km.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('km'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiter'**
  String get appTitle;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// No description provided for @commonOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get commonOk;

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// No description provided for @commonBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @commonLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get commonLoading;

  /// No description provided for @commonNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get commonNote;

  /// No description provided for @commonRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get commonRequired;

  /// No description provided for @commonOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get commonOptional;

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiter Login'**
  String get loginTitle;

  /// No description provided for @loginEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get loginEmailLabel;

  /// No description provided for @loginPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get loginPasswordLabel;

  /// No description provided for @loginButton.
  ///
  /// In en, this message translates to:
  /// **'Log In'**
  String get loginButton;

  /// No description provided for @loginFailed.
  ///
  /// In en, this message translates to:
  /// **'Login failed. Please check your credentials.'**
  String get loginFailed;

  /// No description provided for @homeTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiter'**
  String get homeTitle;

  /// No description provided for @homeWelcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome, {name}'**
  String homeWelcome(String name);

  /// No description provided for @homeLogout.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get homeLogout;

  /// No description provided for @homeAccountSettings.
  ///
  /// In en, this message translates to:
  /// **'Account settings'**
  String get homeAccountSettings;

  /// No description provided for @homeCreateNewOrder.
  ///
  /// In en, this message translates to:
  /// **'Create New Order'**
  String get homeCreateNewOrder;

  /// No description provided for @homeCreateNewOrderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pick a table and start an order'**
  String get homeCreateNewOrderSubtitle;

  /// No description provided for @homeTables.
  ///
  /// In en, this message translates to:
  /// **'Tables'**
  String get homeTables;

  /// No description provided for @homeTablesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'View table status'**
  String get homeTablesSubtitle;

  /// No description provided for @homeOrderTickets.
  ///
  /// In en, this message translates to:
  /// **'Order Tickets'**
  String get homeOrderTickets;

  /// No description provided for @homeOrderTicketsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'See all active orders'**
  String get homeOrderTicketsSubtitle;

  /// No description provided for @homeOrdersByStatus.
  ///
  /// In en, this message translates to:
  /// **'Orders by Status'**
  String get homeOrdersByStatus;

  /// No description provided for @homeOrdersByStatusSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Filter orders by kitchen status'**
  String get homeOrdersByStatusSubtitle;

  /// No description provided for @tableSelectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Select Table'**
  String get tableSelectionTitle;

  /// No description provided for @tableSelectionEmpty.
  ///
  /// In en, this message translates to:
  /// **'No tables found'**
  String get tableSelectionEmpty;

  /// No description provided for @tableStatusAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get tableStatusAvailable;

  /// No description provided for @tableStatusOccupied.
  ///
  /// In en, this message translates to:
  /// **'Occupied'**
  String get tableStatusOccupied;

  /// No description provided for @tableStatusReserved.
  ///
  /// In en, this message translates to:
  /// **'Reserved'**
  String get tableStatusReserved;

  /// No description provided for @tableStatusOutOfOrder.
  ///
  /// In en, this message translates to:
  /// **'Out of order'**
  String get tableStatusOutOfOrder;

  /// No description provided for @tableActiveSessionTitle.
  ///
  /// In en, this message translates to:
  /// **'Table already has an open order'**
  String get tableActiveSessionTitle;

  /// No description provided for @tableActiveSessionMessage.
  ///
  /// In en, this message translates to:
  /// **'{table} has {count} order(s) already placed for this ticket ({ticketNumber}), totaling {total}. Your new order will be added to the same ticket.'**
  String tableActiveSessionMessage(
    Object table,
    Object count,
    Object ticketNumber,
    Object total,
  );

  /// No description provided for @tableActiveSessionContinue.
  ///
  /// In en, this message translates to:
  /// **'Add Order'**
  String get tableActiveSessionContinue;

  /// No description provided for @categoryAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get categoryAll;

  /// No description provided for @productSelectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Table {table}'**
  String productSelectionTitle(String table);

  /// No description provided for @productSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search products'**
  String get productSearchHint;

  /// No description provided for @productSelectionEmpty.
  ///
  /// In en, this message translates to:
  /// **'No products found'**
  String get productSelectionEmpty;

  /// No description provided for @productViewCart.
  ///
  /// In en, this message translates to:
  /// **'View Cart'**
  String get productViewCart;

  /// No description provided for @modifierSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose Options'**
  String get modifierSheetTitle;

  /// No description provided for @modifierQuantity.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get modifierQuantity;

  /// No description provided for @modifierNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Add a note (optional)'**
  String get modifierNoteHint;

  /// No description provided for @modifierAddToCart.
  ///
  /// In en, this message translates to:
  /// **'Add to Cart'**
  String get modifierAddToCart;

  /// No description provided for @modifierSheetApplyToAll.
  ///
  /// In en, this message translates to:
  /// **'Apply to all'**
  String get modifierSheetApplyToAll;

  /// No description provided for @modifierSheetCustomizeEach.
  ///
  /// In en, this message translates to:
  /// **'Customize each'**
  String get modifierSheetCustomizeEach;

  /// No description provided for @modifierSheetUnitNumber.
  ///
  /// In en, this message translates to:
  /// **'Unit {number}'**
  String modifierSheetUnitNumber(Object number);

  /// No description provided for @modifierSheetLineTotal.
  ///
  /// In en, this message translates to:
  /// **'Line Total'**
  String get modifierSheetLineTotal;

  /// No description provided for @cartTitle.
  ///
  /// In en, this message translates to:
  /// **'Cart'**
  String get cartTitle;

  /// No description provided for @cartEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your cart is empty'**
  String get cartEmpty;

  /// No description provided for @cartTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get cartTotal;

  /// No description provided for @cartSubtotal.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get cartSubtotal;

  /// No description provided for @cartTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get cartTax;

  /// No description provided for @cartSubmitOrder.
  ///
  /// In en, this message translates to:
  /// **'Submit Order'**
  String get cartSubmitOrder;

  /// No description provided for @cartOrderSubmittedTitle.
  ///
  /// In en, this message translates to:
  /// **'Order Submitted'**
  String get cartOrderSubmittedTitle;

  /// No description provided for @cartOrderSubmittedMessage.
  ///
  /// In en, this message translates to:
  /// **'Order {number} sent to the kitchen for review.'**
  String cartOrderSubmittedMessage(String number);

  /// No description provided for @orderStatusTitle.
  ///
  /// In en, this message translates to:
  /// **'Order Status'**
  String get orderStatusTitle;

  /// No description provided for @orderStatusBackToTables.
  ///
  /// In en, this message translates to:
  /// **'Back to Table Selection'**
  String get orderStatusBackToTables;

  /// No description provided for @orderStatusWaitingForAcceptance.
  ///
  /// In en, this message translates to:
  /// **'Submitted — waiting for staff to accept'**
  String get orderStatusWaitingForAcceptance;

  /// No description provided for @statusSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submitted'**
  String get statusSubmitted;

  /// No description provided for @statusAccepted.
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get statusAccepted;

  /// No description provided for @statusWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get statusWaiting;

  /// No description provided for @statusCooking.
  ///
  /// In en, this message translates to:
  /// **'Cooking'**
  String get statusCooking;

  /// No description provided for @statusFinished.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get statusFinished;

  /// No description provided for @statusCustomerReceived.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get statusCustomerReceived;

  /// No description provided for @statusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get statusCancelled;

  /// No description provided for @statusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get statusRejected;

  /// No description provided for @orderStatusRejectedHint.
  ///
  /// In en, this message translates to:
  /// **'The kitchen could not accept this order. Please try submitting it again.'**
  String get orderStatusRejectedHint;

  /// No description provided for @statusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get statusUnknown;

  /// No description provided for @customerReceivedButton.
  ///
  /// In en, this message translates to:
  /// **'Customer Received'**
  String get customerReceivedButton;

  /// No description provided for @customerReceivedConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Marked as delivered to the customer.'**
  String get customerReceivedConfirmed;

  /// No description provided for @ticketListTitle.
  ///
  /// In en, this message translates to:
  /// **'Order Tickets'**
  String get ticketListTitle;

  /// No description provided for @ticketListEmpty.
  ///
  /// In en, this message translates to:
  /// **'No orders in this status'**
  String get ticketListEmpty;

  /// No description provided for @ticketFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get ticketFilterAll;

  /// No description provided for @ticketOrderNumber.
  ///
  /// In en, this message translates to:
  /// **'Order {number}'**
  String ticketOrderNumber(String number);

  /// No description provided for @ticketTable.
  ///
  /// In en, this message translates to:
  /// **'Table {table}'**
  String ticketTable(String table);

  /// No description provided for @ticketNoTable.
  ///
  /// In en, this message translates to:
  /// **'Takeaway'**
  String get ticketNoTable;

  /// No description provided for @ticketQuantityShort.
  ///
  /// In en, this message translates to:
  /// **'x{qty}'**
  String ticketQuantityShort(String qty);

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageKhmer.
  ///
  /// In en, this message translates to:
  /// **'Khmer'**
  String get languageKhmer;

  /// No description provided for @accountSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountSettingsTitle;

  /// No description provided for @myAccountNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get myAccountNameLabel;

  /// No description provided for @myAccountEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get myAccountEmailLabel;

  /// No description provided for @myAccountRoleLabel.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get myAccountRoleLabel;

  /// No description provided for @changePasswordSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get changePasswordSectionTitle;

  /// No description provided for @changePasswordCurrentLabel.
  ///
  /// In en, this message translates to:
  /// **'Current Password'**
  String get changePasswordCurrentLabel;

  /// No description provided for @changePasswordNewLabel.
  ///
  /// In en, this message translates to:
  /// **'New Password'**
  String get changePasswordNewLabel;

  /// No description provided for @changePasswordConfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm New Password'**
  String get changePasswordConfirmLabel;

  /// No description provided for @changePasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'New passwords do not match'**
  String get changePasswordMismatch;

  /// No description provided for @changePasswordSuccess.
  ///
  /// In en, this message translates to:
  /// **'Password changed successfully'**
  String get changePasswordSuccess;

  /// No description provided for @changePasswordSubmitButton.
  ///
  /// In en, this message translates to:
  /// **'Update Password'**
  String get changePasswordSubmitButton;

  /// No description provided for @deviceGateAwaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting for assignment'**
  String get deviceGateAwaitingTitle;

  /// No description provided for @deviceGateAwaitingBody.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a system administrator to assign this device to a branch.'**
  String get deviceGateAwaitingBody;

  /// No description provided for @deviceGateDeviceId.
  ///
  /// In en, this message translates to:
  /// **'Device ID: {id}'**
  String deviceGateDeviceId(String id);

  /// No description provided for @deviceGateLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not check this device'**
  String get deviceGateLoadFailedTitle;

  /// No description provided for @deviceGateLoadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Check the connection and try again.'**
  String get deviceGateLoadFailedBody;

  /// No description provided for @deviceGateRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get deviceGateRefresh;

  /// No description provided for @deviceGateLogout.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get deviceGateLogout;

  /// No description provided for @deviceRevokedTitle.
  ///
  /// In en, this message translates to:
  /// **'Device Revoked'**
  String get deviceRevokedTitle;

  /// No description provided for @deviceRevokedBody.
  ///
  /// In en, this message translates to:
  /// **'This device was removed, so it can no longer sign in. Ask a system administrator to reinstate it.'**
  String get deviceRevokedBody;

  /// No description provided for @enrollPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Enroll this device'**
  String get enrollPromptTitle;

  /// No description provided for @enrollPromptNotEnrolled.
  ///
  /// In en, this message translates to:
  /// **'This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here.'**
  String get enrollPromptNotEnrolled;

  /// No description provided for @enrollPromptSecretInvalid.
  ///
  /// In en, this message translates to:
  /// **'This device could not prove its identity: its device secret is missing or no longer valid. Ask a system administrator for a new enrollment code and type it here.'**
  String get enrollPromptSecretInvalid;

  /// No description provided for @enrollCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Enrollment code'**
  String get enrollCodeLabel;

  /// No description provided for @enrollSubmit.
  ///
  /// In en, this message translates to:
  /// **'Enroll and sign in'**
  String get enrollSubmit;

  /// No description provided for @enrollCodeInvalid.
  ///
  /// In en, this message translates to:
  /// **'That code is not valid (unknown, already used or expired).'**
  String get enrollCodeInvalid;

  /// No description provided for @deviceGateCopyId.
  ///
  /// In en, this message translates to:
  /// **'Copy Device ID'**
  String get deviceGateCopyId;

  /// No description provided for @deviceGateIdCopied.
  ///
  /// In en, this message translates to:
  /// **'Device ID copied'**
  String get deviceGateIdCopied;

  /// No description provided for @loginEmailOrUsernameLabel.
  ///
  /// In en, this message translates to:
  /// **'Username or Email'**
  String get loginEmailOrUsernameLabel;

  /// No description provided for @waiterModuleDisabledTitle.
  ///
  /// In en, this message translates to:
  /// **'Dining & Waiter Module Disabled'**
  String get waiterModuleDisabledTitle;

  /// No description provided for @waiterModuleDisabledBody.
  ///
  /// In en, this message translates to:
  /// **'Contact your system vendor to enable the Dining & Waiter module.'**
  String get waiterModuleDisabledBody;

  /// No description provided for @waiterRefreshStatus.
  ///
  /// In en, this message translates to:
  /// **'Refresh Status'**
  String get waiterRefreshStatus;

  /// No description provided for @productOutOfStockBadge.
  ///
  /// In en, this message translates to:
  /// **'86 / Out'**
  String get productOutOfStockBadge;

  /// No description provided for @productStockLimitReached.
  ///
  /// In en, this message translates to:
  /// **'Only {qty} available in stock'**
  String productStockLimitReached(String qty);

  /// No description provided for @accountUsernameLabel.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get accountUsernameLabel;

  /// No description provided for @accountChangeUsernameTitle.
  ///
  /// In en, this message translates to:
  /// **'Change Username'**
  String get accountChangeUsernameTitle;

  /// No description provided for @accountNewUsernameLabel.
  ///
  /// In en, this message translates to:
  /// **'New Username'**
  String get accountNewUsernameLabel;

  /// No description provided for @accountUsernameHelper.
  ///
  /// In en, this message translates to:
  /// **'3-50 chars: lowercase letters, numbers, . _ -'**
  String get accountUsernameHelper;

  /// No description provided for @accountUpdateUsernameButton.
  ///
  /// In en, this message translates to:
  /// **'Update Username'**
  String get accountUpdateUsernameButton;

  /// No description provided for @accountUsernameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your new username and current password.'**
  String get accountUsernameRequired;

  /// No description provided for @accountUsernameUpdated.
  ///
  /// In en, this message translates to:
  /// **'Username updated to @{username}'**
  String accountUsernameUpdated(String username);

  /// No description provided for @accountReloginPrompt.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again.'**
  String get accountReloginPrompt;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'km'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'km':
      return AppLocalizationsKm();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
