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
  /// **'Kitchen Display'**
  String get appTitle;

  /// No description provided for @commonRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get commonRequired;

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Kitchen Display'**
  String get loginTitle;

  /// No description provided for @loginSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your staff account to continue.'**
  String get loginSubtitle;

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

  /// No description provided for @loginFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Login failed'**
  String get loginFailedPrefix;

  /// No description provided for @kitchenLogout.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get kitchenLogout;

  /// No description provided for @kitchenPrinterSettings.
  ///
  /// In en, this message translates to:
  /// **'Kitchen printer settings'**
  String get kitchenPrinterSettings;

  /// No description provided for @kitchenPrintTicket.
  ///
  /// In en, this message translates to:
  /// **'Print Ticket'**
  String get kitchenPrintTicket;

  /// No description provided for @kitchenAccountSettings.
  ///
  /// In en, this message translates to:
  /// **'Account settings'**
  String get kitchenAccountSettings;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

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
  /// **'Finished'**
  String get statusFinished;

  /// No description provided for @actionStartCooking.
  ///
  /// In en, this message translates to:
  /// **'Start Cooking'**
  String get actionStartCooking;

  /// No description provided for @actionFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get actionFinish;

  /// No description provided for @ticketNoTickets.
  ///
  /// In en, this message translates to:
  /// **'No tickets'**
  String get ticketNoTickets;

  /// No description provided for @ticketTable.
  ///
  /// In en, this message translates to:
  /// **'Table {table}'**
  String ticketTable(String table);

  /// No description provided for @ticketTakeaway.
  ///
  /// In en, this message translates to:
  /// **'Takeaway'**
  String get ticketTakeaway;

  /// No description provided for @ticketNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get ticketNote;

  /// No description provided for @ticketQuantityShort.
  ///
  /// In en, this message translates to:
  /// **'{qty}x'**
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
