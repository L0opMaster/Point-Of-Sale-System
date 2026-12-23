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
    Locale('km')
  ];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'KAKNNEA'**
  String get appName;

  /// No description provided for @commonName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get commonName;

  /// No description provided for @commonSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get commonSave;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// No description provided for @commonEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get commonEdit;

  /// No description provided for @commonAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get commonAdd;

  /// No description provided for @commonSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get commonSearch;

  /// No description provided for @commonConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get commonConfirm;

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

  /// No description provided for @commonYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get commonYes;

  /// No description provided for @commonNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get commonNo;

  /// No description provided for @commonBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @commonNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get commonNext;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// No description provided for @commonLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get commonLoading;

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// No description provided for @commonRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get commonRefresh;

  /// No description provided for @commonPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get commonPrint;

  /// No description provided for @commonSavePdf.
  ///
  /// In en, this message translates to:
  /// **'Save PDF'**
  String get commonSavePdf;

  /// No description provided for @commonExportExcel.
  ///
  /// In en, this message translates to:
  /// **'Export Excel'**
  String get commonExportExcel;

  /// No description provided for @commonGeneratingPdf.
  ///
  /// In en, this message translates to:
  /// **'Generating PDF...'**
  String get commonGeneratingPdf;

  /// No description provided for @commonSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get commonSubmit;

  /// No description provided for @commonApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get commonApply;

  /// No description provided for @commonClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get commonClear;

  /// No description provided for @commonReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get commonReset;

  /// No description provided for @commonSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get commonSelect;

  /// No description provided for @commonSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get commonSelectAll;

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

  /// No description provided for @commonNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get commonNone;

  /// No description provided for @commonAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get commonAll;

  /// No description provided for @commonSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get commonSeeAll;

  /// No description provided for @commonHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get commonHide;

  /// No description provided for @commonBackToTop.
  ///
  /// In en, this message translates to:
  /// **'Back to top'**
  String get commonBackToTop;

  /// No description provided for @commonActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get commonActive;

  /// No description provided for @commonInactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get commonInactive;

  /// No description provided for @commonEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get commonEnabled;

  /// No description provided for @commonDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get commonDisabled;

  /// No description provided for @commonError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get commonError;

  /// No description provided for @commonSuccess.
  ///
  /// In en, this message translates to:
  /// **'Success'**
  String get commonSuccess;

  /// No description provided for @commonWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get commonWarning;

  /// No description provided for @commonInfo.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get commonInfo;

  /// No description provided for @errorGeneric.
  ///
  /// In en, this message translates to:
  /// **'An error occurred'**
  String get errorGeneric;

  /// No description provided for @errorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error'**
  String get errorNetwork;

  /// No description provided for @errorUnauthorized.
  ///
  /// In en, this message translates to:
  /// **'You are not authorized'**
  String get errorUnauthorized;

  /// No description provided for @errorNotFound.
  ///
  /// In en, this message translates to:
  /// **'Not found'**
  String get errorNotFound;

  /// No description provided for @errorValidation.
  ///
  /// In en, this message translates to:
  /// **'Please check the highlighted fields'**
  String get errorValidation;

  /// No description provided for @errorSomethingWentWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get errorSomethingWentWrong;

  /// No description provided for @errorTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Please try again'**
  String get errorTryAgain;

  /// No description provided for @navPos.
  ///
  /// In en, this message translates to:
  /// **'POS'**
  String get navPos;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @navInventory.
  ///
  /// In en, this message translates to:
  /// **'Inventory'**
  String get navInventory;

  /// No description provided for @navReports.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get navReports;

  /// No description provided for @navCustomers.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get navCustomers;

  /// No description provided for @navItems.
  ///
  /// In en, this message translates to:
  /// **'Items'**
  String get navItems;

  /// No description provided for @navCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get navCategories;

  /// No description provided for @navTables.
  ///
  /// In en, this message translates to:
  /// **'Tables'**
  String get navTables;

  /// No description provided for @navShifts.
  ///
  /// In en, this message translates to:
  /// **'Shifts'**
  String get navShifts;

  /// No description provided for @navReceipts.
  ///
  /// In en, this message translates to:
  /// **'Receipts'**
  String get navReceipts;

  /// No description provided for @languageLabel.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageLabel;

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

  /// No description provided for @languageSwitchTo.
  ///
  /// In en, this message translates to:
  /// **'Switch to {language}'**
  String languageSwitchTo(String language);

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGeneral;

  /// No description provided for @settingsCompanyProfile.
  ///
  /// In en, this message translates to:
  /// **'Company Profile'**
  String get settingsCompanyProfile;

  /// No description provided for @settingsTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get settingsTax;

  /// No description provided for @settingsPrinters.
  ///
  /// In en, this message translates to:
  /// **'Printers'**
  String get settingsPrinters;

  /// No description provided for @settingsPaymentMethods.
  ///
  /// In en, this message translates to:
  /// **'Payment Methods'**
  String get settingsPaymentMethods;

  /// No description provided for @settingsPosSettings.
  ///
  /// In en, this message translates to:
  /// **'POS Settings'**
  String get settingsPosSettings;

  /// No description provided for @settingsCurrencies.
  ///
  /// In en, this message translates to:
  /// **'Currencies'**
  String get settingsCurrencies;

  /// No description provided for @settingsCurrencySymbol.
  ///
  /// In en, this message translates to:
  /// **'Symbol'**
  String get settingsCurrencySymbol;

  /// No description provided for @settingsExchangeRatePerUsd.
  ///
  /// In en, this message translates to:
  /// **'Exchange rate (per 1 USD)'**
  String get settingsExchangeRatePerUsd;

  /// No description provided for @settingsDisplayExchangeRate.
  ///
  /// In en, this message translates to:
  /// **'Display Exchange Rate (KHR)'**
  String get settingsDisplayExchangeRate;

  /// No description provided for @settingsDisplayExchangeRateHelp.
  ///
  /// In en, this message translates to:
  /// **'Shown as an informational USD amount on KHR receipts and bills. Saved on this device only — does not affect payment totals.'**
  String get settingsDisplayExchangeRateHelp;

  /// No description provided for @settingsDarkMode.
  ///
  /// In en, this message translates to:
  /// **'Dark mode'**
  String get settingsDarkMode;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get settingsLanguage;

  /// No description provided for @settingsMainColor.
  ///
  /// In en, this message translates to:
  /// **'Main Color'**
  String get settingsMainColor;

  /// No description provided for @settingsMainColorGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get settingsMainColorGreen;

  /// No description provided for @settingsMainColorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get settingsMainColorBlue;

  /// No description provided for @settingsMainColorPurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get settingsMainColorPurple;

  /// No description provided for @settingsMainColorOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get settingsMainColorOrange;

  /// No description provided for @settingsMainColorRed.
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get settingsMainColorRed;

  /// No description provided for @settingsMainColorTeal.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get settingsMainColorTeal;

  /// No description provided for @settingsSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get settingsSave;

  /// No description provided for @settingsSaveGeneral.
  ///
  /// In en, this message translates to:
  /// **'Save General'**
  String get settingsSaveGeneral;

  /// No description provided for @settingsSaveCompany.
  ///
  /// In en, this message translates to:
  /// **'Save Company'**
  String get settingsSaveCompany;

  /// No description provided for @settingsSaveTax.
  ///
  /// In en, this message translates to:
  /// **'Save Tax'**
  String get settingsSaveTax;

  /// No description provided for @settingsSavePrinters.
  ///
  /// In en, this message translates to:
  /// **'Save Printers'**
  String get settingsSavePrinters;

  /// No description provided for @settingsPairing.
  ///
  /// In en, this message translates to:
  /// **'Pairing'**
  String get settingsPairing;

  /// No description provided for @settingsPairingServerAddress.
  ///
  /// In en, this message translates to:
  /// **'Server Address (LAN)'**
  String get settingsPairingServerAddress;

  /// No description provided for @settingsPairingServerAddressHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. http://192.168.1.10:8081 — leave blank to auto-detect'**
  String get settingsPairingServerAddressHint;

  /// No description provided for @settingsPairingServerAddressHelp.
  ///
  /// In en, this message translates to:
  /// **'Overrides the auto-detected LAN address used in the Phone Scanner and Customer Display pairing QR codes. Leave blank to auto-detect.'**
  String get settingsPairingServerAddressHelp;

  /// No description provided for @settingsSavePairing.
  ///
  /// In en, this message translates to:
  /// **'Save Pairing'**
  String get settingsSavePairing;

  /// No description provided for @settingsTaxRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Tax rate'**
  String get settingsTaxRateLabel;

  /// No description provided for @itemManagementTaxable.
  ///
  /// In en, this message translates to:
  /// **'Taxable'**
  String get itemManagementTaxable;

  /// No description provided for @itemManagementTaxableHint.
  ///
  /// In en, this message translates to:
  /// **'Charge tax on this item at the rate below. Turn off to keep the rate on file but never tax this item.'**
  String get itemManagementTaxableHint;

  /// No description provided for @settingsGlobalTaxTitle.
  ///
  /// In en, this message translates to:
  /// **'Charge tax'**
  String get settingsGlobalTaxTitle;

  /// No description provided for @settingsItemTaxTitle.
  ///
  /// In en, this message translates to:
  /// **'Item Tax'**
  String get settingsItemTaxTitle;

  /// No description provided for @settingsItemTaxHint.
  ///
  /// In en, this message translates to:
  /// **'Each product is taxed at its own Taxable switch and rate (set on the product). Turning this on turns Global Tax off.'**
  String get settingsItemTaxHint;

  /// No description provided for @settingsGlobalTaxRateTitle.
  ///
  /// In en, this message translates to:
  /// **'Global Tax'**
  String get settingsGlobalTaxRateTitle;

  /// No description provided for @settingsGlobalTaxRateHint.
  ///
  /// In en, this message translates to:
  /// **'Every product is taxed at ONE flat rate below, ignoring each product\'s own Taxable switch and rate. Turning this on turns Item Tax off.'**
  String get settingsGlobalTaxRateHint;

  /// No description provided for @settingsGlobalTaxRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Global tax rate'**
  String get settingsGlobalTaxRateLabel;

  /// No description provided for @settingsTaxModeBothOffHint.
  ///
  /// In en, this message translates to:
  /// **'Both off: no tax is charged anywhere. It only affects new sales — completed sales keep the tax they were made with.'**
  String get settingsTaxModeBothOffHint;

  /// No description provided for @settingsGlobalTaxHint.
  ///
  /// In en, this message translates to:
  /// **'Master switch. When off, no tax is charged anywhere, whatever each item\'s own settings say. It only affects new sales — completed sales keep the tax they were made with.'**
  String get settingsGlobalTaxHint;

  /// No description provided for @settingsDefaultLanguage.
  ///
  /// In en, this message translates to:
  /// **'Default language'**
  String get settingsDefaultLanguage;

  /// No description provided for @settingsReceiptFooter.
  ///
  /// In en, this message translates to:
  /// **'Receipt footer'**
  String get settingsReceiptFooter;

  /// No description provided for @settingsRequireShiftForSales.
  ///
  /// In en, this message translates to:
  /// **'Require shift for sales'**
  String get settingsRequireShiftForSales;

  /// No description provided for @settingsKitchenSendTitle.
  ///
  /// In en, this message translates to:
  /// **'Send order to kitchen'**
  String get settingsKitchenSendTitle;

  /// No description provided for @settingsKitchenSendHint.
  ///
  /// In en, this message translates to:
  /// **'Off: an order can still be accepted/held, but nothing reaches the kitchen display. On: orders are sent as usual. Turning it back on doesn\'t resend what was held back — press Send to Kitchen for that.'**
  String get settingsKitchenSendHint;

  /// No description provided for @settingsShowKhqrOnReceipts.
  ///
  /// In en, this message translates to:
  /// **'Show KHQR on receipts'**
  String get settingsShowKhqrOnReceipts;

  /// No description provided for @printerTransportType.
  ///
  /// In en, this message translates to:
  /// **'Connection type'**
  String get printerTransportType;

  /// No description provided for @printerPdfDriver.
  ///
  /// In en, this message translates to:
  /// **'PDF / Driver printer'**
  String get printerPdfDriver;

  /// No description provided for @printerBluetoothUnsupportedWindows.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth printing is not supported on Windows. Please use Windows printer, Network or USB.'**
  String get printerBluetoothUnsupportedWindows;

  /// No description provided for @printerBluetooth.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth'**
  String get printerBluetooth;

  /// No description provided for @printerUsb.
  ///
  /// In en, this message translates to:
  /// **'USB'**
  String get printerUsb;

  /// No description provided for @printerNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get printerNetwork;

  /// No description provided for @printerPaperSize.
  ///
  /// In en, this message translates to:
  /// **'Paper size'**
  String get printerPaperSize;

  /// No description provided for @printerPaper58mm.
  ///
  /// In en, this message translates to:
  /// **'58mm'**
  String get printerPaper58mm;

  /// No description provided for @printerPaper80mm.
  ///
  /// In en, this message translates to:
  /// **'80mm'**
  String get printerPaper80mm;

  /// No description provided for @printerIpAddress.
  ///
  /// In en, this message translates to:
  /// **'IP address'**
  String get printerIpAddress;

  /// No description provided for @printerPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get printerPort;

  /// No description provided for @printerSelectDevice.
  ///
  /// In en, this message translates to:
  /// **'Select device'**
  String get printerSelectDevice;

  /// No description provided for @printerTestPrint.
  ///
  /// In en, this message translates to:
  /// **'Test print'**
  String get printerTestPrint;

  /// No description provided for @printerConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get printerConnect;

  /// No description provided for @printerDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get printerDisconnect;

  /// No description provided for @printerConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get printerConnected;

  /// No description provided for @printerNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get printerNotConnected;

  /// No description provided for @printerScanDevices.
  ///
  /// In en, this message translates to:
  /// **'Scan devices'**
  String get printerScanDevices;

  /// No description provided for @printerPrintSuccess.
  ///
  /// In en, this message translates to:
  /// **'Print succeeded'**
  String get printerPrintSuccess;

  /// No description provided for @printerPrintFailed.
  ///
  /// In en, this message translates to:
  /// **'Print failed'**
  String get printerPrintFailed;

  /// No description provided for @posTitle.
  ///
  /// In en, this message translates to:
  /// **'POS'**
  String get posTitle;

  /// No description provided for @posSearchProducts.
  ///
  /// In en, this message translates to:
  /// **'Search products'**
  String get posSearchProducts;

  /// No description provided for @posSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or SKU'**
  String get posSearchHint;

  /// No description provided for @posBarcodeHint.
  ///
  /// In en, this message translates to:
  /// **'Scan or enter barcode'**
  String get posBarcodeHint;

  /// No description provided for @posCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get posCategories;

  /// No description provided for @posCart.
  ///
  /// In en, this message translates to:
  /// **'Cart'**
  String get posCart;

  /// No description provided for @posEmptyCart.
  ///
  /// In en, this message translates to:
  /// **'Cart is empty'**
  String get posEmptyCart;

  /// No description provided for @posCheckout.
  ///
  /// In en, this message translates to:
  /// **'Checkout'**
  String get posCheckout;

  /// No description provided for @posHoldTicket.
  ///
  /// In en, this message translates to:
  /// **'Hold ticket'**
  String get posHoldTicket;

  /// No description provided for @posOpenTickets.
  ///
  /// In en, this message translates to:
  /// **'Open tickets'**
  String get posOpenTickets;

  /// No description provided for @posCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get posCustomer;

  /// No description provided for @posTable.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get posTable;

  /// No description provided for @posNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get posNotifications;

  /// No description provided for @posScannerReady.
  ///
  /// In en, this message translates to:
  /// **'Scanner ready — scan a code or type it and press Enter'**
  String get posScannerReady;

  /// No description provided for @posConnectScanner.
  ///
  /// In en, this message translates to:
  /// **'Connect / focus barcode scanner'**
  String get posConnectScanner;

  /// No description provided for @posNotificationsComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Notifications coming soon'**
  String get posNotificationsComingSoon;

  /// No description provided for @orderNotificationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No new orders yet'**
  String get orderNotificationsEmpty;

  /// No description provided for @orderNotificationsTableLabel.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get orderNotificationsTableLabel;

  /// No description provided for @orderNotificationsOrderLabel.
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get orderNotificationsOrderLabel;

  /// No description provided for @orderNotificationsItemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} item(s)'**
  String orderNotificationsItemsCount(Object count);

  /// No description provided for @orderNotificationsSourceCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get orderNotificationsSourceCustomer;

  /// No description provided for @orderNotificationsSourceWaiter.
  ///
  /// In en, this message translates to:
  /// **'Waiter'**
  String get orderNotificationsSourceWaiter;

  /// No description provided for @orderNotificationsSourcePos.
  ///
  /// In en, this message translates to:
  /// **'POS'**
  String get orderNotificationsSourcePos;

  /// No description provided for @orderNotificationsClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get orderNotificationsClose;

  /// No description provided for @orderNotificationsAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get orderNotificationsAccept;

  /// No description provided for @orderNotificationsReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get orderNotificationsReject;

  /// No description provided for @orderNotificationsRejectConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reject this order?'**
  String get orderNotificationsRejectConfirmTitle;

  /// No description provided for @orderNotificationsRejectConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The customer\'s order will be marked as rejected. This cannot be undone.'**
  String get orderNotificationsRejectConfirmBody;

  /// No description provided for @orderNotificationsAccepted.
  ///
  /// In en, this message translates to:
  /// **'Order accepted'**
  String get orderNotificationsAccepted;

  /// No description provided for @orderNotificationsRejected.
  ///
  /// In en, this message translates to:
  /// **'Order rejected'**
  String get orderNotificationsRejected;

  /// No description provided for @orderNotificationsActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update this order. Please try again.'**
  String get orderNotificationsActionFailed;

  /// No description provided for @cartSubtotal.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get cartSubtotal;

  /// No description provided for @cartDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get cartDiscount;

  /// No description provided for @cartTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get cartTax;

  /// No description provided for @cartTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get cartTotal;

  /// No description provided for @cartQty.
  ///
  /// In en, this message translates to:
  /// **'Qty'**
  String get cartQty;

  /// No description provided for @cartPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get cartPrice;

  /// No description provided for @cartRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get cartRemove;

  /// No description provided for @cartClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get cartClear;

  /// No description provided for @cartAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add note'**
  String get cartAddNote;

  /// No description provided for @cartSelectCustomer.
  ///
  /// In en, this message translates to:
  /// **'Select customer'**
  String get cartSelectCustomer;

  /// No description provided for @combinedBillCustomerScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Who is paying?'**
  String get combinedBillCustomerScreenTitle;

  /// No description provided for @combinedBillCustomerScreenSubtitle.
  ///
  /// In en, this message translates to:
  /// **'These tables don\'t already share one customer — pick who this combined bill is charged to, or continue as walk-in.'**
  String get combinedBillCustomerScreenSubtitle;

  /// No description provided for @cartSelectTable.
  ///
  /// In en, this message translates to:
  /// **'Select table'**
  String get cartSelectTable;

  /// No description provided for @cartPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get cartPayment;

  /// No description provided for @cartCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get cartCash;

  /// No description provided for @cartCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get cartCard;

  /// No description provided for @cartKhqr.
  ///
  /// In en, this message translates to:
  /// **'KHQR'**
  String get cartKhqr;

  /// No description provided for @cartAmountPaid.
  ///
  /// In en, this message translates to:
  /// **'Amount paid'**
  String get cartAmountPaid;

  /// No description provided for @cartChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get cartChange;

  /// No description provided for @cartCompleteSale.
  ///
  /// In en, this message translates to:
  /// **'Complete sale'**
  String get cartCompleteSale;

  /// No description provided for @receiptTitle.
  ///
  /// In en, this message translates to:
  /// **'Receipt'**
  String get receiptTitle;

  /// No description provided for @receiptSaleReceipt.
  ///
  /// In en, this message translates to:
  /// **'Sale Receipt'**
  String get receiptSaleReceipt;

  /// No description provided for @receiptInvoiceNumber.
  ///
  /// In en, this message translates to:
  /// **'Invoice No.'**
  String get receiptInvoiceNumber;

  /// No description provided for @receiptDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get receiptDate;

  /// No description provided for @receiptTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get receiptTime;

  /// No description provided for @receiptCashier.
  ///
  /// In en, this message translates to:
  /// **'Cashier'**
  String get receiptCashier;

  /// No description provided for @receiptCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get receiptCustomer;

  /// No description provided for @receiptTable.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get receiptTable;

  /// No description provided for @receiptItem.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get receiptItem;

  /// No description provided for @receiptQty.
  ///
  /// In en, this message translates to:
  /// **'Qty'**
  String get receiptQty;

  /// No description provided for @receiptPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get receiptPrice;

  /// No description provided for @receiptAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get receiptAmount;

  /// No description provided for @receiptSubtotal.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get receiptSubtotal;

  /// No description provided for @receiptDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get receiptDiscount;

  /// No description provided for @receiptDelivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get receiptDelivery;

  /// No description provided for @receiptOtherCharge.
  ///
  /// In en, this message translates to:
  /// **'Other Charge'**
  String get receiptOtherCharge;

  /// No description provided for @receiptTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get receiptTax;

  /// No description provided for @receiptTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get receiptTotal;

  /// Label for the USD equivalent of a KHR sale, printed directly under the Paid row on a receipt.
  ///
  /// In en, this message translates to:
  /// **'Total \$'**
  String get receiptTotalUsd;

  /// No description provided for @receiptPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get receiptPaid;

  /// No description provided for @receiptChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get receiptChange;

  /// No description provided for @receiptPaymentMethod.
  ///
  /// In en, this message translates to:
  /// **'Payment Method'**
  String get receiptPaymentMethod;

  /// No description provided for @receiptThankYou.
  ///
  /// In en, this message translates to:
  /// **'Thank you for your purchase!'**
  String get receiptThankYou;

  /// No description provided for @receiptPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get receiptPrint;

  /// No description provided for @receiptReprint.
  ///
  /// In en, this message translates to:
  /// **'Reprint'**
  String get receiptReprint;

  /// No description provided for @receiptExchangeRate.
  ///
  /// In en, this message translates to:
  /// **'Exchange rate'**
  String get receiptExchangeRate;

  /// No description provided for @receiptTicketNumber.
  ///
  /// In en, this message translates to:
  /// **'Ticket'**
  String get receiptTicketNumber;

  /// No description provided for @receiptBillHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'*** PRE-PAYMENT BILL ***'**
  String get receiptBillHeaderTitle;

  /// No description provided for @receiptPaymentStatus.
  ///
  /// In en, this message translates to:
  /// **'Payment Status'**
  String get receiptPaymentStatus;

  /// No description provided for @receiptUnpaid.
  ///
  /// In en, this message translates to:
  /// **'UNPAID'**
  String get receiptUnpaid;

  /// No description provided for @receiptBillDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'This is a bill for payment. It is NOT a payment receipt.'**
  String get receiptBillDisclaimer;

  /// No description provided for @receiptBillCashierNotice.
  ///
  /// In en, this message translates to:
  /// **'Please present this bill at the cashier.'**
  String get receiptBillCashierNotice;

  /// No description provided for @receiptDineIn.
  ///
  /// In en, this message translates to:
  /// **'Dine In'**
  String get receiptDineIn;

  /// No description provided for @receiptTakeaway.
  ///
  /// In en, this message translates to:
  /// **'Takeaway'**
  String get receiptTakeaway;

  /// No description provided for @receiptOrderType.
  ///
  /// In en, this message translates to:
  /// **'Order Type'**
  String get receiptOrderType;

  /// No description provided for @receiptOrderRound.
  ///
  /// In en, this message translates to:
  /// **'Order {roundNumber}'**
  String receiptOrderRound(Object roundNumber);

  /// No description provided for @navReservations.
  ///
  /// In en, this message translates to:
  /// **'Reservations'**
  String get navReservations;

  /// No description provided for @reservationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reservations'**
  String get reservationsTitle;

  /// No description provided for @reservationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No reservations found'**
  String get reservationsEmpty;

  /// No description provided for @reservationNew.
  ///
  /// In en, this message translates to:
  /// **'New Reservation'**
  String get reservationNew;

  /// No description provided for @reservationCreate.
  ///
  /// In en, this message translates to:
  /// **'Create Reservation'**
  String get reservationCreate;

  /// No description provided for @reservationCustomerName.
  ///
  /// In en, this message translates to:
  /// **'Customer Name'**
  String get reservationCustomerName;

  /// No description provided for @reservationPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone Number'**
  String get reservationPhone;

  /// No description provided for @reservationDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get reservationDate;

  /// No description provided for @reservationTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get reservationTime;

  /// No description provided for @reservationGuests.
  ///
  /// In en, this message translates to:
  /// **'Guests'**
  String get reservationGuests;

  /// No description provided for @reservationGuestsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} guests'**
  String reservationGuestsCount(Object count);

  /// No description provided for @reservationTable.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get reservationTable;

  /// No description provided for @reservationNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get reservationNotes;

  /// No description provided for @reservationCreatedBy.
  ///
  /// In en, this message translates to:
  /// **'Created By'**
  String get reservationCreatedBy;

  /// No description provided for @reservationCreatedAt.
  ///
  /// In en, this message translates to:
  /// **'Created At'**
  String get reservationCreatedAt;

  /// No description provided for @reservationDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Reservation Details'**
  String get reservationDetailTitle;

  /// No description provided for @reservationNotFound.
  ///
  /// In en, this message translates to:
  /// **'Reservation not found'**
  String get reservationNotFound;

  /// No description provided for @reservationFormIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Please fill in date, time, and table'**
  String get reservationFormIncomplete;

  /// No description provided for @reservationStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get reservationStatusPending;

  /// No description provided for @reservationStatusConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get reservationStatusConfirmed;

  /// No description provided for @reservationStatusArrived.
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get reservationStatusArrived;

  /// No description provided for @reservationStatusSeated.
  ///
  /// In en, this message translates to:
  /// **'Seated'**
  String get reservationStatusSeated;

  /// No description provided for @reservationStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get reservationStatusCompleted;

  /// No description provided for @reservationStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get reservationStatusCancelled;

  /// No description provided for @reservationStatusNoShow.
  ///
  /// In en, this message translates to:
  /// **'No-show'**
  String get reservationStatusNoShow;

  /// No description provided for @reservationStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get reservationStatusExpired;

  /// No description provided for @reservationMarkArrived.
  ///
  /// In en, this message translates to:
  /// **'Mark Arrived'**
  String get reservationMarkArrived;

  /// No description provided for @reservationSeatCustomer.
  ///
  /// In en, this message translates to:
  /// **'Seat Customer'**
  String get reservationSeatCustomer;

  /// No description provided for @reservationComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get reservationComplete;

  /// No description provided for @reservationCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel Reservation'**
  String get reservationCancel;

  /// No description provided for @reservationCancelConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel reservation?'**
  String get reservationCancelConfirmTitle;

  /// No description provided for @reservationCancelConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to cancel the reservation for {table} at {time}?'**
  String reservationCancelConfirmMessage(Object table, Object time);

  /// No description provided for @reservationKeepReservation.
  ///
  /// In en, this message translates to:
  /// **'Keep Reservation'**
  String get reservationKeepReservation;

  /// No description provided for @reservationMarkNoShow.
  ///
  /// In en, this message translates to:
  /// **'Mark No-show'**
  String get reservationMarkNoShow;

  /// No description provided for @reservationBadgeLabel.
  ///
  /// In en, this message translates to:
  /// **'Reserved {time}'**
  String reservationBadgeLabel(Object time);

  /// No description provided for @reservationGracePeriodExpired.
  ///
  /// In en, this message translates to:
  /// **'Grace period has expired. The table may be released.'**
  String get reservationGracePeriodExpired;

  /// No description provided for @reservationArriveBefore.
  ///
  /// In en, this message translates to:
  /// **'Please arrive before {time} to keep this reservation.'**
  String reservationArriveBefore(Object time);

  /// No description provided for @reservationFilterToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get reservationFilterToday;

  /// No description provided for @reservationFilterUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get reservationFilterUpcoming;

  /// No description provided for @reservationFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get reservationFilterAll;

  /// No description provided for @reservationSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or phone'**
  String get reservationSearchHint;

  /// No description provided for @dialogConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get dialogConfirmTitle;

  /// No description provided for @dialogConfirmDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm Delete'**
  String get dialogConfirmDeleteTitle;

  /// No description provided for @dialogConfirmDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this item? This action cannot be undone.'**
  String get dialogConfirmDeleteMessage;

  /// No description provided for @dialogUnsavedChangesTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes'**
  String get dialogUnsavedChangesTitle;

  /// No description provided for @dialogUnsavedChangesMessage.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved changes. Discard them?'**
  String get dialogUnsavedChangesMessage;

  /// No description provided for @formName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get formName;

  /// No description provided for @formNameEn.
  ///
  /// In en, this message translates to:
  /// **'Name (English)'**
  String get formNameEn;

  /// No description provided for @formNameKm.
  ///
  /// In en, this message translates to:
  /// **'Name (Khmer)'**
  String get formNameKm;

  /// No description provided for @formPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get formPrice;

  /// No description provided for @formCost.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get formCost;

  /// No description provided for @formSku.
  ///
  /// In en, this message translates to:
  /// **'SKU'**
  String get formSku;

  /// No description provided for @formBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcode'**
  String get formBarcode;

  /// No description provided for @formCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get formCategory;

  /// No description provided for @formPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get formPhone;

  /// No description provided for @formEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get formEmail;

  /// No description provided for @formAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get formAddress;

  /// No description provided for @formWebsite.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get formWebsite;

  /// No description provided for @formMenuUrl.
  ///
  /// In en, this message translates to:
  /// **'Menu URL'**
  String get formMenuUrl;

  /// No description provided for @formMenuUrlHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. https://menu.example.com — used to build each table\'s QR code'**
  String get formMenuUrlHint;

  /// No description provided for @formPleaseEnterValue.
  ///
  /// In en, this message translates to:
  /// **'Please enter a value'**
  String get formPleaseEnterValue;

  /// No description provided for @formInvalidValue.
  ///
  /// In en, this message translates to:
  /// **'Invalid value'**
  String get formInvalidValue;

  /// No description provided for @reportsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get reportsTitle;

  /// No description provided for @reportsSalesSummary.
  ///
  /// In en, this message translates to:
  /// **'Sales Summary'**
  String get reportsSalesSummary;

  /// No description provided for @reportsSalesByItem.
  ///
  /// In en, this message translates to:
  /// **'Sales by Item'**
  String get reportsSalesByItem;

  /// No description provided for @reportsSalesByCategory.
  ///
  /// In en, this message translates to:
  /// **'Sales by Category'**
  String get reportsSalesByCategory;

  /// No description provided for @reportsSalesByEmployee.
  ///
  /// In en, this message translates to:
  /// **'Sales by Employee'**
  String get reportsSalesByEmployee;

  /// No description provided for @reportsSalesByPaymentType.
  ///
  /// In en, this message translates to:
  /// **'Sales by Payment Type'**
  String get reportsSalesByPaymentType;

  /// No description provided for @reportsDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get reportsDiscounts;

  /// No description provided for @reportsTaxes.
  ///
  /// In en, this message translates to:
  /// **'Taxes'**
  String get reportsTaxes;

  /// No description provided for @reportsDateRange.
  ///
  /// In en, this message translates to:
  /// **'Date range'**
  String get reportsDateRange;

  /// No description provided for @reportsExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get reportsExport;

  /// No description provided for @authLogin.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get authLogin;

  /// No description provided for @authUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get authUsername;

  /// No description provided for @authPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authPassword;

  /// No description provided for @authLoginFailed.
  ///
  /// In en, this message translates to:
  /// **'Login failed'**
  String get authLoginFailed;

  /// No description provided for @authLogout.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get authLogout;

  /// No description provided for @loginScreenBadge.
  ///
  /// In en, this message translates to:
  /// **'Smart Restaurant POS'**
  String get loginScreenBadge;

  /// No description provided for @loginScreenHeadline.
  ///
  /// In en, this message translates to:
  /// **'Modern POS\nFor Fast Business'**
  String get loginScreenHeadline;

  /// No description provided for @loginScreenDescription.
  ///
  /// In en, this message translates to:
  /// **'Manage restaurant orders, inventory, kitchen workflow,\ncustomer management, payments, and business reports\nfrom one complete POS platform.'**
  String get loginScreenDescription;

  /// No description provided for @loginScreenFeatureRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Restaurant'**
  String get loginScreenFeatureRestaurant;

  /// No description provided for @loginScreenFeatureMultiBranch.
  ///
  /// In en, this message translates to:
  /// **'Multi Branch'**
  String get loginScreenFeatureMultiBranch;

  /// No description provided for @loginScreenCopyright.
  ///
  /// In en, this message translates to:
  /// **'© 2026 KAKNNEA Technologies'**
  String get loginScreenCopyright;

  /// No description provided for @loginScreenWelcomeBack.
  ///
  /// In en, this message translates to:
  /// **'Welcome Back'**
  String get loginScreenWelcomeBack;

  /// No description provided for @loginScreenSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Login to access your dashboard and manage\nyour restaurant or retail business operations.'**
  String get loginScreenSubtitle;

  /// No description provided for @loginScreenEnterUsernameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter username'**
  String get loginScreenEnterUsernameHint;

  /// No description provided for @loginScreenEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter your email'**
  String get loginScreenEmailRequired;

  /// No description provided for @loginScreenEnterPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Enter password'**
  String get loginScreenEnterPasswordHint;

  /// No description provided for @loginScreenPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter your password'**
  String get loginScreenPasswordRequired;

  /// No description provided for @loginScreenPasswordMinLength.
  ///
  /// In en, this message translates to:
  /// **'Min 6 characters'**
  String get loginScreenPasswordMinLength;

  /// No description provided for @loginScreenRememberMe.
  ///
  /// In en, this message translates to:
  /// **'Remember me'**
  String get loginScreenRememberMe;

  /// No description provided for @loginScreenForgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot Password?'**
  String get loginScreenForgotPassword;

  /// No description provided for @loginScreenNoAccount.
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account?'**
  String get loginScreenNoAccount;

  /// No description provided for @loginScreenRegisterLink.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get loginScreenRegisterLink;

  /// No description provided for @createEmployeeSelectExistingAccountError.
  ///
  /// In en, this message translates to:
  /// **'Select an existing user account to link'**
  String get createEmployeeSelectExistingAccountError;

  /// No description provided for @createEmployeeAccountFieldsRequiredError.
  ///
  /// In en, this message translates to:
  /// **'Email, password, and role are required to create a user account'**
  String get createEmployeeAccountFieldsRequiredError;

  /// No description provided for @createEmployeeUpdatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Employee updated'**
  String get createEmployeeUpdatedMessage;

  /// No description provided for @createEmployeeCreatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Employee created'**
  String get createEmployeeCreatedMessage;

  /// No description provided for @createEmployeeSaveFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to save'**
  String get createEmployeeSaveFailedPrefix;

  /// No description provided for @createEmployeeHasUserAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Has User Account'**
  String get createEmployeeHasUserAccountTitle;

  /// No description provided for @createEmployeeHasUserAccountSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Allow this employee to log into the POS with a role'**
  String get createEmployeeHasUserAccountSubtitle;

  /// No description provided for @createEmployeeLinkedAccountPrefix.
  ///
  /// In en, this message translates to:
  /// **'Linked to user account:'**
  String get createEmployeeLinkedAccountPrefix;

  /// No description provided for @createEmployeeLinkedAccountManageHint.
  ///
  /// In en, this message translates to:
  /// **'Manage its role or password from User Accounts.'**
  String get createEmployeeLinkedAccountManageHint;

  /// No description provided for @createEmployeeCreateNewOption.
  ///
  /// In en, this message translates to:
  /// **'Create New'**
  String get createEmployeeCreateNewOption;

  /// No description provided for @createEmployeeLinkExistingOption.
  ///
  /// In en, this message translates to:
  /// **'Link Existing'**
  String get createEmployeeLinkExistingOption;

  /// No description provided for @createEmployeeLoginEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Login Email *'**
  String get createEmployeeLoginEmailLabel;

  /// No description provided for @createEmployeeAccountPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password *'**
  String get createEmployeeAccountPasswordLabel;

  /// No description provided for @createEmployeeSelectRoleHint.
  ///
  /// In en, this message translates to:
  /// **'Select role'**
  String get createEmployeeSelectRoleHint;

  /// No description provided for @createEmployeeRoleLabel.
  ///
  /// In en, this message translates to:
  /// **'Role *'**
  String get createEmployeeRoleLabel;

  /// No description provided for @createEmployeeExistingUserAccountLabel.
  ///
  /// In en, this message translates to:
  /// **'Existing User Account *'**
  String get createEmployeeExistingUserAccountLabel;

  /// No description provided for @createEmployeeSelectUserHint.
  ///
  /// In en, this message translates to:
  /// **'Select user'**
  String get createEmployeeSelectUserHint;

  /// No description provided for @createEmployeeNoUnlinkedAccountsMessage.
  ///
  /// In en, this message translates to:
  /// **'No unlinked user accounts available. Create one instead.'**
  String get createEmployeeNoUnlinkedAccountsMessage;

  /// No description provided for @createEmployeeEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Employee'**
  String get createEmployeeEditTitle;

  /// No description provided for @createEmployeeNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Employee'**
  String get createEmployeeNewTitle;

  /// No description provided for @createEmployeeFullNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Full Name *'**
  String get createEmployeeFullNameLabel;

  /// No description provided for @createEmployeeCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Employee Code'**
  String get createEmployeeCodeLabel;

  /// No description provided for @createEmployeeCodeHint.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to auto-generate'**
  String get createEmployeeCodeHint;

  /// No description provided for @createEmployeePositionLabel.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get createEmployeePositionLabel;

  /// No description provided for @createEmployeePositionHint.
  ///
  /// In en, this message translates to:
  /// **'Cashier, Chef, Manager...'**
  String get createEmployeePositionHint;

  /// No description provided for @createEmployeeDepartmentLabel.
  ///
  /// In en, this message translates to:
  /// **'Department'**
  String get createEmployeeDepartmentLabel;

  /// No description provided for @createEmployeeHireDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Hire Date'**
  String get createEmployeeHireDateLabel;

  /// No description provided for @createEmployeeNotSetLabel.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get createEmployeeNotSetLabel;

  /// No description provided for @createEmployeeBaseSalaryLabel.
  ///
  /// In en, this message translates to:
  /// **'Base Salary *'**
  String get createEmployeeBaseSalaryLabel;

  /// No description provided for @createEmployeeInvalidAmountError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid amount'**
  String get createEmployeeInvalidAmountError;

  /// No description provided for @createEmployeeNegativeAmountError.
  ///
  /// In en, this message translates to:
  /// **'Cannot be negative'**
  String get createEmployeeNegativeAmountError;

  /// No description provided for @createEmployeePayTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Pay Type'**
  String get createEmployeePayTypeLabel;

  /// No description provided for @createEmployeeStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get createEmployeeStatusLabel;

  /// No description provided for @createEmployeeNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get createEmployeeNotesLabel;

  /// No description provided for @createEmployeeSavingLabel.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get createEmployeeSavingLabel;

  /// No description provided for @createEmployeeSaveChangesLabel.
  ///
  /// In en, this message translates to:
  /// **'Save Changes'**
  String get createEmployeeSaveChangesLabel;

  /// No description provided for @createEmployeeCreateButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Create Employee'**
  String get createEmployeeCreateButtonLabel;

  /// No description provided for @createModifierMinOneOptionError.
  ///
  /// In en, this message translates to:
  /// **'A modifier must have at least one option.'**
  String get createModifierMinOneOptionError;

  /// No description provided for @createModifierDiscardChangesMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to leave this page and discard changes?'**
  String get createModifierDiscardChangesMessage;

  /// No description provided for @createModifierContinueEditingButton.
  ///
  /// In en, this message translates to:
  /// **'CONTINUE EDITING'**
  String get createModifierContinueEditingButton;

  /// No description provided for @createModifierDiscardChangesButton.
  ///
  /// In en, this message translates to:
  /// **'DISCARD CHANGES'**
  String get createModifierDiscardChangesButton;

  /// No description provided for @createModifierEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Modifier'**
  String get createModifierEditTitle;

  /// No description provided for @createModifierCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Create Modifier'**
  String get createModifierCreateTitle;

  /// No description provided for @createModifierAddOptionButton.
  ///
  /// In en, this message translates to:
  /// **'ADD OPTION'**
  String get createModifierAddOptionButton;

  /// No description provided for @createModifierRequiredSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Customer must select an option.'**
  String get createModifierRequiredSubtitle;

  /// No description provided for @createModifierMultiSelectTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow multiple selections'**
  String get createModifierMultiSelectTitle;

  /// No description provided for @createModifierMultiSelectSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Customer can select more than one option.'**
  String get createModifierMultiSelectSubtitle;

  /// No description provided for @createModifierNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Modifier name'**
  String get createModifierNameLabel;

  /// No description provided for @createModifierNameRequiredError.
  ///
  /// In en, this message translates to:
  /// **'Modifier name cannot be blank'**
  String get createModifierNameRequiredError;

  /// No description provided for @createModifierDeleteOptionTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete option'**
  String get createModifierDeleteOptionTooltip;

  /// No description provided for @createModifierOptionNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Option name'**
  String get createModifierOptionNameLabel;

  /// No description provided for @createModifierOptionNameRequiredError.
  ///
  /// In en, this message translates to:
  /// **'Option name is required'**
  String get createModifierOptionNameRequiredError;

  /// No description provided for @createModifierPriceRequiredError.
  ///
  /// In en, this message translates to:
  /// **'Price is required'**
  String get createModifierPriceRequiredError;

  /// No description provided for @createModifierInvalidPriceError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid price'**
  String get createModifierInvalidPriceError;

  /// No description provided for @createModifierNegativePriceError.
  ///
  /// In en, this message translates to:
  /// **'Price cannot be negative'**
  String get createModifierNegativePriceError;

  /// No description provided for @createModifierDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete modifier'**
  String get createModifierDeleteTitle;

  /// No description provided for @createModifierDeleteConfirmPrefix.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete'**
  String get createModifierDeleteConfirmPrefix;

  /// No description provided for @createModifierUpdatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Modifier updated successfully.'**
  String get createModifierUpdatedMessage;

  /// No description provided for @createModifierCreatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Modifier created successfully.'**
  String get createModifierCreatedMessage;

  /// No description provided for @createModifierSaveFailedFallback.
  ///
  /// In en, this message translates to:
  /// **'Failed to save modifier.'**
  String get createModifierSaveFailedFallback;

  /// No description provided for @createModifierDeletedMessage.
  ///
  /// In en, this message translates to:
  /// **'Modifier deleted successfully.'**
  String get createModifierDeletedMessage;

  /// No description provided for @createModifierDeleteFailedFallback.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete modifier.'**
  String get createModifierDeleteFailedFallback;

  /// No description provided for @createTableUpdatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Table updated'**
  String get createTableUpdatedMessage;

  /// No description provided for @createTableCreatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Table created'**
  String get createTableCreatedMessage;

  /// No description provided for @createTableSaveFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to save'**
  String get createTableSaveFailedPrefix;

  /// No description provided for @createTableEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Table'**
  String get createTableEditTitle;

  /// No description provided for @createTableNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Table'**
  String get createTableNewTitle;

  /// No description provided for @createTableNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Table Number *'**
  String get createTableNumberLabel;

  /// No description provided for @createTableNumberHint.
  ///
  /// In en, this message translates to:
  /// **'A1, B2, T-01...'**
  String get createTableNumberHint;

  /// No description provided for @createTableNumberLockedHint.
  ///
  /// In en, this message translates to:
  /// **'Table number cannot be changed'**
  String get createTableNumberLockedHint;

  /// No description provided for @createTableDisplayNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Display Name'**
  String get createTableDisplayNameLabel;

  /// No description provided for @createTableDisplayNameHint.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to use the table number'**
  String get createTableDisplayNameHint;

  /// No description provided for @createTableCapacityLabel.
  ///
  /// In en, this message translates to:
  /// **'Capacity (seats) *'**
  String get createTableCapacityLabel;

  /// No description provided for @createTableInvalidNumberError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid number'**
  String get createTableInvalidNumberError;

  /// No description provided for @createTableMinCapacityError.
  ///
  /// In en, this message translates to:
  /// **'Must be at least 1'**
  String get createTableMinCapacityError;

  /// No description provided for @createTableSectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Section'**
  String get createTableSectionLabel;

  /// No description provided for @createTableSectionHint.
  ///
  /// In en, this message translates to:
  /// **'Main Hall, Patio, VIP...'**
  String get createTableSectionHint;

  /// No description provided for @createTableStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get createTableStatusLabel;

  /// No description provided for @createTableActiveSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Table is available for use in the POS'**
  String get createTableActiveSubtitle;

  /// No description provided for @createTableNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get createTableNotesLabel;

  /// No description provided for @createTableSavingLabel.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get createTableSavingLabel;

  /// No description provided for @createTableSaveChangesLabel.
  ///
  /// In en, this message translates to:
  /// **'Save Changes'**
  String get createTableSaveChangesLabel;

  /// No description provided for @createTableCreateButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Create Table'**
  String get createTableCreateButtonLabel;

  /// No description provided for @categoryManagementUpdateFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to update'**
  String get categoryManagementUpdateFailedPrefix;

  /// No description provided for @categoryManagementEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No categories yet'**
  String get categoryManagementEmptyTitle;

  /// No description provided for @categoryManagementEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Tap + to add a category'**
  String get categoryManagementEmptyHint;

  /// No description provided for @categoryManagementAddButton.
  ///
  /// In en, this message translates to:
  /// **'Add Category'**
  String get categoryManagementAddButton;

  /// No description provided for @categoryManagementEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Category'**
  String get categoryManagementEditTitle;

  /// No description provided for @categoryManagementNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Category'**
  String get categoryManagementNewTitle;

  /// No description provided for @categoryManagementColorLabel.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get categoryManagementColorLabel;

  /// No description provided for @categoryManagementActiveSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show in POS category filter'**
  String get categoryManagementActiveSubtitle;

  /// No description provided for @categoryManagementPreviewNamePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Category Name'**
  String get categoryManagementPreviewNamePlaceholder;

  /// No description provided for @categoryManagementUpdatedSuffix.
  ///
  /// In en, this message translates to:
  /// **'updated'**
  String get categoryManagementUpdatedSuffix;

  /// No description provided for @categoryManagementCreatedSuffix.
  ///
  /// In en, this message translates to:
  /// **'created'**
  String get categoryManagementCreatedSuffix;

  /// No description provided for @categoryManagementSaveFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to save'**
  String get categoryManagementSaveFailedPrefix;

  /// No description provided for @unitManagementUpdateFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to update'**
  String get unitManagementUpdateFailedPrefix;

  /// No description provided for @unitManagementSaveFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to save'**
  String get unitManagementSaveFailedPrefix;

  /// No description provided for @unitManagementEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No units yet'**
  String get unitManagementEmptyTitle;

  /// No description provided for @unitManagementEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Tap + to add a unit'**
  String get unitManagementEmptyHint;

  /// No description provided for @unitManagementAddButton.
  ///
  /// In en, this message translates to:
  /// **'Add Unit'**
  String get unitManagementAddButton;

  /// No description provided for @unitManagementEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Unit'**
  String get unitManagementEditTitle;

  /// No description provided for @unitManagementNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Unit'**
  String get unitManagementNewTitle;

  /// No description provided for @unitManagementUpdatedSuffix.
  ///
  /// In en, this message translates to:
  /// **'updated'**
  String get unitManagementUpdatedSuffix;

  /// No description provided for @unitManagementCreatedSuffix.
  ///
  /// In en, this message translates to:
  /// **'created'**
  String get unitManagementCreatedSuffix;

  /// No description provided for @unitManagementCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get unitManagementCodeLabel;

  /// No description provided for @unitManagementSymbolLabel.
  ///
  /// In en, this message translates to:
  /// **'Symbol'**
  String get unitManagementSymbolLabel;

  /// No description provided for @unitManagementGroupLabel.
  ///
  /// In en, this message translates to:
  /// **'Unit group'**
  String get unitManagementGroupLabel;

  /// No description provided for @unitManagementGroupHelper.
  ///
  /// In en, this message translates to:
  /// **'Units that convert to each other share the same group, e.g. \"weight\"'**
  String get unitManagementGroupHelper;

  /// No description provided for @unitManagementBaseUnitGroupLabel.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get unitManagementBaseUnitGroupLabel;

  /// No description provided for @unitManagementBaseUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Base unit'**
  String get unitManagementBaseUnitLabel;

  /// No description provided for @unitManagementBaseUnitSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The reference unit other units in this group convert against'**
  String get unitManagementBaseUnitSubtitle;

  /// No description provided for @unitManagementBaseUnitPickerLabel.
  ///
  /// In en, this message translates to:
  /// **'Convert to'**
  String get unitManagementBaseUnitPickerLabel;

  /// No description provided for @unitManagementNoCandidatesHelper.
  ///
  /// In en, this message translates to:
  /// **'No other units in this group yet — add the base unit first'**
  String get unitManagementNoCandidatesHelper;

  /// No description provided for @unitManagementConversionFactorLabel.
  ///
  /// In en, this message translates to:
  /// **'Conversion factor'**
  String get unitManagementConversionFactorLabel;

  /// No description provided for @unitManagementConversionFactorHelper.
  ///
  /// In en, this message translates to:
  /// **'How many {symbol} equal 1 of the base unit'**
  String unitManagementConversionFactorHelper(Object symbol);

  /// No description provided for @unitManagementPickBaseUnitError.
  ///
  /// In en, this message translates to:
  /// **'Choose which unit this converts to'**
  String get unitManagementPickBaseUnitError;

  /// No description provided for @customerManagementDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete customers'**
  String get customerManagementDeleteTitle;

  /// No description provided for @customerManagementDeleteConfirmPrefix.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete'**
  String get customerManagementDeleteConfirmPrefix;

  /// No description provided for @customerManagementDeleteConfirmSuffix.
  ///
  /// In en, this message translates to:
  /// **'selected customer(s)?'**
  String get customerManagementDeleteConfirmSuffix;

  /// No description provided for @customerManagementDeletedSuffix.
  ///
  /// In en, this message translates to:
  /// **'customer(s) deleted successfully.'**
  String get customerManagementDeletedSuffix;

  /// No description provided for @customerManagementDeleteFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete customers'**
  String get customerManagementDeleteFailedPrefix;

  /// No description provided for @customerManagementAddButton.
  ///
  /// In en, this message translates to:
  /// **'ADD CUSTOMER'**
  String get customerManagementAddButton;

  /// No description provided for @customerManagementDeleteSelectedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete selected customers'**
  String get customerManagementDeleteSelectedTooltip;

  /// No description provided for @customerManagementSelectedSuffix.
  ///
  /// In en, this message translates to:
  /// **'selected'**
  String get customerManagementSelectedSuffix;

  /// No description provided for @customerManagementSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name, phone or email...'**
  String get customerManagementSearchHint;

  /// No description provided for @customerManagementSortAll.
  ///
  /// In en, this message translates to:
  /// **'Sort: All'**
  String get customerManagementSortAll;

  /// No description provided for @customerManagementSortPoints.
  ///
  /// In en, this message translates to:
  /// **'Sort: Points'**
  String get customerManagementSortPoints;

  /// No description provided for @customerManagementSortName.
  ///
  /// In en, this message translates to:
  /// **'Sort: Name'**
  String get customerManagementSortName;

  /// No description provided for @customerManagementSortCredit.
  ///
  /// In en, this message translates to:
  /// **'Sort: Credit'**
  String get customerManagementSortCredit;

  /// No description provided for @customerManagementShowingPrefix.
  ///
  /// In en, this message translates to:
  /// **'Showing'**
  String get customerManagementShowingPrefix;

  /// No description provided for @customerManagementOfLabel.
  ///
  /// In en, this message translates to:
  /// **'of'**
  String get customerManagementOfLabel;

  /// No description provided for @customerManagementNoResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'No customers found'**
  String get customerManagementNoResultsTitle;

  /// No description provided for @customerManagementNoContactInfo.
  ///
  /// In en, this message translates to:
  /// **'No contact info'**
  String get customerManagementNoContactInfo;

  /// No description provided for @customerManagementPagePrefix.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get customerManagementPagePrefix;

  /// No description provided for @customerManagementFirstPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get customerManagementFirstPageTooltip;

  /// No description provided for @customerManagementPreviousPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get customerManagementPreviousPageTooltip;

  /// No description provided for @customerManagementNextPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get customerManagementNextPageTooltip;

  /// No description provided for @customerManagementLastPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get customerManagementLastPageTooltip;

  /// No description provided for @customerManagementEmptyDescription.
  ///
  /// In en, this message translates to:
  /// **'Keep track of customers and their credit balances.'**
  String get customerManagementEmptyDescription;

  /// No description provided for @customerManagementEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Customer'**
  String get customerManagementEditTitle;

  /// No description provided for @customerManagementNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Customer'**
  String get customerManagementNewTitle;

  /// No description provided for @customerManagementNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Customer Name *'**
  String get customerManagementNameLabel;

  /// No description provided for @customerManagementCreditLimitLabel.
  ///
  /// In en, this message translates to:
  /// **'Credit Limit (៛)'**
  String get customerManagementCreditLimitLabel;

  /// No description provided for @customerManagementNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get customerManagementNotesLabel;

  /// No description provided for @customerManagementSavingLabel.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get customerManagementSavingLabel;

  /// No description provided for @customerManagementUpdateButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Update Customer'**
  String get customerManagementUpdateButtonLabel;

  /// No description provided for @customerManagementCreateButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Create Customer'**
  String get customerManagementCreateButtonLabel;

  /// No description provided for @customerManagementCreatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Customer created'**
  String get customerManagementCreatedMessage;

  /// No description provided for @customerManagementUpdatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Customer updated'**
  String get customerManagementUpdatedMessage;

  /// No description provided for @customerManagementSaveFailedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Failed to save'**
  String get customerManagementSaveFailedPrefix;

  /// No description provided for @customerManagementDetailFallbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get customerManagementDetailFallbackTitle;

  /// No description provided for @customerManagementCreditAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Credit Account'**
  String get customerManagementCreditAccountTitle;

  /// No description provided for @customerManagementBalanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get customerManagementBalanceLabel;

  /// No description provided for @customerManagementLoyaltyTitle.
  ///
  /// In en, this message translates to:
  /// **'Loyalty Points'**
  String get customerManagementLoyaltyTitle;

  /// No description provided for @customerManagementLoyaltyBalanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Points Balance'**
  String get customerManagementLoyaltyBalanceLabel;

  /// No description provided for @customerManagementLoyaltyNoActivity.
  ///
  /// In en, this message translates to:
  /// **'No point activity yet'**
  String get customerManagementLoyaltyNoActivity;

  /// No description provided for @customerManagementLoyaltyRecentActivity.
  ///
  /// In en, this message translates to:
  /// **'Recent Activity'**
  String get customerManagementLoyaltyRecentActivity;

  /// No description provided for @customerManagementLoyaltyViewHistory.
  ///
  /// In en, this message translates to:
  /// **'View history'**
  String get customerManagementLoyaltyViewHistory;

  /// No description provided for @customerManagementLoyaltyHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Points History'**
  String get customerManagementLoyaltyHistoryTitle;

  /// No description provided for @customerManagementLoyaltyRewardsSection.
  ///
  /// In en, this message translates to:
  /// **'Rewards'**
  String get customerManagementLoyaltyRewardsSection;

  /// No description provided for @customerManagementLoyaltyHistorySection.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get customerManagementLoyaltyHistorySection;

  /// No description provided for @customerManagementLoyaltyBalanceAfter.
  ///
  /// In en, this message translates to:
  /// **'Balance {points}'**
  String customerManagementLoyaltyBalanceAfter(Object points);

  /// No description provided for @customerManagementLoyaltyRewardProgressTotal.
  ///
  /// In en, this message translates to:
  /// **'/{cost} Points'**
  String customerManagementLoyaltyRewardProgressTotal(Object cost);

  /// No description provided for @customerManagementLoyaltyRewardPointsMore.
  ///
  /// In en, this message translates to:
  /// **'{remaining} points more to reach {reward}'**
  String customerManagementLoyaltyRewardPointsMore(
      Object remaining, Object reward);

  /// No description provided for @customerManagementLoyaltyRewardReady.
  ///
  /// In en, this message translates to:
  /// **'Enough points to redeem {reward}'**
  String customerManagementLoyaltyRewardReady(Object reward);

  /// No description provided for @customerManagementLoyaltyRewardDiscountOff.
  ///
  /// In en, this message translates to:
  /// **'{value} off'**
  String customerManagementLoyaltyRewardDiscountOff(Object value);

  /// No description provided for @customerManagementLoyaltyTxEarned.
  ///
  /// In en, this message translates to:
  /// **'Earned'**
  String get customerManagementLoyaltyTxEarned;

  /// No description provided for @customerManagementLoyaltyTxRedeemed.
  ///
  /// In en, this message translates to:
  /// **'Redeemed'**
  String get customerManagementLoyaltyTxRedeemed;

  /// No description provided for @customerManagementLoyaltyTxAdjusted.
  ///
  /// In en, this message translates to:
  /// **'Manual adjustment'**
  String get customerManagementLoyaltyTxAdjusted;

  /// No description provided for @customerManagementLoyaltyTxEarnReverse.
  ///
  /// In en, this message translates to:
  /// **'Refund reversal'**
  String get customerManagementLoyaltyTxEarnReverse;

  /// No description provided for @customerManagementLoyaltyTxRedeemReverse.
  ///
  /// In en, this message translates to:
  /// **'Reward restored'**
  String get customerManagementLoyaltyTxRedeemReverse;

  /// No description provided for @customerManagementLimitPrefix.
  ///
  /// In en, this message translates to:
  /// **'Limit:'**
  String get customerManagementLimitPrefix;

  /// No description provided for @customerManagementUsedSuffix.
  ///
  /// In en, this message translates to:
  /// **'used'**
  String get customerManagementUsedSuffix;

  /// No description provided for @customerManagementNoPurchaseHistory.
  ///
  /// In en, this message translates to:
  /// **'No purchase history'**
  String get customerManagementNoPurchaseHistory;

  /// No description provided for @customerManagementPurchaseHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Purchase History'**
  String get customerManagementPurchaseHistoryTitle;

  /// No description provided for @customerManagementSalePrefix.
  ///
  /// In en, this message translates to:
  /// **'Sale #'**
  String get customerManagementSalePrefix;

  /// No description provided for @debugSettingsUpdatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Settings updated'**
  String get debugSettingsUpdatedMessage;

  /// No description provided for @debugSettingsUnavailableMessage.
  ///
  /// In en, this message translates to:
  /// **'Unavailable in release mode'**
  String get debugSettingsUnavailableMessage;

  /// No description provided for @debugSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Debug Settings'**
  String get debugSettingsTitle;

  /// No description provided for @debugSettingsUseApiCartLabel.
  ///
  /// In en, this message translates to:
  /// **'Use API cart service'**
  String get debugSettingsUseApiCartLabel;

  /// No description provided for @debugSettingsHeldTicketSyncLabel.
  ///
  /// In en, this message translates to:
  /// **'Enable held-ticket sync'**
  String get debugSettingsHeldTicketSyncLabel;

  /// No description provided for @createPurchaseOrderSelectSupplier.
  ///
  /// In en, this message translates to:
  /// **'Select a supplier'**
  String get createPurchaseOrderSelectSupplier;

  /// No description provided for @inventoryLinesAddAtLeastOne.
  ///
  /// In en, this message translates to:
  /// **'Add at least one line'**
  String get inventoryLinesAddAtLeastOne;

  /// No description provided for @createPurchaseOrderCreated.
  ///
  /// In en, this message translates to:
  /// **'Purchase order created'**
  String get createPurchaseOrderCreated;

  /// No description provided for @inventoryFailedToSave.
  ///
  /// In en, this message translates to:
  /// **'Failed to save: {error}'**
  String inventoryFailedToSave(Object error);

  /// No description provided for @createPurchaseOrderTitle.
  ///
  /// In en, this message translates to:
  /// **'New Purchase Order'**
  String get createPurchaseOrderTitle;

  /// No description provided for @createPurchaseOrderSupplierLabel.
  ///
  /// In en, this message translates to:
  /// **'Supplier *'**
  String get createPurchaseOrderSupplierLabel;

  /// No description provided for @createPurchaseOrderDeliverToStore.
  ///
  /// In en, this message translates to:
  /// **'Deliver to Store'**
  String get createPurchaseOrderDeliverToStore;

  /// No description provided for @inventoryNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get inventoryNotSet;

  /// No description provided for @createPurchaseOrderOrderDeadline.
  ///
  /// In en, this message translates to:
  /// **'Order Deadline'**
  String get createPurchaseOrderOrderDeadline;

  /// No description provided for @createPurchaseOrderExpectedArrival.
  ///
  /// In en, this message translates to:
  /// **'Expected Arrival'**
  String get createPurchaseOrderExpectedArrival;

  /// No description provided for @createPurchaseOrderTaxRate.
  ///
  /// In en, this message translates to:
  /// **'Tax Rate (%)'**
  String get createPurchaseOrderTaxRate;

  /// No description provided for @inventoryNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get inventoryNotesLabel;

  /// No description provided for @inventoryLinesLabel.
  ///
  /// In en, this message translates to:
  /// **'Lines'**
  String get inventoryLinesLabel;

  /// No description provided for @inventoryAddLine.
  ///
  /// In en, this message translates to:
  /// **'Add Line'**
  String get inventoryAddLine;

  /// No description provided for @inventoryProductLabel.
  ///
  /// In en, this message translates to:
  /// **'Product'**
  String get inventoryProductLabel;

  /// No description provided for @createPurchaseOrderUnitCost.
  ///
  /// In en, this message translates to:
  /// **'Unit Cost'**
  String get createPurchaseOrderUnitCost;

  /// No description provided for @createRecipeEnterName.
  ///
  /// In en, this message translates to:
  /// **'Enter a recipe name'**
  String get createRecipeEnterName;

  /// No description provided for @createRecipeSelectOutputProduct.
  ///
  /// In en, this message translates to:
  /// **'Select an output product'**
  String get createRecipeSelectOutputProduct;

  /// No description provided for @createRecipeEnterValidQuantity.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid output quantity'**
  String get createRecipeEnterValidQuantity;

  /// No description provided for @createRecipeAddAtLeastOneComponent.
  ///
  /// In en, this message translates to:
  /// **'Add at least one component'**
  String get createRecipeAddAtLeastOneComponent;

  /// No description provided for @createRecipeUpdated.
  ///
  /// In en, this message translates to:
  /// **'Recipe updated'**
  String get createRecipeUpdated;

  /// No description provided for @createRecipeCreated.
  ///
  /// In en, this message translates to:
  /// **'Recipe created'**
  String get createRecipeCreated;

  /// No description provided for @createRecipeEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Recipe'**
  String get createRecipeEditTitle;

  /// No description provided for @createRecipeNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Recipe'**
  String get createRecipeNewTitle;

  /// No description provided for @createRecipeNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Recipe Name *'**
  String get createRecipeNameLabel;

  /// No description provided for @createRecipeOutputProductLabel.
  ///
  /// In en, this message translates to:
  /// **'Output Product'**
  String get createRecipeOutputProductLabel;

  /// No description provided for @createRecipeProductNumber.
  ///
  /// In en, this message translates to:
  /// **'Product #{id}'**
  String createRecipeProductNumber(Object id);

  /// No description provided for @createRecipeOutputProductRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Output Product *'**
  String get createRecipeOutputProductRequiredLabel;

  /// No description provided for @createRecipeOutputQtyLabel.
  ///
  /// In en, this message translates to:
  /// **'Output Quantity *'**
  String get createRecipeOutputQtyLabel;

  /// No description provided for @createRecipeComponentsLabel.
  ///
  /// In en, this message translates to:
  /// **'Components'**
  String get createRecipeComponentsLabel;

  /// No description provided for @createRecipeAddComponent.
  ///
  /// In en, this message translates to:
  /// **'Add Component'**
  String get createRecipeAddComponent;

  /// No description provided for @createRecipeComponentLabel.
  ///
  /// In en, this message translates to:
  /// **'Component'**
  String get createRecipeComponentLabel;

  /// No description provided for @createSupplierUpdated.
  ///
  /// In en, this message translates to:
  /// **'Supplier updated'**
  String get createSupplierUpdated;

  /// No description provided for @createSupplierCreated.
  ///
  /// In en, this message translates to:
  /// **'Supplier created'**
  String get createSupplierCreated;

  /// No description provided for @createSupplierEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Supplier'**
  String get createSupplierEditTitle;

  /// No description provided for @createSupplierNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Supplier'**
  String get createSupplierNewTitle;

  /// No description provided for @createSupplierNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Supplier Name *'**
  String get createSupplierNameLabel;

  /// No description provided for @createSupplierContactPerson.
  ///
  /// In en, this message translates to:
  /// **'Contact Person'**
  String get createSupplierContactPerson;

  /// No description provided for @createSupplierPaymentTerms.
  ///
  /// In en, this message translates to:
  /// **'Payment Terms'**
  String get createSupplierPaymentTerms;

  /// No description provided for @createSupplierPaymentTermsHint.
  ///
  /// In en, this message translates to:
  /// **'Net 30, COD...'**
  String get createSupplierPaymentTermsHint;

  /// No description provided for @createSupplierLeadTime.
  ///
  /// In en, this message translates to:
  /// **'Lead Time (days)'**
  String get createSupplierLeadTime;

  /// No description provided for @createSupplierTaxId.
  ///
  /// In en, this message translates to:
  /// **'Tax ID'**
  String get createSupplierTaxId;

  /// No description provided for @createSupplierDefaultCurrency.
  ///
  /// In en, this message translates to:
  /// **'Default Currency'**
  String get createSupplierDefaultCurrency;

  /// No description provided for @createSupplierActiveSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Available when creating purchase orders'**
  String get createSupplierActiveSubtitle;

  /// No description provided for @createSupplierSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get createSupplierSaving;

  /// No description provided for @createSupplierSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save Changes'**
  String get createSupplierSaveChanges;

  /// No description provided for @createSupplierCreateButton.
  ///
  /// In en, this message translates to:
  /// **'Create Supplier'**
  String get createSupplierCreateButton;

  /// No description provided for @createTransferOrderSelectBothStores.
  ///
  /// In en, this message translates to:
  /// **'Select both stores'**
  String get createTransferOrderSelectBothStores;

  /// No description provided for @createTransferOrderStoresMustDiffer.
  ///
  /// In en, this message translates to:
  /// **'From and To store must be different'**
  String get createTransferOrderStoresMustDiffer;

  /// No description provided for @createTransferOrderCreated.
  ///
  /// In en, this message translates to:
  /// **'Transfer created'**
  String get createTransferOrderCreated;

  /// No description provided for @createTransferOrderTitle.
  ///
  /// In en, this message translates to:
  /// **'New Transfer'**
  String get createTransferOrderTitle;

  /// No description provided for @createTransferOrderFromStore.
  ///
  /// In en, this message translates to:
  /// **'From Store *'**
  String get createTransferOrderFromStore;

  /// No description provided for @createTransferOrderToStore.
  ///
  /// In en, this message translates to:
  /// **'To Store *'**
  String get createTransferOrderToStore;

  /// No description provided for @inventoryCountsFailedToStart.
  ///
  /// In en, this message translates to:
  /// **'Failed to start count: {error}'**
  String inventoryCountsFailedToStart(Object error);

  /// No description provided for @inventoryCountsEnterValidQuantity.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid quantity'**
  String get inventoryCountsEnterValidQuantity;

  /// No description provided for @inventoryCountsExpectedPrefix.
  ///
  /// In en, this message translates to:
  /// **'Expected'**
  String get inventoryCountsExpectedPrefix;

  /// No description provided for @inventoryCountsCountedQtyLabel.
  ///
  /// In en, this message translates to:
  /// **'Counted quantity *'**
  String get inventoryCountsCountedQtyLabel;

  /// No description provided for @inventoryCountsPostDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Post count'**
  String get inventoryCountsPostDialogTitle;

  /// No description provided for @inventoryCountsPostDialogMessage.
  ///
  /// In en, this message translates to:
  /// **'This applies every counted variance to stock on hand and cannot be undone. Continue?'**
  String get inventoryCountsPostDialogMessage;

  /// No description provided for @inventoryCountsPostAction.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get inventoryCountsPostAction;

  /// No description provided for @inventoryCountsPostedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Count posted successfully'**
  String get inventoryCountsPostedSuccess;

  /// No description provided for @inventoryCountsFailedToPost.
  ///
  /// In en, this message translates to:
  /// **'Failed to post count: {error}'**
  String inventoryCountsFailedToPost(Object error);

  /// No description provided for @inventoryCountsTitle.
  ///
  /// In en, this message translates to:
  /// **'Inventory Counts'**
  String get inventoryCountsTitle;

  /// No description provided for @inventoryCountsForDate.
  ///
  /// In en, this message translates to:
  /// **'Count for {date}'**
  String inventoryCountsForDate(Object date);

  /// No description provided for @inventoryCountsStartCount.
  ///
  /// In en, this message translates to:
  /// **'Start Count'**
  String get inventoryCountsStartCount;

  /// No description provided for @inventoryCountsPostCountButton.
  ///
  /// In en, this message translates to:
  /// **'Post Count'**
  String get inventoryCountsPostCountButton;

  /// No description provided for @inventoryCountsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No count started for today'**
  String get inventoryCountsEmptyTitle;

  /// No description provided for @inventoryCountsEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tap Start Count to snapshot expected quantities'**
  String get inventoryCountsEmptySubtitle;

  /// No description provided for @inventoryCountsProductsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} products'**
  String inventoryCountsProductsCount(Object count);

  /// No description provided for @inventoryCountsEnterCountTooltip.
  ///
  /// In en, this message translates to:
  /// **'Enter count'**
  String get inventoryCountsEnterCountTooltip;

  /// No description provided for @inventoryHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Inventory History'**
  String get inventoryHistoryTitle;

  /// No description provided for @inventoryHistoryFilterByProduct.
  ///
  /// In en, this message translates to:
  /// **'Filter by product'**
  String get inventoryHistoryFilterByProduct;

  /// No description provided for @inventoryHistoryAllProducts.
  ///
  /// In en, this message translates to:
  /// **'All products'**
  String get inventoryHistoryAllProducts;

  /// No description provided for @inventoryHistoryMovementsLabel.
  ///
  /// In en, this message translates to:
  /// **'Movements'**
  String get inventoryHistoryMovementsLabel;

  /// No description provided for @inventoryHistoryShowingCount.
  ///
  /// In en, this message translates to:
  /// **'Showing {shown} of {total}'**
  String inventoryHistoryShowingCount(Object shown, Object total);

  /// No description provided for @inventoryHistoryNoMovements.
  ///
  /// In en, this message translates to:
  /// **'No movements found'**
  String get inventoryHistoryNoMovements;

  /// No description provided for @inventoryHistoryPaginationRange.
  ///
  /// In en, this message translates to:
  /// **'{first}–{last} of {total}'**
  String inventoryHistoryPaginationRange(
      Object first, Object last, Object total);

  /// No description provided for @inventoryHistoryFirstPage.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get inventoryHistoryFirstPage;

  /// No description provided for @inventoryHistoryPrevPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get inventoryHistoryPrevPage;

  /// No description provided for @inventoryHistoryPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {total}'**
  String inventoryHistoryPageOf(Object page, Object total);

  /// No description provided for @inventoryHistoryNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get inventoryHistoryNextPage;

  /// No description provided for @inventoryHistoryLastPage.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get inventoryHistoryLastPage;

  /// No description provided for @inventoryActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed: {error}'**
  String inventoryActionFailed(Object error);

  /// No description provided for @inventoryCancelOrderButton.
  ///
  /// In en, this message translates to:
  /// **'CANCEL ORDER'**
  String get inventoryCancelOrderButton;

  /// No description provided for @inventoryFirstPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get inventoryFirstPageTooltip;

  /// No description provided for @inventoryHubLowStockLabel.
  ///
  /// In en, this message translates to:
  /// **'Low Stock'**
  String get inventoryHubLowStockLabel;

  /// No description provided for @inventoryHubOutOfStockLabel.
  ///
  /// In en, this message translates to:
  /// **'Out'**
  String get inventoryHubOutOfStockLabel;

  /// No description provided for @inventoryHubTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock Lookup'**
  String get inventoryHubTitle;

  /// No description provided for @inventoryHubTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get inventoryHubTotalLabel;

  /// No description provided for @inventoryKeepButton.
  ///
  /// In en, this message translates to:
  /// **'KEEP'**
  String get inventoryKeepButton;

  /// No description provided for @inventoryLastPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get inventoryLastPageTooltip;

  /// No description provided for @inventoryLineCount.
  ///
  /// In en, this message translates to:
  /// **'{count} line(s)'**
  String inventoryLineCount(Object count);

  /// No description provided for @inventoryNextPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get inventoryNextPageTooltip;

  /// No description provided for @inventoryNoProductsFound.
  ///
  /// In en, this message translates to:
  /// **'No products found'**
  String get inventoryNoProductsFound;

  /// No description provided for @inventoryOrderCount.
  ///
  /// In en, this message translates to:
  /// **'{count} order(s)'**
  String inventoryOrderCount(Object count);

  /// No description provided for @inventoryPaginationPage.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {total}'**
  String inventoryPaginationPage(Object page, Object total);

  /// No description provided for @inventoryPaginationRange.
  ///
  /// In en, this message translates to:
  /// **'{start}–{end} of {total}'**
  String inventoryPaginationRange(Object start, Object end, Object total);

  /// No description provided for @inventoryPreviousPageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get inventoryPreviousPageTooltip;

  /// No description provided for @inventoryShowingCount.
  ///
  /// In en, this message translates to:
  /// **'Showing {shown} of {total}'**
  String inventoryShowingCount(Object shown, Object total);

  /// No description provided for @inventoryValuationAsOf.
  ///
  /// In en, this message translates to:
  /// **'As of {date}'**
  String inventoryValuationAsOf(Object date);

  /// No description provided for @inventoryValuationColProduct.
  ///
  /// In en, this message translates to:
  /// **'Product'**
  String get inventoryValuationColProduct;

  /// No description provided for @inventoryValuationColStock.
  ///
  /// In en, this message translates to:
  /// **'Stock'**
  String get inventoryValuationColStock;

  /// No description provided for @inventoryValuationColValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get inventoryValuationColValue;

  /// No description provided for @inventoryValuationProductsLabel.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get inventoryValuationProductsLabel;

  /// No description provided for @inventoryValuationStockByProduct.
  ///
  /// In en, this message translates to:
  /// **'Stock Value by Product'**
  String get inventoryValuationStockByProduct;

  /// No description provided for @inventoryValuationTitle.
  ///
  /// In en, this message translates to:
  /// **'Inventory Valuation'**
  String get inventoryValuationTitle;

  /// No description provided for @inventoryValuationTotalValue.
  ///
  /// In en, this message translates to:
  /// **'Total Inventory Value'**
  String get inventoryValuationTotalValue;

  /// No description provided for @productionsActionComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get productionsActionComplete;

  /// No description provided for @productionsActionStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get productionsActionStart;

  /// No description provided for @productionsAllComponentsAvailable.
  ///
  /// In en, this message translates to:
  /// **'All components available'**
  String get productionsAllComponentsAvailable;

  /// No description provided for @productionsCancelOrderConfirm.
  ///
  /// In en, this message translates to:
  /// **'Cancel {name}?'**
  String productionsCancelOrderConfirm(Object name);

  /// No description provided for @productionsCancelOrderTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel production order'**
  String get productionsCancelOrderTitle;

  /// No description provided for @productionsCheckAvailabilityButton.
  ///
  /// In en, this message translates to:
  /// **'Check Component Availability'**
  String get productionsCheckAvailabilityButton;

  /// No description provided for @productionsCheckAvailabilityFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to check availability: {error}'**
  String productionsCheckAvailabilityFailed(Object error);

  /// No description provided for @productionsCompleteButton.
  ///
  /// In en, this message translates to:
  /// **'COMPLETE'**
  String get productionsCompleteButton;

  /// No description provided for @productionsCompleteOrderTitle.
  ///
  /// In en, this message translates to:
  /// **'Complete Production Order'**
  String get productionsCompleteOrderTitle;

  /// No description provided for @productionsComponentCount.
  ///
  /// In en, this message translates to:
  /// **'{count} component(s)'**
  String productionsComponentCount(Object count);

  /// No description provided for @productionsComponentNeedHave.
  ///
  /// In en, this message translates to:
  /// **'need {required}, have {onHand}'**
  String productionsComponentNeedHave(Object required, Object onHand);

  /// No description provided for @productionsCreateButton.
  ///
  /// In en, this message translates to:
  /// **'CREATE'**
  String get productionsCreateButton;

  /// No description provided for @productionsDeactivateButton.
  ///
  /// In en, this message translates to:
  /// **'DEACTIVATE'**
  String get productionsDeactivateButton;

  /// No description provided for @productionsDeactivateRecipeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Deactivate \"{name}\"? It will no longer be usable for new production orders.'**
  String productionsDeactivateRecipeConfirm(Object name);

  /// No description provided for @productionsDeactivateRecipeTitle.
  ///
  /// In en, this message translates to:
  /// **'Deactivate recipe'**
  String get productionsDeactivateRecipeTitle;

  /// No description provided for @productionsDeactivateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Deactivate'**
  String get productionsDeactivateTooltip;

  /// No description provided for @productionsInsufficientStock.
  ///
  /// In en, this message translates to:
  /// **'Insufficient stock'**
  String get productionsInsufficientStock;

  /// No description provided for @productionsInvalidProducedQtyError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid produced quantity'**
  String get productionsInvalidProducedQtyError;

  /// No description provided for @productionsMakesLabel.
  ///
  /// In en, this message translates to:
  /// **'Makes'**
  String get productionsMakesLabel;

  /// No description provided for @productionsNewOrderButton.
  ///
  /// In en, this message translates to:
  /// **'NEW ORDER'**
  String get productionsNewOrderButton;

  /// No description provided for @productionsNewOrderTitle.
  ///
  /// In en, this message translates to:
  /// **'New Production Order'**
  String get productionsNewOrderTitle;

  /// No description provided for @productionsNewRecipeButton.
  ///
  /// In en, this message translates to:
  /// **'NEW RECIPE'**
  String get productionsNewRecipeButton;

  /// No description provided for @productionsNoOrdersFound.
  ///
  /// In en, this message translates to:
  /// **'No production orders found'**
  String get productionsNoOrdersFound;

  /// No description provided for @productionsNoRecipesFound.
  ///
  /// In en, this message translates to:
  /// **'No recipes found'**
  String get productionsNoRecipesFound;

  /// No description provided for @productionsNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get productionsNotesLabel;

  /// No description provided for @productionsOrderFallback.
  ///
  /// In en, this message translates to:
  /// **'Order #{id}'**
  String productionsOrderFallback(Object id);

  /// No description provided for @productionsOrdersTab.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get productionsOrdersTab;

  /// No description provided for @productionsPickRecipeQtyError.
  ///
  /// In en, this message translates to:
  /// **'Pick a recipe and enter a valid quantity'**
  String get productionsPickRecipeQtyError;

  /// No description provided for @productionsPlannedLabel.
  ///
  /// In en, this message translates to:
  /// **'Planned'**
  String get productionsPlannedLabel;

  /// No description provided for @productionsPlannedQuantityLabel.
  ///
  /// In en, this message translates to:
  /// **'Planned Quantity *'**
  String get productionsPlannedQuantityLabel;

  /// No description provided for @productionsProducedLabel.
  ///
  /// In en, this message translates to:
  /// **'Produced'**
  String get productionsProducedLabel;

  /// No description provided for @productionsProducedQuantityLabel.
  ///
  /// In en, this message translates to:
  /// **'Produced Quantity *'**
  String get productionsProducedQuantityLabel;

  /// No description provided for @productionsProductFallback.
  ///
  /// In en, this message translates to:
  /// **'Product #{id}'**
  String productionsProductFallback(Object id);

  /// No description provided for @productionsRecipeCount.
  ///
  /// In en, this message translates to:
  /// **'{count} recipe(s)'**
  String productionsRecipeCount(Object count);

  /// No description provided for @productionsRecipeFallback.
  ///
  /// In en, this message translates to:
  /// **'Recipe #{id}'**
  String productionsRecipeFallback(Object id);

  /// No description provided for @productionsRecipeLabel.
  ///
  /// In en, this message translates to:
  /// **'Recipe *'**
  String get productionsRecipeLabel;

  /// No description provided for @productionsRecipesTab.
  ///
  /// In en, this message translates to:
  /// **'Recipes'**
  String get productionsRecipesTab;

  /// No description provided for @productionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Productions'**
  String get productionsTitle;

  /// No description provided for @productionsWasteQuantityLabel.
  ///
  /// In en, this message translates to:
  /// **'Waste Quantity'**
  String get productionsWasteQuantityLabel;

  /// No description provided for @purchaseOrdersActionApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get purchaseOrdersActionApprove;

  /// No description provided for @purchaseOrdersActionReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive Goods'**
  String get purchaseOrdersActionReceive;

  /// No description provided for @receiveGoodsTitle.
  ///
  /// In en, this message translates to:
  /// **'Receive Goods — {po}'**
  String receiveGoodsTitle(String po);

  /// No description provided for @receiveGoodsColItem.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get receiveGoodsColItem;

  /// No description provided for @receiveGoodsColOrdered.
  ///
  /// In en, this message translates to:
  /// **'Ordered'**
  String get receiveGoodsColOrdered;

  /// No description provided for @receiveGoodsColReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get receiveGoodsColReceived;

  /// No description provided for @receiveGoodsColRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get receiveGoodsColRemaining;

  /// No description provided for @receiveGoodsColReceiveNow.
  ///
  /// In en, this message translates to:
  /// **'Receive now'**
  String get receiveGoodsColReceiveNow;

  /// No description provided for @receiveGoodsNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes (optional)'**
  String get receiveGoodsNotesLabel;

  /// No description provided for @receiveGoodsFillRemaining.
  ///
  /// In en, this message translates to:
  /// **'Fill all remaining'**
  String get receiveGoodsFillRemaining;

  /// No description provided for @receiveGoodsConfirm.
  ///
  /// In en, this message translates to:
  /// **'Receive'**
  String get receiveGoodsConfirm;

  /// No description provided for @receiveGoodsNothingToReceive.
  ///
  /// In en, this message translates to:
  /// **'Enter a quantity for at least one item.'**
  String get receiveGoodsNothingToReceive;

  /// No description provided for @receiveGoodsTooMany.
  ///
  /// In en, this message translates to:
  /// **'You cannot receive more than is still open on an item.'**
  String get receiveGoodsTooMany;

  /// No description provided for @receiveGoodsDone.
  ///
  /// In en, this message translates to:
  /// **'Goods received ({ref})'**
  String receiveGoodsDone(String ref);

  /// No description provided for @purchaseOrdersActionDoneSnackbar.
  ///
  /// In en, this message translates to:
  /// **'{action} done'**
  String purchaseOrdersActionDoneSnackbar(Object action);

  /// No description provided for @purchaseOrdersActionSendToSupplier.
  ///
  /// In en, this message translates to:
  /// **'Send to Supplier'**
  String get purchaseOrdersActionSendToSupplier;

  /// No description provided for @purchaseOrdersCancelConfirm.
  ///
  /// In en, this message translates to:
  /// **'Cancel {name}?'**
  String purchaseOrdersCancelConfirm(Object name);

  /// No description provided for @purchaseOrdersCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel purchase order'**
  String get purchaseOrdersCancelTitle;

  /// No description provided for @purchaseOrdersEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Order stock from your suppliers.'**
  String get purchaseOrdersEmptySubtitle;

  /// No description provided for @purchaseOrdersNewButton.
  ///
  /// In en, this message translates to:
  /// **'NEW PURCHASE ORDER'**
  String get purchaseOrdersNewButton;

  /// No description provided for @purchaseOrdersNoOrdersFound.
  ///
  /// In en, this message translates to:
  /// **'No purchase orders found'**
  String get purchaseOrdersNoOrdersFound;

  /// No description provided for @purchaseOrdersPoFallback.
  ///
  /// In en, this message translates to:
  /// **'PO #{id}'**
  String purchaseOrdersPoFallback(Object id);

  /// No description provided for @purchaseOrdersSupplierFallback.
  ///
  /// In en, this message translates to:
  /// **'Supplier #{id}'**
  String purchaseOrdersSupplierFallback(Object id);

  /// No description provided for @purchaseOrdersTitle.
  ///
  /// In en, this message translates to:
  /// **'Purchase Orders'**
  String get purchaseOrdersTitle;

  /// No description provided for @stockAdjustmentReasonDamaged.
  ///
  /// In en, this message translates to:
  /// **'Damaged'**
  String get stockAdjustmentReasonDamaged;

  /// No description provided for @stockAdjustmentReasonFound.
  ///
  /// In en, this message translates to:
  /// **'Found'**
  String get stockAdjustmentReasonFound;

  /// No description provided for @stockAdjustmentReasonLost.
  ///
  /// In en, this message translates to:
  /// **'Lost'**
  String get stockAdjustmentReasonLost;

  /// No description provided for @stockAdjustmentReasonManualCount.
  ///
  /// In en, this message translates to:
  /// **'Manual Count'**
  String get stockAdjustmentReasonManualCount;

  /// No description provided for @stockAdjustmentReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get stockAdjustmentReasonOther;

  /// No description provided for @stockAdjustmentReasonReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get stockAdjustmentReasonReceived;

  /// No description provided for @stockAdjustmentReasonReturned.
  ///
  /// In en, this message translates to:
  /// **'Returned'**
  String get stockAdjustmentReasonReturned;

  /// No description provided for @stockAdjustmentsEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Record manual stock corrections — damaged, lost, found, or recounted items.'**
  String get stockAdjustmentsEmptySubtitle;

  /// No description provided for @stockAdjustmentsMovementsHeader.
  ///
  /// In en, this message translates to:
  /// **'Movements'**
  String get stockAdjustmentsMovementsHeader;

  /// No description provided for @stockAdjustmentsNewButton.
  ///
  /// In en, this message translates to:
  /// **'NEW ADJUSTMENT'**
  String get stockAdjustmentsNewButton;

  /// No description provided for @stockAdjustmentsNewTitle.
  ///
  /// In en, this message translates to:
  /// **'New Stock Adjustment'**
  String get stockAdjustmentsNewTitle;

  /// No description provided for @stockAdjustmentsNoMatchingMovements.
  ///
  /// In en, this message translates to:
  /// **'No matching movements found'**
  String get stockAdjustmentsNoMatchingMovements;

  /// No description provided for @stockAdjustmentsNoMovements.
  ///
  /// In en, this message translates to:
  /// **'No movements found'**
  String get stockAdjustmentsNoMovements;

  /// No description provided for @stockAdjustmentsPickProductError.
  ///
  /// In en, this message translates to:
  /// **'Pick a product and enter a non-zero quantity'**
  String get stockAdjustmentsPickProductError;

  /// No description provided for @stockAdjustmentsProductLabel.
  ///
  /// In en, this message translates to:
  /// **'Product *'**
  String get stockAdjustmentsProductLabel;

  /// No description provided for @stockAdjustmentsQuantityChangeLabel.
  ///
  /// In en, this message translates to:
  /// **'Quantity change *'**
  String get stockAdjustmentsQuantityChangeLabel;

  /// No description provided for @stockAdjustmentsQuantityHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 10 or -5'**
  String get stockAdjustmentsQuantityHint;

  /// No description provided for @stockAdjustmentsReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get stockAdjustmentsReasonLabel;

  /// No description provided for @stockAdjustmentsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by product or reason...'**
  String get stockAdjustmentsSearchHint;

  /// No description provided for @stockAdjustmentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock Adjustments'**
  String get stockAdjustmentsTitle;

  /// No description provided for @suppliersAddButton.
  ///
  /// In en, this message translates to:
  /// **'ADD SUPPLIER'**
  String get suppliersAddButton;

  /// No description provided for @suppliersDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected supplier(s)?'**
  String suppliersDeleteConfirm(Object count);

  /// No description provided for @suppliersDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete suppliers: {error}'**
  String suppliersDeleteFailed(Object error);

  /// No description provided for @suppliersDeleteSelectedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete selected suppliers'**
  String get suppliersDeleteSelectedTooltip;

  /// No description provided for @suppliersDeleteSuccess.
  ///
  /// In en, this message translates to:
  /// **'{count} supplier(s) deleted successfully.'**
  String suppliersDeleteSuccess(Object count);

  /// No description provided for @suppliersDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete suppliers'**
  String get suppliersDeleteTitle;

  /// No description provided for @suppliersEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Keep track of who you buy stock from.'**
  String get suppliersEmptySubtitle;

  /// No description provided for @suppliersNoContactSet.
  ///
  /// In en, this message translates to:
  /// **'No contact set'**
  String get suppliersNoContactSet;

  /// No description provided for @suppliersNoMatchingSuppliersFound.
  ///
  /// In en, this message translates to:
  /// **'No matching suppliers found'**
  String get suppliersNoMatchingSuppliersFound;

  /// No description provided for @suppliersNoSuppliersFound.
  ///
  /// In en, this message translates to:
  /// **'No suppliers found'**
  String get suppliersNoSuppliersFound;

  /// No description provided for @suppliersOwedAmount.
  ///
  /// In en, this message translates to:
  /// **'Owed {amount}'**
  String suppliersOwedAmount(Object amount);

  /// No description provided for @suppliersSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search suppliers...'**
  String get suppliersSearchHint;

  /// No description provided for @suppliersSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String suppliersSelectedCount(Object count);

  /// No description provided for @suppliersTitle.
  ///
  /// In en, this message translates to:
  /// **'Suppliers'**
  String get suppliersTitle;

  /// No description provided for @transferOrdersCancelConfirm.
  ///
  /// In en, this message translates to:
  /// **'Cancel transfer {name}?'**
  String transferOrdersCancelConfirm(Object name);

  /// No description provided for @transferOrdersCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel transfer'**
  String get transferOrdersCancelTitle;

  /// No description provided for @transferOrdersCancelTransferButton.
  ///
  /// In en, this message translates to:
  /// **'CANCEL TRANSFER'**
  String get transferOrdersCancelTransferButton;

  /// No description provided for @transferOrdersCompletedSnackbar.
  ///
  /// In en, this message translates to:
  /// **'Transfer completed'**
  String get transferOrdersCompletedSnackbar;

  /// No description provided for @transferOrdersCount.
  ///
  /// In en, this message translates to:
  /// **'{count} transfer(s)'**
  String transferOrdersCount(Object count);

  /// No description provided for @transferOrdersEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Move stock between store locations.'**
  String get transferOrdersEmptySubtitle;

  /// No description provided for @transferOrdersFailedToCancel.
  ///
  /// In en, this message translates to:
  /// **'Failed to cancel: {error}'**
  String transferOrdersFailedToCancel(Object error);

  /// No description provided for @transferOrdersFailedToComplete.
  ///
  /// In en, this message translates to:
  /// **'Failed to complete: {error}'**
  String transferOrdersFailedToComplete(Object error);

  /// No description provided for @transferOrdersMarkComplete.
  ///
  /// In en, this message translates to:
  /// **'Mark Complete'**
  String get transferOrdersMarkComplete;

  /// No description provided for @transferOrdersNewButton.
  ///
  /// In en, this message translates to:
  /// **'NEW TRANSFER'**
  String get transferOrdersNewButton;

  /// No description provided for @transferOrdersNoTransfersFound.
  ///
  /// In en, this message translates to:
  /// **'No transfers found'**
  String get transferOrdersNoTransfersFound;

  /// No description provided for @transferOrdersTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfer Orders'**
  String get transferOrdersTitle;

  /// No description provided for @transferOrdersTransferFallback.
  ///
  /// In en, this message translates to:
  /// **'Transfer #{id}'**
  String transferOrdersTransferFallback(Object id);

  /// No description provided for @paymentScreenMethodAba.
  ///
  /// In en, this message translates to:
  /// **'ABA Pay'**
  String get paymentScreenMethodAba;

  /// No description provided for @paymentScreenMethodBankTransfer.
  ///
  /// In en, this message translates to:
  /// **'Bank Transfer'**
  String get paymentScreenMethodBankTransfer;

  /// No description provided for @paymentScreenMethodWing.
  ///
  /// In en, this message translates to:
  /// **'Wing'**
  String get paymentScreenMethodWing;

  /// No description provided for @paymentScreenMethodAcleda.
  ///
  /// In en, this message translates to:
  /// **'ACLEDA'**
  String get paymentScreenMethodAcleda;

  /// No description provided for @paymentScreenMethodCheck.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get paymentScreenMethodCheck;

  /// No description provided for @paymentScreenMethodOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get paymentScreenMethodOther;

  /// No description provided for @paymentScreenSplitAmountTitle.
  ///
  /// In en, this message translates to:
  /// **'Split {number} Amount'**
  String paymentScreenSplitAmountTitle(Object number);

  /// No description provided for @paymentScreenSplitPayment.
  ///
  /// In en, this message translates to:
  /// **'Split Payment'**
  String get paymentScreenSplitPayment;

  /// No description provided for @paymentScreenPaymentComplete.
  ///
  /// In en, this message translates to:
  /// **'Payment Complete'**
  String get paymentScreenPaymentComplete;

  /// No description provided for @paymentScreenPaymentFailed.
  ///
  /// In en, this message translates to:
  /// **'Payment Failed'**
  String get paymentScreenPaymentFailed;

  /// No description provided for @paymentScreenCartCount.
  ///
  /// In en, this message translates to:
  /// **'Cart ({count})'**
  String paymentScreenCartCount(Object count);

  /// No description provided for @paymentScreenBaseModifierLine.
  ///
  /// In en, this message translates to:
  /// **'Base: {base} + Modifier: {modifier}'**
  String paymentScreenBaseModifierLine(Object base, Object modifier);

  /// No description provided for @paymentScreenTotalDue.
  ///
  /// In en, this message translates to:
  /// **'Total Due'**
  String get paymentScreenTotalDue;

  /// No description provided for @paymentScreenCashReceived.
  ///
  /// In en, this message translates to:
  /// **'Cash Received'**
  String get paymentScreenCashReceived;

  /// No description provided for @paymentScreenExact.
  ///
  /// In en, this message translates to:
  /// **'Exact'**
  String get paymentScreenExact;

  /// No description provided for @paymentScreenShort.
  ///
  /// In en, this message translates to:
  /// **'Short'**
  String get paymentScreenShort;

  /// No description provided for @paymentScreenChargeCash.
  ///
  /// In en, this message translates to:
  /// **'Charge Cash'**
  String get paymentScreenChargeCash;

  /// No description provided for @paymentScreenPayFullAmount.
  ///
  /// In en, this message translates to:
  /// **'Pay Full Amount'**
  String get paymentScreenPayFullAmount;

  /// No description provided for @paymentScreenPayLater.
  ///
  /// In en, this message translates to:
  /// **'Pay Later / Credit'**
  String get paymentScreenPayLater;

  /// No description provided for @paymentScreenCreditRequiresCustomer.
  ///
  /// In en, this message translates to:
  /// **'Select a customer first to sell on credit'**
  String get paymentScreenCreditRequiresCustomer;

  /// No description provided for @paymentScreenCreditDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Credit Sale'**
  String get paymentScreenCreditDialogTitle;

  /// No description provided for @paymentScreenCreditDueDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Due Date'**
  String get paymentScreenCreditDueDateLabel;

  /// No description provided for @paymentScreenCreditExpiresLabel.
  ///
  /// In en, this message translates to:
  /// **'Expiration Date (optional)'**
  String get paymentScreenCreditExpiresLabel;

  /// No description provided for @paymentScreenCreditNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes (optional)'**
  String get paymentScreenCreditNotesLabel;

  /// No description provided for @paymentScreenCreditConfirm.
  ///
  /// In en, this message translates to:
  /// **'Create Credit Sale'**
  String get paymentScreenCreditConfirm;

  /// No description provided for @paymentScreenCreditDueDateInvalid.
  ///
  /// In en, this message translates to:
  /// **'Due date cannot be before today'**
  String get paymentScreenCreditDueDateInvalid;

  /// No description provided for @paymentScreenCreditExpiresInvalid.
  ///
  /// In en, this message translates to:
  /// **'Expiration date cannot be before the due date'**
  String get paymentScreenCreditExpiresInvalid;

  /// No description provided for @paymentScreenCreditSaleCreated.
  ///
  /// In en, this message translates to:
  /// **'Credit Sale Created'**
  String get paymentScreenCreditSaleCreated;

  /// No description provided for @paymentScreenCreditStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get paymentScreenCreditStatusLabel;

  /// No description provided for @paymentScreenCreditDueLabel.
  ///
  /// In en, this message translates to:
  /// **'Due'**
  String get paymentScreenCreditDueLabel;

  /// No description provided for @paymentScreenCreditSaleFailed.
  ///
  /// In en, this message translates to:
  /// **'Credit sale failed: {error}'**
  String paymentScreenCreditSaleFailed(Object error);

  /// No description provided for @creditRepaymentDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Record Payment'**
  String get creditRepaymentDialogTitle;

  /// No description provided for @creditPaymentReceiptTitle.
  ///
  /// In en, this message translates to:
  /// **'CREDIT PAYMENT'**
  String get creditPaymentReceiptTitle;

  /// No description provided for @creditPaymentReceiptCreditSaleLabel.
  ///
  /// In en, this message translates to:
  /// **'Credit Sale'**
  String get creditPaymentReceiptCreditSaleLabel;

  /// No description provided for @creditPaymentReceiptPreviousBalanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Previous Balance'**
  String get creditPaymentReceiptPreviousBalanceLabel;

  /// No description provided for @creditPaymentReceiptPaymentLabel.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get creditPaymentReceiptPaymentLabel;

  /// No description provided for @creditRepaymentRemainingLabel.
  ///
  /// In en, this message translates to:
  /// **'Remaining Balance'**
  String get creditRepaymentRemainingLabel;

  /// No description provided for @creditRepaymentAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Payment Amount'**
  String get creditRepaymentAmountLabel;

  /// No description provided for @creditRepaymentPayFullButton.
  ///
  /// In en, this message translates to:
  /// **'Pay Full Balance'**
  String get creditRepaymentPayFullButton;

  /// No description provided for @creditRepaymentMethodLabel.
  ///
  /// In en, this message translates to:
  /// **'Payment Method'**
  String get creditRepaymentMethodLabel;

  /// No description provided for @creditRepaymentNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes (optional)'**
  String get creditRepaymentNotesLabel;

  /// No description provided for @creditRepaymentConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Pay {amount}'**
  String creditRepaymentConfirmButton(Object amount);

  /// No description provided for @creditRepaymentAmountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid amount'**
  String get creditRepaymentAmountInvalid;

  /// No description provided for @creditRepaymentExceedsBalance.
  ///
  /// In en, this message translates to:
  /// **'Amount exceeds remaining balance'**
  String get creditRepaymentExceedsBalance;

  /// No description provided for @creditRepaymentSuccess.
  ///
  /// In en, this message translates to:
  /// **'Payment recorded'**
  String get creditRepaymentSuccess;

  /// No description provided for @creditRepaymentFailed.
  ///
  /// In en, this message translates to:
  /// **'Payment failed: {error}'**
  String creditRepaymentFailed(Object error);

  /// No description provided for @customerManagementCreditSalesTitle.
  ///
  /// In en, this message translates to:
  /// **'Credit Sales'**
  String get customerManagementCreditSalesTitle;

  /// No description provided for @customerManagementTotalCreditLabel.
  ///
  /// In en, this message translates to:
  /// **'Total Credit'**
  String get customerManagementTotalCreditLabel;

  /// No description provided for @customerManagementTotalPaidLabel.
  ///
  /// In en, this message translates to:
  /// **'Total Paid'**
  String get customerManagementTotalPaidLabel;

  /// No description provided for @customerManagementOutstandingLabel.
  ///
  /// In en, this message translates to:
  /// **'Outstanding'**
  String get customerManagementOutstandingLabel;

  /// No description provided for @customerManagementRecordPaymentButton.
  ///
  /// In en, this message translates to:
  /// **'Record Payment'**
  String get customerManagementRecordPaymentButton;

  /// No description provided for @customerManagementPaymentHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment History'**
  String get customerManagementPaymentHistoryTitle;

  /// No description provided for @customerManagementNoCreditSales.
  ///
  /// In en, this message translates to:
  /// **'No credit sales'**
  String get customerManagementNoCreditSales;

  /// No description provided for @customerManagementNoPaymentHistory.
  ///
  /// In en, this message translates to:
  /// **'No payments recorded yet'**
  String get customerManagementNoPaymentHistory;

  /// No description provided for @receiptsScreenRecordPaymentAction.
  ///
  /// In en, this message translates to:
  /// **'Record Payment'**
  String get receiptsScreenRecordPaymentAction;

  /// No description provided for @creditStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get creditStatusOpen;

  /// No description provided for @creditStatusPartiallyPaid.
  ///
  /// In en, this message translates to:
  /// **'Partially Paid'**
  String get creditStatusPartiallyPaid;

  /// No description provided for @creditStatusPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get creditStatusPaid;

  /// No description provided for @creditStatusOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get creditStatusOverdue;

  /// No description provided for @creditStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get creditStatusExpired;

  /// No description provided for @creditStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get creditStatusCancelled;

  /// No description provided for @paymentScreenTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total: {amount}'**
  String paymentScreenTotalLabel(Object amount);

  /// No description provided for @paymentScreenRemainingLabel.
  ///
  /// In en, this message translates to:
  /// **'Remaining: {amount}'**
  String paymentScreenRemainingLabel(Object amount);

  /// No description provided for @paymentScreenAllPaid.
  ///
  /// In en, this message translates to:
  /// **'All paid'**
  String get paymentScreenAllPaid;

  /// No description provided for @paymentScreenRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get paymentScreenRemaining;

  /// No description provided for @paymentScreenOfAmount.
  ///
  /// In en, this message translates to:
  /// **'of {amount}'**
  String paymentScreenOfAmount(Object amount);

  /// No description provided for @paymentScreenCharge.
  ///
  /// In en, this message translates to:
  /// **'Charge'**
  String get paymentScreenCharge;

  /// No description provided for @paymentScreenSubmitting.
  ///
  /// In en, this message translates to:
  /// **'Submitting…'**
  String get paymentScreenSubmitting;

  /// No description provided for @paymentScreenInvoiceNumber.
  ///
  /// In en, this message translates to:
  /// **'Invoice #{number}'**
  String paymentScreenInvoiceNumber(Object number);

  /// No description provided for @paymentScreenWaitingNumber.
  ///
  /// In en, this message translates to:
  /// **'Waiting Number  #{number}'**
  String paymentScreenWaitingNumber(Object number);

  /// No description provided for @paymentScreenReceiptHeader.
  ///
  /// In en, this message translates to:
  /// **'KAKNNEA POS'**
  String get paymentScreenReceiptHeader;

  /// No description provided for @paymentScreenPayments.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get paymentScreenPayments;

  /// No description provided for @paymentScreenPrintReceipt.
  ///
  /// In en, this message translates to:
  /// **'Print Receipt'**
  String get paymentScreenPrintReceipt;

  /// No description provided for @paymentScreenEmailReceipt.
  ///
  /// In en, this message translates to:
  /// **'Email Receipt'**
  String get paymentScreenEmailReceipt;

  /// No description provided for @paymentScreenNewSale.
  ///
  /// In en, this message translates to:
  /// **'New Sale'**
  String get paymentScreenNewSale;

  /// No description provided for @paymentScreenPrinting.
  ///
  /// In en, this message translates to:
  /// **'Printing…'**
  String get paymentScreenPrinting;

  /// No description provided for @paymentScreenAutoPrintFailed.
  ///
  /// In en, this message translates to:
  /// **'Auto-print failed. Check the printer, then tap Print Receipt to try again.'**
  String get paymentScreenAutoPrintFailed;

  /// No description provided for @paymentScreenTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get paymentScreenTryAgain;

  /// No description provided for @paymentScreenTotalChanged.
  ///
  /// In en, this message translates to:
  /// **'The total changed to {total} — please review it and charge again.'**
  String paymentScreenTotalChanged(String total);

  /// No description provided for @paymentScreenWaitingTicketSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Payment succeeded, but waiting ticket was not saved: {error}'**
  String paymentScreenWaitingTicketSaveFailed(Object error);

  /// No description provided for @paymentScreenHeldTicketReleaseFailed.
  ///
  /// In en, this message translates to:
  /// **'Payment succeeded, but held ticket #{ticketId} could not be closed automatically — please delete it manually from Held Tickets.'**
  String paymentScreenHeldTicketReleaseFailed(Object ticketId);

  /// No description provided for @paymentScreenSaleFailed.
  ///
  /// In en, this message translates to:
  /// **'Sale failed: {error}'**
  String paymentScreenSaleFailed(Object error);

  /// No description provided for @itemManagementDeleteItemsTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete items'**
  String get itemManagementDeleteItemsTitle;

  /// No description provided for @itemManagementDeleteItemsMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected item(s)?'**
  String itemManagementDeleteItemsMessage(Object count);

  /// No description provided for @itemManagementItemsDeletedSuccess.
  ///
  /// In en, this message translates to:
  /// **'{count} item(s) deleted successfully.'**
  String itemManagementItemsDeletedSuccess(Object count);

  /// No description provided for @itemManagementFailedToDeleteItems.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete items: {error}'**
  String itemManagementFailedToDeleteItems(Object error);

  /// No description provided for @itemManagementAddItem.
  ///
  /// In en, this message translates to:
  /// **'Add Item'**
  String get itemManagementAddItem;

  /// No description provided for @itemManagementDeleteSelectedItemsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete selected items'**
  String get itemManagementDeleteSelectedItemsTooltip;

  /// No description provided for @itemManagementSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String itemManagementSelectedCount(Object count);

  /// No description provided for @itemManagementSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search items by name or SKU...'**
  String get itemManagementSearchHint;

  /// No description provided for @itemManagementSortByLabel.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get itemManagementSortByLabel;

  /// No description provided for @itemManagementSortPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get itemManagementSortPrice;

  /// No description provided for @itemManagementSortStock.
  ///
  /// In en, this message translates to:
  /// **'Stock'**
  String get itemManagementSortStock;

  /// No description provided for @itemManagementSortName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get itemManagementSortName;

  /// No description provided for @itemManagementStatusFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All statuses'**
  String get itemManagementStatusFilterAll;

  /// No description provided for @itemManagementCategoryFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All categories'**
  String get itemManagementCategoryFilterAll;

  /// No description provided for @itemManagementShowingCount.
  ///
  /// In en, this message translates to:
  /// **'Showing {shown} of {total}'**
  String itemManagementShowingCount(Object shown, Object total);

  /// No description provided for @itemManagementNoItemsFound.
  ///
  /// In en, this message translates to:
  /// **'No items found'**
  String get itemManagementNoItemsFound;

  /// No description provided for @itemManagementNoCategorySet.
  ///
  /// In en, this message translates to:
  /// **'No category set'**
  String get itemManagementNoCategorySet;

  /// No description provided for @itemManagementFirstPage.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get itemManagementFirstPage;

  /// No description provided for @itemManagementPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get itemManagementPreviousPage;

  /// No description provided for @itemManagementPageOfPages.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String itemManagementPageOfPages(Object current, Object total);

  /// No description provided for @itemManagementNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get itemManagementNextPage;

  /// No description provided for @itemManagementLastPage.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get itemManagementLastPage;

  /// No description provided for @itemManagementRangeOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{first}–{last} of {total}'**
  String itemManagementRangeOfTotal(Object first, Object last, Object total);

  /// No description provided for @itemManagementEmptyStateDescription.
  ///
  /// In en, this message translates to:
  /// **'Create and manage the items sold at the POS.'**
  String get itemManagementEmptyStateDescription;

  /// No description provided for @itemManagementProductImageTitle.
  ///
  /// In en, this message translates to:
  /// **'Product Image'**
  String get itemManagementProductImageTitle;

  /// No description provided for @itemManagementImageUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Image URL'**
  String get itemManagementImageUrlLabel;

  /// No description provided for @itemManagementUseUrl.
  ///
  /// In en, this message translates to:
  /// **'Use URL'**
  String get itemManagementUseUrl;

  /// No description provided for @itemManagementOrUploadFromDevice.
  ///
  /// In en, this message translates to:
  /// **'Or upload from device'**
  String get itemManagementOrUploadFromDevice;

  /// No description provided for @itemManagementUploadImage.
  ///
  /// In en, this message translates to:
  /// **'Upload Image'**
  String get itemManagementUploadImage;

  /// No description provided for @itemManagementImageUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Image upload failed'**
  String get itemManagementImageUploadFailed;

  /// No description provided for @itemManagementGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t generate a value'**
  String get itemManagementGenerateFailed;

  /// No description provided for @itemManagementGenerateSkuTooltip.
  ///
  /// In en, this message translates to:
  /// **'Generate SKU'**
  String get itemManagementGenerateSkuTooltip;

  /// No description provided for @itemManagementGenerateBarcodeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Generate barcode'**
  String get itemManagementGenerateBarcodeTooltip;

  /// No description provided for @itemManagementSkuRequired.
  ///
  /// In en, this message translates to:
  /// **'SKU is required'**
  String get itemManagementSkuRequired;

  /// No description provided for @itemManagementBarcodeRequired.
  ///
  /// In en, this message translates to:
  /// **'Barcode is required'**
  String get itemManagementBarcodeRequired;

  /// No description provided for @itemManagementKhmerNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Khmer name is required'**
  String get itemManagementKhmerNameRequired;

  /// No description provided for @itemManagementPleaseSelectCategory.
  ///
  /// In en, this message translates to:
  /// **'Please select a category'**
  String get itemManagementPleaseSelectCategory;

  /// No description provided for @itemManagementItemUpdated.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" updated'**
  String itemManagementItemUpdated(Object name);

  /// No description provided for @itemManagementItemCreated.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" created'**
  String itemManagementItemCreated(Object name);

  /// No description provided for @itemManagementFailedToSave.
  ///
  /// In en, this message translates to:
  /// **'Failed to save: {error}'**
  String itemManagementFailedToSave(Object error);

  /// No description provided for @itemManagementModifiersNotUpdated.
  ///
  /// In en, this message translates to:
  /// **'Item saved, but modifiers were not updated: {error}'**
  String itemManagementModifiersNotUpdated(Object error);

  /// No description provided for @itemManagementEditItemTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Item'**
  String get itemManagementEditItemTitle;

  /// No description provided for @itemManagementNewItemTitle.
  ///
  /// In en, this message translates to:
  /// **'New Item'**
  String get itemManagementNewItemTitle;

  /// No description provided for @itemManagementSectionBasicInfo.
  ///
  /// In en, this message translates to:
  /// **'Basic Info'**
  String get itemManagementSectionBasicInfo;

  /// No description provided for @itemManagementSelectCategoryHint.
  ///
  /// In en, this message translates to:
  /// **'Select a category'**
  String get itemManagementSelectCategoryHint;

  /// No description provided for @itemManagementSectionDescriptionOptional.
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get itemManagementSectionDescriptionOptional;

  /// No description provided for @itemManagementDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Additional details visible in POS ticket'**
  String get itemManagementDescriptionHint;

  /// No description provided for @itemManagementSectionPricing.
  ///
  /// In en, this message translates to:
  /// **'Pricing'**
  String get itemManagementSectionPricing;

  /// No description provided for @itemManagementSellPriceLabel.
  ///
  /// In en, this message translates to:
  /// **'Sell Price *'**
  String get itemManagementSellPriceLabel;

  /// No description provided for @itemManagementInvalidNumber.
  ///
  /// In en, this message translates to:
  /// **'Invalid number'**
  String get itemManagementInvalidNumber;

  /// No description provided for @itemManagementSectionInventory.
  ///
  /// In en, this message translates to:
  /// **'Inventory'**
  String get itemManagementSectionInventory;

  /// No description provided for @itemManagementTrackInventoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Track inventory'**
  String get itemManagementTrackInventoryTitle;

  /// No description provided for @itemManagementManageStockQuantitySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage stock quantity'**
  String get itemManagementManageStockQuantitySubtitle;

  /// No description provided for @itemManagementPurchasableTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow purchasing from supplier'**
  String get itemManagementPurchasableTitle;

  /// No description provided for @itemManagementPurchasableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Can be added to a Purchase Order'**
  String get itemManagementPurchasableSubtitle;

  /// No description provided for @itemManagementInitialStockLabel.
  ///
  /// In en, this message translates to:
  /// **'Initial Stock'**
  String get itemManagementInitialStockLabel;

  /// No description provided for @itemManagementLowStockAlertLabel.
  ///
  /// In en, this message translates to:
  /// **'Low Stock Alert'**
  String get itemManagementLowStockAlertLabel;

  /// No description provided for @itemManagementSectionStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get itemManagementSectionStatus;

  /// No description provided for @itemManagementProductAvailableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Product is available for sale'**
  String get itemManagementProductAvailableSubtitle;

  /// No description provided for @itemManagementSellableTitle.
  ///
  /// In en, this message translates to:
  /// **'Sellable'**
  String get itemManagementSellableTitle;

  /// No description provided for @itemManagementCanBeSoldInPosSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Can be sold in POS'**
  String get itemManagementCanBeSoldInPosSubtitle;

  /// No description provided for @itemManagementSectionModifiers.
  ///
  /// In en, this message translates to:
  /// **'Modifiers'**
  String get itemManagementSectionModifiers;

  /// No description provided for @itemManagementNoModifiersYet.
  ///
  /// In en, this message translates to:
  /// **'No modifiers yet. Create one from Modifiers management first.'**
  String get itemManagementNoModifiersYet;

  /// No description provided for @itemManagementNoOptions.
  ///
  /// In en, this message translates to:
  /// **'No options'**
  String get itemManagementNoOptions;

  /// No description provided for @itemManagementSectionImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get itemManagementSectionImage;

  /// No description provided for @itemManagementSavingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get itemManagementSavingEllipsis;

  /// No description provided for @itemManagementUpdateItem.
  ///
  /// In en, this message translates to:
  /// **'Update Item'**
  String get itemManagementUpdateItem;

  /// No description provided for @itemManagementCreateItem.
  ///
  /// In en, this message translates to:
  /// **'Create Item'**
  String get itemManagementCreateItem;

  /// No description provided for @employeeManagementTitle.
  ///
  /// In en, this message translates to:
  /// **'Employee List'**
  String get employeeManagementTitle;

  /// No description provided for @employeeManagementDeleteDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete employees'**
  String get employeeManagementDeleteDialogTitle;

  /// No description provided for @employeeManagementDeleteDialogMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected employee(s)?'**
  String employeeManagementDeleteDialogMessage(Object count);

  /// No description provided for @employeeManagementDeleteSuccess.
  ///
  /// In en, this message translates to:
  /// **'{count} employee(s) deleted successfully.'**
  String employeeManagementDeleteSuccess(Object count);

  /// No description provided for @employeeManagementDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete employees: {error}'**
  String employeeManagementDeleteFailed(Object error);

  /// No description provided for @employeeManagementAddEmployee.
  ///
  /// In en, this message translates to:
  /// **'ADD EMPLOYEE'**
  String get employeeManagementAddEmployee;

  /// No description provided for @employeeManagementDeleteSelectedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete selected employees'**
  String get employeeManagementDeleteSelectedTooltip;

  /// No description provided for @employeeManagementSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String employeeManagementSelectedCount(Object count);

  /// No description provided for @employeeManagementSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search employees...'**
  String get employeeManagementSearchHint;

  /// No description provided for @employeeManagementStatusFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All statuses'**
  String get employeeManagementStatusFilterAll;

  /// No description provided for @employeeManagementSortByLabel.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get employeeManagementSortByLabel;

  /// No description provided for @employeeManagementSortSalary.
  ///
  /// In en, this message translates to:
  /// **'Salary'**
  String get employeeManagementSortSalary;

  /// No description provided for @employeeManagementEmployeesHeader.
  ///
  /// In en, this message translates to:
  /// **'Employees'**
  String get employeeManagementEmployeesHeader;

  /// No description provided for @employeeManagementShowingCount.
  ///
  /// In en, this message translates to:
  /// **'Showing {shown} of {total}'**
  String employeeManagementShowingCount(Object shown, Object total);

  /// No description provided for @employeeManagementNoEmployeesFound.
  ///
  /// In en, this message translates to:
  /// **'No employees found'**
  String get employeeManagementNoEmployeesFound;

  /// No description provided for @employeeManagementNoPositionSet.
  ///
  /// In en, this message translates to:
  /// **'No position set'**
  String get employeeManagementNoPositionSet;

  /// No description provided for @employeeManagementRangeOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{first}–{last} of {total}'**
  String employeeManagementRangeOfTotal(
      Object first, Object last, Object total);

  /// No description provided for @employeeManagementFirstPage.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get employeeManagementFirstPage;

  /// No description provided for @employeeManagementPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get employeeManagementPreviousPage;

  /// No description provided for @employeeManagementPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String employeeManagementPageOf(Object current, Object total);

  /// No description provided for @employeeManagementNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get employeeManagementNextPage;

  /// No description provided for @employeeManagementLastPage.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get employeeManagementLastPage;

  /// No description provided for @employeeManagementEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Employee'**
  String get employeeManagementEmptyTitle;

  /// No description provided for @employeeManagementEmptyDescription.
  ///
  /// In en, this message translates to:
  /// **'Create sets of options that can be applied to employees.'**
  String get employeeManagementEmptyDescription;

  /// No description provided for @modifierManagementTitle.
  ///
  /// In en, this message translates to:
  /// **'Modifiers'**
  String get modifierManagementTitle;

  /// No description provided for @modifierManagementDeleteDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete modifiers'**
  String get modifierManagementDeleteDialogTitle;

  /// No description provided for @modifierManagementDeleteDialogMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected modifier(s)?'**
  String modifierManagementDeleteDialogMessage(Object count);

  /// No description provided for @modifierManagementDeleteSuccess.
  ///
  /// In en, this message translates to:
  /// **'{count} modifier(s) deleted successfully.'**
  String modifierManagementDeleteSuccess(Object count);

  /// No description provided for @modifierManagementDeleteFailedDefault.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete modifiers.'**
  String get modifierManagementDeleteFailedDefault;

  /// No description provided for @modifierManagementEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Item modifiers'**
  String get modifierManagementEmptyTitle;

  /// No description provided for @modifierManagementEmptyDescription.
  ///
  /// In en, this message translates to:
  /// **'Create sets of options that can be applied to items.'**
  String get modifierManagementEmptyDescription;

  /// No description provided for @modifierManagementAddModifier.
  ///
  /// In en, this message translates to:
  /// **'ADD MODIFIER'**
  String get modifierManagementAddModifier;

  /// No description provided for @modifierManagementDeleteSelectedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete selected modifiers'**
  String get modifierManagementDeleteSelectedTooltip;

  /// No description provided for @modifierManagementSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String modifierManagementSelectedCount(Object count);

  /// No description provided for @modifierManagementSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search modifiers...'**
  String get modifierManagementSearchHint;

  /// No description provided for @modifierManagementFilterRequiredAll.
  ///
  /// In en, this message translates to:
  /// **'Required: All'**
  String get modifierManagementFilterRequiredAll;

  /// No description provided for @modifierManagementFilterMultiAll.
  ///
  /// In en, this message translates to:
  /// **'Multiple: All'**
  String get modifierManagementFilterMultiAll;

  /// No description provided for @modifierManagementFilterMulti.
  ///
  /// In en, this message translates to:
  /// **'Allow multiple'**
  String get modifierManagementFilterMulti;

  /// No description provided for @modifierManagementFilterSingle.
  ///
  /// In en, this message translates to:
  /// **'Single choice'**
  String get modifierManagementFilterSingle;

  /// No description provided for @modifierManagementSectionHeader.
  ///
  /// In en, this message translates to:
  /// **'Modifier'**
  String get modifierManagementSectionHeader;

  /// No description provided for @modifierManagementShowingCount.
  ///
  /// In en, this message translates to:
  /// **'Showing {shown} of {total}'**
  String modifierManagementShowingCount(Object shown, Object total);

  /// No description provided for @modifierManagementNoModifiersFound.
  ///
  /// In en, this message translates to:
  /// **'No modifiers found'**
  String get modifierManagementNoModifiersFound;

  /// No description provided for @modifierManagementNoOptions.
  ///
  /// In en, this message translates to:
  /// **'No options'**
  String get modifierManagementNoOptions;

  /// No description provided for @modifierManagementApplyToProductsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Apply to products'**
  String get modifierManagementApplyToProductsTooltip;

  /// No description provided for @modifierManagementProductsUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated products for \"{name}\".'**
  String modifierManagementProductsUpdated(Object name);

  /// No description provided for @modifierManagementRangeOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{first}–{last} of {total}'**
  String modifierManagementRangeOfTotal(
      Object first, Object last, Object total);

  /// No description provided for @modifierManagementFirstPage.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get modifierManagementFirstPage;

  /// No description provided for @modifierManagementPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get modifierManagementPreviousPage;

  /// No description provided for @modifierManagementPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String modifierManagementPageOf(Object current, Object total);

  /// No description provided for @modifierManagementNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get modifierManagementNextPage;

  /// No description provided for @modifierManagementLastPage.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get modifierManagementLastPage;

  /// No description provided for @modifierProductAssignmentSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Search failed: {error}'**
  String modifierProductAssignmentSearchFailed(Object error);

  /// No description provided for @modifierProductAssignmentTitle.
  ///
  /// In en, this message translates to:
  /// **'Apply \"{groupName}\" to products'**
  String modifierProductAssignmentTitle(Object groupName);

  /// No description provided for @modifierProductAssignmentDescription.
  ///
  /// In en, this message translates to:
  /// **'Customers will be able to choose from this modifier whenever a checked product is added to the cart.'**
  String get modifierProductAssignmentDescription;

  /// No description provided for @modifierProductAssignmentSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} product(s) selected'**
  String modifierProductAssignmentSelectedCount(Object count);

  /// No description provided for @modifierProductAssignmentNoProducts.
  ///
  /// In en, this message translates to:
  /// **'No products found'**
  String get modifierProductAssignmentNoProducts;

  /// No description provided for @openTicketPageEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No held tickets'**
  String get openTicketPageEmptyTitle;

  /// No description provided for @openTicketPageEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tap \"Hold\" on the POS screen to save a sale here'**
  String get openTicketPageEmptySubtitle;

  /// No description provided for @openTicketPageTicketNumber.
  ///
  /// In en, this message translates to:
  /// **'Ticket #{number}'**
  String openTicketPageTicketNumber(Object number);

  /// No description provided for @openTicketPageItemCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String openTicketPageItemCount(Object count);

  /// No description provided for @openTicketPageJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get openTicketPageJustNow;

  /// No description provided for @openTicketPageMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m ago'**
  String openTicketPageMinutesAgo(Object minutes);

  /// No description provided for @openTicketPageHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{hours}h ago'**
  String openTicketPageHoursAgo(Object hours);

  /// No description provided for @openTicketPageDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days}d ago'**
  String openTicketPageDaysAgo(Object days);

  /// No description provided for @openTicketPageRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get openTicketPageRestore;

  /// No description provided for @openTicketPageCombineTables.
  ///
  /// In en, this message translates to:
  /// **'Combine Tables'**
  String get openTicketPageCombineTables;

  /// No description provided for @openTicketPageCombineTablesHint.
  ///
  /// In en, this message translates to:
  /// **'Select 2 or more tables to pay together'**
  String get openTicketPageCombineTablesHint;

  /// No description provided for @openTicketPagePayCombinedButton.
  ///
  /// In en, this message translates to:
  /// **'Pay Combined ({count})'**
  String openTicketPagePayCombinedButton(Object count);

  /// No description provided for @openTicketPageCreditCombinedButton.
  ///
  /// In en, this message translates to:
  /// **'Credit Combined ({count})'**
  String openTicketPageCreditCombinedButton(Object count);

  /// No description provided for @paginationFirstPage.
  ///
  /// In en, this message translates to:
  /// **'First page'**
  String get paginationFirstPage;

  /// No description provided for @paginationLastPage.
  ///
  /// In en, this message translates to:
  /// **'Last page'**
  String get paginationLastPage;

  /// No description provided for @paginationNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get paginationNextPage;

  /// No description provided for @paginationPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String paginationPageOf(Object current, Object total);

  /// No description provided for @paginationPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get paginationPreviousPage;

  /// No description provided for @paginationRangeOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{first}–{last} of {total}'**
  String paginationRangeOfTotal(Object first, Object last, Object total);

  /// No description provided for @paginationShowingOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Showing {shown} of {total}'**
  String paginationShowingOfTotal(Object shown, Object total);

  /// No description provided for @permissionScreenEmpty.
  ///
  /// In en, this message translates to:
  /// **'No permissions found'**
  String get permissionScreenEmpty;

  /// No description provided for @permissionScreenListHeader.
  ///
  /// In en, this message translates to:
  /// **'Permission List'**
  String get permissionScreenListHeader;

  /// No description provided for @permissionScreenNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching permissions found'**
  String get permissionScreenNoMatch;

  /// No description provided for @permissionScreenSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search permissions...'**
  String get permissionScreenSearchHint;

  /// No description provided for @permissionScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get permissionScreenTitle;

  /// No description provided for @phoneScanScreenBarcodeSent.
  ///
  /// In en, this message translates to:
  /// **'{value} sent to POS'**
  String phoneScanScreenBarcodeSent(Object value);

  /// No description provided for @phoneScanScreenConnectButton.
  ///
  /// In en, this message translates to:
  /// **'Connect to POS'**
  String get phoneScanScreenConnectButton;

  /// No description provided for @phoneScanScreenConnectedReady.
  ///
  /// In en, this message translates to:
  /// **'Connected — point the camera at a 1D barcode'**
  String get phoneScanScreenConnectedReady;

  /// No description provided for @phoneScanScreenConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not connect. Check the server URL, Wi-Fi and code.'**
  String get phoneScanScreenConnectFailed;

  /// No description provided for @phoneScanScreenConnectHeadline.
  ///
  /// In en, this message translates to:
  /// **'Connect this phone to the active POS'**
  String get phoneScanScreenConnectHeadline;

  /// No description provided for @phoneScanScreenConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get phoneScanScreenConnecting;

  /// No description provided for @phoneScanScreenConnectSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The phone and POS must use the same Wi-Fi and backend server.'**
  String get phoneScanScreenConnectSubtitle;

  /// No description provided for @phoneScanScreenDetectedSending.
  ///
  /// In en, this message translates to:
  /// **'{value} detected — sending to POS'**
  String phoneScanScreenDetectedSending(Object value);

  /// No description provided for @phoneScanScreenDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get phoneScanScreenDisconnected;

  /// No description provided for @phoneScanScreenDisconnectTooltip.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get phoneScanScreenDisconnectTooltip;

  /// No description provided for @phoneScanScreenEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Enter the 8-character code shown on the POS'**
  String get phoneScanScreenEnterCode;

  /// No description provided for @phoneScanScreenFlashlight.
  ///
  /// In en, this message translates to:
  /// **'Flashlight'**
  String get phoneScanScreenFlashlight;

  /// No description provided for @phoneScanScreenLastBarcode.
  ///
  /// In en, this message translates to:
  /// **'Last barcode: {barcode}'**
  String phoneScanScreenLastBarcode(Object barcode);

  /// No description provided for @phoneScanScreenPosEndedSession.
  ///
  /// In en, this message translates to:
  /// **'The POS ended this scanner session'**
  String get phoneScanScreenPosEndedSession;

  /// No description provided for @phoneScanScreenReadyToScan.
  ///
  /// In en, this message translates to:
  /// **'Ready to scan'**
  String get phoneScanScreenReadyToScan;

  /// No description provided for @phoneScanScreenRelayError.
  ///
  /// In en, this message translates to:
  /// **'Scanner relay error'**
  String get phoneScanScreenRelayError;

  /// No description provided for @phoneScanScreenServerUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'POS server URL'**
  String get phoneScanScreenServerUrlLabel;

  /// No description provided for @phoneScanScreenSessionCodeHint.
  ///
  /// In en, this message translates to:
  /// **'Example: 7KMX4P2R'**
  String get phoneScanScreenSessionCodeHint;

  /// No description provided for @phoneScanScreenSessionCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'POS session code'**
  String get phoneScanScreenSessionCodeLabel;

  /// No description provided for @phoneScanScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Phone 1D Scanner'**
  String get phoneScanScreenTitle;

  /// No description provided for @posDrawerAddCustomer.
  ///
  /// In en, this message translates to:
  /// **'Add Customer'**
  String get posDrawerAddCustomer;

  /// No description provided for @posDrawerAddItem.
  ///
  /// In en, this message translates to:
  /// **'Add Item'**
  String get posDrawerAddItem;

  /// No description provided for @posDrawerAddTable.
  ///
  /// In en, this message translates to:
  /// **'Add Table'**
  String get posDrawerAddTable;

  /// No description provided for @posDrawerCustomerList.
  ///
  /// In en, this message translates to:
  /// **'Customer List'**
  String get posDrawerCustomerList;

  /// No description provided for @posDrawerEmployees.
  ///
  /// In en, this message translates to:
  /// **'Employees'**
  String get posDrawerEmployees;

  /// No description provided for @posDrawerEmployeesList.
  ///
  /// In en, this message translates to:
  /// **'Employees List'**
  String get posDrawerEmployeesList;

  /// No description provided for @posDrawerHeldTickets.
  ///
  /// In en, this message translates to:
  /// **'Held Tickets'**
  String get posDrawerHeldTickets;

  /// No description provided for @posDrawerHeldTicketsColumnTicket.
  ///
  /// In en, this message translates to:
  /// **'Ticket #'**
  String get posDrawerHeldTicketsColumnTicket;

  /// No description provided for @posDrawerInventoryCounts.
  ///
  /// In en, this message translates to:
  /// **'Inventory Counts'**
  String get posDrawerInventoryCounts;

  /// No description provided for @posDrawerInventoryHistory.
  ///
  /// In en, this message translates to:
  /// **'Inventory History'**
  String get posDrawerInventoryHistory;

  /// No description provided for @posDrawerInventoryManagement.
  ///
  /// In en, this message translates to:
  /// **'Inventory Management'**
  String get posDrawerInventoryManagement;

  /// No description provided for @posDrawerInventoryValuation.
  ///
  /// In en, this message translates to:
  /// **'Inventory Valuation'**
  String get posDrawerInventoryValuation;

  /// No description provided for @posDrawerDailyPurchases.
  ///
  /// In en, this message translates to:
  /// **'Daily Purchases'**
  String get posDrawerDailyPurchases;

  /// No description provided for @dailyPurchasesShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get dailyPurchasesShowAll;

  /// No description provided for @dailyPurchasesCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Purchases'**
  String get dailyPurchasesCountLabel;

  /// No description provided for @dailyPurchasesAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Purchase'**
  String get dailyPurchasesAdd;

  /// No description provided for @dailyPurchasesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Purchase'**
  String get dailyPurchasesEdit;

  /// No description provided for @dailyPurchasesDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get dailyPurchasesDate;

  /// No description provided for @dailyPurchasesItemName.
  ///
  /// In en, this message translates to:
  /// **'Item name'**
  String get dailyPurchasesItemName;

  /// No description provided for @dailyPurchasesQuantity.
  ///
  /// In en, this message translates to:
  /// **'Qty'**
  String get dailyPurchasesQuantity;

  /// No description provided for @dailyPurchasesUnit.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get dailyPurchasesUnit;

  /// No description provided for @dailyPurchasesUnitPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get dailyPurchasesUnitPrice;

  /// No description provided for @dailyPurchasesTotalPrice.
  ///
  /// In en, this message translates to:
  /// **'Total price'**
  String get dailyPurchasesTotalPrice;

  /// No description provided for @dailyPurchasesNote.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get dailyPurchasesNote;

  /// No description provided for @dailyPurchasesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No purchases for this period'**
  String get dailyPurchasesEmpty;

  /// No description provided for @dailyPurchasesTotalSpent.
  ///
  /// In en, this message translates to:
  /// **'Total spent'**
  String get dailyPurchasesTotalSpent;

  /// No description provided for @dailyPurchasesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} purchases'**
  String dailyPurchasesCount(int count);

  /// No description provided for @dailyPurchasesDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this purchase?'**
  String get dailyPurchasesDeleteTitle;

  /// No description provided for @dailyPurchasesDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'{item} will be removed from the list and the totals.'**
  String dailyPurchasesDeleteConfirm(String item);

  /// No description provided for @dailyPurchasesSaved.
  ///
  /// In en, this message translates to:
  /// **'Purchase saved'**
  String get dailyPurchasesSaved;

  /// No description provided for @dailyPurchasesNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the item name'**
  String get dailyPurchasesNameRequired;

  /// No description provided for @dailyPurchasesQtyInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a quantity above 0'**
  String get dailyPurchasesQtyInvalid;

  /// No description provided for @dailyPurchasesPriceInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a price (0 or more)'**
  String get dailyPurchasesPriceInvalid;

  /// No description provided for @posDrawerInventorySummary.
  ///
  /// In en, this message translates to:
  /// **'Inventory Summary'**
  String get posDrawerInventorySummary;

  /// No description provided for @inventorySummaryPurchaseOrders.
  ///
  /// In en, this message translates to:
  /// **'Purchase Orders'**
  String get inventorySummaryPurchaseOrders;

  /// No description provided for @inventorySummaryOrderedValue.
  ///
  /// In en, this message translates to:
  /// **'Ordered value'**
  String get inventorySummaryOrderedValue;

  /// No description provided for @inventorySummaryGoodsReceived.
  ///
  /// In en, this message translates to:
  /// **'Goods Received'**
  String get inventorySummaryGoodsReceived;

  /// No description provided for @inventorySummaryReceivedValue.
  ///
  /// In en, this message translates to:
  /// **'Received value'**
  String get inventorySummaryReceivedValue;

  /// No description provided for @inventorySummaryStockIn.
  ///
  /// In en, this message translates to:
  /// **'Stock in'**
  String get inventorySummaryStockIn;

  /// No description provided for @inventorySummaryStockOut.
  ///
  /// In en, this message translates to:
  /// **'Stock out'**
  String get inventorySummaryStockOut;

  /// No description provided for @inventorySummaryNetChange.
  ///
  /// In en, this message translates to:
  /// **'Net change'**
  String get inventorySummaryNetChange;

  /// No description provided for @inventorySummaryMovements.
  ///
  /// In en, this message translates to:
  /// **'Movements'**
  String get inventorySummaryMovements;

  /// No description provided for @inventorySummaryByType.
  ///
  /// In en, this message translates to:
  /// **'By movement type'**
  String get inventorySummaryByType;

  /// No description provided for @inventorySummaryByDay.
  ///
  /// In en, this message translates to:
  /// **'Purchases by day'**
  String get inventorySummaryByDay;

  /// No description provided for @inventorySummaryOrders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get inventorySummaryOrders;

  /// No description provided for @inventorySummaryReceipts.
  ///
  /// In en, this message translates to:
  /// **'Receipts'**
  String get inventorySummaryReceipts;

  /// No description provided for @inventorySummaryModeSupplier.
  ///
  /// In en, this message translates to:
  /// **'Supplier'**
  String get inventorySummaryModeSupplier;

  /// No description provided for @inventorySummaryModeSupplierDaily.
  ///
  /// In en, this message translates to:
  /// **'Supplier + Daily purchases'**
  String get inventorySummaryModeSupplierDaily;

  /// No description provided for @inventorySummaryDailyPurchases.
  ///
  /// In en, this message translates to:
  /// **'Daily Purchases'**
  String get inventorySummaryDailyPurchases;

  /// No description provided for @inventorySummaryDailyTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get inventorySummaryDailyTotal;

  /// No description provided for @inventorySummaryTotalPurchases.
  ///
  /// In en, this message translates to:
  /// **'Total purchases'**
  String get inventorySummaryTotalPurchases;

  /// No description provided for @inventorySummaryTotalPurchasesSub.
  ///
  /// In en, this message translates to:
  /// **'Received {supplier} + Daily {daily}'**
  String inventorySummaryTotalPurchasesSub(String supplier, String daily);

  /// No description provided for @inventorySummaryDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get inventorySummaryDaily;

  /// No description provided for @posDrawerItemList.
  ///
  /// In en, this message translates to:
  /// **'Item List'**
  String get posDrawerItemList;

  /// No description provided for @posDrawerLogoutConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to logout?'**
  String get posDrawerLogoutConfirm;

  /// No description provided for @posDrawerModifiers.
  ///
  /// In en, this message translates to:
  /// **'Modifiers'**
  String get posDrawerModifiers;

  /// No description provided for @posDrawerOnlineStatus.
  ///
  /// In en, this message translates to:
  /// **'Online · Cashier'**
  String get posDrawerOnlineStatus;

  /// No description provided for @posDrawerPermission.
  ///
  /// In en, this message translates to:
  /// **'Permission'**
  String get posDrawerPermission;

  /// No description provided for @posDrawerProductions.
  ///
  /// In en, this message translates to:
  /// **'Productions'**
  String get posDrawerProductions;

  /// No description provided for @posDrawerPurchaseOrders.
  ///
  /// In en, this message translates to:
  /// **'Purchase Orders'**
  String get posDrawerPurchaseOrders;

  /// No description provided for @posDrawerRegister.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get posDrawerRegister;

  /// No description provided for @posDrawerRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get posDrawerRole;

  /// No description provided for @posDrawerSalesByCashier.
  ///
  /// In en, this message translates to:
  /// **'Sales by Cashier'**
  String get posDrawerSalesByCashier;

  /// No description provided for @posDrawerSalesByModifier.
  ///
  /// In en, this message translates to:
  /// **'Sales by Modifier'**
  String get posDrawerSalesByModifier;

  /// No description provided for @posDrawerStockAdjustments.
  ///
  /// In en, this message translates to:
  /// **'Stock Adjustments'**
  String get posDrawerStockAdjustments;

  /// No description provided for @posDrawerStockLookup.
  ///
  /// In en, this message translates to:
  /// **'Stock Lookup'**
  String get posDrawerStockLookup;

  /// No description provided for @posDrawerStoreName.
  ///
  /// In en, this message translates to:
  /// **'Kaknnea Store'**
  String get posDrawerStoreName;

  /// No description provided for @posDrawerSuppliers.
  ///
  /// In en, this message translates to:
  /// **'Suppliers'**
  String get posDrawerSuppliers;

  /// No description provided for @posDrawerTableList.
  ///
  /// In en, this message translates to:
  /// **'Table List'**
  String get posDrawerTableList;

  /// No description provided for @posDrawerTransferOrders.
  ///
  /// In en, this message translates to:
  /// **'Transfer Orders'**
  String get posDrawerTransferOrders;

  /// No description provided for @posDrawerUnits.
  ///
  /// In en, this message translates to:
  /// **'Units'**
  String get posDrawerUnits;

  /// No description provided for @posDrawerUserAccount.
  ///
  /// In en, this message translates to:
  /// **'User Account'**
  String get posDrawerUserAccount;

  /// No description provided for @posSettingsScreenAlertEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Alert email (optional)'**
  String get posSettingsScreenAlertEmailLabel;

  /// No description provided for @posSettingsScreenAutoPrint.
  ///
  /// In en, this message translates to:
  /// **'Auto-print after payment'**
  String get posSettingsScreenAutoPrint;

  /// No description provided for @posSettingsScreenCashRounding.
  ///
  /// In en, this message translates to:
  /// **'Cash Rounding'**
  String get posSettingsScreenCashRounding;

  /// No description provided for @posSettingsScreenColumns.
  ///
  /// In en, this message translates to:
  /// **'Columns'**
  String get posSettingsScreenColumns;

  /// No description provided for @posSettingsScreenDefaultLayout.
  ///
  /// In en, this message translates to:
  /// **'Default layout'**
  String get posSettingsScreenDefaultLayout;

  /// No description provided for @posSettingsScreenDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get posSettingsScreenDiscount;

  /// No description provided for @posSettingsScreenEnableFavorites.
  ///
  /// In en, this message translates to:
  /// **'Enable favorites'**
  String get posSettingsScreenEnableFavorites;

  /// No description provided for @posSettingsScreenEnableKitchenDisplay.
  ///
  /// In en, this message translates to:
  /// **'Enable kitchen display'**
  String get posSettingsScreenEnableKitchenDisplay;

  /// No description provided for @posSettingsScreenKitchenDisplay.
  ///
  /// In en, this message translates to:
  /// **'Kitchen Display'**
  String get posSettingsScreenKitchenDisplay;

  /// No description provided for @posSettingsScreenKitchenPrinterLabel.
  ///
  /// In en, this message translates to:
  /// **'Kitchen printer name/IP'**
  String get posSettingsScreenKitchenPrinterLabel;

  /// No description provided for @posSettingsScreenKitchenSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Send orders to kitchen printer'**
  String get posSettingsScreenKitchenSubtitle;

  /// No description provided for @posSettingsScreenLowStockAlert.
  ///
  /// In en, this message translates to:
  /// **'Low stock alert'**
  String get posSettingsScreenLowStockAlert;

  /// No description provided for @posSettingsScreenLoyalty.
  ///
  /// In en, this message translates to:
  /// **'Loyalty'**
  String get posSettingsScreenLoyalty;

  /// No description provided for @posSettingsScreenLoyaltyEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable loyalty points'**
  String get posSettingsScreenLoyaltyEnabled;

  /// No description provided for @posSettingsScreenLoyaltyEnabledSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Turns off earning and redemption everywhere in the POS without losing any existing balances or history'**
  String get posSettingsScreenLoyaltyEnabledSubtitle;

  /// No description provided for @posSettingsScreenLoyaltyEarnRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Currency units per 1 point earned'**
  String get posSettingsScreenLoyaltyEarnRateLabel;

  /// No description provided for @posSettingsScreenLoyaltyMinRedeemLabel.
  ///
  /// In en, this message translates to:
  /// **'Minimum points balance required to redeem any reward'**
  String get posSettingsScreenLoyaltyMinRedeemLabel;

  /// No description provided for @posSettingsScreenLoyaltyCombinedRedeemLabel.
  ///
  /// In en, this message translates to:
  /// **'Allow loyalty on combined-table payments'**
  String get posSettingsScreenLoyaltyCombinedRedeemLabel;

  /// No description provided for @posSettingsScreenLoyaltyCombinedRedeemSubtitle.
  ///
  /// In en, this message translates to:
  /// **'When off, paying several tables together never shows a customer/reward step and never earns points, even if a table already has a customer'**
  String get posSettingsScreenLoyaltyCombinedRedeemSubtitle;

  /// No description provided for @posSettingsScreenPaperWidth.
  ///
  /// In en, this message translates to:
  /// **'Paper width (mm)'**
  String get posSettingsScreenPaperWidth;

  /// No description provided for @posSettingsScreenPinFavoriteProducts.
  ///
  /// In en, this message translates to:
  /// **'Pin favourite products'**
  String get posSettingsScreenPinFavoriteProducts;

  /// No description provided for @posSettingsScreenPinSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Cashier must enter PIN on launch'**
  String get posSettingsScreenPinSubtitle;

  /// No description provided for @posSettingsScreenQuickPresets.
  ///
  /// In en, this message translates to:
  /// **'Quick presets: {presets}'**
  String posSettingsScreenQuickPresets(Object presets);

  /// No description provided for @posSettingsScreenRequireDiscountReason.
  ///
  /// In en, this message translates to:
  /// **'Require reason for discount'**
  String get posSettingsScreenRequireDiscountReason;

  /// No description provided for @posSettingsScreenRequirePin.
  ///
  /// In en, this message translates to:
  /// **'Require PIN to open POS'**
  String get posSettingsScreenRequirePin;

  /// No description provided for @posSettingsScreenRoundingInterval.
  ///
  /// In en, this message translates to:
  /// **'Rounding interval'**
  String get posSettingsScreenRoundingInterval;

  /// No description provided for @posSettingsScreenRoundingMode.
  ///
  /// In en, this message translates to:
  /// **'Rounding mode'**
  String get posSettingsScreenRoundingMode;

  /// No description provided for @posSettingsScreenSaleScreen.
  ///
  /// In en, this message translates to:
  /// **'Sale Screen'**
  String get posSettingsScreenSaleScreen;

  /// No description provided for @posSettingsScreenSaveAll.
  ///
  /// In en, this message translates to:
  /// **'Save All Settings'**
  String get posSettingsScreenSaveAll;

  /// No description provided for @posSettingsScreenSaveAllTooltip.
  ///
  /// In en, this message translates to:
  /// **'Save all settings'**
  String get posSettingsScreenSaveAllTooltip;

  /// No description provided for @posSettingsScreenSaved.
  ///
  /// In en, this message translates to:
  /// **'POS settings saved'**
  String get posSettingsScreenSaved;

  /// No description provided for @posSettingsScreenSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save: {error}'**
  String posSettingsScreenSaveFailed(Object error);

  /// No description provided for @posSettingsScreenSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get posSettingsScreenSaving;

  /// No description provided for @posSettingsScreenSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get posSettingsScreenSecurity;

  /// No description provided for @posSettingsScreenShowBarcodes.
  ///
  /// In en, this message translates to:
  /// **'Show barcodes'**
  String get posSettingsScreenShowBarcodes;

  /// No description provided for @posSettingsScreenShowCustomerInfo.
  ///
  /// In en, this message translates to:
  /// **'Show customer info'**
  String get posSettingsScreenShowCustomerInfo;

  /// No description provided for @posSettingsScreenShowNewOrderButton.
  ///
  /// In en, this message translates to:
  /// **'Show \"New order\" button on table sessions'**
  String get posSettingsScreenShowNewOrderButton;

  /// No description provided for @posSettingsScreenShowNewOrderButtonHint.
  ///
  /// In en, this message translates to:
  /// **'The + button on an occupied table\'s Held Tickets card that starts another order for that table. Off by default; this device only.'**
  String get posSettingsScreenShowNewOrderButtonHint;

  /// No description provided for @posSettingsScreenStockAlerts.
  ///
  /// In en, this message translates to:
  /// **'Stock Alerts'**
  String get posSettingsScreenStockAlerts;

  /// No description provided for @posSettingsScreenTableSessions.
  ///
  /// In en, this message translates to:
  /// **'Table Sessions'**
  String get posSettingsScreenTableSessions;

  /// No description provided for @receiptsScreenBaseWithUnit.
  ///
  /// In en, this message translates to:
  /// **'Base: {amount}/{unit}'**
  String receiptsScreenBaseWithUnit(Object amount, Object unit);

  /// No description provided for @receiptsScreenConfirmRefundButton.
  ///
  /// In en, this message translates to:
  /// **'Confirm Refund'**
  String get receiptsScreenConfirmRefundButton;

  /// No description provided for @receiptsScreenDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days}d ago'**
  String receiptsScreenDaysAgo(Object days);

  /// No description provided for @receiptsScreenDeliveryLabel.
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get receiptsScreenDeliveryLabel;

  /// No description provided for @receiptsScreenDescriptionHeader.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get receiptsScreenDescriptionHeader;

  /// No description provided for @receiptsScreenEachUnitFallback.
  ///
  /// In en, this message translates to:
  /// **'ea'**
  String get receiptsScreenEachUnitFallback;

  /// No description provided for @receiptsScreenEmailDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Enter the customer\'s email address:'**
  String get receiptsScreenEmailDialogBody;

  /// No description provided for @receiptsScreenEmailDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Email Receipt'**
  String get receiptsScreenEmailDialogTitle;

  /// No description provided for @receiptsScreenEmailHint.
  ///
  /// In en, this message translates to:
  /// **'customer@example.com'**
  String get receiptsScreenEmailHint;

  /// No description provided for @receiptsScreenEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Complete a sale to see it here'**
  String get receiptsScreenEmptySubtitle;

  /// No description provided for @receiptsScreenEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No receipts yet'**
  String get receiptsScreenEmptyTitle;

  /// No description provided for @receiptsScreenExchangeRateValue.
  ///
  /// In en, this message translates to:
  /// **'1 USD = {rate} KHR'**
  String receiptsScreenExchangeRateValue(Object rate);

  /// No description provided for @receiptsScreenHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{hours}h ago'**
  String receiptsScreenHoursAgo(Object hours);

  /// No description provided for @receiptsScreenItemFallback.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get receiptsScreenItemFallback;

  /// No description provided for @receiptsScreenJustNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get receiptsScreenJustNow;

  /// No description provided for @receiptsScreenManagerEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Manager email'**
  String get receiptsScreenManagerEmailLabel;

  /// No description provided for @receiptsScreenManagerPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Manager password'**
  String get receiptsScreenManagerPasswordLabel;

  /// No description provided for @receiptsScreenMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m ago'**
  String receiptsScreenMinutesAgo(Object minutes);

  /// No description provided for @receiptsScreenModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Mode'**
  String get receiptsScreenModeLabel;

  /// No description provided for @receiptsScreenModifiersWithUnit.
  ///
  /// In en, this message translates to:
  /// **'Modifiers: {amount}/{unit}'**
  String receiptsScreenModifiersWithUnit(Object amount, Object unit);

  /// No description provided for @receiptsScreenOtherLabel.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get receiptsScreenOtherLabel;

  /// No description provided for @receiptsScreenPaymentFallback.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get receiptsScreenPaymentFallback;

  /// No description provided for @receiptsScreenPoweredBy.
  ///
  /// In en, this message translates to:
  /// **'Powered by KAKNNEA'**
  String get receiptsScreenPoweredBy;

  /// No description provided for @receiptsScreenPrintNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Print receipt - connect a printer'**
  String get receiptsScreenPrintNotConnected;

  /// No description provided for @receiptsScreenPrintReceipt.
  ///
  /// In en, this message translates to:
  /// **'Print Receipt'**
  String get receiptsScreenPrintReceipt;

  /// No description provided for @receiptsScreenPrintAll.
  ///
  /// In en, this message translates to:
  /// **'Print All'**
  String get receiptsScreenPrintAll;

  /// No description provided for @receiptsScreenPrintAllTooltip.
  ///
  /// In en, this message translates to:
  /// **'Print all receipts'**
  String get receiptsScreenPrintAllTooltip;

  /// No description provided for @receiptsScreenPrintAllConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Print all receipts?'**
  String get receiptsScreenPrintAllConfirmTitle;

  /// No description provided for @receiptsScreenPrintAllConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Print all {count} receipts?'**
  String receiptsScreenPrintAllConfirmBody(Object count);

  /// No description provided for @receiptsScreenPreparingReceipts.
  ///
  /// In en, this message translates to:
  /// **'Preparing receipts...'**
  String get receiptsScreenPreparingReceipts;

  /// No description provided for @receiptsScreenPrintingReceipts.
  ///
  /// In en, this message translates to:
  /// **'Printing receipts...'**
  String get receiptsScreenPrintingReceipts;

  /// No description provided for @receiptsScreenPrintAllProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} / {total}'**
  String receiptsScreenPrintAllProgress(Object done, Object total);

  /// No description provided for @receiptsScreenLoadReceiptFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load receipt {invoice}.'**
  String receiptsScreenLoadReceiptFailed(Object invoice);

  /// No description provided for @receiptsScreenPrintReceiptFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to print receipt.'**
  String get receiptsScreenPrintReceiptFailed;

  /// No description provided for @receiptsScreenPrintAllDone.
  ///
  /// In en, this message translates to:
  /// **'Printed {printed} of {total} receipts.'**
  String receiptsScreenPrintAllDone(Object printed, Object total);

  /// No description provided for @receiptsScreenPrintAllPartialFailure.
  ///
  /// In en, this message translates to:
  /// **'{count} receipt(s) could not be printed.'**
  String receiptsScreenPrintAllPartialFailure(Object count);

  /// No description provided for @receiptsScreenSavePdf.
  ///
  /// In en, this message translates to:
  /// **'Save PDF'**
  String get receiptsScreenSavePdf;

  /// No description provided for @receiptsScreenReasonOptionalLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get receiptsScreenReasonOptionalLabel;

  /// No description provided for @receiptsScreenReceiptCount.
  ///
  /// In en, this message translates to:
  /// **'{count} receipt(s)'**
  String receiptsScreenReceiptCount(Object count);

  /// No description provided for @receiptsScreenReceiptNoLabel.
  ///
  /// In en, this message translates to:
  /// **'Receipt No.'**
  String get receiptsScreenReceiptNoLabel;

  /// No description provided for @receiptsScreenReceiptSentTo.
  ///
  /// In en, this message translates to:
  /// **'Receipt sent to {email}'**
  String receiptsScreenReceiptSentTo(Object email);

  /// No description provided for @receiptsScreenRefundAlreadyRefundedLine.
  ///
  /// In en, this message translates to:
  /// **'Already refunded: {amount}'**
  String receiptsScreenRefundAlreadyRefundedLine(Object amount);

  /// No description provided for @receiptsScreenRefundAmountOnlyNotice.
  ///
  /// In en, this message translates to:
  /// **'Amount Refund: refunds money only. Inventory and cost of goods sold (COGS) are not returned.'**
  String get receiptsScreenRefundAmountOnlyNotice;

  /// No description provided for @receiptsScreenRefundAmountLine.
  ///
  /// In en, this message translates to:
  /// **'Refund amount: {amount}'**
  String receiptsScreenRefundAmountLine(Object amount);

  /// No description provided for @receiptsScreenRefundConfirmPrefix.
  ///
  /// In en, this message translates to:
  /// **'Issue a refund for {reference}?'**
  String receiptsScreenRefundConfirmPrefix(Object reference);

  /// No description provided for @receiptsScreenRefund.
  ///
  /// In en, this message translates to:
  /// **'Refund'**
  String get receiptsScreenRefund;

  /// No description provided for @receiptsScreenRestoreAction.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get receiptsScreenRestoreAction;

  /// No description provided for @receiptsScreenConfirmRestoreButton.
  ///
  /// In en, this message translates to:
  /// **'Confirm Restore'**
  String get receiptsScreenConfirmRestoreButton;

  /// No description provided for @receiptsScreenRestoreConfirmPrefix.
  ///
  /// In en, this message translates to:
  /// **'Restore {reference} back to an active ticket?'**
  String receiptsScreenRestoreConfirmPrefix(Object reference);

  /// No description provided for @receiptsScreenRestoreSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Ticket restored'**
  String get receiptsScreenRestoreSubmitted;

  /// No description provided for @receiptsScreenStatusVoid.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get receiptsScreenStatusVoid;

  /// No description provided for @receiptsScreenStatusRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get receiptsScreenStatusRefunded;

  /// No description provided for @receiptsScreenStatusPartiallyRefunded.
  ///
  /// In en, this message translates to:
  /// **'Partially Refunded'**
  String get receiptsScreenStatusPartiallyRefunded;

  /// No description provided for @receiptsScreenStatusCredit.
  ///
  /// In en, this message translates to:
  /// **'Credit'**
  String get receiptsScreenStatusCredit;

  /// No description provided for @receiptsScreenStatusDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get receiptsScreenStatusDraft;

  /// No description provided for @receiptsScreenStatusHold.
  ///
  /// In en, this message translates to:
  /// **'On Hold'**
  String get receiptsScreenStatusHold;

  /// No description provided for @receiptsScreenRefundReceiptFallback.
  ///
  /// In en, this message translates to:
  /// **'receipt #{id}'**
  String receiptsScreenRefundReceiptFallback(Object id);

  /// No description provided for @receiptsScreenRefundSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Refund submitted'**
  String get receiptsScreenRefundSubmitted;

  /// No description provided for @receiptsScreenRefundTotalLine.
  ///
  /// In en, this message translates to:
  /// **'Total: {amount}'**
  String receiptsScreenRefundTotalLine(Object amount);

  /// No description provided for @receiptsScreenSaleFallback.
  ///
  /// In en, this message translates to:
  /// **'Sale #{id}'**
  String receiptsScreenSaleFallback(Object id);

  /// No description provided for @receiptsScreenSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by invoice, customer...'**
  String get receiptsScreenSearchHint;

  /// No description provided for @receiptsScreenSelectHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a receipt to view details'**
  String get receiptsScreenSelectHint;

  /// No description provided for @receiptsScreenSendButton.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get receiptsScreenSendButton;

  /// No description provided for @receiptsScreenSendByEmail.
  ///
  /// In en, this message translates to:
  /// **'Send by Email'**
  String get receiptsScreenSendByEmail;

  /// No description provided for @receiptsScreenShiftSegment.
  ///
  /// In en, this message translates to:
  /// **'Shift'**
  String get receiptsScreenShiftSegment;

  /// No description provided for @receiptsScreenTelLabel.
  ///
  /// In en, this message translates to:
  /// **'Tel: {phone}'**
  String receiptsScreenTelLabel(Object phone);

  /// No description provided for @receiptsScreenThankYouFooter.
  ///
  /// In en, this message translates to:
  /// **'Thank you ❤️'**
  String get receiptsScreenThankYouFooter;

  /// No description provided for @receiptsScreenTotalRielLabel.
  ///
  /// In en, this message translates to:
  /// **'Total (Riel)'**
  String get receiptsScreenTotalRielLabel;

  /// No description provided for @receiptsScreenWalkIn.
  ///
  /// In en, this message translates to:
  /// **'Walk-in'**
  String get receiptsScreenWalkIn;

  /// Shown under a sale in the Receipts list when it was settled as part of a combined dining-session bill, so multiple sales sharing one bill number are visually identifiable as belonging together.
  ///
  /// In en, this message translates to:
  /// **'Bill: {billNumber}'**
  String receiptsScreenBillNumber(String billNumber);

  /// No description provided for @receiptsScreenViewModeTicket.
  ///
  /// In en, this message translates to:
  /// **'Ticket'**
  String get receiptsScreenViewModeTicket;

  /// No description provided for @receiptsScreenViewModeBill.
  ///
  /// In en, this message translates to:
  /// **'Bill'**
  String get receiptsScreenViewModeBill;

  /// No description provided for @receiptsScreenViewModeCombinedBill.
  ///
  /// In en, this message translates to:
  /// **'CBill'**
  String get receiptsScreenViewModeCombinedBill;

  /// No description provided for @receiptsScreenCombinedBillTableCount.
  ///
  /// In en, this message translates to:
  /// **'{count} tables'**
  String receiptsScreenCombinedBillTableCount(Object count);

  /// No description provided for @receiptsScreenBillTicketCount.
  ///
  /// In en, this message translates to:
  /// **'{count} tickets'**
  String receiptsScreenBillTicketCount(Object count);

  /// No description provided for @receiptsScreenBillTableLabel.
  ///
  /// In en, this message translates to:
  /// **'Table {tableNumber}'**
  String receiptsScreenBillTableLabel(Object tableNumber);

  /// No description provided for @roleManagementScreenEmpty.
  ///
  /// In en, this message translates to:
  /// **'No roles found'**
  String get roleManagementScreenEmpty;

  /// No description provided for @roleManagementScreenListHeader.
  ///
  /// In en, this message translates to:
  /// **'Role List'**
  String get roleManagementScreenListHeader;

  /// No description provided for @roleManagementScreenNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching roles found'**
  String get roleManagementScreenNoMatch;

  /// No description provided for @roleManagementScreenPermissionsFor.
  ///
  /// In en, this message translates to:
  /// **'Permissions for {role}'**
  String roleManagementScreenPermissionsFor(Object role);

  /// No description provided for @roleManagementScreenPermissionsGranted.
  ///
  /// In en, this message translates to:
  /// **'{count} permission(s) granted'**
  String roleManagementScreenPermissionsGranted(Object count);

  /// No description provided for @roleManagementScreenSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save: {error}'**
  String roleManagementScreenSaveFailed(Object error);

  /// No description provided for @roleManagementScreenSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search roles...'**
  String get roleManagementScreenSearchHint;

  /// No description provided for @roleManagementScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Roles'**
  String get roleManagementScreenTitle;

  /// No description provided for @shiftScreenBlockers.
  ///
  /// In en, this message translates to:
  /// **'Blockers: {list}'**
  String shiftScreenBlockers(Object list);

  /// No description provided for @shiftScreenCashEvents.
  ///
  /// In en, this message translates to:
  /// **'Cash Events'**
  String get shiftScreenCashEvents;

  /// No description provided for @shiftScreenCashIn.
  ///
  /// In en, this message translates to:
  /// **'Cash In'**
  String get shiftScreenCashIn;

  /// No description provided for @shiftScreenCashOut.
  ///
  /// In en, this message translates to:
  /// **'Cash Out'**
  String get shiftScreenCashOut;

  /// No description provided for @shiftScreenCloseShiftFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to close shift: {error}'**
  String shiftScreenCloseShiftFailed(Object error);

  /// No description provided for @shiftScreenCloseShift.
  ///
  /// In en, this message translates to:
  /// **'Close Shift'**
  String get shiftScreenCloseShift;

  /// No description provided for @shiftScreenClosingCashLabel.
  ///
  /// In en, this message translates to:
  /// **'Closing cash'**
  String get shiftScreenClosingCashLabel;

  /// No description provided for @shiftScreenExpectedCash.
  ///
  /// In en, this message translates to:
  /// **'Expected cash: {amount}'**
  String shiftScreenExpectedCash(Object amount);

  /// No description provided for @shiftScreenNoCashEvents.
  ///
  /// In en, this message translates to:
  /// **'No cash events yet'**
  String get shiftScreenNoCashEvents;

  /// No description provided for @shiftScreenNoOpenShiftSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Open a shift before taking sales.'**
  String get shiftScreenNoOpenShiftSubtitle;

  /// No description provided for @shiftScreenNoOpenShiftTitle.
  ///
  /// In en, this message translates to:
  /// **'No open shift'**
  String get shiftScreenNoOpenShiftTitle;

  /// No description provided for @shiftScreenOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened {time}'**
  String shiftScreenOpened(Object time);

  /// No description provided for @shiftScreenOpeningCash.
  ///
  /// In en, this message translates to:
  /// **'Opening cash: {amount}'**
  String shiftScreenOpeningCash(Object amount);

  /// No description provided for @shiftScreenOpeningCashLabel.
  ///
  /// In en, this message translates to:
  /// **'Opening cash'**
  String get shiftScreenOpeningCashLabel;

  /// No description provided for @shiftScreenOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get shiftScreenOpen;

  /// No description provided for @shiftScreenRegister.
  ///
  /// In en, this message translates to:
  /// **'Register: {name}'**
  String shiftScreenRegister(String name);

  /// No description provided for @shiftScreenRegisterNotAssigned.
  ///
  /// In en, this message translates to:
  /// **'This POS device is not assigned to a register.'**
  String get shiftScreenRegisterNotAssigned;

  /// No description provided for @registerDeviceTitle.
  ///
  /// In en, this message translates to:
  /// **'Register & POS Device'**
  String get registerDeviceTitle;

  /// No description provided for @registerDeviceSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Which register this POS uses'**
  String get registerDeviceSettingsSubtitle;

  /// No description provided for @registerDevicePosDevice.
  ///
  /// In en, this message translates to:
  /// **'POS Device'**
  String get registerDevicePosDevice;

  /// No description provided for @registerDeviceTerminalId.
  ///
  /// In en, this message translates to:
  /// **'Terminal ID'**
  String get registerDeviceTerminalId;

  /// No description provided for @registerDeviceCopyTerminal.
  ///
  /// In en, this message translates to:
  /// **'Copy terminal ID'**
  String get registerDeviceCopyTerminal;

  /// No description provided for @registerDeviceCopied.
  ///
  /// In en, this message translates to:
  /// **'Terminal ID copied'**
  String get registerDeviceCopied;

  /// No description provided for @registerDeviceAssignedRegister.
  ///
  /// In en, this message translates to:
  /// **'Assigned Register'**
  String get registerDeviceAssignedRegister;

  /// No description provided for @registerDeviceRegister.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get registerDeviceRegister;

  /// No description provided for @registerDeviceNotAssigned.
  ///
  /// In en, this message translates to:
  /// **'Not assigned'**
  String get registerDeviceNotAssigned;

  /// No description provided for @registerDeviceStore.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get registerDeviceStore;

  /// No description provided for @registerDeviceStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get registerDeviceStatus;

  /// No description provided for @registerDeviceStatusAssigned.
  ///
  /// In en, this message translates to:
  /// **'Assigned'**
  String get registerDeviceStatusAssigned;

  /// No description provided for @registerDeviceUnassignedInfo.
  ///
  /// In en, this message translates to:
  /// **'This POS device is not assigned to a register.'**
  String get registerDeviceUnassignedInfo;

  /// No description provided for @registerDeviceContactManager.
  ///
  /// In en, this message translates to:
  /// **'Contact a system administrator to assign this POS to a register.'**
  String get registerDeviceContactManager;

  /// No description provided for @registerDeviceUnknownDevice.
  ///
  /// In en, this message translates to:
  /// **'This POS has not been registered with the server yet. Sign out and sign in again.'**
  String get registerDeviceUnknownDevice;

  /// No description provided for @registerDeviceAssign.
  ///
  /// In en, this message translates to:
  /// **'Assign Register'**
  String get registerDeviceAssign;

  /// No description provided for @registerDeviceChange.
  ///
  /// In en, this message translates to:
  /// **'Change Register'**
  String get registerDeviceChange;

  /// No description provided for @registerDeviceRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove Assignment'**
  String get registerDeviceRemove;

  /// No description provided for @registerDeviceAssigning.
  ///
  /// In en, this message translates to:
  /// **'Assigning...'**
  String get registerDeviceAssigning;

  /// No description provided for @registerDeviceChanging.
  ///
  /// In en, this message translates to:
  /// **'Changing...'**
  String get registerDeviceChanging;

  /// No description provided for @registerDeviceRemoving.
  ///
  /// In en, this message translates to:
  /// **'Removing...'**
  String get registerDeviceRemoving;

  /// No description provided for @registerDevicePickTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a register'**
  String get registerDevicePickTitle;

  /// No description provided for @registerDeviceNoRegisters.
  ///
  /// In en, this message translates to:
  /// **'No registers are available to assign.'**
  String get registerDeviceNoRegisters;

  /// No description provided for @registerDeviceInUseTag.
  ///
  /// In en, this message translates to:
  /// **'shift in progress'**
  String get registerDeviceInUseTag;

  /// No description provided for @registerDeviceConfirmAssignTitle.
  ///
  /// In en, this message translates to:
  /// **'Assign this POS to {register}?'**
  String registerDeviceConfirmAssignTitle(String register);

  /// No description provided for @registerDeviceConfirmAssignBody.
  ///
  /// In en, this message translates to:
  /// **'This device will use this Register for Shift and payment operations.'**
  String get registerDeviceConfirmAssignBody;

  /// No description provided for @registerDeviceConfirmAssignAction.
  ///
  /// In en, this message translates to:
  /// **'Assign'**
  String get registerDeviceConfirmAssignAction;

  /// No description provided for @registerDeviceConfirmChangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Change Register assignment?'**
  String get registerDeviceConfirmChangeTitle;

  /// No description provided for @registerDeviceConfirmChangeBody.
  ///
  /// In en, this message translates to:
  /// **'Current:\n{current}\n\nNew:\n{next}\n\nThe new Register will be used for future Shift and payment operations.'**
  String registerDeviceConfirmChangeBody(String current, String next);

  /// No description provided for @registerDeviceConfirmChangeAction.
  ///
  /// In en, this message translates to:
  /// **'Change Register'**
  String get registerDeviceConfirmChangeAction;

  /// No description provided for @registerDeviceConfirmRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this Register assignment?'**
  String get registerDeviceConfirmRemoveTitle;

  /// No description provided for @registerDeviceConfirmRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'This POS will no longer have a Register assigned.'**
  String get registerDeviceConfirmRemoveBody;

  /// No description provided for @registerDeviceConfirmRemoveAction.
  ///
  /// In en, this message translates to:
  /// **'Remove Assignment'**
  String get registerDeviceConfirmRemoveAction;

  /// No description provided for @registerDeviceAssigned.
  ///
  /// In en, this message translates to:
  /// **'Register assigned'**
  String get registerDeviceAssigned;

  /// No description provided for @registerDeviceChanged.
  ///
  /// In en, this message translates to:
  /// **'Register changed'**
  String get registerDeviceChanged;

  /// No description provided for @registerDeviceRemoved.
  ///
  /// In en, this message translates to:
  /// **'Assignment removed'**
  String get registerDeviceRemoved;

  /// No description provided for @registerDeviceErrForbidden.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to change this POS Register.'**
  String get registerDeviceErrForbidden;

  /// No description provided for @registerDeviceErrActiveShift.
  ///
  /// In en, this message translates to:
  /// **'This Register cannot be changed while its Shift is active (open or waiting for manager approval). Close or approve the current Shift first, then try again.'**
  String get registerDeviceErrActiveShift;

  /// No description provided for @registerDeviceErrAlreadyAssigned.
  ///
  /// In en, this message translates to:
  /// **'This Register is already assigned to another POS device.'**
  String get registerDeviceErrAlreadyAssigned;

  /// No description provided for @registerDeviceErrInactive.
  ///
  /// In en, this message translates to:
  /// **'This Register is inactive and cannot be assigned.'**
  String get registerDeviceErrInactive;

  /// No description provided for @registerDeviceErrMismatch.
  ///
  /// In en, this message translates to:
  /// **'The POS Register assignment has changed. The current assignment has been refreshed.'**
  String get registerDeviceErrMismatch;

  /// No description provided for @registerDeviceErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'The device or register was not found. Refresh and try again.'**
  String get registerDeviceErrNotFound;

  /// No description provided for @registerDeviceErrNetwork.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the server. Check the connection and try again.'**
  String get registerDeviceErrNetwork;

  /// No description provided for @registerDeviceErrServer.
  ///
  /// In en, this message translates to:
  /// **'The server could not complete the request. Try again later.'**
  String get registerDeviceErrServer;

  /// No description provided for @registerDeviceErrOther.
  ///
  /// In en, this message translates to:
  /// **'Could not change the register: {error}'**
  String registerDeviceErrOther(String error);

  /// No description provided for @registerDeviceLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the register information.'**
  String get registerDeviceLoadFailed;

  /// No description provided for @registerDeviceForceUnbind.
  ///
  /// In en, this message translates to:
  /// **'Force Unbind'**
  String get registerDeviceForceUnbind;

  /// No description provided for @registerDeviceForceUnbinding.
  ///
  /// In en, this message translates to:
  /// **'Unbinding...'**
  String get registerDeviceForceUnbinding;

  /// No description provided for @registerDeviceForceUnbindTitle.
  ///
  /// In en, this message translates to:
  /// **'Force unbind the other device?'**
  String get registerDeviceForceUnbindTitle;

  /// No description provided for @registerDeviceForceUnbindBody.
  ///
  /// In en, this message translates to:
  /// **'The POS device that currently holds this Register will lose it and must be assigned a Register again. This POS will then be assigned to the Register.'**
  String get registerDeviceForceUnbindBody;

  /// No description provided for @registerDeviceForceUnbindAction.
  ///
  /// In en, this message translates to:
  /// **'Force Unbind'**
  String get registerDeviceForceUnbindAction;

  /// No description provided for @shiftScreenCashier.
  ///
  /// In en, this message translates to:
  /// **'Cashier: {name}'**
  String shiftScreenCashier(String name);

  /// No description provided for @shiftScreenCounted.
  ///
  /// In en, this message translates to:
  /// **'Counted cash: {amount}'**
  String shiftScreenCounted(String amount);

  /// No description provided for @shiftScreenStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Status: Open'**
  String get shiftScreenStatusOpen;

  /// No description provided for @shiftScreenPendingTitle.
  ///
  /// In en, this message translates to:
  /// **'Pending Manager Approval'**
  String get shiftScreenPendingTitle;

  /// No description provided for @shiftScreenPendingBody.
  ///
  /// In en, this message translates to:
  /// **'This register is locked until a manager approves the count or asks for a recount.'**
  String get shiftScreenPendingBody;

  /// No description provided for @shiftScreenPendingBodyOther.
  ///
  /// In en, this message translates to:
  /// **'This register is locked: the shift of {name} is waiting for manager approval.'**
  String shiftScreenPendingBodyOther(String name);

  /// No description provided for @shiftScreenClosedByLine.
  ///
  /// In en, this message translates to:
  /// **'Counted by {name}'**
  String shiftScreenClosedByLine(String name);

  /// No description provided for @shiftScreenCloseCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Actual cash counted'**
  String get shiftScreenCloseCountLabel;

  /// No description provided for @shiftScreenCloseEnterCount.
  ///
  /// In en, this message translates to:
  /// **'Enter the cash you counted to see the result.'**
  String get shiftScreenCloseEnterCount;

  /// No description provided for @shiftScreenCloseWithinLimit.
  ///
  /// In en, this message translates to:
  /// **'Within the allowed difference. The shift will close.'**
  String get shiftScreenCloseWithinLimit;

  /// No description provided for @shiftScreenCloseNeedsApproval.
  ///
  /// In en, this message translates to:
  /// **'The difference is more than {limit}. A manager must approve the count before the shift closes.'**
  String shiftScreenCloseNeedsApproval(String limit);

  /// No description provided for @shiftScreenCloseReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get shiftScreenCloseReview;

  /// No description provided for @shiftScreenCloseSentForApproval.
  ///
  /// In en, this message translates to:
  /// **'Sent for manager approval. The register stays locked until a manager decides.'**
  String get shiftScreenCloseSentForApproval;

  /// No description provided for @shiftScreenPrintZReport.
  ///
  /// In en, this message translates to:
  /// **'Print Z Report'**
  String get shiftScreenPrintZReport;

  /// No description provided for @shiftScreenClosedOk.
  ///
  /// In en, this message translates to:
  /// **'Shift closed'**
  String get shiftScreenClosedOk;

  /// No description provided for @shiftApprovalsTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting for approval'**
  String get shiftApprovalsTitle;

  /// No description provided for @shiftApprovalsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No shifts are waiting for approval.'**
  String get shiftApprovalsEmpty;

  /// No description provided for @shiftApprovalsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the shifts waiting for approval.'**
  String get shiftApprovalsLoadFailed;

  /// No description provided for @shiftApprovalShiftLine.
  ///
  /// In en, this message translates to:
  /// **'Shift #{id} · {cashier} · {register}'**
  String shiftApprovalShiftLine(String id, String cashier, String register);

  /// No description provided for @shiftApprovalFigures.
  ///
  /// In en, this message translates to:
  /// **'Expected {expected} · Counted {counted} · Difference {variance}'**
  String shiftApprovalFigures(String expected, String counted, String variance);

  /// No description provided for @shiftApprovalApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get shiftApprovalApprove;

  /// No description provided for @shiftApprovalReject.
  ///
  /// In en, this message translates to:
  /// **'Request recount'**
  String get shiftApprovalReject;

  /// No description provided for @shiftApprovalApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Approve this count?'**
  String get shiftApprovalApproveTitle;

  /// No description provided for @shiftApprovalApproveBody.
  ///
  /// In en, this message translates to:
  /// **'The shift will close with the counted cash of {counted} (expected {expected}, difference {variance}).'**
  String shiftApprovalApproveBody(
      String counted, String expected, String variance);

  /// No description provided for @shiftApprovalRejectTitle.
  ///
  /// In en, this message translates to:
  /// **'Send back for a recount?'**
  String get shiftApprovalRejectTitle;

  /// No description provided for @shiftApprovalRejectBody.
  ///
  /// In en, this message translates to:
  /// **'The shift reopens so the cashier can count the drawer again.'**
  String get shiftApprovalRejectBody;

  /// No description provided for @shiftApprovalReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason (required)'**
  String get shiftApprovalReasonLabel;

  /// No description provided for @shiftApprovalNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get shiftApprovalNoteLabel;

  /// No description provided for @shiftApprovalManagerEmail.
  ///
  /// In en, this message translates to:
  /// **'Manager e-mail'**
  String get shiftApprovalManagerEmail;

  /// No description provided for @shiftScreenForceCloseShift.
  ///
  /// In en, this message translates to:
  /// **'Force Close Shift'**
  String get shiftScreenForceCloseShift;

  /// No description provided for @shiftForceCloseBody.
  ///
  /// In en, this message translates to:
  /// **'You are closing {cashier}\'s shift on their behalf. Count the drawer, give a reason and confirm with your manager password. This is recorded in the audit log.'**
  String shiftForceCloseBody(String cashier);

  /// No description provided for @shiftForceCloseReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason (required)'**
  String get shiftForceCloseReasonLabel;

  /// No description provided for @shiftForceCloseNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to force close this shift.'**
  String get shiftForceCloseNotAllowed;

  /// No description provided for @shiftForceCloseNoLongerActive.
  ///
  /// In en, this message translates to:
  /// **'This shift is no longer open - it was closed or changed in the meantime. The screen has been refreshed.'**
  String get shiftForceCloseNoLongerActive;

  /// No description provided for @shiftForceCloseDone.
  ///
  /// In en, this message translates to:
  /// **'Shift force closed'**
  String get shiftForceCloseDone;

  /// No description provided for @xReportTitle.
  ///
  /// In en, this message translates to:
  /// **'X Report'**
  String get xReportTitle;

  /// No description provided for @xReportReadOnlyBadge.
  ///
  /// In en, this message translates to:
  /// **'READ ONLY'**
  String get xReportReadOnlyBadge;

  /// No description provided for @xReportReadOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'A snapshot of the current shift. Viewing it does not close the shift or change any figure.'**
  String get xReportReadOnlyNote;

  /// No description provided for @xReportHubSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Read-only snapshot of the current shift on this register'**
  String get xReportHubSubtitle;

  /// No description provided for @xReportShiftNumber.
  ///
  /// In en, this message translates to:
  /// **'Shift #{id}'**
  String xReportShiftNumber(String id);

  /// No description provided for @xReportStore.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get xReportStore;

  /// No description provided for @xReportRegister.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get xReportRegister;

  /// No description provided for @xReportCashier.
  ///
  /// In en, this message translates to:
  /// **'Cashier'**
  String get xReportCashier;

  /// No description provided for @xReportOpenedAt.
  ///
  /// In en, this message translates to:
  /// **'Opened at'**
  String get xReportOpenedAt;

  /// No description provided for @xReportStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get xReportStatus;

  /// No description provided for @xReportStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get xReportStatusOpen;

  /// No description provided for @xReportStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for manager approval'**
  String get xReportStatusPending;

  /// No description provided for @xReportStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get xReportStatusClosed;

  /// No description provided for @xReportUpdatedAt.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String xReportUpdatedAt(String time);

  /// No description provided for @xReportCashDrawer.
  ///
  /// In en, this message translates to:
  /// **'Cash Drawer'**
  String get xReportCashDrawer;

  /// No description provided for @xReportOpeningCash.
  ///
  /// In en, this message translates to:
  /// **'Opening cash'**
  String get xReportOpeningCash;

  /// No description provided for @xReportCashSales.
  ///
  /// In en, this message translates to:
  /// **'Cash sales'**
  String get xReportCashSales;

  /// No description provided for @xReportCashRepayments.
  ///
  /// In en, this message translates to:
  /// **'Cash repayments'**
  String get xReportCashRepayments;

  /// No description provided for @xReportCashRefunds.
  ///
  /// In en, this message translates to:
  /// **'Cash refunds'**
  String get xReportCashRefunds;

  /// No description provided for @xReportCashIn.
  ///
  /// In en, this message translates to:
  /// **'Cash in'**
  String get xReportCashIn;

  /// No description provided for @xReportPaidIn.
  ///
  /// In en, this message translates to:
  /// **'Paid in'**
  String get xReportPaidIn;

  /// No description provided for @xReportCashOut.
  ///
  /// In en, this message translates to:
  /// **'Cash out'**
  String get xReportCashOut;

  /// No description provided for @xReportPaidOut.
  ///
  /// In en, this message translates to:
  /// **'Paid out'**
  String get xReportPaidOut;

  /// No description provided for @xReportExpectedCash.
  ///
  /// In en, this message translates to:
  /// **'Expected cash'**
  String get xReportExpectedCash;

  /// No description provided for @xReportCountedCash.
  ///
  /// In en, this message translates to:
  /// **'Counted cash'**
  String get xReportCountedCash;

  /// No description provided for @xReportVariance.
  ///
  /// In en, this message translates to:
  /// **'Variance'**
  String get xReportVariance;

  /// No description provided for @xReportSales.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get xReportSales;

  /// No description provided for @xReportSalesCount.
  ///
  /// In en, this message translates to:
  /// **'Sales count'**
  String get xReportSalesCount;

  /// No description provided for @xReportGrossSales.
  ///
  /// In en, this message translates to:
  /// **'Gross sales'**
  String get xReportGrossSales;

  /// No description provided for @xReportDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get xReportDiscounts;

  /// No description provided for @xReportTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get xReportTax;

  /// No description provided for @xReportNetSales.
  ///
  /// In en, this message translates to:
  /// **'Net sales'**
  String get xReportNetSales;

  /// No description provided for @xReportCreditSales.
  ///
  /// In en, this message translates to:
  /// **'Credit sales (not cash received): {count}'**
  String xReportCreditSales(String count);

  /// No description provided for @xReportRefundedSales.
  ///
  /// In en, this message translates to:
  /// **'Sales refunded or partly refunded'**
  String get xReportRefundedSales;

  /// No description provided for @xReportCreditReturns.
  ///
  /// In en, this message translates to:
  /// **'Credit returns already deducted'**
  String get xReportCreditReturns;

  /// No description provided for @xReportPayments.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get xReportPayments;

  /// No description provided for @xReportPaymentsNote.
  ///
  /// In en, this message translates to:
  /// **'Money received by this shift, not including credit repayments.'**
  String get xReportPaymentsNote;

  /// No description provided for @xReportNoPayments.
  ///
  /// In en, this message translates to:
  /// **'No payments received yet'**
  String get xReportNoPayments;

  /// No description provided for @xReportRefunds.
  ///
  /// In en, this message translates to:
  /// **'Refunds'**
  String get xReportRefunds;

  /// No description provided for @xReportRefundsNote.
  ///
  /// In en, this message translates to:
  /// **'Cash refunds reduce expected cash. Non-cash refunds do not.'**
  String get xReportRefundsNote;

  /// No description provided for @xReportNonCashRefunds.
  ///
  /// In en, this message translates to:
  /// **'Non-cash refunds'**
  String get xReportNonCashRefunds;

  /// No description provided for @xReportTotalRefunds.
  ///
  /// In en, this message translates to:
  /// **'Total refunds'**
  String get xReportTotalRefunds;

  /// No description provided for @xReportNoRefunds.
  ///
  /// In en, this message translates to:
  /// **'No refunds'**
  String get xReportNoRefunds;

  /// No description provided for @xReportRepayments.
  ///
  /// In en, this message translates to:
  /// **'Repayments'**
  String get xReportRepayments;

  /// No description provided for @xReportRepaymentsNote.
  ///
  /// In en, this message translates to:
  /// **'Credit repayments received by this shift, shown apart from sales payments.'**
  String get xReportRepaymentsNote;

  /// No description provided for @xReportNonCashRepayments.
  ///
  /// In en, this message translates to:
  /// **'Non-cash repayments'**
  String get xReportNonCashRepayments;

  /// No description provided for @xReportTotalRepayments.
  ///
  /// In en, this message translates to:
  /// **'Total repayments'**
  String get xReportTotalRepayments;

  /// No description provided for @xReportNoRepayments.
  ///
  /// In en, this message translates to:
  /// **'No repayments'**
  String get xReportNoRepayments;

  /// No description provided for @xReportTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get xReportTotal;

  /// No description provided for @xReportNoActiveShift.
  ///
  /// In en, this message translates to:
  /// **'No active shift is available for this register.'**
  String get xReportNoActiveShift;

  /// No description provided for @xReportPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to view the X Report.'**
  String get xReportPermissionDenied;

  /// No description provided for @xReportLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load X Report: {error}'**
  String xReportLoadFailed(String error);

  /// No description provided for @xReportMalformed.
  ///
  /// In en, this message translates to:
  /// **'The server sent an incomplete X Report, so nothing is shown instead of wrong numbers.'**
  String get xReportMalformed;

  /// No description provided for @xReportShowingPrevious.
  ///
  /// In en, this message translates to:
  /// **'Showing the last report loaded.'**
  String get xReportShowingPrevious;

  /// No description provided for @xReportPrint80.
  ///
  /// In en, this message translates to:
  /// **'Print 80mm'**
  String get xReportPrint80;

  /// No description provided for @xReportPrintA4.
  ///
  /// In en, this message translates to:
  /// **'Print A4'**
  String get xReportPrintA4;

  /// No description provided for @xReportPrinting.
  ///
  /// In en, this message translates to:
  /// **'Printing…'**
  String get xReportPrinting;

  /// No description provided for @xReportPrintFailed.
  ///
  /// In en, this message translates to:
  /// **'Print failed: {error}'**
  String xReportPrintFailed(String error);

  /// No description provided for @xReportAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get xReportAmount;

  /// No description provided for @xReportItem.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get xReportItem;

  /// No description provided for @shiftApprovalManagerPassword.
  ///
  /// In en, this message translates to:
  /// **'Manager password'**
  String get shiftApprovalManagerPassword;

  /// No description provided for @shiftApprovalApproved.
  ///
  /// In en, this message translates to:
  /// **'Shift approved and closed'**
  String get shiftApprovalApproved;

  /// No description provided for @shiftApprovalRejected.
  ///
  /// In en, this message translates to:
  /// **'Shift reopened for a recount'**
  String get shiftApprovalRejected;

  /// No description provided for @shiftApprovalFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not complete: {error}'**
  String shiftApprovalFailed(String error);

  /// No description provided for @shiftScreenOpenShiftFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to open shift: {error}'**
  String shiftScreenOpenShiftFailed(Object error);

  /// No description provided for @shiftScreenOpenShift.
  ///
  /// In en, this message translates to:
  /// **'Open Shift'**
  String get shiftScreenOpenShift;

  /// No description provided for @shiftScreenPrecheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load close precheck: {error}'**
  String shiftScreenPrecheckFailed(Object error);

  /// No description provided for @shiftScreenReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get shiftScreenReasonLabel;

  /// No description provided for @shiftScreenSaveCashEventFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save cash event: {error}'**
  String shiftScreenSaveCashEventFailed(Object error);

  /// No description provided for @shiftScreenShiftNumber.
  ///
  /// In en, this message translates to:
  /// **'Shift #{id}'**
  String shiftScreenShiftNumber(Object id);

  /// No description provided for @shiftScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Shift Management'**
  String get shiftScreenTitle;

  /// No description provided for @shiftScreenVariance.
  ///
  /// In en, this message translates to:
  /// **'Variance: {amount}'**
  String shiftScreenVariance(Object amount);

  /// No description provided for @posDrawerManageShift.
  ///
  /// In en, this message translates to:
  /// **'Manage Shift'**
  String get posDrawerManageShift;

  /// No description provided for @posDrawerShiftHistory.
  ///
  /// In en, this message translates to:
  /// **'Shift History'**
  String get posDrawerShiftHistory;

  /// No description provided for @posDrawerOrderAuditLog.
  ///
  /// In en, this message translates to:
  /// **'Order Audit Log'**
  String get posDrawerOrderAuditLog;

  /// No description provided for @orderAuditLogScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Order Audit Log'**
  String get orderAuditLogScreenTitle;

  /// No description provided for @orderAuditLogSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by employee, email, or ticket #'**
  String get orderAuditLogSearchHint;

  /// No description provided for @orderAuditLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No orders logged yet'**
  String get orderAuditLogEmpty;

  /// No description provided for @orderAuditLogColumnTicket.
  ///
  /// In en, this message translates to:
  /// **'Ticket #'**
  String get orderAuditLogColumnTicket;

  /// No description provided for @orderAuditLogColumnEmployee.
  ///
  /// In en, this message translates to:
  /// **'Employee'**
  String get orderAuditLogColumnEmployee;

  /// No description provided for @orderAuditLogColumnSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get orderAuditLogColumnSource;

  /// No description provided for @orderAuditLogColumnTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get orderAuditLogColumnTime;

  /// No description provided for @orderAuditLogSourceWaiterApp.
  ///
  /// In en, this message translates to:
  /// **'Waiter App'**
  String get orderAuditLogSourceWaiterApp;

  /// No description provided for @orderAuditLogSourcePosApp.
  ///
  /// In en, this message translates to:
  /// **'POS'**
  String get orderAuditLogSourcePosApp;

  /// No description provided for @shiftHistoryScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Shift History'**
  String get shiftHistoryScreenTitle;

  /// No description provided for @shiftHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No shifts yet'**
  String get shiftHistoryEmpty;

  /// No description provided for @shiftHistoryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load shift history: {error}'**
  String shiftHistoryLoadFailed(Object error);

  /// No description provided for @shiftHistoryClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed {time}'**
  String shiftHistoryClosed(Object time);

  /// No description provided for @shiftHistoryClosingCash.
  ///
  /// In en, this message translates to:
  /// **'Closing cash: {amount}'**
  String shiftHistoryClosingCash(Object amount);

  /// No description provided for @shiftHistorySales.
  ///
  /// In en, this message translates to:
  /// **'Sales: {amount}'**
  String shiftHistorySales(Object amount);

  /// No description provided for @shiftHistoryStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get shiftHistoryStatusOpen;

  /// No description provided for @shiftHistoryStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get shiftHistoryStatusClosed;

  /// No description provided for @shiftHistoryStatusPendingApproval.
  ///
  /// In en, this message translates to:
  /// **'Pending approval'**
  String get shiftHistoryStatusPendingApproval;

  /// No description provided for @paginationPageOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {totalPages}'**
  String paginationPageOfTotal(Object page, Object totalPages);

  /// No description provided for @tableManagementDeleteTablesTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete tables'**
  String get tableManagementDeleteTablesTitle;

  /// No description provided for @tableManagementDeleteTablesMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected table(s)? Occupied tables cannot be deleted.'**
  String tableManagementDeleteTablesMessage(Object count);

  /// No description provided for @tableManagementDeleteSuccess.
  ///
  /// In en, this message translates to:
  /// **'{count} table(s) deleted successfully.'**
  String tableManagementDeleteSuccess(Object count);

  /// No description provided for @tableManagementDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete tables: {error}'**
  String tableManagementDeleteFailed(Object error);

  /// No description provided for @tableManagementAddTable.
  ///
  /// In en, this message translates to:
  /// **'Add Table'**
  String get tableManagementAddTable;

  /// No description provided for @tableManagementDeleteSelectedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete selected tables'**
  String get tableManagementDeleteSelectedTooltip;

  /// No description provided for @tableManagementGenerateQrTooltip.
  ///
  /// In en, this message translates to:
  /// **'Generate QR code'**
  String get tableManagementGenerateQrTooltip;

  /// No description provided for @tableManagementSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String tableManagementSelectedCount(Object count);

  /// No description provided for @tableManagementSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search tables...'**
  String get tableManagementSearchHint;

  /// No description provided for @tableManagementNoResults.
  ///
  /// In en, this message translates to:
  /// **'No tables found'**
  String get tableManagementNoResults;

  /// No description provided for @tableManagementStatusFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All statuses'**
  String get tableManagementStatusFilterAll;

  /// No description provided for @tableManagementStatusAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get tableManagementStatusAvailable;

  /// No description provided for @tableManagementStatusOccupied.
  ///
  /// In en, this message translates to:
  /// **'Occupied'**
  String get tableManagementStatusOccupied;

  /// No description provided for @tableManagementStatusReserved.
  ///
  /// In en, this message translates to:
  /// **'Reserved'**
  String get tableManagementStatusReserved;

  /// No description provided for @tableManagementStatusOutOfOrder.
  ///
  /// In en, this message translates to:
  /// **'Out of order'**
  String get tableManagementStatusOutOfOrder;

  /// No description provided for @tableManagementSeatsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} seats'**
  String tableManagementSeatsCount(Object count);

  /// No description provided for @tableManagementEmptyStateDescription.
  ///
  /// In en, this message translates to:
  /// **'Set up the tables available for dine-in orders.'**
  String get tableManagementEmptyStateDescription;

  /// No description provided for @userAccountAllFieldsRequired.
  ///
  /// In en, this message translates to:
  /// **'All fields are required'**
  String get userAccountAllFieldsRequired;

  /// No description provided for @userAccountCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to create user: {error}'**
  String userAccountCreateFailed(Object error);

  /// No description provided for @userAccountAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add User Account'**
  String get userAccountAddTitle;

  /// No description provided for @userAccountFullNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Full Name *'**
  String get userAccountFullNameLabel;

  /// No description provided for @userAccountEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email *'**
  String get userAccountEmailLabel;

  /// No description provided for @userAccountPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password *'**
  String get userAccountPasswordLabel;

  /// No description provided for @userAccountRoleLabel.
  ///
  /// In en, this message translates to:
  /// **'Role *'**
  String get userAccountRoleLabel;

  /// No description provided for @userAccountCreateButton.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get userAccountCreateButton;

  /// No description provided for @userAccountUpdateStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to update status: {error}'**
  String userAccountUpdateStatusFailed(Object error);

  /// No description provided for @userAccountScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'User Accounts'**
  String get userAccountScreenTitle;

  /// No description provided for @userAccountAddButton.
  ///
  /// In en, this message translates to:
  /// **'Add User'**
  String get userAccountAddButton;

  /// No description provided for @userAccountSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search users...'**
  String get userAccountSearchHint;

  /// No description provided for @userAccountEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'No user accounts yet'**
  String get userAccountEmptyMessage;

  /// No description provided for @userAccountNoResultsMessage.
  ///
  /// In en, this message translates to:
  /// **'No user accounts found'**
  String get userAccountNoResultsMessage;

  /// No description provided for @cartActionsApplyDiscountTitle.
  ///
  /// In en, this message translates to:
  /// **'Apply Discount'**
  String get cartActionsApplyDiscountTitle;

  /// No description provided for @cartActionsAmountHint.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get cartActionsAmountHint;

  /// No description provided for @cartActionsClearCart.
  ///
  /// In en, this message translates to:
  /// **'Clear Cart'**
  String get cartActionsClearCart;

  /// No description provided for @cartFooterTotalAmount.
  ///
  /// In en, this message translates to:
  /// **'Total: {amount}'**
  String cartFooterTotalAmount(Object amount);

  /// No description provided for @cartFooterDiscountAmount.
  ///
  /// In en, this message translates to:
  /// **'Discount: -{amount}'**
  String cartFooterDiscountAmount(Object amount);

  /// No description provided for @cartFooterLoyaltyAmount.
  ///
  /// In en, this message translates to:
  /// **'Loyalty: -{amount}'**
  String cartFooterLoyaltyAmount(Object amount);

  /// No description provided for @cartFooterFinalAmount.
  ///
  /// In en, this message translates to:
  /// **'Final: {amount}'**
  String cartFooterFinalAmount(Object amount);

  /// No description provided for @cartFooterClearDiscount.
  ///
  /// In en, this message translates to:
  /// **'Clear Discount'**
  String get cartFooterClearDiscount;

  /// No description provided for @cartFooterClearLoyalty.
  ///
  /// In en, this message translates to:
  /// **'Clear Loyalty'**
  String get cartFooterClearLoyalty;

  /// No description provided for @cartItemsListTapToAdd.
  ///
  /// In en, this message translates to:
  /// **'Tap a product to add it'**
  String get cartItemsListTapToAdd;

  /// No description provided for @cartItemsListOpenHeldTickets.
  ///
  /// In en, this message translates to:
  /// **'Open Held Tickets'**
  String get cartItemsListOpenHeldTickets;

  /// No description provided for @cartItemsListDescriptionHeader.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get cartItemsListDescriptionHeader;

  /// No description provided for @cartItemsListEditItemTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit {name}'**
  String cartItemsListEditItemTitle(Object name);

  /// No description provided for @cartItemsListQuantityLabel.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get cartItemsListQuantityLabel;

  /// No description provided for @cartItemsListNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get cartItemsListNoteLabel;

  /// No description provided for @cartItemsListNoteHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. extra sauce, no ice'**
  String get cartItemsListNoteHint;

  /// No description provided for @cartItemsListDiscountPerUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Discount per unit'**
  String get cartItemsListDiscountPerUnitLabel;

  /// No description provided for @cartItemsListMaxDiscountHint.
  ///
  /// In en, this message translates to:
  /// **'Max {amount}'**
  String cartItemsListMaxDiscountHint(Object amount);

  /// No description provided for @cartItemsListRemovedItem.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}'**
  String cartItemsListRemovedItem(Object name);

  /// No description provided for @cartItemsListUndoAction.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get cartItemsListUndoAction;

  /// No description provided for @cartItemsListBaseModifierBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Base: {base} + Modifier: {modifier}'**
  String cartItemsListBaseModifierBreakdown(Object base, Object modifier);

  /// No description provided for @cartItemsListModifierLink.
  ///
  /// In en, this message translates to:
  /// **'Modifier'**
  String get cartItemsListModifierLink;

  /// No description provided for @cartItemsListPrintItemTooltip.
  ///
  /// In en, this message translates to:
  /// **'Print this item to the kitchen now'**
  String get cartItemsListPrintItemTooltip;

  /// No description provided for @cartItemsListPrintItemSuccess.
  ///
  /// In en, this message translates to:
  /// **'Printed {name}'**
  String cartItemsListPrintItemSuccess(Object name);

  /// No description provided for @cartPanelCancelTicketTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel ticket'**
  String get cartPanelCancelTicketTitle;

  /// No description provided for @cartPanelCancelTicketMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to cancel Ticket #{ticketId}? This cannot be undone.'**
  String cartPanelCancelTicketMessage(Object ticketId);

  /// No description provided for @cartPanelKeepButton.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get cartPanelKeepButton;

  /// No description provided for @cartPanelCancelTicketButton.
  ///
  /// In en, this message translates to:
  /// **'Cancel Ticket'**
  String get cartPanelCancelTicketButton;

  /// No description provided for @cartPanelCancelTicketFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to cancel ticket: {error}'**
  String cartPanelCancelTicketFailed(Object error);

  /// No description provided for @cartPanelTicketCancelled.
  ///
  /// In en, this message translates to:
  /// **'Ticket cancelled'**
  String get cartPanelTicketCancelled;

  /// No description provided for @cartPanelTicketLabel.
  ///
  /// In en, this message translates to:
  /// **'Ticket'**
  String get cartPanelTicketLabel;

  /// No description provided for @cartPanelWalkIn.
  ///
  /// In en, this message translates to:
  /// **'Walk-in'**
  String get cartPanelWalkIn;

  /// No description provided for @cartPanelCustomerFallback.
  ///
  /// In en, this message translates to:
  /// **'Customer #{id}'**
  String cartPanelCustomerFallback(Object id);

  /// No description provided for @cartPanelSearchCustomerHint.
  ///
  /// In en, this message translates to:
  /// **'Search name or phone'**
  String get cartPanelSearchCustomerHint;

  /// No description provided for @cartPanelWalkInNoCustomerButton.
  ///
  /// In en, this message translates to:
  /// **'Walk-in (no customer)'**
  String get cartPanelWalkInNoCustomerButton;

  /// No description provided for @cartPanelLoadCustomersFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load customers: {error}'**
  String cartPanelLoadCustomersFailed(Object error);

  /// No description provided for @cartPanelNoCustomersFound.
  ///
  /// In en, this message translates to:
  /// **'No customers found'**
  String get cartPanelNoCustomersFound;

  /// No description provided for @loyaltyRedeemRewardTitle.
  ///
  /// In en, this message translates to:
  /// **'Redeem a Reward'**
  String get loyaltyRedeemRewardTitle;

  /// No description provided for @loyaltyPointsBalance.
  ///
  /// In en, this message translates to:
  /// **'Points balance: {points}'**
  String loyaltyPointsBalance(Object points);

  /// No description provided for @loyaltyLoadRewardsFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load rewards: {error}'**
  String loyaltyLoadRewardsFailed(Object error);

  /// No description provided for @loyaltyNoRewardsAvailable.
  ///
  /// In en, this message translates to:
  /// **'No rewards available'**
  String get loyaltyNoRewardsAvailable;

  /// No description provided for @loyaltyRewardCost.
  ///
  /// In en, this message translates to:
  /// **'{points} points'**
  String loyaltyRewardCost(Object points);

  /// No description provided for @loyaltyRewardMinOrderRequirement.
  ///
  /// In en, this message translates to:
  /// **'Requires {amount} order total'**
  String loyaltyRewardMinOrderRequirement(Object amount);

  /// No description provided for @loyaltyRedeemRewardButton.
  ///
  /// In en, this message translates to:
  /// **'Redeem Reward'**
  String get loyaltyRedeemRewardButton;

  /// No description provided for @loyaltyRewardDiscountLabel.
  ///
  /// In en, this message translates to:
  /// **'Reward'**
  String get loyaltyRewardDiscountLabel;

  /// No description provided for @loyaltyClearRewardButton.
  ///
  /// In en, this message translates to:
  /// **'Remove reward'**
  String get loyaltyClearRewardButton;

  /// No description provided for @loyaltyPointsEarnedReceipt.
  ///
  /// In en, this message translates to:
  /// **'Points Earned'**
  String get loyaltyPointsEarnedReceipt;

  /// No description provided for @loyaltyUpdatedBalanceReceipt.
  ///
  /// In en, this message translates to:
  /// **'Updated Balance'**
  String get loyaltyUpdatedBalanceReceipt;

  /// No description provided for @loyaltyRewardRedeemedReceipt.
  ///
  /// In en, this message translates to:
  /// **'Reward Redeemed'**
  String get loyaltyRewardRedeemedReceipt;

  /// No description provided for @rewardsManagementTitle.
  ///
  /// In en, this message translates to:
  /// **'Rewards'**
  String get rewardsManagementTitle;

  /// No description provided for @rewardsManagementAddTooltip.
  ///
  /// In en, this message translates to:
  /// **'Add reward'**
  String get rewardsManagementAddTooltip;

  /// No description provided for @rewardsManagementEmpty.
  ///
  /// In en, this message translates to:
  /// **'No rewards yet'**
  String get rewardsManagementEmpty;

  /// No description provided for @rewardsManagementLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load rewards: {error}'**
  String rewardsManagementLoadFailed(Object error);

  /// No description provided for @rewardsManagementPointsCostLabel.
  ///
  /// In en, this message translates to:
  /// **'Points Cost'**
  String get rewardsManagementPointsCostLabel;

  /// No description provided for @rewardsManagementDiscountTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Discount Type'**
  String get rewardsManagementDiscountTypeLabel;

  /// No description provided for @rewardsManagementDiscountTypeFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed Amount'**
  String get rewardsManagementDiscountTypeFixed;

  /// No description provided for @rewardsManagementDiscountTypePercent.
  ///
  /// In en, this message translates to:
  /// **'Percentage'**
  String get rewardsManagementDiscountTypePercent;

  /// No description provided for @rewardsManagementDiscountValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Discount Value'**
  String get rewardsManagementDiscountValueLabel;

  /// No description provided for @rewardsManagementMinOrderLabel.
  ///
  /// In en, this message translates to:
  /// **'Require minimum order amount'**
  String get rewardsManagementMinOrderLabel;

  /// No description provided for @rewardsManagementMinOrderAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Minimum Order Amount'**
  String get rewardsManagementMinOrderAmountLabel;

  /// No description provided for @rewardsManagementMinOrderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{amount}+ order'**
  String rewardsManagementMinOrderSubtitle(Object amount);

  /// No description provided for @rewardsManagementEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Reward'**
  String get rewardsManagementEditTitle;

  /// No description provided for @rewardsManagementAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Reward'**
  String get rewardsManagementAddTitle;

  /// No description provided for @rewardsManagementSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save reward: {error}'**
  String rewardsManagementSaveFailed(Object error);

  /// No description provided for @rewardsManagementPointsCostSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{points} points'**
  String rewardsManagementPointsCostSubtitle(Object points);

  /// No description provided for @posDrawerDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get posDrawerDiscounts;

  /// No description provided for @discountManagementTitle.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get discountManagementTitle;

  /// No description provided for @discountManagementAddTooltip.
  ///
  /// In en, this message translates to:
  /// **'Add discount'**
  String get discountManagementAddTooltip;

  /// No description provided for @discountManagementEmpty.
  ///
  /// In en, this message translates to:
  /// **'No discounts yet'**
  String get discountManagementEmpty;

  /// No description provided for @discountManagementLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load discounts: {error}'**
  String discountManagementLoadFailed(Object error);

  /// No description provided for @discountManagementDiscountTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Discount Type'**
  String get discountManagementDiscountTypeLabel;

  /// No description provided for @discountManagementDiscountTypeFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed Amount'**
  String get discountManagementDiscountTypeFixed;

  /// No description provided for @discountManagementDiscountTypePercent.
  ///
  /// In en, this message translates to:
  /// **'Percentage'**
  String get discountManagementDiscountTypePercent;

  /// No description provided for @discountManagementDiscountValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Discount Value'**
  String get discountManagementDiscountValueLabel;

  /// No description provided for @discountManagementEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Discount'**
  String get discountManagementEditTitle;

  /// No description provided for @discountManagementAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Discount'**
  String get discountManagementAddTitle;

  /// No description provided for @discountManagementSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save discount: {error}'**
  String discountManagementSaveFailed(Object error);

  /// No description provided for @discountManagementDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Discount?'**
  String get discountManagementDeleteTitle;

  /// No description provided for @discountManagementDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete \"{name}\". This cannot be undone.'**
  String discountManagementDeleteMessage(Object name);

  /// No description provided for @discountManagementDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete discount: {error}'**
  String discountManagementDeleteFailed(Object error);

  /// No description provided for @cartPanelFooterCharge.
  ///
  /// In en, this message translates to:
  /// **'Charge'**
  String get cartPanelFooterCharge;

  /// No description provided for @cartPanelFooterHold.
  ///
  /// In en, this message translates to:
  /// **'Hold'**
  String get cartPanelFooterHold;

  /// No description provided for @cartTotalsItemDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Item Discounts'**
  String get cartTotalsItemDiscounts;

  /// No description provided for @cartTotalsTicketHeld.
  ///
  /// In en, this message translates to:
  /// **'Ticket #{ticketNumber} held'**
  String cartTotalsTicketHeld(Object ticketNumber);

  /// No description provided for @cartTotalsHoldFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not hold order: {error}'**
  String cartTotalsHoldFailed(Object error);

  /// No description provided for @cartTotalsHold.
  ///
  /// In en, this message translates to:
  /// **'Hold'**
  String get cartTotalsHold;

  /// No description provided for @cartTotalsAddDiscount.
  ///
  /// In en, this message translates to:
  /// **'Add Discount'**
  String get cartTotalsAddDiscount;

  /// No description provided for @cartTotalsFixedAmount.
  ///
  /// In en, this message translates to:
  /// **'Fixed {symbol}'**
  String cartTotalsFixedAmount(String symbol);

  /// No description provided for @cartTotalsPercentAmount.
  ///
  /// In en, this message translates to:
  /// **'Percent %'**
  String get cartTotalsPercentAmount;

  /// No description provided for @cartTotalsAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount ({symbol})'**
  String cartTotalsAmountLabel(String symbol);

  /// No description provided for @cartTotalsPercentLabel.
  ///
  /// In en, this message translates to:
  /// **'Percent (%)'**
  String get cartTotalsPercentLabel;

  /// No description provided for @cartTotalsQuickSelect.
  ///
  /// In en, this message translates to:
  /// **'Quick select:'**
  String get cartTotalsQuickSelect;

  /// No description provided for @cartTotalsPickFromCatalog.
  ///
  /// In en, this message translates to:
  /// **'Pick from discount list'**
  String get cartTotalsPickFromCatalog;

  /// No description provided for @cartTotalsDiscountApplied.
  ///
  /// In en, this message translates to:
  /// **'Discount: {name}'**
  String cartTotalsDiscountApplied(Object name);

  /// No description provided for @discountPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Select Discount'**
  String get discountPickerTitle;

  /// No description provided for @discountPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No active discounts available'**
  String get discountPickerEmpty;

  /// No description provided for @discountPickerLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load discounts: {error}'**
  String discountPickerLoadFailed(Object error);

  /// No description provided for @cartTotalsRemoveDiscount.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get cartTotalsRemoveDiscount;

  /// No description provided for @categoryTabsAllItems.
  ///
  /// In en, this message translates to:
  /// **'All Items'**
  String get categoryTabsAllItems;

  /// No description provided for @heldTicketsCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel ticket'**
  String get heldTicketsCancelTitle;

  /// No description provided for @heldTicketsCancelConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to cancel Ticket #{ticketId}? This cannot be undone.'**
  String heldTicketsCancelConfirm(Object ticketId);

  /// No description provided for @heldTicketsKeep.
  ///
  /// In en, this message translates to:
  /// **'KEEP'**
  String get heldTicketsKeep;

  /// No description provided for @heldTicketsCancelTicketButton.
  ///
  /// In en, this message translates to:
  /// **'CANCEL TICKET'**
  String get heldTicketsCancelTicketButton;

  /// No description provided for @heldTicketsCancelFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to cancel ticket: {error}'**
  String heldTicketsCancelFailed(Object error);

  /// No description provided for @heldTicketsCancelled.
  ///
  /// In en, this message translates to:
  /// **'Ticket #{ticketId} cancelled'**
  String heldTicketsCancelled(Object ticketId);

  /// No description provided for @heldTicketsTitle.
  ///
  /// In en, this message translates to:
  /// **'Held Tickets'**
  String get heldTicketsTitle;

  /// No description provided for @heldTicketsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search tickets...'**
  String get heldTicketsSearchHint;

  /// No description provided for @heldTicketsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No held tickets'**
  String get heldTicketsEmpty;

  /// No description provided for @heldTicketsEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Tap \"Hold\" on a sale to save it here'**
  String get heldTicketsEmptyHint;

  /// No description provided for @heldTicketsTicketLabel.
  ///
  /// In en, this message translates to:
  /// **'Ticket #{ticketNumber}'**
  String heldTicketsTicketLabel(Object ticketNumber);

  /// No description provided for @heldTicketsTapToRestore.
  ///
  /// In en, this message translates to:
  /// **'Tap to restore'**
  String get heldTicketsTapToRestore;

  /// No description provided for @heldTicketsItemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String heldTicketsItemsCount(Object count);

  /// No description provided for @heldTicketsResumeOrder.
  ///
  /// In en, this message translates to:
  /// **'Resume Order'**
  String get heldTicketsResumeOrder;

  /// No description provided for @heldTicketsPrintBill.
  ///
  /// In en, this message translates to:
  /// **'Print Bill'**
  String get heldTicketsPrintBill;

  /// No description provided for @heldTicketsPrintBillAgain.
  ///
  /// In en, this message translates to:
  /// **'Print Bill Again'**
  String get heldTicketsPrintBillAgain;

  /// No description provided for @heldTicketsUnpaidBadge.
  ///
  /// In en, this message translates to:
  /// **'UNPAID'**
  String get heldTicketsUnpaidBadge;

  /// No description provided for @heldTicketsBillPrintedBadge.
  ///
  /// In en, this message translates to:
  /// **'BILL PRINTED'**
  String get heldTicketsBillPrintedBadge;

  /// No description provided for @heldTicketsQrOrderBadge.
  ///
  /// In en, this message translates to:
  /// **'QR ORDER'**
  String get heldTicketsQrOrderBadge;

  /// No description provided for @heldTicketsBillPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Bill Preview'**
  String get heldTicketsBillPreviewTitle;

  /// No description provided for @heldTicketsSessionBadge.
  ///
  /// In en, this message translates to:
  /// **'SESSION'**
  String get heldTicketsSessionBadge;

  /// No description provided for @heldTicketsSessionTitle.
  ///
  /// In en, this message translates to:
  /// **'Table {table}'**
  String heldTicketsSessionTitle(Object table);

  /// No description provided for @heldTicketsSessionOrdersCount.
  ///
  /// In en, this message translates to:
  /// **'{count} orders'**
  String heldTicketsSessionOrdersCount(Object count);

  /// No description provided for @heldTicketsSessionPayButton.
  ///
  /// In en, this message translates to:
  /// **'Pay Bill'**
  String get heldTicketsSessionPayButton;

  /// No description provided for @heldTicketsSessionCreditButton.
  ///
  /// In en, this message translates to:
  /// **'Credit'**
  String get heldTicketsSessionCreditButton;

  /// Button on a table-session card that prints one separate bill per ticket in the session, instead of one combined bill for the whole table.
  ///
  /// In en, this message translates to:
  /// **'Print Each Ticket'**
  String get heldTicketsPrintEachButton;

  /// Tooltip on the small print button inside a single order chip on a table-session card.
  ///
  /// In en, this message translates to:
  /// **'Print bill for ticket {label}'**
  String heldTicketsPrintOneTooltip(Object label);

  /// Success message after printing a single order's bill from a table session.
  ///
  /// In en, this message translates to:
  /// **'Printed bill for {label}'**
  String heldTicketsPrintOneSuccess(Object label);

  /// Shown when Print Each Ticket is pressed on a session with no tickets.
  ///
  /// In en, this message translates to:
  /// **'This session has no tickets to print.'**
  String get heldTicketsNoTicketsToPrint;

  /// Success message after printing one bill per ticket.
  ///
  /// In en, this message translates to:
  /// **'Printed {count} ticket bill(s)'**
  String heldTicketsPrintEachSuccess(Object count);

  /// Shown when printing one bill per ticket fails partway through, so the cashier knows which ticket still needs printing.
  ///
  /// In en, this message translates to:
  /// **'Printed {done} of {total} ticket bills — stopped at {ticket}. Check the printer and print the rest again.'**
  String heldTicketsPrintEachFailed(Object done, Object total, Object ticket);

  /// No description provided for @heldTicketsSessionNewOrderTooltip.
  ///
  /// In en, this message translates to:
  /// **'New order for this table'**
  String get heldTicketsSessionNewOrderTooltip;

  /// No description provided for @heldTicketsSessionNewOrderConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Start a new order?'**
  String get heldTicketsSessionNewOrderConfirmTitle;

  /// No description provided for @heldTicketsSessionNewOrderConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Your current cart has items that haven\'t been held or sent yet. Starting a new order for {table} will clear them. Continue?'**
  String heldTicketsSessionNewOrderConfirmBody(Object table);

  /// No description provided for @heldTicketsSessionNewOrderFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start a new order: {error}'**
  String heldTicketsSessionNewOrderFailed(Object error);

  /// No description provided for @heldTicketsSendToKitchenButton.
  ///
  /// In en, this message translates to:
  /// **'Send to Kitchen'**
  String get heldTicketsSendToKitchenButton;

  /// No description provided for @heldTicketsSendToKitchenSuccess.
  ///
  /// In en, this message translates to:
  /// **'Sent {count} order(s) to kitchen'**
  String heldTicketsSendToKitchenSuccess(Object count);

  /// No description provided for @heldTicketsUnsentOrderBadge.
  ///
  /// In en, this message translates to:
  /// **'NEW'**
  String get heldTicketsUnsentOrderBadge;

  /// No description provided for @heldTicketsRejectedOrderBadge.
  ///
  /// In en, this message translates to:
  /// **'REJECTED'**
  String get heldTicketsRejectedOrderBadge;

  /// No description provided for @modifierSheetQuantity.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get modifierSheetQuantity;

  /// No description provided for @modifierSheetNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Add a note...'**
  String get modifierSheetNoteHint;

  /// No description provided for @modifierSheetValidationError.
  ///
  /// In en, this message translates to:
  /// **'Please select an option for all required modifiers.'**
  String get modifierSheetValidationError;

  /// No description provided for @modifierSheetLineTotal.
  ///
  /// In en, this message translates to:
  /// **'Line Total'**
  String get modifierSheetLineTotal;

  /// No description provided for @modifierSheetUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get modifierSheetUpdate;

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

  /// No description provided for @phoneScannerConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting POS to scanner relay...'**
  String get phoneScannerConnecting;

  /// No description provided for @phoneScannerWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for phone scanner'**
  String get phoneScannerWaiting;

  /// No description provided for @phoneScannerStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not start phone scanner session'**
  String get phoneScannerStartFailed;

  /// No description provided for @phoneScannerStopped.
  ///
  /// In en, this message translates to:
  /// **'Scanner session stopped'**
  String get phoneScannerStopped;

  /// No description provided for @phoneScannerDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Phone scanner'**
  String get phoneScannerDialogTitle;

  /// No description provided for @phoneScannerInstructions.
  ///
  /// In en, this message translates to:
  /// **'On the phone, open Phone 1D Scanner. Enter the Windows computer/server LAN address and this code:'**
  String get phoneScannerInstructions;

  /// No description provided for @phoneScannerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get phoneScannerUnavailable;

  /// No description provided for @phoneScannerCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy session code'**
  String get phoneScannerCopyCode;

  /// No description provided for @phoneScannerExampleUrl.
  ///
  /// In en, this message translates to:
  /// **'Example phone URL: http://192.168.1.10:8081\nDo not enter localhost on the phone.'**
  String get phoneScannerExampleUrl;

  /// No description provided for @phoneScannerStopSession.
  ///
  /// In en, this message translates to:
  /// **'Stop session'**
  String get phoneScannerStopSession;

  /// No description provided for @phoneScannerKeepRunning.
  ///
  /// In en, this message translates to:
  /// **'Keep running'**
  String get phoneScannerKeepRunning;

  /// No description provided for @phoneScannerPhoneReady.
  ///
  /// In en, this message translates to:
  /// **'Phone connected and ready'**
  String get phoneScannerPhoneReady;

  /// No description provided for @phoneScannerPhoneDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Phone disconnected — session stopped'**
  String get phoneScannerPhoneDisconnected;

  /// No description provided for @phoneScannerRelayError.
  ///
  /// In en, this message translates to:
  /// **'Scanner relay error'**
  String get phoneScannerRelayError;

  /// No description provided for @phoneScannerConnectedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Phone scanner connected'**
  String get phoneScannerConnectedTooltip;

  /// No description provided for @phoneScannerConnectTooltip.
  ///
  /// In en, this message translates to:
  /// **'Connect phone scanner'**
  String get phoneScannerConnectTooltip;

  /// No description provided for @phoneScannerSessionStoppedStatus.
  ///
  /// In en, this message translates to:
  /// **'Scanner session is stopped'**
  String get phoneScannerSessionStoppedStatus;

  /// No description provided for @phoneScannerScanQrLabel.
  ///
  /// In en, this message translates to:
  /// **'Scan this QR code'**
  String get phoneScannerScanQrLabel;

  /// No description provided for @phoneScannerOrManualLabel.
  ///
  /// In en, this message translates to:
  /// **'Or enter manually'**
  String get phoneScannerOrManualLabel;

  /// No description provided for @phoneScannerServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Server: {server}'**
  String phoneScannerServerLabel(Object server);

  /// No description provided for @phoneScannerQrUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t detect a LAN address automatically. Connect this computer to Wi-Fi/LAN, or enter the address manually on the phone.'**
  String get phoneScannerQrUnavailable;

  /// No description provided for @productCardOutOfStock.
  ///
  /// In en, this message translates to:
  /// **'Out of Stock'**
  String get productCardOutOfStock;

  /// No description provided for @cartOnlyStockAvailable.
  ///
  /// In en, this message translates to:
  /// **'Only {count} available'**
  String cartOnlyStockAvailable(Object count);

  /// No description provided for @statusBarToggleMenu.
  ///
  /// In en, this message translates to:
  /// **'Toggle menu'**
  String get statusBarToggleMenu;

  /// No description provided for @statusBarShiftLabel.
  ///
  /// In en, this message translates to:
  /// **'Shift'**
  String get statusBarShiftLabel;

  /// No description provided for @statusBarOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get statusBarOnline;

  /// No description provided for @statusBarOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get statusBarOffline;

  /// No description provided for @statusBarTransactions.
  ///
  /// In en, this message translates to:
  /// **'Trans'**
  String get statusBarTransactions;

  /// No description provided for @statusBarBills.
  ///
  /// In en, this message translates to:
  /// **'Bills'**
  String get statusBarBills;

  /// No description provided for @tableSelectorTitle.
  ///
  /// In en, this message translates to:
  /// **'Select Table'**
  String get tableSelectorTitle;

  /// No description provided for @tableSelectorEmpty.
  ///
  /// In en, this message translates to:
  /// **'No tables available'**
  String get tableSelectorEmpty;

  /// No description provided for @tableSelectorInUseBadge.
  ///
  /// In en, this message translates to:
  /// **'IN USE'**
  String get tableSelectorInUseBadge;

  /// No description provided for @tableSelectorInUse.
  ///
  /// In en, this message translates to:
  /// **'{table} is in use'**
  String tableSelectorInUse(Object table);

  /// No description provided for @tableSelectorNoTable.
  ///
  /// In en, this message translates to:
  /// **'No Table'**
  String get tableSelectorNoTable;

  /// No description provided for @tableSelectorSelectedLabel.
  ///
  /// In en, this message translates to:
  /// **'Selected: {table}'**
  String tableSelectorSelectedLabel(Object table);

  /// No description provided for @tableSelectorNoneSelected.
  ///
  /// In en, this message translates to:
  /// **'No table selected'**
  String get tableSelectorNoneSelected;

  /// No description provided for @waitingTicketsTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting Numbers'**
  String get waitingTicketsTitle;

  /// No description provided for @waitingTicketsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No waiting customers'**
  String get waitingTicketsEmpty;

  /// No description provided for @waitingTicketsItemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String waitingTicketsItemsCount(Object count);

  /// No description provided for @waitingTicketsReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get waitingTicketsReady;

  /// No description provided for @waitingTicketsCollected.
  ///
  /// In en, this message translates to:
  /// **'Collected'**
  String get waitingTicketsCollected;

  /// No description provided for @waitingTicketsPrintYourNumber.
  ///
  /// In en, this message translates to:
  /// **'Your Number'**
  String get waitingTicketsPrintYourNumber;

  /// No description provided for @waitingTicketsPrintInstruction.
  ///
  /// In en, this message translates to:
  /// **'Please come to the counter when your number is called'**
  String get waitingTicketsPrintInstruction;

  /// No description provided for @cashierPerformanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Sales by Cashier'**
  String get cashierPerformanceTitle;

  /// No description provided for @reportsNoDataForPeriod.
  ///
  /// In en, this message translates to:
  /// **'No data for this period'**
  String get reportsNoDataForPeriod;

  /// No description provided for @reportsTxCount.
  ///
  /// In en, this message translates to:
  /// **'{count} tx'**
  String reportsTxCount(Object count);

  /// No description provided for @categoryPerformanceTopByRevenue.
  ///
  /// In en, this message translates to:
  /// **'Top Categories by Revenue'**
  String get categoryPerformanceTopByRevenue;

  /// No description provided for @categoryPerformanceFallbackName.
  ///
  /// In en, this message translates to:
  /// **'Category #{id}'**
  String categoryPerformanceFallbackName(Object id);

  /// No description provided for @categoryPerformanceItemsSoldCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items sold'**
  String categoryPerformanceItemsSoldCount(Object count);

  /// No description provided for @discountsScreenSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get discountsScreenSummary;

  /// No description provided for @discountsScreenDiscountsGiven.
  ///
  /// In en, this message translates to:
  /// **'Discounts Given'**
  String get discountsScreenDiscountsGiven;

  /// No description provided for @discountsScreenTotalDiscountAmount.
  ///
  /// In en, this message translates to:
  /// **'Total Discount Amount'**
  String get discountsScreenTotalDiscountAmount;

  /// No description provided for @discountsScreenNoData.
  ///
  /// In en, this message translates to:
  /// **'No discounts for this period'**
  String get discountsScreenNoData;

  /// No description provided for @discountsScreenChartTitle.
  ///
  /// In en, this message translates to:
  /// **'Discount Amount'**
  String get discountsScreenChartTitle;

  /// No description provided for @discountsScreenTransactionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Discount Transactions'**
  String get discountsScreenTransactionsTitle;

  /// No description provided for @monthlySalesTitle.
  ///
  /// In en, this message translates to:
  /// **'Monthly Sales — {year}'**
  String monthlySalesTitle(Object year);

  /// No description provided for @monthlySalesPreviousYear.
  ///
  /// In en, this message translates to:
  /// **'Previous year'**
  String get monthlySalesPreviousYear;

  /// No description provided for @monthlySalesNextYear.
  ///
  /// In en, this message translates to:
  /// **'Next year'**
  String get monthlySalesNextYear;

  /// No description provided for @monthlySalesNoData.
  ///
  /// In en, this message translates to:
  /// **'No data for this year'**
  String get monthlySalesNoData;

  /// No description provided for @monthlySalesTotalRevenue.
  ///
  /// In en, this message translates to:
  /// **'Total Revenue'**
  String get monthlySalesTotalRevenue;

  /// No description provided for @paymentMixShareByMethod.
  ///
  /// In en, this message translates to:
  /// **'Share by Payment Method'**
  String get paymentMixShareByMethod;

  /// No description provided for @paymentMixTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total:'**
  String get paymentMixTotalLabel;

  /// No description provided for @reportsHubSalesReportsSection.
  ///
  /// In en, this message translates to:
  /// **'Sales Reports'**
  String get reportsHubSalesReportsSection;

  /// No description provided for @reportsHubSalesSummarySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Daily sales totals with filters by store & cashier'**
  String get reportsHubSalesSummarySubtitle;

  /// No description provided for @reportsHubSalesByItemSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Quantity sold, gross, discount & net per product'**
  String get reportsHubSalesByItemSubtitle;

  /// No description provided for @reportsHubSalesByCategorySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Revenue & quantity per product category'**
  String get reportsHubSalesByCategorySubtitle;

  /// No description provided for @reportsHubSalesByCashierSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sales totals & transaction counts per cashier'**
  String get reportsHubSalesByCashierSubtitle;

  /// No description provided for @reportsHubPaymentMixSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Revenue breakdown by payment method'**
  String get reportsHubPaymentMixSubtitle;

  /// No description provided for @reportsHubReceiptsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'In-depth sales with items, customers & payments'**
  String get reportsHubReceiptsSubtitle;

  /// No description provided for @reportsHubSalesByModifierTitle.
  ///
  /// In en, this message translates to:
  /// **'Sales by Modifier'**
  String get reportsHubSalesByModifierTitle;

  /// No description provided for @reportsHubSalesByModifierSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Revenue & quantity per modifier option'**
  String get reportsHubSalesByModifierSubtitle;

  /// No description provided for @reportsHubDiscountsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Discounts applied across receipts'**
  String get reportsHubDiscountsSubtitle;

  /// No description provided for @reportsHubTaxesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Taxable sales & tax collected per day'**
  String get reportsHubTaxesSubtitle;

  /// No description provided for @reportsHubOtherReportsSection.
  ///
  /// In en, this message translates to:
  /// **'Other Reports'**
  String get reportsHubOtherReportsSection;

  /// No description provided for @reportsHubDailyReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily Report'**
  String get reportsHubDailyReportTitle;

  /// No description provided for @reportsHubDailyReportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Today\'s sales snapshot with top products & payments'**
  String get reportsHubDailyReportSubtitle;

  /// No description provided for @reportsHubTopProductsTitle.
  ///
  /// In en, this message translates to:
  /// **'Top Products'**
  String get reportsHubTopProductsTitle;

  /// No description provided for @reportsHubTopProductsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Best-selling items by quantity & revenue'**
  String get reportsHubTopProductsSubtitle;

  /// No description provided for @reportsHubPerformanceSection.
  ///
  /// In en, this message translates to:
  /// **'Performance'**
  String get reportsHubPerformanceSection;

  /// No description provided for @reportsHubMonthlySalesTitle.
  ///
  /// In en, this message translates to:
  /// **'Monthly Sales'**
  String get reportsHubMonthlySalesTitle;

  /// No description provided for @reportsHubMonthlySalesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Revenue trend across months in a year'**
  String get reportsHubMonthlySalesSubtitle;

  /// No description provided for @reportsHubStockMovementsTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock Movements'**
  String get reportsHubStockMovementsTitle;

  /// No description provided for @reportsHubStockMovementsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'In/out movements within a date range'**
  String get reportsHubStockMovementsSubtitle;

  /// No description provided for @reportsHubChangeDateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Change date'**
  String get reportsHubChangeDateTooltip;

  /// No description provided for @reportsHubGrossSales.
  ///
  /// In en, this message translates to:
  /// **'Gross Sales'**
  String get reportsHubGrossSales;

  /// No description provided for @reportsHubNetSales.
  ///
  /// In en, this message translates to:
  /// **'Net Sales'**
  String get reportsHubNetSales;

  /// No description provided for @reportsHubTransactions.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get reportsHubTransactions;

  /// No description provided for @reportsHubAvgPerSale.
  ///
  /// In en, this message translates to:
  /// **'Avg per Sale'**
  String get reportsHubAvgPerSale;

  /// No description provided for @reportsHubPaymentBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Payment Breakdown'**
  String get reportsHubPaymentBreakdown;

  /// No description provided for @reportsHubQuantitySold.
  ///
  /// In en, this message translates to:
  /// **'{count} sold'**
  String reportsHubQuantitySold(Object count);

  /// No description provided for @reportsHubCashierPerformanceSection.
  ///
  /// In en, this message translates to:
  /// **'Cashier Performance'**
  String get reportsHubCashierPerformanceSection;

  /// No description provided for @reportsHubNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'N/A'**
  String get reportsHubNotAvailable;

  /// No description provided for @salesByItemSortByRevenue.
  ///
  /// In en, this message translates to:
  /// **'By Revenue'**
  String get salesByItemSortByRevenue;

  /// No description provided for @salesByItemSortByQuantity.
  ///
  /// In en, this message translates to:
  /// **'By Quantity'**
  String get salesByItemSortByQuantity;

  /// No description provided for @salesByItemTopItems.
  ///
  /// In en, this message translates to:
  /// **'Top Items'**
  String get salesByItemTopItems;

  /// No description provided for @salesByItemSkuLabel.
  ///
  /// In en, this message translates to:
  /// **'SKU:'**
  String get salesByItemSkuLabel;

  /// No description provided for @salesByItemGrossLabel.
  ///
  /// In en, this message translates to:
  /// **'Gross'**
  String get salesByItemGrossLabel;

  /// No description provided for @salesByItemNetLabel.
  ///
  /// In en, this message translates to:
  /// **'Net'**
  String get salesByItemNetLabel;

  /// No description provided for @reportsSalesByModifier.
  ///
  /// In en, this message translates to:
  /// **'Sales by Modifier'**
  String get reportsSalesByModifier;

  /// No description provided for @salesByModifierTopOptionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Top Modifier Options by Revenue'**
  String get salesByModifierTopOptionsTitle;

  /// No description provided for @reportsRevenue.
  ///
  /// In en, this message translates to:
  /// **'Revenue'**
  String get reportsRevenue;

  /// No description provided for @reportsSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get reportsSummary;

  /// No description provided for @reportsGrossSales.
  ///
  /// In en, this message translates to:
  /// **'Gross Sales'**
  String get reportsGrossSales;

  /// No description provided for @reportsNetSales.
  ///
  /// In en, this message translates to:
  /// **'Net Sales'**
  String get reportsNetSales;

  /// No description provided for @reportsSalesCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Sales Count'**
  String get reportsSalesCountLabel;

  /// No description provided for @reportsItemsSold.
  ///
  /// In en, this message translates to:
  /// **'Items Sold'**
  String get reportsItemsSold;

  /// No description provided for @reportsAvgSale.
  ///
  /// In en, this message translates to:
  /// **'Avg Sale'**
  String get reportsAvgSale;

  /// No description provided for @reportsPaymentMethods.
  ///
  /// In en, this message translates to:
  /// **'Payment Methods'**
  String get reportsPaymentMethods;

  /// No description provided for @reportsTransactionsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} tx'**
  String reportsTransactionsCount(Object count);

  /// No description provided for @reportsNoReceiptsForPeriod.
  ///
  /// In en, this message translates to:
  /// **'No receipts for this period'**
  String get reportsNoReceiptsForPeriod;

  /// No description provided for @reportsGross.
  ///
  /// In en, this message translates to:
  /// **'Gross'**
  String get reportsGross;

  /// No description provided for @reportsBalance.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get reportsBalance;

  /// No description provided for @reportsCreditSale.
  ///
  /// In en, this message translates to:
  /// **'Credit Sale'**
  String get reportsCreditSale;

  /// No description provided for @reportsTransactions.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get reportsTransactions;

  /// No description provided for @reportsAvgPerSale.
  ///
  /// In en, this message translates to:
  /// **'Avg per Sale'**
  String get reportsAvgPerSale;

  /// No description provided for @reportsNetSalesPerDay.
  ///
  /// In en, this message translates to:
  /// **'Net Sales per Day'**
  String get reportsNetSalesPerDay;

  /// No description provided for @reportsSalesByCashier.
  ///
  /// In en, this message translates to:
  /// **'Sales by Cashier'**
  String get reportsSalesByCashier;

  /// No description provided for @reportsDailyBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Daily Breakdown'**
  String get reportsDailyBreakdown;

  /// No description provided for @reportsOrders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get reportsOrders;

  /// No description provided for @reportsNet.
  ///
  /// In en, this message translates to:
  /// **'Net'**
  String get reportsNet;

  /// No description provided for @reportsSalesCountSingular.
  ///
  /// In en, this message translates to:
  /// **'{count} sale'**
  String reportsSalesCountSingular(Object count);

  /// No description provided for @reportsSalesCountPlural.
  ///
  /// In en, this message translates to:
  /// **'{count} sales'**
  String reportsSalesCountPlural(Object count);

  /// No description provided for @reportsStockMovements.
  ///
  /// In en, this message translates to:
  /// **'Stock Movements'**
  String get reportsStockMovements;

  /// No description provided for @reportsNoMovementsForPeriod.
  ///
  /// In en, this message translates to:
  /// **'No movements for this period'**
  String get reportsNoMovementsForPeriod;

  /// No description provided for @reportsProductFallback.
  ///
  /// In en, this message translates to:
  /// **'Product #{id}'**
  String reportsProductFallback(Object id);

  /// No description provided for @reportsTotalTaxCollected.
  ///
  /// In en, this message translates to:
  /// **'Total Tax Collected'**
  String get reportsTotalTaxCollected;

  /// No description provided for @reportsNoTaxDataForPeriod.
  ///
  /// In en, this message translates to:
  /// **'No tax data for this period'**
  String get reportsNoTaxDataForPeriod;

  /// No description provided for @reportsTaxCollectedPerDay.
  ///
  /// In en, this message translates to:
  /// **'Tax Collected per Day'**
  String get reportsTaxCollectedPerDay;

  /// No description provided for @reportsTaxableSales.
  ///
  /// In en, this message translates to:
  /// **'Taxable Sales'**
  String get reportsTaxableSales;

  /// No description provided for @reportsTaxCollected.
  ///
  /// In en, this message translates to:
  /// **'Tax Collected'**
  String get reportsTaxCollected;

  /// No description provided for @reportsSalesLabel.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get reportsSalesLabel;

  /// No description provided for @reportsTopProducts.
  ///
  /// In en, this message translates to:
  /// **'Top Products'**
  String get reportsTopProducts;

  /// No description provided for @reportsQuantitySold.
  ///
  /// In en, this message translates to:
  /// **'{qty} sold'**
  String reportsQuantitySold(Object qty);

  /// No description provided for @reportFilterToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get reportFilterToday;

  /// No description provided for @reportFilterYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get reportFilterYesterday;

  /// No description provided for @reportFilterThisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get reportFilterThisWeek;

  /// No description provided for @reportFilterLastWeek.
  ///
  /// In en, this message translates to:
  /// **'Last week'**
  String get reportFilterLastWeek;

  /// No description provided for @reportFilterThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get reportFilterThisMonth;

  /// No description provided for @reportFilterLastMonth.
  ///
  /// In en, this message translates to:
  /// **'Last month'**
  String get reportFilterLastMonth;

  /// No description provided for @reportFilterLast7Days.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get reportFilterLast7Days;

  /// No description provided for @reportFilterLast30Days.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get reportFilterLast30Days;

  /// No description provided for @reportFilterThisYear.
  ///
  /// In en, this message translates to:
  /// **'This Year'**
  String get reportFilterThisYear;

  /// No description provided for @reportFilterCustomRange.
  ///
  /// In en, this message translates to:
  /// **'Custom range…'**
  String get reportFilterCustomRange;

  /// No description provided for @reportFilterAllDay.
  ///
  /// In en, this message translates to:
  /// **'All day'**
  String get reportFilterAllDay;

  /// No description provided for @reportFilterCustomPeriod.
  ///
  /// In en, this message translates to:
  /// **'Custom period'**
  String get reportFilterCustomPeriod;

  /// No description provided for @reportFilterStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get reportFilterStart;

  /// No description provided for @reportFilterEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get reportFilterEnd;

  /// No description provided for @reportFilterAllCashiers.
  ///
  /// In en, this message translates to:
  /// **'All cashiers'**
  String get reportFilterAllCashiers;

  /// No description provided for @reportPaginationPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get reportPaginationPreviousPage;

  /// No description provided for @reportPaginationNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get reportPaginationNextPage;

  /// No description provided for @reportPaginationPageInfo.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {totalPages} ({total} total)'**
  String reportPaginationPageInfo(Object page, Object totalPages, Object total);

  /// No description provided for @customerDisplayTooltipConnected.
  ///
  /// In en, this message translates to:
  /// **'Customer display connected'**
  String get customerDisplayTooltipConnected;

  /// No description provided for @customerDisplayTooltipConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect customer display'**
  String get customerDisplayTooltipConnect;

  /// No description provided for @customerDisplayDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Customer Display'**
  String get customerDisplayDialogTitle;

  /// No description provided for @customerDisplayDialogInstructions.
  ///
  /// In en, this message translates to:
  /// **'On the customer-screen device, enter this store\'s server address and the code below to connect.'**
  String get customerDisplayDialogInstructions;

  /// No description provided for @customerDisplayCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get customerDisplayCopyCode;

  /// No description provided for @customerDisplayStopSession.
  ///
  /// In en, this message translates to:
  /// **'Stop session'**
  String get customerDisplayStopSession;

  /// No description provided for @customerDisplayKeepRunning.
  ///
  /// In en, this message translates to:
  /// **'Keep running'**
  String get customerDisplayKeepRunning;

  /// No description provided for @customerDisplayStatusStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting session...'**
  String get customerDisplayStatusStarting;

  /// No description provided for @customerDisplayStatusStopped.
  ///
  /// In en, this message translates to:
  /// **'Session stopped'**
  String get customerDisplayStatusStopped;

  /// No description provided for @customerDisplayStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Customer display connected'**
  String get customerDisplayStatusConnected;

  /// No description provided for @customerDisplayStatusWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the customer display to connect...'**
  String get customerDisplayStatusWaiting;

  /// No description provided for @customerDisplayScanQrLabel.
  ///
  /// In en, this message translates to:
  /// **'Scan this QR code'**
  String get customerDisplayScanQrLabel;

  /// No description provided for @customerDisplayOrManualLabel.
  ///
  /// In en, this message translates to:
  /// **'Or enter manually'**
  String get customerDisplayOrManualLabel;

  /// No description provided for @customerDisplayServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Server: {server}'**
  String customerDisplayServerLabel(Object server);

  /// No description provided for @customerDisplayQrUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t detect a LAN address automatically. Connect this computer to Wi-Fi/LAN, or enter the address manually on the display.'**
  String get customerDisplayQrUnavailable;

  /// No description provided for @pairingQrScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan Pairing QR Code'**
  String get pairingQrScanTitle;

  /// No description provided for @pairingQrScanInstructions.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the QR code shown on the POS screen'**
  String get pairingQrScanInstructions;

  /// No description provided for @pairingQrScanInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid pairing QR code.'**
  String get pairingQrScanInvalid;

  /// No description provided for @pairingQrScanWrongType.
  ///
  /// In en, this message translates to:
  /// **'This QR code is for {actual}, not {expected}.'**
  String pairingQrScanWrongType(Object actual, Object expected);

  /// No description provided for @pairingQrTypePhoneScanner.
  ///
  /// In en, this message translates to:
  /// **'Phone Scanner'**
  String get pairingQrTypePhoneScanner;

  /// No description provided for @pairingQrTypeCustomerDisplay.
  ///
  /// In en, this message translates to:
  /// **'Customer Display'**
  String get pairingQrTypeCustomerDisplay;

  /// No description provided for @phoneScanScreenScanQrButton.
  ///
  /// In en, this message translates to:
  /// **'Scan QR Code'**
  String get phoneScanScreenScanQrButton;

  /// No description provided for @phoneScanScreenOrDivider.
  ///
  /// In en, this message translates to:
  /// **'OR'**
  String get phoneScanScreenOrDivider;

  /// No description provided for @reportPdfGeneratedLabel.
  ///
  /// In en, this message translates to:
  /// **'Generated'**
  String get reportPdfGeneratedLabel;

  /// No description provided for @reportPdfPageLabel.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get reportPdfPageLabel;

  /// No description provided for @salesSummaryPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Sales Summary Report'**
  String get salesSummaryPdfTitle;

  /// No description provided for @salesSummaryPdfColDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get salesSummaryPdfColDate;

  /// No description provided for @salesSummaryPdfColOrders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get salesSummaryPdfColOrders;

  /// No description provided for @salesSummaryPdfColQty.
  ///
  /// In en, this message translates to:
  /// **'Qty'**
  String get salesSummaryPdfColQty;

  /// No description provided for @salesSummaryPdfColGross.
  ///
  /// In en, this message translates to:
  /// **'Gross'**
  String get salesSummaryPdfColGross;

  /// No description provided for @salesSummaryPdfColDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get salesSummaryPdfColDiscount;

  /// No description provided for @salesSummaryPdfColTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get salesSummaryPdfColTax;

  /// No description provided for @salesSummaryPdfColNet.
  ///
  /// In en, this message translates to:
  /// **'Net'**
  String get salesSummaryPdfColNet;

  /// No description provided for @salesSummaryPdfGrossSalesLabel.
  ///
  /// In en, this message translates to:
  /// **'Gross Sales'**
  String get salesSummaryPdfGrossSalesLabel;

  /// No description provided for @salesSummaryPdfDiscountsLabel.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get salesSummaryPdfDiscountsLabel;

  /// No description provided for @salesSummaryPdfNetSalesLabel.
  ///
  /// In en, this message translates to:
  /// **'Net Sales'**
  String get salesSummaryPdfNetSalesLabel;

  /// No description provided for @salesSummaryPdfTransactionsLabel.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get salesSummaryPdfTransactionsLabel;

  /// No description provided for @salesSummaryPdfItemsSoldLabel.
  ///
  /// In en, this message translates to:
  /// **'Items Sold'**
  String get salesSummaryPdfItemsSoldLabel;

  /// No description provided for @salesReportPdfColReceiptNo.
  ///
  /// In en, this message translates to:
  /// **'Receipt #'**
  String get salesReportPdfColReceiptNo;

  /// No description provided for @salesReportPdfColPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get salesReportPdfColPayment;

  /// No description provided for @stockMovementPdfColType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get stockMovementPdfColType;

  /// No description provided for @stockMovementPdfMovementsLabel.
  ///
  /// In en, this message translates to:
  /// **'Movements'**
  String get stockMovementPdfMovementsLabel;

  /// No description provided for @inventoryValuationPdfTotalValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Total Value'**
  String get inventoryValuationPdfTotalValueLabel;

  /// No description provided for @salesByModifierPdfColGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get salesByModifierPdfColGroup;

  /// No description provided for @salesByModifierPdfColOption.
  ///
  /// In en, this message translates to:
  /// **'Option'**
  String get salesByModifierPdfColOption;

  /// No description provided for @commonLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get commonLocation;

  /// No description provided for @commonUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get commonUser;

  /// No description provided for @commonStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get commonStatus;

  /// No description provided for @formSupplier.
  ///
  /// In en, this message translates to:
  /// **'Supplier'**
  String get formSupplier;

  /// No description provided for @formFromStore.
  ///
  /// In en, this message translates to:
  /// **'From Store'**
  String get formFromStore;

  /// No description provided for @formToStore.
  ///
  /// In en, this message translates to:
  /// **'To Store'**
  String get formToStore;

  /// No description provided for @formStore.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get formStore;

  /// No description provided for @formRecipe.
  ///
  /// In en, this message translates to:
  /// **'Recipe'**
  String get formRecipe;

  /// No description provided for @inventoryHubInStockLabel.
  ///
  /// In en, this message translates to:
  /// **'In Stock'**
  String get inventoryHubInStockLabel;

  /// No description provided for @inventoryHistoryPdfFilterProduct.
  ///
  /// In en, this message translates to:
  /// **'Product: {name}'**
  String inventoryHistoryPdfFilterProduct(Object name);

  /// No description provided for @stockAdjustmentsPdfFilterQuery.
  ///
  /// In en, this message translates to:
  /// **'Search: {query}'**
  String stockAdjustmentsPdfFilterQuery(Object query);

  /// No description provided for @purchaseOrderPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Purchase Order'**
  String get purchaseOrderPdfTitle;

  /// No description provided for @purchaseOrderPdfNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'PO Number'**
  String get purchaseOrderPdfNumberLabel;

  /// No description provided for @purchaseOrderPdfLineTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Line Total'**
  String get purchaseOrderPdfLineTotalLabel;

  /// No description provided for @transferOrderPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock Transfer'**
  String get transferOrderPdfTitle;

  /// No description provided for @transferOrderPdfNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Transfer Number'**
  String get transferOrderPdfNumberLabel;

  /// No description provided for @productionOrderPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Production Order'**
  String get productionOrderPdfTitle;

  /// No description provided for @productionOrderPdfNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Production Order #'**
  String get productionOrderPdfNumberLabel;

  /// No description provided for @productionOrderPdfStartedLabel.
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get productionOrderPdfStartedLabel;

  /// No description provided for @productionOrderPdfCompletedLabel.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get productionOrderPdfCompletedLabel;

  /// No description provided for @productionOrderPdfYieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Yield %'**
  String get productionOrderPdfYieldLabel;

  /// No description provided for @productionOrderPdfWasteLabel.
  ///
  /// In en, this message translates to:
  /// **'Waste Qty'**
  String get productionOrderPdfWasteLabel;

  /// No description provided for @productionOrderPdfComponentLabel.
  ///
  /// In en, this message translates to:
  /// **'Component'**
  String get productionOrderPdfComponentLabel;

  /// No description provided for @productionOrderPdfRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get productionOrderPdfRequiredLabel;

  /// No description provided for @productionOrderPdfConsumedLabel.
  ///
  /// In en, this message translates to:
  /// **'Consumed'**
  String get productionOrderPdfConsumedLabel;

  /// No description provided for @inventoryCountPdfSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Count Sheet'**
  String get inventoryCountPdfSheetTitle;

  /// No description provided for @inventoryCountPdfReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Count Report'**
  String get inventoryCountPdfReportTitle;

  /// No description provided for @inventoryCountPdfExpectedLabel.
  ///
  /// In en, this message translates to:
  /// **'Expected'**
  String get inventoryCountPdfExpectedLabel;

  /// No description provided for @inventoryCountPdfCountedLabel.
  ///
  /// In en, this message translates to:
  /// **'Counted'**
  String get inventoryCountPdfCountedLabel;

  /// No description provided for @inventoryCountPdfVarianceLabel.
  ///
  /// In en, this message translates to:
  /// **'Variance'**
  String get inventoryCountPdfVarianceLabel;

  /// No description provided for @inventoryCountPdfPrintSheet.
  ///
  /// In en, this message translates to:
  /// **'Print Count Sheet'**
  String get inventoryCountPdfPrintSheet;

  /// No description provided for @inventoryCountPdfSaveSheet.
  ///
  /// In en, this message translates to:
  /// **'Save Count Sheet PDF'**
  String get inventoryCountPdfSaveSheet;

  /// No description provided for @inventoryCountPdfPrintReport.
  ///
  /// In en, this message translates to:
  /// **'Print Count Report'**
  String get inventoryCountPdfPrintReport;

  /// No description provided for @inventoryCountPdfSaveReport.
  ///
  /// In en, this message translates to:
  /// **'Save Count Report PDF'**
  String get inventoryCountPdfSaveReport;

  /// No description provided for @inventoryCountSystemAtStart.
  ///
  /// In en, this message translates to:
  /// **'System at start'**
  String get inventoryCountSystemAtStart;

  /// No description provided for @inventoryCountExpectedAtCount.
  ///
  /// In en, this message translates to:
  /// **'Expected at count'**
  String get inventoryCountExpectedAtCount;

  /// No description provided for @inventoryCountAppliedVariance.
  ///
  /// In en, this message translates to:
  /// **'Applied variance'**
  String get inventoryCountAppliedVariance;

  /// No description provided for @inventoryCountCountedBy.
  ///
  /// In en, this message translates to:
  /// **'Counted by'**
  String get inventoryCountCountedBy;

  /// No description provided for @inventoryCountCountedAt.
  ///
  /// In en, this message translates to:
  /// **'Counted at'**
  String get inventoryCountCountedAt;

  /// No description provided for @inventoryCountPostedBy.
  ///
  /// In en, this message translates to:
  /// **'Posted by'**
  String get inventoryCountPostedBy;

  /// No description provided for @inventoryCountPostedAt.
  ///
  /// In en, this message translates to:
  /// **'Posted at'**
  String get inventoryCountPostedAt;

  /// No description provided for @inventoryCountExpectedCapturedOnSave.
  ///
  /// In en, this message translates to:
  /// **'captured when you save the count'**
  String get inventoryCountExpectedCapturedOnSave;

  /// No description provided for @inventoryCountExpectedRecapturedOnSave.
  ///
  /// In en, this message translates to:
  /// **'captured again when you save the count'**
  String get inventoryCountExpectedRecapturedOnSave;

  /// No description provided for @inventoryCountNetVariance.
  ///
  /// In en, this message translates to:
  /// **'Net variance'**
  String get inventoryCountNetVariance;

  /// No description provided for @inventoryCountGrossVariance.
  ///
  /// In en, this message translates to:
  /// **'Gross variance'**
  String get inventoryCountGrossVariance;

  /// No description provided for @inventoryStoreUnboundTitle.
  ///
  /// In en, this message translates to:
  /// **'This device is not assigned to a register'**
  String get inventoryStoreUnboundTitle;

  /// No description provided for @inventoryStoreUnboundMessage.
  ///
  /// In en, this message translates to:
  /// **'Inventory belongs to a store, and this POS gets its store from its register. Ask a system administrator to assign this device to an active register, then try again.'**
  String get inventoryStoreUnboundMessage;

  /// No description provided for @inventoryStoreErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this device\'s store'**
  String get inventoryStoreErrorTitle;

  /// No description provided for @inventoryStoreBanner.
  ///
  /// In en, this message translates to:
  /// **'Store: {name}'**
  String inventoryStoreBanner(String name);

  /// No description provided for @inventoryCountCountedLines.
  ///
  /// In en, this message translates to:
  /// **'Counted lines'**
  String get inventoryCountCountedLines;

  /// No description provided for @inventoryCountSummaryProductsCounted.
  ///
  /// In en, this message translates to:
  /// **'{products} products • {counted} counted'**
  String inventoryCountSummaryProductsCounted(String products, String counted);

  /// No description provided for @inventoryCountSummaryNetGross.
  ///
  /// In en, this message translates to:
  /// **'Net variance: {net} • Gross variance: {gross}'**
  String inventoryCountSummaryNetGross(String net, String gross);

  /// No description provided for @inventoryDocumentActionsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Print / Save PDF'**
  String get inventoryDocumentActionsTooltip;

  /// No description provided for @itemManagementProductTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Product Type'**
  String get itemManagementProductTypeLabel;

  /// No description provided for @itemManagementProductTypeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What kind of item this is — determines how it can be sold, stocked, and purchased.'**
  String get itemManagementProductTypeSubtitle;

  /// No description provided for @itemManagementProductTypeSaleItem.
  ///
  /// In en, this message translates to:
  /// **'Sale Item'**
  String get itemManagementProductTypeSaleItem;

  /// No description provided for @itemManagementProductTypeStockItem.
  ///
  /// In en, this message translates to:
  /// **'Stock Item'**
  String get itemManagementProductTypeStockItem;

  /// No description provided for @itemManagementProductTypeService.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get itemManagementProductTypeService;

  /// No description provided for @itemManagementProductTypeIngredient.
  ///
  /// In en, this message translates to:
  /// **'Ingredient'**
  String get itemManagementProductTypeIngredient;

  /// No description provided for @itemManagementProductTypeConversionOnly.
  ///
  /// In en, this message translates to:
  /// **'Conversion Only'**
  String get itemManagementProductTypeConversionOnly;

  /// No description provided for @itemManagementSectionUnits.
  ///
  /// In en, this message translates to:
  /// **'Units'**
  String get itemManagementSectionUnits;

  /// No description provided for @itemManagementSaleUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Sale Unit'**
  String get itemManagementSaleUnitLabel;

  /// No description provided for @itemManagementPurchaseUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Purchase Unit'**
  String get itemManagementPurchaseUnitLabel;

  /// No description provided for @itemManagementStockUnitLabel.
  ///
  /// In en, this message translates to:
  /// **'Stock Unit'**
  String get itemManagementStockUnitLabel;

  /// No description provided for @itemManagementUnitDefaultOption.
  ///
  /// In en, this message translates to:
  /// **'Default (EACH)'**
  String get itemManagementUnitDefaultOption;

  /// No description provided for @tableQrScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Table QR Code'**
  String get tableQrScreenTitle;

  /// No description provided for @tableQrScanToOrderEn.
  ///
  /// In en, this message translates to:
  /// **'Scan to Order'**
  String get tableQrScanToOrderEn;

  /// No description provided for @tableQrScanToOrderKm.
  ///
  /// In en, this message translates to:
  /// **'ស្កេនដើម្បីកម្មង់'**
  String get tableQrScanToOrderKm;

  /// No description provided for @tableQrLoading.
  ///
  /// In en, this message translates to:
  /// **'Preparing QR code...'**
  String get tableQrLoading;

  /// No description provided for @tableQrLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load the QR code: {error}'**
  String tableQrLoadFailed(Object error);

  /// No description provided for @tableQrMenuUrlNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Menu URL not configured — ask an admin to set it in Settings.'**
  String get tableQrMenuUrlNotConfigured;

  /// No description provided for @tableQrPrintButton.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get tableQrPrintButton;

  /// No description provided for @tableQrSharePdfButton.
  ///
  /// In en, this message translates to:
  /// **'Share PDF'**
  String get tableQrSharePdfButton;

  /// No description provided for @tableQrRegenerateButton.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get tableQrRegenerateButton;

  /// No description provided for @tableQrRegenerateConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Regenerate QR code?'**
  String get tableQrRegenerateConfirmTitle;

  /// No description provided for @tableQrRegenerateConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'The previous QR code will stop working immediately — any copies already printed will no longer open the ordering page for this table.'**
  String get tableQrRegenerateConfirmMessage;

  /// No description provided for @tableQrRegenerateConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get tableQrRegenerateConfirmButton;

  /// No description provided for @tableQrRegenerateSuccess.
  ///
  /// In en, this message translates to:
  /// **'A new QR code was generated. Reprint it for this table.'**
  String get tableQrRegenerateSuccess;

  /// No description provided for @tableQrRegenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to regenerate the QR code: {error}'**
  String tableQrRegenerateFailed(Object error);

  /// No description provided for @tableQrPrintFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to print the QR code: {error}'**
  String tableQrPrintFailed(Object error);

  /// No description provided for @settingsMyAccount.
  ///
  /// In en, this message translates to:
  /// **'My Account'**
  String get settingsMyAccount;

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

  /// No description provided for @myAccountChangePasswordButton.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get myAccountChangePasswordButton;

  /// No description provided for @changePasswordDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get changePasswordDialogTitle;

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

  /// No description provided for @openTicketPageStuckTicketsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Stuck tickets (in progress)'**
  String get openTicketPageStuckTicketsSectionTitle;

  /// No description provided for @openTicketPageStuckTicketsSectionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'These tickets were checked out on a device that disconnected before finishing. Release one to make it available again.'**
  String get openTicketPageStuckTicketsSectionSubtitle;

  /// No description provided for @openTicketPageReleaseAction.
  ///
  /// In en, this message translates to:
  /// **'Release'**
  String get openTicketPageReleaseAction;

  /// No description provided for @openTicketPageReleaseDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Release Ticket?'**
  String get openTicketPageReleaseDialogTitle;

  /// No description provided for @openTicketPageReleaseDialogMessage.
  ///
  /// In en, this message translates to:
  /// **'This will make the ticket available again as an open ticket.'**
  String get openTicketPageReleaseDialogMessage;

  /// No description provided for @openTicketPageReleaseSuccess.
  ///
  /// In en, this message translates to:
  /// **'Ticket released — it\'s available again'**
  String get openTicketPageReleaseSuccess;

  /// No description provided for @openTicketPageReleaseFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to release ticket: {error}'**
  String openTicketPageReleaseFailed(Object error);

  /// No description provided for @heldTicketsMoveTableButton.
  ///
  /// In en, this message translates to:
  /// **'Move Table'**
  String get heldTicketsMoveTableButton;

  /// No description provided for @moveTableDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Move {table} to which table?'**
  String moveTableDialogTitle(Object table);

  /// No description provided for @moveTableNoFreeTables.
  ///
  /// In en, this message translates to:
  /// **'No free tables available'**
  String get moveTableNoFreeTables;

  /// No description provided for @moveTableSuccess.
  ///
  /// In en, this message translates to:
  /// **'Moved {from} to {to}'**
  String moveTableSuccess(Object from, Object to);

  /// No description provided for @printerWindowsRaw.
  ///
  /// In en, this message translates to:
  /// **'Windows printer (raw ESC/POS)'**
  String get printerWindowsRaw;

  /// No description provided for @printerWindowsPrinterName.
  ///
  /// In en, this message translates to:
  /// **'Windows printer'**
  String get printerWindowsPrinterName;

  /// No description provided for @printerWindowsRawHint.
  ///
  /// In en, this message translates to:
  /// **'Sends the receipt straight to the printer with no page size, so the driver cannot add blank paper. Pick the printer exactly as it is named in Windows.'**
  String get printerWindowsRawHint;

  /// No description provided for @printerWindowsNoPrinters.
  ///
  /// In en, this message translates to:
  /// **'No printers found'**
  String get printerWindowsNoPrinters;

  /// No description provided for @posSettingsScreenDisplay.
  ///
  /// In en, this message translates to:
  /// **'Display'**
  String get posSettingsScreenDisplay;

  /// No description provided for @posSettingsScreenShowLanguageButton.
  ///
  /// In en, this message translates to:
  /// **'Show language button on the POS screen'**
  String get posSettingsScreenShowLanguageButton;

  /// No description provided for @posSettingsScreenShowLanguageButtonHint.
  ///
  /// In en, this message translates to:
  /// **'Adds the language switch to the POS top bar. Off by default; the language can still be changed in Settings.'**
  String get posSettingsScreenShowLanguageButtonHint;

  /// No description provided for @cogsCostUnknown.
  ///
  /// In en, this message translates to:
  /// **'Cost not recorded'**
  String get cogsCostUnknown;

  /// No description provided for @cogsProfit.
  ///
  /// In en, this message translates to:
  /// **'Profit'**
  String get cogsProfit;

  /// No description provided for @cogsReturned.
  ///
  /// In en, this message translates to:
  /// **'returned'**
  String get cogsReturned;

  /// No description provided for @cogsRevenue.
  ///
  /// In en, this message translates to:
  /// **'Revenue'**
  String get cogsRevenue;

  /// No description provided for @cogsUnitCost.
  ///
  /// In en, this message translates to:
  /// **'Unit cost'**
  String get cogsUnitCost;

  /// No description provided for @costBasisBilled.
  ///
  /// In en, this message translates to:
  /// **'Billed'**
  String get costBasisBilled;

  /// No description provided for @costBasisHint.
  ///
  /// In en, this message translates to:
  /// **'Billed = what suppliers invoiced. Received = goods that arrived. Only one is counted.'**
  String get costBasisHint;

  /// No description provided for @costBasisLabel.
  ///
  /// In en, this message translates to:
  /// **'Supplier cost counted as'**
  String get costBasisLabel;

  /// No description provided for @costBasisReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get costBasisReceived;

  /// No description provided for @financeAddExpense.
  ///
  /// In en, this message translates to:
  /// **'Add expense'**
  String get financeAddExpense;

  /// No description provided for @financeAddIncome.
  ///
  /// In en, this message translates to:
  /// **'Add other income'**
  String get financeAddIncome;

  /// No description provided for @financeAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get financeAmount;

  /// No description provided for @financeCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get financeCategory;

  /// No description provided for @financeCategoryNameEn.
  ///
  /// In en, this message translates to:
  /// **'Name (English)'**
  String get financeCategoryNameEn;

  /// No description provided for @financeCategoryNameKm.
  ///
  /// In en, this message translates to:
  /// **'Name (Khmer)'**
  String get financeCategoryNameKm;

  /// No description provided for @financeCount.
  ///
  /// In en, this message translates to:
  /// **'{count} entries'**
  String financeCount(int count);

  /// No description provided for @financeDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get financeDate;

  /// No description provided for @financeDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'{item} will be removed from the list and the reports.'**
  String financeDeleteMessage(String item);

  /// No description provided for @financeDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this entry?'**
  String get financeDeleteTitle;

  /// No description provided for @financeDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get financeDeleted;

  /// No description provided for @financeDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get financeDescription;

  /// No description provided for @financeEditExpense.
  ///
  /// In en, this message translates to:
  /// **'Edit expense'**
  String get financeEditExpense;

  /// No description provided for @financeEditIncome.
  ///
  /// In en, this message translates to:
  /// **'Edit other income'**
  String get financeEditIncome;

  /// No description provided for @financeExpensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Expenses'**
  String get financeExpensesTitle;

  /// No description provided for @financeInvalidAmount.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount'**
  String get financeInvalidAmount;

  /// No description provided for @financeNewCategory.
  ///
  /// In en, this message translates to:
  /// **'New category'**
  String get financeNewCategory;

  /// No description provided for @financeNoCategories.
  ///
  /// In en, this message translates to:
  /// **'Add a category first'**
  String get financeNoCategories;

  /// No description provided for @financeNoEntries.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded for this period'**
  String get financeNoEntries;

  /// No description provided for @financeNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get financeNote;

  /// No description provided for @financeOtherIncomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Other income'**
  String get financeOtherIncomeTitle;

  /// No description provided for @financePayer.
  ///
  /// In en, this message translates to:
  /// **'Received from'**
  String get financePayer;

  /// No description provided for @financePaymentMethod.
  ///
  /// In en, this message translates to:
  /// **'Payment method'**
  String get financePaymentMethod;

  /// No description provided for @financeReference.
  ///
  /// In en, this message translates to:
  /// **'Reference'**
  String get financeReference;

  /// No description provided for @financeRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get financeRequired;

  /// No description provided for @financeSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get financeSaved;

  /// No description provided for @financeStatusDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get financeStatusDraft;

  /// No description provided for @financeTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get financeTotal;

  /// No description provided for @incomeByChannel.
  ///
  /// In en, this message translates to:
  /// **'By channel'**
  String get incomeByChannel;

  /// No description provided for @incomeCashReceived.
  ///
  /// In en, this message translates to:
  /// **'Cash received on these sales'**
  String get incomeCashReceived;

  /// No description provided for @incomeChannelOther.
  ///
  /// In en, this message translates to:
  /// **'Other income'**
  String get incomeChannelOther;

  /// No description provided for @incomeChannelPOS.
  ///
  /// In en, this message translates to:
  /// **'POS'**
  String get incomeChannelPOS;

  /// No description provided for @incomeChannelQR.
  ///
  /// In en, this message translates to:
  /// **'QR menu'**
  String get incomeChannelQR;

  /// No description provided for @incomeChannelWaiter.
  ///
  /// In en, this message translates to:
  /// **'Waiter'**
  String get incomeChannelWaiter;

  /// No description provided for @incomeCollectionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Customer cash received (by payment date)'**
  String get incomeCollectionsTitle;

  /// No description provided for @incomeCreditRepayments.
  ///
  /// In en, this message translates to:
  /// **'Credit repayments — cash, not income'**
  String get incomeCreditRepayments;

  /// No description provided for @incomeCreditSales.
  ///
  /// In en, this message translates to:
  /// **'Credit sales this period (already in revenue)'**
  String get incomeCreditSales;

  /// No description provided for @incomeEntries.
  ///
  /// In en, this message translates to:
  /// **'Entries'**
  String get incomeEntries;

  /// No description provided for @incomeImmediatePayments.
  ///
  /// In en, this message translates to:
  /// **'Paid at the time of sale'**
  String get incomeImmediatePayments;

  /// No description provided for @incomeNetCash.
  ///
  /// In en, this message translates to:
  /// **'Net cash from customers'**
  String get incomeNetCash;

  /// No description provided for @incomeNote.
  ///
  /// In en, this message translates to:
  /// **'Revenue is counted when the sale is made. A customer paying a credit sale later is cash received, not new revenue. Tax is not revenue.'**
  String get incomeNote;

  /// No description provided for @incomeOwed.
  ///
  /// In en, this message translates to:
  /// **'Still owed by customers'**
  String get incomeOwed;

  /// No description provided for @incomeReceivableNow.
  ///
  /// In en, this message translates to:
  /// **'Customers owe now'**
  String get incomeReceivableNow;

  /// No description provided for @incomeRefundsPaid.
  ///
  /// In en, this message translates to:
  /// **'Refunds paid out'**
  String get incomeRefundsPaid;

  /// No description provided for @profitByDay.
  ///
  /// In en, this message translates to:
  /// **'By day'**
  String get profitByDay;

  /// No description provided for @profitCogs.
  ///
  /// In en, this message translates to:
  /// **'Cost of goods sold'**
  String get profitCogs;

  /// No description provided for @profitCostIncomplete.
  ///
  /// In en, this message translates to:
  /// **'{count} sale lines have no recorded cost, so cost of goods sold is incomplete and gross profit is overstated by up to {amount}.'**
  String profitCostIncomplete(int count, String amount);

  /// No description provided for @profitCostNote.
  ///
  /// In en, this message translates to:
  /// **'Cost of goods sold is the weighted-average cost frozen on each sale line when it was sold. Buying stock is not a cost until it is sold.'**
  String get profitCostNote;

  /// No description provided for @profitIncludeDailyPurchases.
  ///
  /// In en, this message translates to:
  /// **'Include Daily Purchases'**
  String get profitIncludeDailyPurchases;

  /// No description provided for @profitDailyPurchasesOn.
  ///
  /// In en, this message translates to:
  /// **'ON'**
  String get profitDailyPurchasesOn;

  /// No description provided for @profitDailyPurchasesOff.
  ///
  /// In en, this message translates to:
  /// **'OFF'**
  String get profitDailyPurchasesOff;

  /// No description provided for @profitDailyPurchasesIncluded.
  ///
  /// In en, this message translates to:
  /// **'Daily Purchases: Included'**
  String get profitDailyPurchasesIncluded;

  /// No description provided for @profitDailyPurchasesExcluded.
  ///
  /// In en, this message translates to:
  /// **'Daily Purchases: Excluded'**
  String get profitDailyPurchasesExcluded;

  /// No description provided for @profitDailyPurchasesHint.
  ///
  /// In en, this message translates to:
  /// **'Turn OFF if a product\'s cost already covers the same ingredients you also enter as Daily Purchases; otherwise that cost is counted twice and net profit is understated.'**
  String get profitDailyPurchasesHint;

  /// No description provided for @profitDailyPurchases.
  ///
  /// In en, this message translates to:
  /// **'Daily purchases'**
  String get profitDailyPurchases;

  /// No description provided for @profitEmployeeExpenses.
  ///
  /// In en, this message translates to:
  /// **'Employee expenses'**
  String get profitEmployeeExpenses;

  /// No description provided for @profitExpenses.
  ///
  /// In en, this message translates to:
  /// **'Operating expenses'**
  String get profitExpenses;

  /// No description provided for @profitExpensesByCategory.
  ///
  /// In en, this message translates to:
  /// **'Expenses by category'**
  String get profitExpensesByCategory;

  /// No description provided for @profitExpensesRecorded.
  ///
  /// In en, this message translates to:
  /// **'Recorded expenses'**
  String get profitExpensesRecorded;

  /// No description provided for @profitGrossMargin.
  ///
  /// In en, this message translates to:
  /// **'Gross margin'**
  String get profitGrossMargin;

  /// No description provided for @profitGrossProfit.
  ///
  /// In en, this message translates to:
  /// **'Gross profit'**
  String get profitGrossProfit;

  /// No description provided for @profitNetMargin.
  ///
  /// In en, this message translates to:
  /// **'Net margin'**
  String get profitNetMargin;

  /// No description provided for @profitNetProfit.
  ///
  /// In en, this message translates to:
  /// **'Net profit'**
  String get profitNetProfit;

  /// No description provided for @profitNoData.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded for this period'**
  String get profitNoData;

  /// No description provided for @profitOtherIncome.
  ///
  /// In en, this message translates to:
  /// **'Other income'**
  String get profitOtherIncome;

  /// No description provided for @profitPayroll.
  ///
  /// In en, this message translates to:
  /// **'Payroll'**
  String get profitPayroll;

  /// No description provided for @profitRefunds.
  ///
  /// In en, this message translates to:
  /// **'Refunds'**
  String get profitRefunds;

  /// No description provided for @profitSalesRevenue.
  ///
  /// In en, this message translates to:
  /// **'Sales revenue'**
  String get profitSalesRevenue;

  /// No description provided for @profitSupplierCost.
  ///
  /// In en, this message translates to:
  /// **'Supplier cost'**
  String get profitSupplierCost;

  /// No description provided for @profitTaxMemo.
  ///
  /// In en, this message translates to:
  /// **'Tax collected (not revenue)'**
  String get profitTaxMemo;

  /// No description provided for @profitTotalIncome.
  ///
  /// In en, this message translates to:
  /// **'Total income'**
  String get profitTotalIncome;

  /// No description provided for @purchaseCostBilled.
  ///
  /// In en, this message translates to:
  /// **'Billed'**
  String get purchaseCostBilled;

  /// No description provided for @purchaseCostByDay.
  ///
  /// In en, this message translates to:
  /// **'By day'**
  String get purchaseCostByDay;

  /// No description provided for @purchaseCostBySupplier.
  ///
  /// In en, this message translates to:
  /// **'By supplier'**
  String get purchaseCostBySupplier;

  /// No description provided for @purchaseCostCounted.
  ///
  /// In en, this message translates to:
  /// **'Counted as cost'**
  String get purchaseCostCounted;

  /// No description provided for @purchaseCostOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Outstanding'**
  String get purchaseCostOutstanding;

  /// No description provided for @purchaseCostPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get purchaseCostPaid;

  /// No description provided for @purchaseCostSupplier.
  ///
  /// In en, this message translates to:
  /// **'Supplier'**
  String get purchaseCostSupplier;

  /// No description provided for @purchaseCostSupplierTotal.
  ///
  /// In en, this message translates to:
  /// **'Supplier total'**
  String get purchaseCostSupplierTotal;

  /// No description provided for @purchaseCostTotal.
  ///
  /// In en, this message translates to:
  /// **'Total purchase cost'**
  String get purchaseCostTotal;

  /// No description provided for @reportsCogsTitle.
  ///
  /// In en, this message translates to:
  /// **'Cost of goods sold'**
  String get reportsCogsTitle;

  /// No description provided for @reportsIncomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Income'**
  String get reportsIncomeTitle;

  /// No description provided for @reportsProfitLossTitle.
  ///
  /// In en, this message translates to:
  /// **'Profit & Loss'**
  String get reportsProfitLossTitle;

  /// No description provided for @reportsPurchaseCostTitle.
  ///
  /// In en, this message translates to:
  /// **'Purchase Cost'**
  String get reportsPurchaseCostTitle;

  /// No description provided for @customerManagementReturnedGoods.
  ///
  /// In en, this message translates to:
  /// **'Goods returned'**
  String get customerManagementReturnedGoods;

  /// No description provided for @financeMenuGroup.
  ///
  /// In en, this message translates to:
  /// **'Profit & costs'**
  String get financeMenuGroup;

  /// No description provided for @reportsHubProfitCostSection.
  ///
  /// In en, this message translates to:
  /// **'Profit & Costs'**
  String get reportsHubProfitCostSection;

  /// No description provided for @reportsPurchaseCostSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What purchasing cost, by supplier and by day'**
  String get reportsPurchaseCostSubtitle;

  /// No description provided for @reportsProfitLossSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Income, costs and profit for a period'**
  String get reportsProfitLossSubtitle;

  /// No description provided for @reportsIncomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sales revenue and other income, kept apart'**
  String get reportsIncomeSubtitle;

  /// No description provided for @reportsCogsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What the items you sold cost, from each sale\'s own cost'**
  String get reportsCogsSubtitle;

  /// No description provided for @financeExpensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Rent, electricity, salaries, marketing and other costs'**
  String get financeExpensesSubtitle;

  /// No description provided for @financeOtherIncomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Money earned outside sales'**
  String get financeOtherIncomeSubtitle;

  /// No description provided for @profitMargin.
  ///
  /// In en, this message translates to:
  /// **'Margin'**
  String get profitMargin;

  /// No description provided for @creditCollectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Collect customer payment'**
  String get creditCollectionTitle;

  /// No description provided for @creditCollectionAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount received'**
  String get creditCollectionAmount;

  /// No description provided for @creditCollectionPayAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get creditCollectionPayAll;

  /// No description provided for @creditCollectionNote.
  ///
  /// In en, this message translates to:
  /// **'Cash received against existing debt, oldest first. It is not new sales income.'**
  String get creditCollectionNote;

  /// No description provided for @creditCollectionAppliedTitle.
  ///
  /// In en, this message translates to:
  /// **'How it will be applied'**
  String get creditCollectionAppliedTitle;

  /// No description provided for @creditCollectionOpeningBalance.
  ///
  /// In en, this message translates to:
  /// **'Opening balance'**
  String get creditCollectionOpeningBalance;

  /// No description provided for @creditCollectionAfter.
  ///
  /// In en, this message translates to:
  /// **'Owed afterwards'**
  String get creditCollectionAfter;

  /// No description provided for @creditCollectionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Collect'**
  String get creditCollectionConfirm;

  /// No description provided for @creditCollectionExceeds.
  ///
  /// In en, this message translates to:
  /// **'More than the customer owes ({amount})'**
  String creditCollectionExceeds(String amount);

  /// No description provided for @creditCollectionDone.
  ///
  /// In en, this message translates to:
  /// **'Payment collected'**
  String get creditCollectionDone;

  /// No description provided for @creditCollectionButton.
  ///
  /// In en, this message translates to:
  /// **'Collect payment'**
  String get creditCollectionButton;

  /// No description provided for @financeStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get financeStatus;

  /// No description provided for @zReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Z Report'**
  String get zReportTitle;

  /// No description provided for @zReportHubSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Final, stored report of a closed shift'**
  String get zReportHubSubtitle;

  /// No description provided for @zReportFinalBadge.
  ///
  /// In en, this message translates to:
  /// **'FINAL'**
  String get zReportFinalBadge;

  /// No description provided for @zReportFinalTitle.
  ///
  /// In en, this message translates to:
  /// **'FINAL SHIFT REPORT'**
  String get zReportFinalTitle;

  /// No description provided for @zReportFinalNote.
  ///
  /// In en, this message translates to:
  /// **'Final and unchangeable. These figures were frozen when the shift was finalized.'**
  String get zReportFinalNote;

  /// No description provided for @zReportNumber.
  ///
  /// In en, this message translates to:
  /// **'Report number'**
  String get zReportNumber;

  /// No description provided for @zReportClosedAt.
  ///
  /// In en, this message translates to:
  /// **'Closed at'**
  String get zReportClosedAt;

  /// No description provided for @zReportFinalizedAt.
  ///
  /// In en, this message translates to:
  /// **'Finalized at'**
  String get zReportFinalizedAt;

  /// No description provided for @zReportCountedAt.
  ///
  /// In en, this message translates to:
  /// **'Counted at'**
  String get zReportCountedAt;

  /// No description provided for @zReportClosure.
  ///
  /// In en, this message translates to:
  /// **'Closure'**
  String get zReportClosure;

  /// No description provided for @zReportClosedBy.
  ///
  /// In en, this message translates to:
  /// **'Closed by'**
  String get zReportClosedBy;

  /// No description provided for @zReportApprovedBy.
  ///
  /// In en, this message translates to:
  /// **'Approved by'**
  String get zReportApprovedBy;

  /// No description provided for @zReportApprovedAt.
  ///
  /// In en, this message translates to:
  /// **'Approved at'**
  String get zReportApprovedAt;

  /// No description provided for @zReportApprovalNote.
  ///
  /// In en, this message translates to:
  /// **'Approval note'**
  String get zReportApprovalNote;

  /// No description provided for @zReportClosePath.
  ///
  /// In en, this message translates to:
  /// **'Close path'**
  String get zReportClosePath;

  /// No description provided for @zReportPathCashierClose.
  ///
  /// In en, this message translates to:
  /// **'Cashier close'**
  String get zReportPathCashierClose;

  /// No description provided for @zReportPathManagerClose.
  ///
  /// In en, this message translates to:
  /// **'Manager close'**
  String get zReportPathManagerClose;

  /// No description provided for @zReportPathApprovedAfterPending.
  ///
  /// In en, this message translates to:
  /// **'Approved after pending'**
  String get zReportPathApprovedAfterPending;

  /// No description provided for @zReportPathForceClose.
  ///
  /// In en, this message translates to:
  /// **'Force close'**
  String get zReportPathForceClose;

  /// No description provided for @zReportVarianceOverThreshold.
  ///
  /// In en, this message translates to:
  /// **'Variance was over the threshold'**
  String get zReportVarianceOverThreshold;

  /// No description provided for @zReportForceClosedBy.
  ///
  /// In en, this message translates to:
  /// **'Force closed by'**
  String get zReportForceClosedBy;

  /// No description provided for @zReportAuthorisedBy.
  ///
  /// In en, this message translates to:
  /// **'Authorised by'**
  String get zReportAuthorisedBy;

  /// No description provided for @zReportForceReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get zReportForceReason;

  /// No description provided for @zReportFiguresBasis.
  ///
  /// In en, this message translates to:
  /// **'Figures basis'**
  String get zReportFiguresBasis;

  /// No description provided for @zReportBasisCashierCount.
  ///
  /// In en, this message translates to:
  /// **'Counted at cashier close'**
  String get zReportBasisCashierCount;

  /// No description provided for @zReportBasisClose.
  ///
  /// In en, this message translates to:
  /// **'Captured at direct shift close'**
  String get zReportBasisClose;

  /// No description provided for @zReportBasisFallback.
  ///
  /// In en, this message translates to:
  /// **'Captured using approval-time fallback'**
  String get zReportBasisFallback;

  /// No description provided for @zReportOpenItems.
  ///
  /// In en, this message translates to:
  /// **'OPEN ITEMS AT CLOSE'**
  String get zReportOpenItems;

  /// No description provided for @zReportOpenItemsNote.
  ///
  /// In en, this message translates to:
  /// **'Frozen at the cashier\'s count. Not the current state.'**
  String get zReportOpenItemsNote;

  /// No description provided for @zReportHeldTickets.
  ///
  /// In en, this message translates to:
  /// **'Held tickets'**
  String get zReportHeldTickets;

  /// No description provided for @zReportInProgress.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get zReportInProgress;

  /// No description provided for @zReportOutstandingCredit.
  ///
  /// In en, this message translates to:
  /// **'Outstanding credit'**
  String get zReportOutstandingCredit;

  /// No description provided for @zReportCashReconciliation.
  ///
  /// In en, this message translates to:
  /// **'Cash reconciliation'**
  String get zReportCashReconciliation;

  /// No description provided for @zReportReconciled.
  ///
  /// In en, this message translates to:
  /// **'Reconciled'**
  String get zReportReconciled;

  /// No description provided for @zReportNotReconciled.
  ///
  /// In en, this message translates to:
  /// **'Not reconciled'**
  String get zReportNotReconciled;

  /// No description provided for @zReportNotFinalizedTitle.
  ///
  /// In en, this message translates to:
  /// **'Z Report not available'**
  String get zReportNotFinalizedTitle;

  /// No description provided for @zReportNotFinalized.
  ///
  /// In en, this message translates to:
  /// **'This shift has not been finalized yet.'**
  String get zReportNotFinalized;

  /// No description provided for @zReportNotFound.
  ///
  /// In en, this message translates to:
  /// **'Z Report not found for this shift.'**
  String get zReportNotFound;

  /// No description provided for @zReportPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to view this Z Report.'**
  String get zReportPermissionDenied;

  /// No description provided for @zReportLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load Z Report.\nPlease try again.'**
  String get zReportLoadFailed;

  /// No description provided for @zReportMalformed.
  ///
  /// In en, this message translates to:
  /// **'The server sent an incomplete Z Report, so nothing is shown instead of wrong numbers.'**
  String get zReportMalformed;

  /// No description provided for @zReportShowingPrevious.
  ///
  /// In en, this message translates to:
  /// **'Showing the last report loaded.'**
  String get zReportShowingPrevious;

  /// No description provided for @zReportSelectTitle.
  ///
  /// In en, this message translates to:
  /// **'Z Report - choose a shift'**
  String get zReportSelectTitle;

  /// No description provided for @zReportSelectHint.
  ///
  /// In en, this message translates to:
  /// **'Only closed shifts have a Z Report.'**
  String get zReportSelectHint;

  /// No description provided for @zReportSelectEmpty.
  ///
  /// In en, this message translates to:
  /// **'No finalized shifts yet'**
  String get zReportSelectEmpty;

  /// No description provided for @zReportListLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load the list of Z Reports.\nPlease try again.'**
  String get zReportListLoadFailed;

  /// No description provided for @zReportListPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to list Z Reports.'**
  String get zReportListPermissionDenied;

  /// No description provided for @zReportPrintFooter.
  ///
  /// In en, this message translates to:
  /// **'FINAL Z REPORT'**
  String get zReportPrintFooter;

  /// No description provided for @dailyReportBusinessDay.
  ///
  /// In en, this message translates to:
  /// **'Business Day: {date}'**
  String dailyReportBusinessDay(Object date);

  /// No description provided for @dailyReportLiveNote.
  ///
  /// In en, this message translates to:
  /// **'Live business-day report. Figures follow the activity recorded on this date.'**
  String get dailyReportLiveNote;

  /// No description provided for @dailyReportLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading Daily Report...'**
  String get dailyReportLoading;

  /// No description provided for @dailyReportLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'The Daily Report could not be loaded.\nPlease try again.'**
  String get dailyReportLoadFailed;

  /// No description provided for @dailyReportPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to view reports.'**
  String get dailyReportPermissionDenied;

  /// No description provided for @dailyReportMalformed.
  ///
  /// In en, this message translates to:
  /// **'The server sent a Daily Report this app cannot read.'**
  String get dailyReportMalformed;

  /// No description provided for @dailyReportEmpty.
  ///
  /// In en, this message translates to:
  /// **'No business activity for this date.'**
  String get dailyReportEmpty;

  /// No description provided for @dailyReportFilterDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get dailyReportFilterDate;

  /// No description provided for @dailyReportFilterStore.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get dailyReportFilterStore;

  /// No description provided for @dailyReportFilterRegister.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get dailyReportFilterRegister;

  /// No description provided for @dailyReportFilterShift.
  ///
  /// In en, this message translates to:
  /// **'Shift'**
  String get dailyReportFilterShift;

  /// No description provided for @dailyReportFilterMethod.
  ///
  /// In en, this message translates to:
  /// **'Payment method'**
  String get dailyReportFilterMethod;

  /// No description provided for @dailyReportFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get dailyReportFilterAll;

  /// No description provided for @dailyReportSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get dailyReportSummary;

  /// No description provided for @dailyReportSalesSection.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get dailyReportSalesSection;

  /// No description provided for @dailyReportTotalSales.
  ///
  /// In en, this message translates to:
  /// **'Total Sales (incl. tax)'**
  String get dailyReportTotalSales;

  /// No description provided for @dailyReportBeforeTax.
  ///
  /// In en, this message translates to:
  /// **'Before Tax'**
  String get dailyReportBeforeTax;

  /// No description provided for @dailyReportTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get dailyReportTax;

  /// No description provided for @dailyReportDiscounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get dailyReportDiscounts;

  /// No description provided for @dailyReportGrossSales.
  ///
  /// In en, this message translates to:
  /// **'Gross Sales'**
  String get dailyReportGrossSales;

  /// No description provided for @dailyReportCharges.
  ///
  /// In en, this message translates to:
  /// **'Charges'**
  String get dailyReportCharges;

  /// No description provided for @dailyReportSalesCount.
  ///
  /// In en, this message translates to:
  /// **'Sales count'**
  String get dailyReportSalesCount;

  /// No description provided for @dailyReportCreditSales.
  ///
  /// In en, this message translates to:
  /// **'Credit Sales'**
  String get dailyReportCreditSales;

  /// No description provided for @dailyReportSalesNotFiltered.
  ///
  /// In en, this message translates to:
  /// **'All sales - not filtered by payment method'**
  String get dailyReportSalesNotFiltered;

  /// No description provided for @dailyReportPayments.
  ///
  /// In en, this message translates to:
  /// **'Payments Received'**
  String get dailyReportPayments;

  /// No description provided for @dailyReportRefunds.
  ///
  /// In en, this message translates to:
  /// **'Refunds'**
  String get dailyReportRefunds;

  /// No description provided for @dailyReportRefundsHint.
  ///
  /// In en, this message translates to:
  /// **'Money paid back to customers'**
  String get dailyReportRefundsHint;

  /// No description provided for @dailyReportRepayments.
  ///
  /// In en, this message translates to:
  /// **'Customer Repayments'**
  String get dailyReportRepayments;

  /// No description provided for @dailyReportRepaymentsHint.
  ///
  /// In en, this message translates to:
  /// **'Credit repayments received on this date'**
  String get dailyReportRepaymentsHint;

  /// No description provided for @dailyReportCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get dailyReportCash;

  /// No description provided for @dailyReportNonCash.
  ///
  /// In en, this message translates to:
  /// **'Non-cash'**
  String get dailyReportNonCash;

  /// No description provided for @dailyReportTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get dailyReportTotal;

  /// No description provided for @dailyReportNoneRecorded.
  ///
  /// In en, this message translates to:
  /// **'None recorded'**
  String get dailyReportNoneRecorded;

  /// No description provided for @dailyReportCashMovement.
  ///
  /// In en, this message translates to:
  /// **'Cash Movement'**
  String get dailyReportCashMovement;

  /// No description provided for @dailyReportSaleCash.
  ///
  /// In en, this message translates to:
  /// **'Cash sales'**
  String get dailyReportSaleCash;

  /// No description provided for @dailyReportCashRepayments.
  ///
  /// In en, this message translates to:
  /// **'Cash repayments'**
  String get dailyReportCashRepayments;

  /// No description provided for @dailyReportCashRefunds.
  ///
  /// In en, this message translates to:
  /// **'Cash refunds'**
  String get dailyReportCashRefunds;

  /// No description provided for @dailyReportCashIn.
  ///
  /// In en, this message translates to:
  /// **'Cash in'**
  String get dailyReportCashIn;

  /// No description provided for @dailyReportPaidIn.
  ///
  /// In en, this message translates to:
  /// **'Paid in'**
  String get dailyReportPaidIn;

  /// No description provided for @dailyReportCashOut.
  ///
  /// In en, this message translates to:
  /// **'Cash out'**
  String get dailyReportCashOut;

  /// No description provided for @dailyReportPaidOut.
  ///
  /// In en, this message translates to:
  /// **'Paid out'**
  String get dailyReportPaidOut;

  /// No description provided for @dailyReportNetMovement.
  ///
  /// In en, this message translates to:
  /// **'Net cash movement'**
  String get dailyReportNetMovement;

  /// No description provided for @dailyReportCashMovementPaymentOnly.
  ///
  /// In en, this message translates to:
  /// **'Cash payment events only'**
  String get dailyReportCashMovementPaymentOnly;

  /// No description provided for @dailyReportCashMovementEmpty.
  ///
  /// In en, this message translates to:
  /// **'No cash movement applies to this payment method'**
  String get dailyReportCashMovementEmpty;

  /// No description provided for @dailyReportCreditReturns.
  ///
  /// In en, this message translates to:
  /// **'Credit Returns'**
  String get dailyReportCreditReturns;

  /// No description provided for @dailyReportCreditReturnsNotFiltered.
  ///
  /// In en, this message translates to:
  /// **'All credit returns - not filtered by payment method'**
  String get dailyReportCreditReturnsNotFiltered;

  /// No description provided for @dailyReportReturned.
  ///
  /// In en, this message translates to:
  /// **'Returned'**
  String get dailyReportReturned;

  /// No description provided for @dailyReportReturnedTax.
  ///
  /// In en, this message translates to:
  /// **'Returned tax'**
  String get dailyReportReturnedTax;

  /// No description provided for @dailyReportCashRefunded.
  ///
  /// In en, this message translates to:
  /// **'Cash refunded'**
  String get dailyReportCashRefunded;

  /// No description provided for @dailyReportIncludedInRefunds.
  ///
  /// In en, this message translates to:
  /// **'Included in Refunds - not an additional outflow'**
  String get dailyReportIncludedInRefunds;

  /// No description provided for @dailyReportSourceLive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get dailyReportSourceLive;

  /// No description provided for @dailyReportSourceAudit.
  ///
  /// In en, this message translates to:
  /// **'Historical audit backfill'**
  String get dailyReportSourceAudit;

  /// No description provided for @dailyReportSourceUndated.
  ///
  /// In en, this message translates to:
  /// **'Historical date fallback'**
  String get dailyReportSourceUndated;

  /// No description provided for @dailyReportSourceOther.
  ///
  /// In en, this message translates to:
  /// **'Other source: {source}'**
  String dailyReportSourceOther(Object source);

  /// No description provided for @dailyReportPrecisionExact.
  ///
  /// In en, this message translates to:
  /// **'Exact date'**
  String get dailyReportPrecisionExact;

  /// No description provided for @dailyReportPrecisionFallback.
  ///
  /// In en, this message translates to:
  /// **'Shown on the sale\'s day - the real return date is unknown'**
  String get dailyReportPrecisionFallback;

  /// No description provided for @dailyReportPrecisionUnknown.
  ///
  /// In en, this message translates to:
  /// **'Date precision unknown'**
  String get dailyReportPrecisionUnknown;

  /// No description provided for @dailyReportLateCompletions.
  ///
  /// In en, this message translates to:
  /// **'Late Completions'**
  String get dailyReportLateCompletions;

  /// No description provided for @dailyReportLateHint.
  ///
  /// In en, this message translates to:
  /// **'Completed after the originating shift was closed.'**
  String get dailyReportLateHint;

  /// No description provided for @dailyReportLateCount.
  ///
  /// In en, this message translates to:
  /// **'{count} sales'**
  String dailyReportLateCount(Object count);

  /// No description provided for @dailyReportUnassigned.
  ///
  /// In en, this message translates to:
  /// **'Unassigned / Legacy'**
  String get dailyReportUnassigned;

  /// No description provided for @dailyReportUnassignedIncluded.
  ///
  /// In en, this message translates to:
  /// **'Records with no shift. Included in the totals above.'**
  String get dailyReportUnassignedIncluded;

  /// No description provided for @dailyReportUnassignedOutside.
  ///
  /// In en, this message translates to:
  /// **'Outside selected scope - not included in the totals above.'**
  String get dailyReportUnassignedOutside;

  /// No description provided for @dailyReportShifts.
  ///
  /// In en, this message translates to:
  /// **'Shifts'**
  String get dailyReportShifts;

  /// No description provided for @dailyReportShiftTitle.
  ///
  /// In en, this message translates to:
  /// **'Shift #{id}'**
  String dailyReportShiftTitle(Object id);

  /// No description provided for @dailyReportShiftsNoRegister.
  ///
  /// In en, this message translates to:
  /// **'Shifts without a register'**
  String get dailyReportShiftsNoRegister;

  /// No description provided for @dailyReportOpenedBy.
  ///
  /// In en, this message translates to:
  /// **'Opened by {name}'**
  String dailyReportOpenedBy(Object name);

  /// No description provided for @dailyReportAppearsActivity.
  ///
  /// In en, this message translates to:
  /// **'Had activity'**
  String get dailyReportAppearsActivity;

  /// No description provided for @dailyReportAppearsOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened this day'**
  String get dailyReportAppearsOpened;

  /// No description provided for @dailyReportAppearsClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed this day'**
  String get dailyReportAppearsClosed;

  /// No description provided for @dailyReportAppearsApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved this day'**
  String get dailyReportAppearsApproved;

  /// No description provided for @dailyReportAppearsCounted.
  ///
  /// In en, this message translates to:
  /// **'Counted this day'**
  String get dailyReportAppearsCounted;

  /// No description provided for @dailyReportSpansDates.
  ///
  /// In en, this message translates to:
  /// **'Spans several dates'**
  String get dailyReportSpansDates;

  /// No description provided for @dailyReportDateSlice.
  ///
  /// In en, this message translates to:
  /// **'Figures are this date\'s slice only'**
  String get dailyReportDateSlice;

  /// No description provided for @dailyReportReconciliation.
  ///
  /// In en, this message translates to:
  /// **'Shift Reconciliation'**
  String get dailyReportReconciliation;

  /// No description provided for @dailyReportReconciliationHint.
  ///
  /// In en, this message translates to:
  /// **'Drawer count facts. Not part of the daily totals.'**
  String get dailyReportReconciliationHint;

  /// No description provided for @dailyReportOpeningCash.
  ///
  /// In en, this message translates to:
  /// **'Opening cash'**
  String get dailyReportOpeningCash;

  /// No description provided for @dailyReportCountedCash.
  ///
  /// In en, this message translates to:
  /// **'Counted cash'**
  String get dailyReportCountedCash;

  /// No description provided for @dailyReportExpectedCash.
  ///
  /// In en, this message translates to:
  /// **'Expected cash'**
  String get dailyReportExpectedCash;

  /// No description provided for @dailyReportVariance.
  ///
  /// In en, this message translates to:
  /// **'Variance'**
  String get dailyReportVariance;

  /// No description provided for @dailyReportCountedAt.
  ///
  /// In en, this message translates to:
  /// **'Counted at'**
  String get dailyReportCountedAt;

  /// No description provided for @dailyReportZReport.
  ///
  /// In en, this message translates to:
  /// **'Z Report'**
  String get dailyReportZReport;

  /// No description provided for @dailyReportReconLive.
  ///
  /// In en, this message translates to:
  /// **'Live (shift still open)'**
  String get dailyReportReconLive;

  /// No description provided for @dailyReportReconPending.
  ///
  /// In en, this message translates to:
  /// **'Pending approval (frozen count)'**
  String get dailyReportReconPending;

  /// No description provided for @dailyReportReconFinal.
  ///
  /// In en, this message translates to:
  /// **'Final (Z Report)'**
  String get dailyReportReconFinal;

  /// No description provided for @dailyReportReconStored.
  ///
  /// In en, this message translates to:
  /// **'Stored shift figures'**
  String get dailyReportReconStored;

  /// No description provided for @dailyReportPickDate.
  ///
  /// In en, this message translates to:
  /// **'Change date'**
  String get dailyReportPickDate;

  /// No description provided for @dailyReportExportCsv.
  ///
  /// In en, this message translates to:
  /// **'Export CSV'**
  String get dailyReportExportCsv;

  /// No description provided for @dailyReportExportPdf.
  ///
  /// In en, this message translates to:
  /// **'Export PDF'**
  String get dailyReportExportPdf;

  /// No description provided for @dailyReportExporting.
  ///
  /// In en, this message translates to:
  /// **'Exporting...'**
  String get dailyReportExporting;

  /// No description provided for @dailyReportExportSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String dailyReportExportSaved(Object path);

  /// No description provided for @dailyReportExportPdfDone.
  ///
  /// In en, this message translates to:
  /// **'The PDF was saved or shared.'**
  String get dailyReportExportPdfDone;

  /// No description provided for @dailyReportExportNotCompleted.
  ///
  /// In en, this message translates to:
  /// **'The export was not completed.'**
  String get dailyReportExportNotCompleted;

  /// No description provided for @dailyReportExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String dailyReportExportFailed(Object error);

  /// No description provided for @dailyReportExportUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Saving files is not supported on this device.'**
  String get dailyReportExportUnsupported;

  /// No description provided for @dailyReportAllStores.
  ///
  /// In en, this message translates to:
  /// **'All Stores'**
  String get dailyReportAllStores;

  /// No description provided for @dailyReportAllRegisters.
  ///
  /// In en, this message translates to:
  /// **'All Registers'**
  String get dailyReportAllRegisters;

  /// No description provided for @dailyReportAllShifts.
  ///
  /// In en, this message translates to:
  /// **'All Shifts'**
  String get dailyReportAllShifts;

  /// No description provided for @dailyReportCsvMetric.
  ///
  /// In en, this message translates to:
  /// **'Metric'**
  String get dailyReportCsvMetric;

  /// No description provided for @dailyReportCsvMethod.
  ///
  /// In en, this message translates to:
  /// **'Method'**
  String get dailyReportCsvMethod;

  /// No description provided for @dailyReportCsvCount.
  ///
  /// In en, this message translates to:
  /// **'Count'**
  String get dailyReportCsvCount;

  /// No description provided for @dailyReportCsvValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get dailyReportCsvValue;

  /// No description provided for @dailyReportCsvSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get dailyReportCsvSource;

  /// No description provided for @dailyReportCsvDatePrecision.
  ///
  /// In en, this message translates to:
  /// **'Date precision'**
  String get dailyReportCsvDatePrecision;

  /// No description provided for @dailyReportCsvAccountingNote.
  ///
  /// In en, this message translates to:
  /// **'Accounting note'**
  String get dailyReportCsvAccountingNote;

  /// No description provided for @dailyReportCsvIncludedInRefundsFlag.
  ///
  /// In en, this message translates to:
  /// **'Included in refunds'**
  String get dailyReportCsvIncludedInRefundsFlag;

  /// No description provided for @dailyReportCsvAdditionalOutflowFlag.
  ///
  /// In en, this message translates to:
  /// **'Additional cash outflow'**
  String get dailyReportCsvAdditionalOutflowFlag;

  /// No description provided for @dailyReportCsvScope.
  ///
  /// In en, this message translates to:
  /// **'Scope'**
  String get dailyReportCsvScope;

  /// No description provided for @dailyReportCsvIncludedInTotals.
  ///
  /// In en, this message translates to:
  /// **'Included in totals'**
  String get dailyReportCsvIncludedInTotals;

  /// No description provided for @dailyReportCsvAppearsBecause.
  ///
  /// In en, this message translates to:
  /// **'Appears because'**
  String get dailyReportCsvAppearsBecause;

  /// No description provided for @dailyReportCsvSpansDates.
  ///
  /// In en, this message translates to:
  /// **'Spans dates'**
  String get dailyReportCsvSpansDates;

  /// No description provided for @dailyReportCsvDateSlice.
  ///
  /// In en, this message translates to:
  /// **'Date slice'**
  String get dailyReportCsvDateSlice;

  /// No description provided for @dailyReportCsvStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get dailyReportCsvStatus;

  /// No description provided for @dailyReportCsvBasis.
  ///
  /// In en, this message translates to:
  /// **'Basis'**
  String get dailyReportCsvBasis;

  /// No description provided for @dailyReportCsvCompletedAfterClose.
  ///
  /// In en, this message translates to:
  /// **'Completed after shift close'**
  String get dailyReportCsvCompletedAfterClose;

  /// No description provided for @dailyReportCsvNotPartOfTotals.
  ///
  /// In en, this message translates to:
  /// **'NOT PART OF DAILY TOTALS'**
  String get dailyReportCsvNotPartOfTotals;

  /// No description provided for @dailyReportCsvCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get dailyReportCsvCurrency;

  /// No description provided for @dailyReportCsvTimezone.
  ///
  /// In en, this message translates to:
  /// **'Timezone'**
  String get dailyReportCsvTimezone;

  /// No description provided for @dailyReportCsvBusinessDay.
  ///
  /// In en, this message translates to:
  /// **'Business Day'**
  String get dailyReportCsvBusinessDay;

  /// No description provided for @dailyReportCsvOpenedBy.
  ///
  /// In en, this message translates to:
  /// **'Opened by'**
  String get dailyReportCsvOpenedBy;

  /// No description provided for @unitAllowsFractionTitle.
  ///
  /// In en, this message translates to:
  /// **'Allows fractions'**
  String get unitAllowsFractionTitle;

  /// No description provided for @unitAllowsFractionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Off = whole numbers only (e.g. boxes). Quantities allow up to 3 decimals when on.'**
  String get unitAllowsFractionSubtitle;

  /// No description provided for @quantityErrorInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid number'**
  String get quantityErrorInvalid;

  /// No description provided for @quantityErrorTooManyDecimals.
  ///
  /// In en, this message translates to:
  /// **'At most 3 decimal places'**
  String get quantityErrorTooManyDecimals;

  /// No description provided for @quantityErrorWholeOnly.
  ///
  /// In en, this message translates to:
  /// **'This unit allows whole numbers only'**
  String get quantityErrorWholeOnly;

  /// No description provided for @quantityErrorNotPositive.
  ///
  /// In en, this message translates to:
  /// **'Must be greater than 0'**
  String get quantityErrorNotPositive;

  /// No description provided for @quantityErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Number is too large'**
  String get quantityErrorTooLarge;

  /// No description provided for @itemManagementAdjustCost.
  ///
  /// In en, this message translates to:
  /// **'Adjust cost'**
  String get itemManagementAdjustCost;

  /// No description provided for @itemManagementAdjustCostTitle.
  ///
  /// In en, this message translates to:
  /// **'Adjust cost'**
  String get itemManagementAdjustCostTitle;

  /// No description provided for @itemManagementAdjustCostCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current cost: {cost}'**
  String itemManagementAdjustCostCurrent(String cost);

  /// No description provided for @itemManagementAdjustCostNewLabel.
  ///
  /// In en, this message translates to:
  /// **'New cost *'**
  String get itemManagementAdjustCostNewLabel;

  /// No description provided for @itemManagementAdjustCostReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason *'**
  String get itemManagementAdjustCostReasonLabel;

  /// No description provided for @itemManagementAdjustCostReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Why is the cost changing?'**
  String get itemManagementAdjustCostReasonHint;

  /// No description provided for @itemManagementCostReadOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'Set by purchases. Use \"Adjust cost\" to correct it.'**
  String get itemManagementCostReadOnlyHint;

  /// No description provided for @itemManagementAdjustCostForbidden.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to adjust product cost. Ask an owner or a manager who can manage products.'**
  String get itemManagementAdjustCostForbidden;

  /// No description provided for @itemManagementAdjustCostDone.
  ///
  /// In en, this message translates to:
  /// **'Cost adjusted to {cost}'**
  String itemManagementAdjustCostDone(String cost);

  /// No description provided for @storesRegistersTitle.
  ///
  /// In en, this message translates to:
  /// **'Stores & Registers'**
  String get storesRegistersTitle;

  /// No description provided for @storesRegistersSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Create and edit stores and registers'**
  String get storesRegistersSettingsSubtitle;

  /// No description provided for @storesRegistersNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Only a system administrator can manage stores and registers.'**
  String get storesRegistersNotAllowed;

  /// No description provided for @storesRegistersAddStore.
  ///
  /// In en, this message translates to:
  /// **'Add store'**
  String get storesRegistersAddStore;

  /// No description provided for @storesRegistersEditStore.
  ///
  /// In en, this message translates to:
  /// **'Edit store'**
  String get storesRegistersEditStore;

  /// No description provided for @storesRegistersAddRegister.
  ///
  /// In en, this message translates to:
  /// **'Add register'**
  String get storesRegistersAddRegister;

  /// No description provided for @storesRegistersEditRegister.
  ///
  /// In en, this message translates to:
  /// **'Edit register'**
  String get storesRegistersEditRegister;

  /// No description provided for @storesRegistersName.
  ///
  /// In en, this message translates to:
  /// **'Name *'**
  String get storesRegistersName;

  /// No description provided for @storesRegistersAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get storesRegistersAddress;

  /// No description provided for @storesRegistersPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get storesRegistersPhone;

  /// No description provided for @storesRegistersCode.
  ///
  /// In en, this message translates to:
  /// **'Code *'**
  String get storesRegistersCode;

  /// No description provided for @storesRegistersCodeHint.
  ///
  /// In en, this message translates to:
  /// **'For example REG1'**
  String get storesRegistersCodeHint;

  /// No description provided for @storesRegistersRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get storesRegistersRequired;

  /// No description provided for @storesRegistersNoStores.
  ///
  /// In en, this message translates to:
  /// **'No stores yet. Add the first store.'**
  String get storesRegistersNoStores;

  /// No description provided for @storesRegistersNoRegisters.
  ///
  /// In en, this message translates to:
  /// **'No registers in this store yet.'**
  String get storesRegistersNoRegisters;

  /// No description provided for @storesRegistersActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get storesRegistersActive;

  /// No description provided for @storesRegistersInUse.
  ///
  /// In en, this message translates to:
  /// **'shift in progress'**
  String get storesRegistersInUse;

  /// No description provided for @storesRegistersSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get storesRegistersSaved;

  /// No description provided for @storesRegistersLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load stores and registers.'**
  String get storesRegistersLoadFailed;

  /// No description provided for @storesRegistersForbidden.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to do this.'**
  String get storesRegistersForbidden;

  /// No description provided for @storesRegistersSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save: {detail}'**
  String storesRegistersSaveFailed(String detail);

  /// No description provided for @storesRegistersUnbindAll.
  ///
  /// In en, this message translates to:
  /// **'Unbind all devices'**
  String get storesRegistersUnbindAll;

  /// No description provided for @storesRegistersUnbindAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Unbind all devices in {store}?'**
  String storesRegistersUnbindAllTitle(String store);

  /// No description provided for @storesRegistersUnbindAllBody.
  ///
  /// In en, this message translates to:
  /// **'Every POS device in this store will lose its register and must be assigned one again before it can sell. This cannot be undone.\n\nIt is refused, and nothing is unbound, while any register in this store has an open shift or one waiting for manager approval. Close or approve those shifts first.'**
  String get storesRegistersUnbindAllBody;

  /// No description provided for @storesRegistersUnbindAllAction.
  ///
  /// In en, this message translates to:
  /// **'Unbind all'**
  String get storesRegistersUnbindAllAction;

  /// No description provided for @storesRegistersUnbindAllDone.
  ///
  /// In en, this message translates to:
  /// **'Devices unbound: {count}'**
  String storesRegistersUnbindAllDone(int count);

  /// No description provided for @storesRegistersUnbindAllFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not unbind devices: {detail}'**
  String storesRegistersUnbindAllFailed(String detail);

  /// No description provided for @approvalDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Manager approval'**
  String get approvalDialogTitle;

  /// No description provided for @approvalDialogExplain.
  ///
  /// In en, this message translates to:
  /// **'{action} needs a manager\'s approval. Ask a manager to enter their e-mail and password.'**
  String approvalDialogExplain(String action);

  /// No description provided for @approvalDialogAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount: {amount}'**
  String approvalDialogAmount(String amount);

  /// No description provided for @approvalApproverEmail.
  ///
  /// In en, this message translates to:
  /// **'Manager e-mail'**
  String get approvalApproverEmail;

  /// No description provided for @approvalApproverPassword.
  ///
  /// In en, this message translates to:
  /// **'Manager password'**
  String get approvalApproverPassword;

  /// No description provided for @approvalReasonOptional.
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get approvalReasonOptional;

  /// No description provided for @approvalApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get approvalApprove;

  /// No description provided for @approvalCredentialsRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the manager\'s e-mail and password.'**
  String get approvalCredentialsRequired;

  /// No description provided for @approvalCancelled.
  ///
  /// In en, this message translates to:
  /// **'Approval cancelled. Nothing was done.'**
  String get approvalCancelled;

  /// No description provided for @approvalActionVoidSale.
  ///
  /// In en, this message translates to:
  /// **'Voiding this sale'**
  String get approvalActionVoidSale;

  /// No description provided for @approvalActionRestoreSale.
  ///
  /// In en, this message translates to:
  /// **'Restoring this sale'**
  String get approvalActionRestoreSale;

  /// No description provided for @approvalActionRefund.
  ///
  /// In en, this message translates to:
  /// **'This refund'**
  String get approvalActionRefund;

  /// No description provided for @approvalActionDiscount.
  ///
  /// In en, this message translates to:
  /// **'A discount above the limit'**
  String get approvalActionDiscount;

  /// No description provided for @approvalActionPriceOverride.
  ///
  /// In en, this message translates to:
  /// **'A change of price'**
  String get approvalActionPriceOverride;

  /// No description provided for @approvalActionCashOut.
  ///
  /// In en, this message translates to:
  /// **'A cash-out above the limit'**
  String get approvalActionCashOut;

  /// No description provided for @approvalActionUnknown.
  ///
  /// In en, this message translates to:
  /// **'This action'**
  String get approvalActionUnknown;

  /// No description provided for @permissionDeniedMessage.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to do this.'**
  String get permissionDeniedMessage;

  /// No description provided for @sessionEndedNotice.
  ///
  /// In en, this message translates to:
  /// **'Your session ended, please log in again.'**
  String get sessionEndedNotice;

  /// No description provided for @shiftScreenReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'A reason is required for cash in and cash out.'**
  String get shiftScreenReasonRequired;

  /// No description provided for @approvalLimitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Approval limits'**
  String get approvalLimitsTitle;

  /// No description provided for @approvalLimitsHint.
  ///
  /// In en, this message translates to:
  /// **'Above these limits, a cashier needs a manager\'s approval. Cash-out is in the store currency.'**
  String get approvalLimitsHint;

  /// No description provided for @approvalLimitDiscountLabel.
  ///
  /// In en, this message translates to:
  /// **'Discount limit (% of the bill)'**
  String get approvalLimitDiscountLabel;

  /// No description provided for @approvalLimitCashOutLabel.
  ///
  /// In en, this message translates to:
  /// **'Cash-out limit ({currency})'**
  String approvalLimitCashOutLabel(String currency);

  /// No description provided for @approvalLimitDiscountInvalid.
  ///
  /// In en, this message translates to:
  /// **'The discount limit must be a number from 0 to 100.'**
  String get approvalLimitDiscountInvalid;

  /// No description provided for @approvalLimitCashOutInvalid.
  ///
  /// In en, this message translates to:
  /// **'The cash-out limit must be a number of 0 or more.'**
  String get approvalLimitCashOutInvalid;

  /// No description provided for @approvalLimitsReadOnly.
  ///
  /// In en, this message translates to:
  /// **'You can see these limits but only someone who manages settings can change them.'**
  String get approvalLimitsReadOnly;

  /// No description provided for @roleGroupSale.
  ///
  /// In en, this message translates to:
  /// **'Sale (till)'**
  String get roleGroupSale;

  /// No description provided for @roleGroupManagement.
  ///
  /// In en, this message translates to:
  /// **'Management'**
  String get roleGroupManagement;

  /// No description provided for @roleGroupBoth.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get roleGroupBoth;

  /// No description provided for @roleLockedOwner.
  ///
  /// In en, this message translates to:
  /// **'The OWNER role always holds every permission and cannot be edited.'**
  String get roleLockedOwner;

  /// No description provided for @roleOwnerOnlyEdit.
  ///
  /// In en, this message translates to:
  /// **'Only an owner can edit this role.'**
  String get roleOwnerOnlyEdit;

  /// No description provided for @rolePermissionSystemAdminOnly.
  ///
  /// In en, this message translates to:
  /// **'Only a system administrator can change this.'**
  String get rolePermissionSystemAdminOnly;

  /// No description provided for @roleReadOnlyBadge.
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get roleReadOnlyBadge;

  /// No description provided for @roleEditorReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Why are you changing this? (optional, kept in the history)'**
  String get roleEditorReasonLabel;

  /// No description provided for @roleSaved.
  ///
  /// In en, this message translates to:
  /// **'Role saved.'**
  String get roleSaved;

  /// No description provided for @roleAuditButton.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get roleAuditButton;

  /// No description provided for @roleAuditTitle.
  ///
  /// In en, this message translates to:
  /// **'Role change history'**
  String get roleAuditTitle;

  /// No description provided for @roleAuditEmpty.
  ///
  /// In en, this message translates to:
  /// **'No role changes recorded yet.'**
  String get roleAuditEmpty;

  /// No description provided for @roleAuditGrant.
  ///
  /// In en, this message translates to:
  /// **'{permission} was granted to {role}'**
  String roleAuditGrant(String permission, String role);

  /// No description provided for @roleAuditRevoke.
  ///
  /// In en, this message translates to:
  /// **'{permission} was removed from {role}'**
  String roleAuditRevoke(String permission, String role);

  /// No description provided for @roleAuditAssign.
  ///
  /// In en, this message translates to:
  /// **'{user} was given the role {role}'**
  String roleAuditAssign(String user, String role);

  /// No description provided for @roleAuditRemoveRole.
  ///
  /// In en, this message translates to:
  /// **'{user} no longer has the role {role}'**
  String roleAuditRemoveRole(String user, String role);

  /// No description provided for @roleAuditOther.
  ///
  /// In en, this message translates to:
  /// **'{action} on {role}'**
  String roleAuditOther(String action, String role);

  /// No description provided for @roleAuditBy.
  ///
  /// In en, this message translates to:
  /// **'by {actor}'**
  String roleAuditBy(String actor);

  /// No description provided for @roleAuditReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String roleAuditReason(String reason);

  /// No description provided for @roleChangeAction.
  ///
  /// In en, this message translates to:
  /// **'Change role'**
  String get roleChangeAction;

  /// No description provided for @roleChangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Change the role of {user}'**
  String roleChangeTitle(String user);

  /// No description provided for @roleChangeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Change {user} from {from} to {to}? Their permissions change at once.'**
  String roleChangeConfirm(String user, String from, String to);

  /// No description provided for @roleChangeDone.
  ///
  /// In en, this message translates to:
  /// **'The role was changed.'**
  String get roleChangeDone;

  /// No description provided for @roleChangeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Only an owner can change this account.'**
  String get roleChangeNotAllowed;

  /// No description provided for @roleChangeConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Change role'**
  String get roleChangeConfirmButton;

  /// No description provided for @myAccountDeviceTitle.
  ///
  /// In en, this message translates to:
  /// **'My account & device'**
  String get myAccountDeviceTitle;

  /// No description provided for @myAccountDevicePreferences.
  ///
  /// In en, this message translates to:
  /// **'Language and appearance'**
  String get myAccountDevicePreferences;

  /// No description provided for @myAccountDevicePrinter.
  ///
  /// In en, this message translates to:
  /// **'This device\'s printer'**
  String get myAccountDevicePrinter;

  /// No description provided for @voidTicketReasonTitle.
  ///
  /// In en, this message translates to:
  /// **'Why is this ticket being deleted?'**
  String get voidTicketReasonTitle;

  /// No description provided for @voidTicketReasonHint.
  ///
  /// In en, this message translates to:
  /// **'This ticket was already sent to the kitchen or paid on, so a reason is kept and a manager approves.'**
  String get voidTicketReasonHint;

  /// No description provided for @voidReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason (required)'**
  String get voidReasonLabel;

  /// No description provided for @voidReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'A reason is required.'**
  String get voidReasonRequired;

  /// No description provided for @voidTicketDone.
  ///
  /// In en, this message translates to:
  /// **'The ticket was deleted and kept as a voided record.'**
  String get voidTicketDone;

  /// No description provided for @receiptsScreenVoidAction.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get receiptsScreenVoidAction;

  /// No description provided for @receiptsScreenVoidTitle.
  ///
  /// In en, this message translates to:
  /// **'Void this sale'**
  String get receiptsScreenVoidTitle;

  /// No description provided for @receiptsScreenVoidConfirm.
  ///
  /// In en, this message translates to:
  /// **'Void {sale}? Everything paid is given back (a full refund), the items return to stock, and a manager\'s approval is recorded.'**
  String receiptsScreenVoidConfirm(String sale);

  /// No description provided for @receiptsScreenVoidConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Void sale'**
  String get receiptsScreenVoidConfirmButton;

  /// No description provided for @receiptsScreenVoidDone.
  ///
  /// In en, this message translates to:
  /// **'The sale was voided and the payment given back.'**
  String get receiptsScreenVoidDone;

  /// No description provided for @approvalActionVoidTicket.
  ///
  /// In en, this message translates to:
  /// **'Deleting this ticket'**
  String get approvalActionVoidTicket;

  /// No description provided for @approvalLimitRefundLabel.
  ///
  /// In en, this message translates to:
  /// **'Refund limit without a second person ({currency})'**
  String approvalLimitRefundLabel(String currency);

  /// No description provided for @approvalLimitRefundInvalid.
  ///
  /// In en, this message translates to:
  /// **'The refund limit must be a number of 0 or more.'**
  String get approvalLimitRefundInvalid;

  /// No description provided for @refundConfirmNoApproval.
  ///
  /// In en, this message translates to:
  /// **'This refund is within your limit: no approval is needed.'**
  String get refundConfirmNoApproval;

  /// No description provided for @refundConfirmNeedsApproval.
  ///
  /// In en, this message translates to:
  /// **'This refund is above your limit: another user who may refund will be asked to approve it.'**
  String get refundConfirmNeedsApproval;

  /// No description provided for @receiptVoidedLabel.
  ///
  /// In en, this message translates to:
  /// **'VOIDED'**
  String get receiptVoidedLabel;

  /// No description provided for @receiptVoidedDetail.
  ///
  /// In en, this message translates to:
  /// **'Voided {when}. Reason: {reason}'**
  String receiptVoidedDetail(String when, String reason);

  /// No description provided for @receiptVoidedBy.
  ///
  /// In en, this message translates to:
  /// **'By {user}, approved by {approver}'**
  String receiptVoidedBy(String user, String approver);

  /// No description provided for @storePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Select a store'**
  String get storePickerTitle;

  /// No description provided for @storePickerMessage.
  ///
  /// In en, this message translates to:
  /// **'Choose the store you are working in. Stock and reports are for this store.'**
  String get storePickerMessage;

  /// No description provided for @needsStoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Needs a store'**
  String get needsStoreTitle;

  /// No description provided for @needsStoreIntro.
  ///
  /// In en, this message translates to:
  /// **'These were created before their store was known. Choose a store for each one; nothing here is ever voided automatically.'**
  String get needsStoreIntro;

  /// No description provided for @needsStoreTickets.
  ///
  /// In en, this message translates to:
  /// **'Open tickets'**
  String get needsStoreTickets;

  /// No description provided for @needsStoreTables.
  ///
  /// In en, this message translates to:
  /// **'Tables'**
  String get needsStoreTables;

  /// No description provided for @needsStoreReservations.
  ///
  /// In en, this message translates to:
  /// **'Reservations'**
  String get needsStoreReservations;

  /// No description provided for @needsStoreEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing needs a store.'**
  String get needsStoreEmpty;

  /// No description provided for @needsStoreAssign.
  ///
  /// In en, this message translates to:
  /// **'Assign store'**
  String get needsStoreAssign;

  /// No description provided for @needsStoreChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a store'**
  String get needsStoreChoose;

  /// No description provided for @needsStoreAssigned.
  ///
  /// In en, this message translates to:
  /// **'Store assigned'**
  String get needsStoreAssigned;

  /// No description provided for @needsStoreOverdueHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h without a store'**
  String needsStoreOverdueHours(int hours);

  /// No description provided for @needsStoreAssignHere.
  ///
  /// In en, this message translates to:
  /// **'Assign to this store'**
  String get needsStoreAssignHere;

  /// No description provided for @needsStoreLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the list.'**
  String get needsStoreLoadFailed;

  /// No description provided for @storeSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Company & store settings'**
  String get storeSettingsTitle;

  /// No description provided for @storeSettingsCompanySection.
  ///
  /// In en, this message translates to:
  /// **'Company'**
  String get storeSettingsCompanySection;

  /// No description provided for @storeSettingsCompanyHint.
  ///
  /// In en, this message translates to:
  /// **'These values apply to every store that has not set its own.'**
  String get storeSettingsCompanyHint;

  /// No description provided for @storeSettingsThisStore.
  ///
  /// In en, this message translates to:
  /// **'This store: {name}'**
  String storeSettingsThisStore(String name);

  /// No description provided for @storeSettingsInherited.
  ///
  /// In en, this message translates to:
  /// **'Company value: {value}'**
  String storeSettingsInherited(String value);

  /// No description provided for @storeSettingsOwn.
  ///
  /// In en, this message translates to:
  /// **'This store\'s own value'**
  String get storeSettingsOwn;

  /// No description provided for @storeSettingsUseCompany.
  ///
  /// In en, this message translates to:
  /// **'Use company value'**
  String get storeSettingsUseCompany;

  /// No description provided for @storeSettingsSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get storeSettingsSave;

  /// No description provided for @storeSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get storeSettingsSaved;

  /// No description provided for @storeSettingsChooseStore.
  ///
  /// In en, this message translates to:
  /// **'Choose the store you are working in first.'**
  String get storeSettingsChooseStore;

  /// No description provided for @storeSettingsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load or save the settings.'**
  String get storeSettingsLoadFailed;

  /// No description provided for @storeSettingsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get storeSettingsOn;

  /// No description provided for @storeSettingsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get storeSettingsOff;

  /// No description provided for @storeSettingDiscountLimit.
  ///
  /// In en, this message translates to:
  /// **'Discount without approval (%)'**
  String get storeSettingDiscountLimit;

  /// No description provided for @storeSettingCashOutLimit.
  ///
  /// In en, this message translates to:
  /// **'Cash-out without approval'**
  String get storeSettingCashOutLimit;

  /// No description provided for @storeSettingRefundLimit.
  ///
  /// In en, this message translates to:
  /// **'Cash refund without approval'**
  String get storeSettingRefundLimit;

  /// No description provided for @storeSettingAlertHours.
  ///
  /// In en, this message translates to:
  /// **'Hours before an unplaced ticket is highlighted'**
  String get storeSettingAlertHours;

  /// No description provided for @storeSettingStaleTimeout.
  ///
  /// In en, this message translates to:
  /// **'Minutes before an abandoned held ticket is released'**
  String get storeSettingStaleTimeout;

  /// No description provided for @storeSettingRequireShift.
  ///
  /// In en, this message translates to:
  /// **'Require an open shift for sales'**
  String get storeSettingRequireShift;

  /// No description provided for @storeSettingDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Receipt: shop name'**
  String get storeSettingDisplayName;

  /// No description provided for @storeSettingAddress.
  ///
  /// In en, this message translates to:
  /// **'Receipt: address'**
  String get storeSettingAddress;

  /// No description provided for @storeSettingPhone.
  ///
  /// In en, this message translates to:
  /// **'Receipt: phone'**
  String get storeSettingPhone;

  /// No description provided for @storeSettingTaxIdLine.
  ///
  /// In en, this message translates to:
  /// **'Receipt: tax id line'**
  String get storeSettingTaxIdLine;

  /// No description provided for @storeSettingFooter.
  ///
  /// In en, this message translates to:
  /// **'Receipt: footer text'**
  String get storeSettingFooter;

  /// No description provided for @settingsLimitsMoved.
  ///
  /// In en, this message translates to:
  /// **'Approval limits are company settings. Change them in Company & store settings.'**
  String get settingsLimitsMoved;

  /// No description provided for @storeSettingInvoicePrefix.
  ///
  /// In en, this message translates to:
  /// **'Document number prefix'**
  String get storeSettingInvoicePrefix;

  /// No description provided for @storeSettingInvoicePrefixHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. A- gives A-00001. Only new documents use it; documents already issued keep their numbers.'**
  String get storeSettingInvoicePrefixHint;

  /// No description provided for @storeSettingsNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get storeSettingsNotSet;

  /// No description provided for @storeSettingsNotSetPrefix.
  ///
  /// In en, this message translates to:
  /// **'Not set (standard number format)'**
  String get storeSettingsNotSetPrefix;

  /// No description provided for @financeStoreField.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get financeStoreField;

  /// No description provided for @financeCompanyWideOption.
  ///
  /// In en, this message translates to:
  /// **'Company-wide (not allocated)'**
  String get financeCompanyWideOption;

  /// No description provided for @reportStoreLine.
  ///
  /// In en, this message translates to:
  /// **'Store: {name}'**
  String reportStoreLine(String name);

  /// No description provided for @reportCompanyWideTitle.
  ///
  /// In en, this message translates to:
  /// **'Company-wide (not allocated)'**
  String get reportCompanyWideTitle;

  /// No description provided for @reportByStoreTitle.
  ///
  /// In en, this message translates to:
  /// **'By store'**
  String get reportByStoreTitle;

  /// No description provided for @dailyCloseTitle.
  ///
  /// In en, this message translates to:
  /// **'Store daily close'**
  String get dailyCloseTitle;

  /// No description provided for @dailyCloseDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get dailyCloseDate;

  /// No description provided for @dailyCloseShifts.
  ///
  /// In en, this message translates to:
  /// **'Shifts closed'**
  String get dailyCloseShifts;

  /// No description provided for @dailyCloseZReports.
  ///
  /// In en, this message translates to:
  /// **'Z Reports'**
  String get dailyCloseZReports;

  /// No description provided for @dailyCloseVoids.
  ///
  /// In en, this message translates to:
  /// **'Voids'**
  String get dailyCloseVoids;

  /// No description provided for @dailyCloseNoShifts.
  ///
  /// In en, this message translates to:
  /// **'No shift was closed on this day.'**
  String get dailyCloseNoShifts;

  /// No description provided for @dailyCloseLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the daily close.'**
  String get dailyCloseLoadFailed;

  /// No description provided for @dailyCloseNote.
  ///
  /// In en, this message translates to:
  /// **'Added up from the Z Reports of this store\'s shifts'**
  String get dailyCloseNote;

  /// No description provided for @dailyCloseAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get dailyCloseAddress;

  /// No description provided for @dailyClosePhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get dailyClosePhone;

  /// No description provided for @settingsCatAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'My account'**
  String get settingsCatAccountTitle;

  /// No description provided for @settingsCatAccountSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your profile, password and sign-out'**
  String get settingsCatAccountSubtitle;

  /// No description provided for @settingsCatGeneralTitle.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsCatGeneralTitle;

  /// No description provided for @settingsCatGeneralSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Language, default currency, shifts and appearance'**
  String get settingsCatGeneralSubtitle;

  /// No description provided for @settingsCatBusinessTitle.
  ///
  /// In en, this message translates to:
  /// **'Business & Tax'**
  String get settingsCatBusinessTitle;

  /// No description provided for @settingsCatBusinessSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Company profile, logo, contact details and tax'**
  String get settingsCatBusinessSubtitle;

  /// No description provided for @settingsCatPaymentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Payments & Currency'**
  String get settingsCatPaymentsTitle;

  /// No description provided for @settingsCatPaymentsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Payment methods, currencies and exchange rates'**
  String get settingsCatPaymentsSubtitle;

  /// No description provided for @settingsCatHardwareTitle.
  ///
  /// In en, this message translates to:
  /// **'Printers & Hardware'**
  String get settingsCatHardwareTitle;

  /// No description provided for @settingsCatHardwareSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Receipt printers (USB, Bluetooth, Wi-Fi), paper size and test print'**
  String get settingsCatHardwareSubtitle;

  /// No description provided for @settingsCatNetworkTitle.
  ///
  /// In en, this message translates to:
  /// **'Network & Sync'**
  String get settingsCatNetworkTitle;

  /// No description provided for @settingsCatNetworkSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pairing server address for customer and kitchen screens'**
  String get settingsCatNetworkSubtitle;

  /// No description provided for @settingsCatPosTitle.
  ///
  /// In en, this message translates to:
  /// **'POS, Stores & Rewards'**
  String get settingsCatPosTitle;

  /// No description provided for @settingsCatPosSubtitle.
  ///
  /// In en, this message translates to:
  /// **'POS options, register devices, stores and rewards'**
  String get settingsCatPosSubtitle;

  /// No description provided for @storeContextSelectTitle.
  ///
  /// In en, this message translates to:
  /// **'Select a store'**
  String get storeContextSelectTitle;

  /// No description provided for @storeSwitcherAllStores.
  ///
  /// In en, this message translates to:
  /// **'All stores'**
  String get storeSwitcherAllStores;

  /// No description provided for @storeBadgeFixedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Store is fixed for your account'**
  String get storeBadgeFixedTooltip;

  /// No description provided for @storeRegisterBadgeNoRegister.
  ///
  /// In en, this message translates to:
  /// **'No Register'**
  String get storeRegisterBadgeNoRegister;

  /// No description provided for @ownerEodTitle.
  ///
  /// In en, this message translates to:
  /// **'Owner end of day'**
  String get ownerEodTitle;

  /// No description provided for @ownerEodRun.
  ///
  /// In en, this message translates to:
  /// **'Run end of day'**
  String get ownerEodRun;

  /// No description provided for @ownerEodRunConfirm.
  ///
  /// In en, this message translates to:
  /// **'Run the end of day for {date}? This saves the day\'s figures.'**
  String ownerEodRunConfirm(String date);

  /// No description provided for @ownerEodRunDone.
  ///
  /// In en, this message translates to:
  /// **'End of day saved'**
  String get ownerEodRunDone;

  /// No description provided for @ownerEodDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get ownerEodDate;

  /// No description provided for @ownerEodNetSales.
  ///
  /// In en, this message translates to:
  /// **'Net sales'**
  String get ownerEodNetSales;

  /// No description provided for @ownerEodCashCollected.
  ///
  /// In en, this message translates to:
  /// **'Cash collected'**
  String get ownerEodCashCollected;

  /// No description provided for @ownerEodNewCredit.
  ///
  /// In en, this message translates to:
  /// **'New credit'**
  String get ownerEodNewCredit;

  /// No description provided for @ownerEodArBalance.
  ///
  /// In en, this message translates to:
  /// **'Receivables balance'**
  String get ownerEodArBalance;

  /// No description provided for @ownerEodOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue over 30 days'**
  String get ownerEodOverdue;

  /// No description provided for @ownerEodSalesCount.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get ownerEodSalesCount;

  /// No description provided for @ownerEodPaymentsCount.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get ownerEodPaymentsCount;

  /// No description provided for @ownerEodCollections.
  ///
  /// In en, this message translates to:
  /// **'Collected by payment method'**
  String get ownerEodCollections;

  /// No description provided for @ownerEodAging.
  ///
  /// In en, this message translates to:
  /// **'Receivables aging'**
  String get ownerEodAging;

  /// No description provided for @ownerEodCustomerCredit.
  ///
  /// In en, this message translates to:
  /// **'Customer credit'**
  String get ownerEodCustomerCredit;

  /// No description provided for @ownerEodInvoices.
  ///
  /// In en, this message translates to:
  /// **'Open invoices'**
  String get ownerEodInvoices;

  /// No description provided for @ownerEodSnapshot.
  ///
  /// In en, this message translates to:
  /// **'Saved end of day'**
  String get ownerEodSnapshot;

  /// No description provided for @ownerEodLive.
  ///
  /// In en, this message translates to:
  /// **'Live figures (not yet run)'**
  String get ownerEodLive;

  /// No description provided for @ownerEodNoData.
  ///
  /// In en, this message translates to:
  /// **'Nothing for this day'**
  String get ownerEodNoData;

  /// No description provided for @ownerEodInvoiceCount.
  ///
  /// In en, this message translates to:
  /// **'{count} invoices'**
  String ownerEodInvoiceCount(String count);

  /// No description provided for @ownerEodDaysOutstanding.
  ///
  /// In en, this message translates to:
  /// **'{days} days'**
  String ownerEodDaysOutstanding(String days);

  /// No description provided for @terminalStoreMismatch.
  ///
  /// In en, this message translates to:
  /// **'Terminal is bound to {terminalStore}. Cannot process checkout for {activeStore}.'**
  String terminalStoreMismatch(String terminalStore, String activeStore);

  /// No description provided for @storeSwitchDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard Cart?'**
  String get storeSwitchDiscardTitle;

  /// No description provided for @storeSwitchDiscardMessage.
  ///
  /// In en, this message translates to:
  /// **'Switching stores will clear the current cart items. Do you want to proceed?'**
  String get storeSwitchDiscardMessage;

  /// No description provided for @storeSwitchDiscardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard & Switch'**
  String get storeSwitchDiscardConfirm;

  /// No description provided for @createEmployeeAddNewPosition.
  ///
  /// In en, this message translates to:
  /// **'Add new position…'**
  String get createEmployeeAddNewPosition;

  /// No description provided for @createEmployeeAddNewDepartment.
  ///
  /// In en, this message translates to:
  /// **'Add new department…'**
  String get createEmployeeAddNewDepartment;

  /// No description provided for @createEmployeeNewPositionTitle.
  ///
  /// In en, this message translates to:
  /// **'New position'**
  String get createEmployeeNewPositionTitle;

  /// No description provided for @createEmployeeNewDepartmentTitle.
  ///
  /// In en, this message translates to:
  /// **'New department'**
  String get createEmployeeNewDepartmentTitle;

  /// No description provided for @createEmployeePositionDepartmentLabel.
  ///
  /// In en, this message translates to:
  /// **'Department (optional)'**
  String get createEmployeePositionDepartmentLabel;

  /// No description provided for @storeAssignmentLabel.
  ///
  /// In en, this message translates to:
  /// **'Store Assignment'**
  String get storeAssignmentLabel;

  /// No description provided for @storeAssignmentChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a store'**
  String get storeAssignmentChoose;

  /// No description provided for @storeAssignmentNone.
  ///
  /// In en, this message translates to:
  /// **'No store'**
  String get storeAssignmentNone;

  /// No description provided for @storeAssignmentSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Saved, but the store assignment failed: {error}'**
  String storeAssignmentSaveFailed(String error);

  /// No description provided for @employeeAssignedStore.
  ///
  /// In en, this message translates to:
  /// **'Assigned Store: {name}'**
  String employeeAssignedStore(String name);

  /// No description provided for @storeSettingThemeColor.
  ///
  /// In en, this message translates to:
  /// **'Theme Color'**
  String get storeSettingThemeColor;

  /// No description provided for @storeSettingColorCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get storeSettingColorCustom;

  /// No description provided for @storeSettingColorHint.
  ///
  /// In en, this message translates to:
  /// **'Hex colour, e.g. #00897B'**
  String get storeSettingColorHint;

  /// No description provided for @storeSettingColorInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a colour like #00897B (six hex digits).'**
  String get storeSettingColorInvalid;

  /// No description provided for @storeSettingColorTeal.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get storeSettingColorTeal;

  /// No description provided for @storeSettingColorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get storeSettingColorBlue;

  /// No description provided for @storeSettingColorRed.
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get storeSettingColorRed;

  /// No description provided for @storeSettingColorOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get storeSettingColorOrange;

  /// No description provided for @storeSettingColorPurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get storeSettingColorPurple;

  /// No description provided for @storeSettingColorDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get storeSettingColorDark;

  /// No description provided for @settingsCatStoreProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Store profile'**
  String get settingsCatStoreProfileTitle;

  /// No description provided for @settingsCatStoreProfileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Name, address, phone and tax line printed for your store'**
  String get settingsCatStoreProfileSubtitle;

  /// No description provided for @settingsStoreProfile.
  ///
  /// In en, this message translates to:
  /// **'Store profile'**
  String get settingsStoreProfile;

  /// No description provided for @settingsStoreOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'These settings apply to your store only: {name}'**
  String settingsStoreOnlyHint(String name);

  /// No description provided for @settingsNoStoreForSettings.
  ///
  /// In en, this message translates to:
  /// **'No store is assigned to this account or device, so there is nothing to configure.'**
  String get settingsNoStoreForSettings;

  /// No description provided for @userPermissionsButtonTooltip.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get userPermissionsButtonTooltip;

  /// No description provided for @userPermissionsDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Permissions - {name}'**
  String userPermissionsDialogTitle(String name);

  /// No description provided for @userPermissionsRoleHint.
  ///
  /// In en, this message translates to:
  /// **'Role: {roles}. You can only give permissions you have yourself.'**
  String userPermissionsRoleHint(String roles);

  /// No description provided for @userPermissionsNoneToGive.
  ///
  /// In en, this message translates to:
  /// **'You have no permissions to give.'**
  String get userPermissionsNoneToGive;

  /// No description provided for @userPermissionsGroupSale.
  ///
  /// In en, this message translates to:
  /// **'Till & service'**
  String get userPermissionsGroupSale;

  /// No description provided for @userPermissionsGroupManagement.
  ///
  /// In en, this message translates to:
  /// **'Management'**
  String get userPermissionsGroupManagement;

  /// No description provided for @userPermissionsFromRole.
  ///
  /// In en, this message translates to:
  /// **'From role'**
  String get userPermissionsFromRole;

  /// No description provided for @roleTopManagementOnlyEdit.
  ///
  /// In en, this message translates to:
  /// **'Only Top Management can modify global role templates. Please assign individual user permissions instead.'**
  String get roleTopManagementOnlyEdit;

  /// No description provided for @inventoryAllStoresReadOnly.
  ///
  /// In en, this message translates to:
  /// **'All stores - read only. Pick one store to create or change anything.'**
  String get inventoryAllStoresReadOnly;

  /// No description provided for @permRecommendedFor.
  ///
  /// In en, this message translates to:
  /// **'Recommended for {roles}'**
  String permRecommendedFor(String roles);

  /// No description provided for @permInvPurchasesCreate.
  ///
  /// In en, this message translates to:
  /// **'Create and edit purchase orders (submit, send, close)'**
  String get permInvPurchasesCreate;

  /// No description provided for @permInvPurchasesApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve purchase orders'**
  String get permInvPurchasesApprove;

  /// No description provided for @permInvPurchasesCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel purchase orders'**
  String get permInvPurchasesCancel;

  /// No description provided for @permInvPurchasesReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive goods'**
  String get permInvPurchasesReceive;

  /// No description provided for @permInvPurchasesReturn.
  ///
  /// In en, this message translates to:
  /// **'Return goods to a supplier'**
  String get permInvPurchasesReturn;

  /// No description provided for @permInvTransfersCreate.
  ///
  /// In en, this message translates to:
  /// **'Create transfers'**
  String get permInvTransfersCreate;

  /// No description provided for @permInvTransfersComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete transfers'**
  String get permInvTransfersComplete;

  /// No description provided for @permInvTransfersCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel transfers'**
  String get permInvTransfersCancel;

  /// No description provided for @permInvAdjustmentsCreate.
  ///
  /// In en, this message translates to:
  /// **'Create adjustments'**
  String get permInvAdjustmentsCreate;

  /// No description provided for @permInvAdjustmentsStockIn.
  ///
  /// In en, this message translates to:
  /// **'Add stock directly (stock-in)'**
  String get permInvAdjustmentsStockIn;

  /// No description provided for @permInvAdjustmentsConvert.
  ///
  /// In en, this message translates to:
  /// **'Convert products'**
  String get permInvAdjustmentsConvert;

  /// No description provided for @permInvCountsStart.
  ///
  /// In en, this message translates to:
  /// **'Start a count'**
  String get permInvCountsStart;

  /// No description provided for @permInvCountsEnter.
  ///
  /// In en, this message translates to:
  /// **'Enter counted quantities'**
  String get permInvCountsEnter;

  /// No description provided for @permInvCountsPost.
  ///
  /// In en, this message translates to:
  /// **'Post a count'**
  String get permInvCountsPost;

  /// No description provided for @permInvProductionRecipeManage.
  ///
  /// In en, this message translates to:
  /// **'Manage recipes'**
  String get permInvProductionRecipeManage;

  /// No description provided for @permInvProductionCreate.
  ///
  /// In en, this message translates to:
  /// **'Create production orders'**
  String get permInvProductionCreate;

  /// No description provided for @permInvProductionStart.
  ///
  /// In en, this message translates to:
  /// **'Start production orders'**
  String get permInvProductionStart;

  /// No description provided for @permInvProductionComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete production orders'**
  String get permInvProductionComplete;

  /// No description provided for @permInvProductionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel production orders'**
  String get permInvProductionCancel;

  /// No description provided for @permInvSuppliersManage.
  ///
  /// In en, this message translates to:
  /// **'Add and edit suppliers'**
  String get permInvSuppliersManage;

  /// No description provided for @permInvSuppliersDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete suppliers'**
  String get permInvSuppliersDelete;

  /// No description provided for @permInvDailyPurchaseManage.
  ///
  /// In en, this message translates to:
  /// **'Add and edit daily purchases'**
  String get permInvDailyPurchaseManage;

  /// No description provided for @permInvDailyPurchaseDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete daily purchases'**
  String get permInvDailyPurchaseDelete;

  /// No description provided for @permCatalogItemsCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Item'**
  String get permCatalogItemsCreate;

  /// No description provided for @permCatalogItemsEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Item'**
  String get permCatalogItemsEdit;

  /// No description provided for @permCatalogItemsCostAdjust.
  ///
  /// In en, this message translates to:
  /// **'Adjust Cost'**
  String get permCatalogItemsCostAdjust;

  /// No description provided for @permCatalogItemsDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete Item'**
  String get permCatalogItemsDelete;

  /// No description provided for @permCatalogCategoriesCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Category'**
  String get permCatalogCategoriesCreate;

  /// No description provided for @permCatalogCategoriesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Category'**
  String get permCatalogCategoriesEdit;

  /// No description provided for @permCatalogModifiersCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Modifier'**
  String get permCatalogModifiersCreate;

  /// No description provided for @permCatalogModifiersEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Modifier'**
  String get permCatalogModifiersEdit;

  /// No description provided for @permCatalogModifiersDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete Modifier'**
  String get permCatalogModifiersDelete;

  /// No description provided for @permCatalogModifiersAssign.
  ///
  /// In en, this message translates to:
  /// **'Assign Modifiers to Items'**
  String get permCatalogModifiersAssign;

  /// No description provided for @permCatalogUnitsCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Unit'**
  String get permCatalogUnitsCreate;

  /// No description provided for @permCatalogUnitsEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Unit (and switch on / off)'**
  String get permCatalogUnitsEdit;

  /// No description provided for @permCatalogDiscountsCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Discount'**
  String get permCatalogDiscountsCreate;

  /// No description provided for @permCatalogDiscountsEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Discount'**
  String get permCatalogDiscountsEdit;

  /// No description provided for @permCatalogDiscountsDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete Discount'**
  String get permCatalogDiscountsDelete;

  /// No description provided for @permCatalogPriceLists.
  ///
  /// In en, this message translates to:
  /// **'Price Lists'**
  String get permCatalogPriceLists;

  /// No description provided for @permCatalogPriceListsManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Price Lists'**
  String get permCatalogPriceListsManage;

  /// No description provided for @permRoleCashiers.
  ///
  /// In en, this message translates to:
  /// **'Cashiers'**
  String get permRoleCashiers;

  /// No description provided for @permRoleManagers.
  ///
  /// In en, this message translates to:
  /// **'Managers'**
  String get permRoleManagers;

  /// No description provided for @permRoleAccountants.
  ///
  /// In en, this message translates to:
  /// **'Accountants'**
  String get permRoleAccountants;

  /// No description provided for @permRoleOwners.
  ///
  /// In en, this message translates to:
  /// **'Owners'**
  String get permRoleOwners;

  /// No description provided for @permOpens.
  ///
  /// In en, this message translates to:
  /// **'Opens: {items}'**
  String permOpens(String items);

  /// No description provided for @permGroupOther.
  ///
  /// In en, this message translates to:
  /// **'Other permissions'**
  String get permGroupOther;

  /// No description provided for @permPaymentProcess.
  ///
  /// In en, this message translates to:
  /// **'Take payments'**
  String get permPaymentProcess;

  /// No description provided for @permDiscountApply.
  ///
  /// In en, this message translates to:
  /// **'Give discounts at the till'**
  String get permDiscountApply;

  /// No description provided for @permDiscountOverLimit.
  ///
  /// In en, this message translates to:
  /// **'Give discounts above the limit'**
  String get permDiscountOverLimit;

  /// No description provided for @permPriceOverride.
  ///
  /// In en, this message translates to:
  /// **'Change a price at the till'**
  String get permPriceOverride;

  /// No description provided for @permVoidSale.
  ///
  /// In en, this message translates to:
  /// **'Void a sale'**
  String get permVoidSale;

  /// No description provided for @permRefund.
  ///
  /// In en, this message translates to:
  /// **'Refund a sale'**
  String get permRefund;

  /// No description provided for @permHeldTicketRelease.
  ///
  /// In en, this message translates to:
  /// **'Release a held ticket'**
  String get permHeldTicketRelease;

  /// No description provided for @permKitchen.
  ///
  /// In en, this message translates to:
  /// **'Kitchen and waiter orders'**
  String get permKitchen;

  /// No description provided for @permDiningView.
  ///
  /// In en, this message translates to:
  /// **'See dining sessions'**
  String get permDiningView;

  /// No description provided for @permDiningManage.
  ///
  /// In en, this message translates to:
  /// **'Manage dining sessions'**
  String get permDiningManage;

  /// No description provided for @permExpenseManage.
  ///
  /// In en, this message translates to:
  /// **'Add and edit expenses and other income'**
  String get permExpenseManage;

  /// No description provided for @permExpenseApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve expenses and other income'**
  String get permExpenseApprove;

  /// No description provided for @permEmployeeManage.
  ///
  /// In en, this message translates to:
  /// **'Add and edit employees'**
  String get permEmployeeManage;

  /// No description provided for @permPayrollView.
  ///
  /// In en, this message translates to:
  /// **'See payroll'**
  String get permPayrollView;

  /// No description provided for @permPayrollManage.
  ///
  /// In en, this message translates to:
  /// **'Create, approve and pay payroll runs'**
  String get permPayrollManage;

  /// No description provided for @permCustomerCredit.
  ///
  /// In en, this message translates to:
  /// **'Customer credit'**
  String get permCustomerCredit;

  /// No description provided for @permReservationManage.
  ///
  /// In en, this message translates to:
  /// **'Create and change reservations'**
  String get permReservationManage;

  /// No description provided for @permShiftOpen.
  ///
  /// In en, this message translates to:
  /// **'Open a shift'**
  String get permShiftOpen;

  /// No description provided for @permShiftClose.
  ///
  /// In en, this message translates to:
  /// **'Close your own shift'**
  String get permShiftClose;

  /// No description provided for @permCashEvent.
  ///
  /// In en, this message translates to:
  /// **'Cash in and cash out'**
  String get permCashEvent;

  /// No description provided for @permGroupPosSales.
  ///
  /// In en, this message translates to:
  /// **'POS & Sales'**
  String get permGroupPosSales;

  /// No description provided for @permPosRegisterSell.
  ///
  /// In en, this message translates to:
  /// **'Sell'**
  String get permPosRegisterSell;

  /// No description provided for @permPosRegisterPay.
  ///
  /// In en, this message translates to:
  /// **'Pay'**
  String get permPosRegisterPay;

  /// No description provided for @permPosRegisterPayLater.
  ///
  /// In en, this message translates to:
  /// **'Pay Later'**
  String get permPosRegisterPayLater;

  /// No description provided for @permPosRegisterDiscount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get permPosRegisterDiscount;

  /// No description provided for @permPosRegisterDiscountOverLimit.
  ///
  /// In en, this message translates to:
  /// **'Discount Over Limit'**
  String get permPosRegisterDiscountOverLimit;

  /// No description provided for @permPosRegisterPriceOverride.
  ///
  /// In en, this message translates to:
  /// **'Price Override'**
  String get permPosRegisterPriceOverride;

  /// No description provided for @permPosReceiptsViewAll.
  ///
  /// In en, this message translates to:
  /// **'View All Stores'**
  String get permPosReceiptsViewAll;

  /// No description provided for @permPosReceiptsReprintAny.
  ///
  /// In en, this message translates to:
  /// **'Reprint Any Date'**
  String get permPosReceiptsReprintAny;

  /// No description provided for @permPosReceiptsRefund.
  ///
  /// In en, this message translates to:
  /// **'Refund'**
  String get permPosReceiptsRefund;

  /// No description provided for @permPosReceiptsRefundApprove.
  ///
  /// In en, this message translates to:
  /// **'Refund Approver'**
  String get permPosReceiptsRefundApprove;

  /// No description provided for @permPosReceiptsVoid.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get permPosReceiptsVoid;

  /// No description provided for @permPosReceiptsRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get permPosReceiptsRestore;

  /// No description provided for @navDiningTickets.
  ///
  /// In en, this message translates to:
  /// **'Dining & Tickets'**
  String get navDiningTickets;

  /// No description provided for @permDiningKitchen.
  ///
  /// In en, this message translates to:
  /// **'Kitchen'**
  String get permDiningKitchen;

  /// No description provided for @permDiningTablesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit / Status'**
  String get permDiningTablesEdit;

  /// No description provided for @permDiningTablesDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get permDiningTablesDelete;

  /// No description provided for @permDiningTablesQr.
  ///
  /// In en, this message translates to:
  /// **'Generate QR'**
  String get permDiningTablesQr;

  /// No description provided for @permDiningTablesQrRegenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate QR'**
  String get permDiningTablesQrRegenerate;

  /// No description provided for @permDiningTablesAssignStore.
  ///
  /// In en, this message translates to:
  /// **'Assign Store'**
  String get permDiningTablesAssignStore;

  /// No description provided for @permDiningReservationsCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get permDiningReservationsCreate;

  /// No description provided for @permDiningReservationsArrive.
  ///
  /// In en, this message translates to:
  /// **'Arrive / Seat'**
  String get permDiningReservationsArrive;

  /// No description provided for @permDiningReservationsCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel / No-show'**
  String get permDiningReservationsCancel;

  /// No description provided for @permDiningTicketsRelease.
  ///
  /// In en, this message translates to:
  /// **'Release Stuck Ticket'**
  String get permDiningTicketsRelease;

  /// No description provided for @permDiningTicketsVoid.
  ///
  /// In en, this message translates to:
  /// **'Void'**
  String get permDiningTicketsVoid;

  /// No description provided for @permDiningTicketsMove.
  ///
  /// In en, this message translates to:
  /// **'Move Table'**
  String get permDiningTicketsMove;

  /// No description provided for @permDiningTicketsSplitMerge.
  ///
  /// In en, this message translates to:
  /// **'Split / Merge'**
  String get permDiningTicketsSplitMerge;

  /// No description provided for @permDiningTicketsCloseSession.
  ///
  /// In en, this message translates to:
  /// **'Close Session'**
  String get permDiningTicketsCloseSession;

  /// No description provided for @permDiningKitchenSend.
  ///
  /// In en, this message translates to:
  /// **'Send to Kitchen'**
  String get permDiningKitchenSend;

  /// No description provided for @permDiningKitchenOperate.
  ///
  /// In en, this message translates to:
  /// **'Operate / Bump'**
  String get permDiningKitchenOperate;

  /// No description provided for @permDiningKitchenCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get permDiningKitchenCancel;

  /// No description provided for @permDiningKitchenDeliver.
  ///
  /// In en, this message translates to:
  /// **'Mark Delivered'**
  String get permDiningKitchenDeliver;

  /// No description provided for @navShiftsCash.
  ///
  /// In en, this message translates to:
  /// **'Shifts & Cash'**
  String get navShiftsCash;

  /// No description provided for @permShiftsCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current Shift'**
  String get permShiftsCurrent;

  /// No description provided for @permShiftsCurrentOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Shift'**
  String get permShiftsCurrentOpen;

  /// No description provided for @permShiftsCurrentClose.
  ///
  /// In en, this message translates to:
  /// **'Close Own Shift'**
  String get permShiftsCurrentClose;

  /// No description provided for @permShiftsCurrentForceClose.
  ///
  /// In en, this message translates to:
  /// **'Force Close Others'**
  String get permShiftsCurrentForceClose;

  /// No description provided for @permShiftsVarianceApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve Variances'**
  String get permShiftsVarianceApprove;

  /// No description provided for @permShiftsCash.
  ///
  /// In en, this message translates to:
  /// **'Cash Events'**
  String get permShiftsCash;

  /// No description provided for @permShiftsCashIn.
  ///
  /// In en, this message translates to:
  /// **'Cash In / Paid In'**
  String get permShiftsCashIn;

  /// No description provided for @permShiftsCashOut.
  ///
  /// In en, this message translates to:
  /// **'Cash Out / Paid Out'**
  String get permShiftsCashOut;

  /// No description provided for @permShiftsCashOutOverLimit.
  ///
  /// In en, this message translates to:
  /// **'Cash Out Over Limit'**
  String get permShiftsCashOutOverLimit;

  /// No description provided for @permShiftsCashOpenDrawer.
  ///
  /// In en, this message translates to:
  /// **'Open Drawer'**
  String get permShiftsCashOpenDrawer;

  /// No description provided for @permShiftsReportsViewAll.
  ///
  /// In en, this message translates to:
  /// **'View All Cashiers'**
  String get permShiftsReportsViewAll;

  /// No description provided for @permShiftsZreportDailyClose.
  ///
  /// In en, this message translates to:
  /// **'Store Daily Close'**
  String get permShiftsZreportDailyClose;

  /// No description provided for @permShiftsRegisters.
  ///
  /// In en, this message translates to:
  /// **'Registers & Devices'**
  String get permShiftsRegisters;

  /// No description provided for @permShiftsRegistersManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Registers'**
  String get permShiftsRegistersManage;

  /// No description provided for @permShiftsRegistersBindDevice.
  ///
  /// In en, this message translates to:
  /// **'Bind Devices'**
  String get permShiftsRegistersBindDevice;

  /// No description provided for @permSettingsStoreValues.
  ///
  /// In en, this message translates to:
  /// **'Store Values & Limits'**
  String get permSettingsStoreValues;

  /// No description provided for @permSettingsGeneralManage.
  ///
  /// In en, this message translates to:
  /// **'Change General Settings'**
  String get permSettingsGeneralManage;

  /// No description provided for @permSettingsCompanyManage.
  ///
  /// In en, this message translates to:
  /// **'Edit Company Profile'**
  String get permSettingsCompanyManage;

  /// No description provided for @permSettingsTaxManage.
  ///
  /// In en, this message translates to:
  /// **'Change Tax Settings'**
  String get permSettingsTaxManage;

  /// No description provided for @permSettingsPaymentMethodsManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Payment Methods'**
  String get permSettingsPaymentMethodsManage;

  /// No description provided for @permSettingsCurrenciesManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Currencies'**
  String get permSettingsCurrenciesManage;

  /// No description provided for @permSettingsCurrenciesRateManage.
  ///
  /// In en, this message translates to:
  /// **'Change Exchange Rates'**
  String get permSettingsCurrenciesRateManage;

  /// No description provided for @permSettingsPrintersManage.
  ///
  /// In en, this message translates to:
  /// **'Change Printer Settings'**
  String get permSettingsPrintersManage;

  /// No description provided for @permSettingsPosManage.
  ///
  /// In en, this message translates to:
  /// **'Change POS Settings'**
  String get permSettingsPosManage;

  /// No description provided for @permSettingsPosSecurityManage.
  ///
  /// In en, this message translates to:
  /// **'PIN, Discount Reason & Presets'**
  String get permSettingsPosSecurityManage;

  /// No description provided for @permSettingsStoreManage.
  ///
  /// In en, this message translates to:
  /// **'Edit Store Values'**
  String get permSettingsStoreManage;

  /// No description provided for @permSettingsCompanyDefaultsManage.
  ///
  /// In en, this message translates to:
  /// **'Edit Company Defaults'**
  String get permSettingsCompanyDefaultsManage;

  /// No description provided for @permSettingsLimitsManage.
  ///
  /// In en, this message translates to:
  /// **'Change Approval Limits'**
  String get permSettingsLimitsManage;

  /// No description provided for @settingsNoPermissionToChange.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to change this.'**
  String get settingsNoPermissionToChange;

  /// No description provided for @permGroupCustomersLoyalty.
  ///
  /// In en, this message translates to:
  /// **'Customers & Loyalty'**
  String get permGroupCustomersLoyalty;

  /// No description provided for @permCustomersCreditAccounts.
  ///
  /// In en, this message translates to:
  /// **'Credit Accounts'**
  String get permCustomersCreditAccounts;

  /// No description provided for @permCustomersLoyaltyPoints.
  ///
  /// In en, this message translates to:
  /// **'Loyalty Points'**
  String get permCustomersLoyaltyPoints;

  /// No description provided for @permCustomersListEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Customer'**
  String get permCustomersListEdit;

  /// No description provided for @permCustomersListDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete Customer'**
  String get permCustomersListDelete;

  /// No description provided for @permCustomersCreditLimit.
  ///
  /// In en, this message translates to:
  /// **'Credit Limit'**
  String get permCustomersCreditLimit;

  /// No description provided for @permCustomersCreditHold.
  ///
  /// In en, this message translates to:
  /// **'Credit Hold'**
  String get permCustomersCreditHold;

  /// No description provided for @permCustomersCreditCollect.
  ///
  /// In en, this message translates to:
  /// **'Collect Payment'**
  String get permCustomersCreditCollect;

  /// No description provided for @permCustomersCreditOpeningBalance.
  ///
  /// In en, this message translates to:
  /// **'Opening Balance'**
  String get permCustomersCreditOpeningBalance;

  /// No description provided for @permCustomersCreditAdjust.
  ///
  /// In en, this message translates to:
  /// **'Credit/Debit Notes'**
  String get permCustomersCreditAdjust;

  /// No description provided for @permCustomersLoyaltyAdjustPoints.
  ///
  /// In en, this message translates to:
  /// **'Adjust Points'**
  String get permCustomersLoyaltyAdjustPoints;

  /// No description provided for @permCustomersRewardsManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Rewards'**
  String get permCustomersRewardsManage;

  /// No description provided for @customerManagementCreditHoldLabel.
  ///
  /// In en, this message translates to:
  /// **'Credit hold'**
  String get customerManagementCreditHoldLabel;

  /// No description provided for @customerManagementCreditHoldHint.
  ///
  /// In en, this message translates to:
  /// **'Blocks new credit sales for this customer'**
  String get customerManagementCreditHoldHint;

  /// No description provided for @navReportsHub.
  ///
  /// In en, this message translates to:
  /// **'Reports Hub'**
  String get navReportsHub;

  /// No description provided for @permReportsDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily Reports'**
  String get permReportsDaily;

  /// No description provided for @permReportsSales.
  ///
  /// In en, this message translates to:
  /// **'Sales Reports'**
  String get permReportsSales;

  /// No description provided for @permReportsStaff.
  ///
  /// In en, this message translates to:
  /// **'Staff Reports'**
  String get permReportsStaff;

  /// No description provided for @permReportsTaxes.
  ///
  /// In en, this message translates to:
  /// **'Taxes'**
  String get permReportsTaxes;

  /// No description provided for @permReportsInventory.
  ///
  /// In en, this message translates to:
  /// **'Inventory Reports'**
  String get permReportsInventory;

  /// No description provided for @permReportsFinance.
  ///
  /// In en, this message translates to:
  /// **'Finance Reports'**
  String get permReportsFinance;

  /// No description provided for @permReportsProfit.
  ///
  /// In en, this message translates to:
  /// **'Profit & Cost'**
  String get permReportsProfit;

  /// No description provided for @permReportsAudit.
  ///
  /// In en, this message translates to:
  /// **'Audit'**
  String get permReportsAudit;

  /// No description provided for @permReportsExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get permReportsExport;

  /// No description provided for @navFinance.
  ///
  /// In en, this message translates to:
  /// **'Finance'**
  String get navFinance;

  /// No description provided for @permFinanceExpensesCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Expense'**
  String get permFinanceExpensesCreate;

  /// No description provided for @permFinanceExpensesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Expense'**
  String get permFinanceExpensesEdit;

  /// No description provided for @permFinanceExpensesDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete Expense'**
  String get permFinanceExpensesDelete;

  /// No description provided for @permFinanceExpensesApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve Expense'**
  String get permFinanceExpensesApprove;

  /// No description provided for @permFinanceIncomeCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Income'**
  String get permFinanceIncomeCreate;

  /// No description provided for @permFinanceIncomeEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Income'**
  String get permFinanceIncomeEdit;

  /// No description provided for @permFinanceIncomeDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete Income'**
  String get permFinanceIncomeDelete;

  /// No description provided for @permFinanceIncomeApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve Income'**
  String get permFinanceIncomeApprove;

  /// No description provided for @permFinanceCategoriesManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Categories'**
  String get permFinanceCategoriesManage;

  /// No description provided for @permGroupEmployeesIdentity.
  ///
  /// In en, this message translates to:
  /// **'Employees & Identity'**
  String get permGroupEmployeesIdentity;

  /// No description provided for @permHrEmployeesSalaryView.
  ///
  /// In en, this message translates to:
  /// **'See Salary'**
  String get permHrEmployeesSalaryView;

  /// No description provided for @permHrEmployeesCreate.
  ///
  /// In en, this message translates to:
  /// **'Add Employee'**
  String get permHrEmployeesCreate;

  /// No description provided for @permHrEmployeesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Employee'**
  String get permHrEmployeesEdit;

  /// No description provided for @permHrEmployeesDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete Employee'**
  String get permHrEmployeesDelete;

  /// No description provided for @permHrPositionsManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Positions'**
  String get permHrPositionsManage;

  /// No description provided for @permHrDepartmentsManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Departments'**
  String get permHrDepartmentsManage;

  /// No description provided for @permUsersCreate.
  ///
  /// In en, this message translates to:
  /// **'Add User'**
  String get permUsersCreate;

  /// No description provided for @permUsersStatusManage.
  ///
  /// In en, this message translates to:
  /// **'Enable / Disable User'**
  String get permUsersStatusManage;

  /// No description provided for @permUsersRoleAssign.
  ///
  /// In en, this message translates to:
  /// **'Assign Roles'**
  String get permUsersRoleAssign;

  /// No description provided for @permUsersPermissionsManage.
  ///
  /// In en, this message translates to:
  /// **'Edit User Permissions'**
  String get permUsersPermissionsManage;

  /// No description provided for @permUsersStoresManage.
  ///
  /// In en, this message translates to:
  /// **'Assign Stores'**
  String get permUsersStoresManage;

  /// No description provided for @permRolesPermissionsEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Role Permissions'**
  String get permRolesPermissionsEdit;

  /// No description provided for @permRolesGrantAll.
  ///
  /// In en, this message translates to:
  /// **'Grant All Permissions'**
  String get permRolesGrantAll;

  /// No description provided for @permRolesAuditView.
  ///
  /// In en, this message translates to:
  /// **'Audit Log'**
  String get permRolesAuditView;

  /// No description provided for @roleEditNeedsPermission.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to edit role permissions.'**
  String get roleEditNeedsPermission;

  /// No description provided for @deviceGateUnboundTitle.
  ///
  /// In en, this message translates to:
  /// **'Device Not Bound'**
  String get deviceGateUnboundTitle;

  /// No description provided for @deviceGateUnboundBody.
  ///
  /// In en, this message translates to:
  /// **'This POS device is not assigned to a register yet. Assign it to a register before selling or opening a shift.'**
  String get deviceGateUnboundBody;

  /// No description provided for @deviceGateOpenSetup.
  ///
  /// In en, this message translates to:
  /// **'Open Register & POS Device'**
  String get deviceGateOpenSetup;

  /// No description provided for @deviceGateNotRegisteredTitle.
  ///
  /// In en, this message translates to:
  /// **'Device not registered'**
  String get deviceGateNotRegisteredTitle;

  /// No description provided for @deviceGateNotRegisteredBody.
  ///
  /// In en, this message translates to:
  /// **'This device is not registered to a POS terminal. Please ask a system administrator.'**
  String get deviceGateNotRegisteredBody;

  /// No description provided for @deviceGateRefresh.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get deviceGateRefresh;

  /// No description provided for @deviceGateLoadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Could not check this device\'s register. Check the connection and try again.'**
  String get deviceGateLoadFailedBody;

  /// No description provided for @deviceMgmtTitle.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get deviceMgmtTitle;

  /// No description provided for @deviceMgmtSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'See the connected devices, rename them or terminate one'**
  String get deviceMgmtSettingsSubtitle;

  /// No description provided for @deviceMgmtNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'You do not have access to the device list.'**
  String get deviceMgmtNotAllowed;

  /// No description provided for @deviceMgmtLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the devices.'**
  String get deviceMgmtLoadFailed;

  /// No description provided for @deviceMgmtEmpty.
  ///
  /// In en, this message translates to:
  /// **'No devices to show.'**
  String get deviceMgmtEmpty;

  /// No description provided for @deviceMgmtStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get deviceMgmtStatusActive;

  /// No description provided for @deviceMgmtStatusTerminated.
  ///
  /// In en, this message translates to:
  /// **'Terminated'**
  String get deviceMgmtStatusTerminated;

  /// No description provided for @deviceMgmtInUse.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get deviceMgmtInUse;

  /// No description provided for @deviceMgmtThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get deviceMgmtThisDevice;

  /// No description provided for @deviceMgmtTerminalId.
  ///
  /// In en, this message translates to:
  /// **'Terminal ID: {id}'**
  String deviceMgmtTerminalId(String id);

  /// No description provided for @deviceMgmtStore.
  ///
  /// In en, this message translates to:
  /// **'Store: {store}'**
  String deviceMgmtStore(String store);

  /// No description provided for @deviceMgmtNoStore.
  ///
  /// In en, this message translates to:
  /// **'No store (not bound to a register)'**
  String get deviceMgmtNoStore;

  /// No description provided for @deviceMgmtRegister.
  ///
  /// In en, this message translates to:
  /// **'Register: {register}'**
  String deviceMgmtRegister(String register);

  /// No description provided for @deviceMgmtLastUser.
  ///
  /// In en, this message translates to:
  /// **'Last signed in: {name}'**
  String deviceMgmtLastUser(String name);

  /// No description provided for @deviceMgmtRename.
  ///
  /// In en, this message translates to:
  /// **'Rename device'**
  String get deviceMgmtRename;

  /// No description provided for @deviceMgmtNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Device name'**
  String get deviceMgmtNameLabel;

  /// No description provided for @deviceMgmtNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a name'**
  String get deviceMgmtNameRequired;

  /// No description provided for @deviceMgmtTerminate.
  ///
  /// In en, this message translates to:
  /// **'Terminate device'**
  String get deviceMgmtTerminate;

  /// No description provided for @deviceMgmtTerminateTitle.
  ///
  /// In en, this message translates to:
  /// **'Terminate {name}?'**
  String deviceMgmtTerminateTitle(String name);

  /// No description provided for @deviceMgmtTerminateBody.
  ///
  /// In en, this message translates to:
  /// **'This device will be signed out and can no longer sign in. The register it holds is freed for another device.\n\nOnly top management can reinstate it afterwards.'**
  String get deviceMgmtTerminateBody;

  /// No description provided for @deviceMgmtTerminateConfirm.
  ///
  /// In en, this message translates to:
  /// **'Terminate'**
  String get deviceMgmtTerminateConfirm;

  /// No description provided for @deviceMgmtRenamed.
  ///
  /// In en, this message translates to:
  /// **'Device renamed'**
  String get deviceMgmtRenamed;

  /// No description provided for @deviceMgmtTerminated.
  ///
  /// In en, this message translates to:
  /// **'Device terminated'**
  String get deviceMgmtTerminated;

  /// No description provided for @deviceMgmtForbidden.
  ///
  /// In en, this message translates to:
  /// **'You may not do this on a device of another store.'**
  String get deviceMgmtForbidden;

  /// No description provided for @deviceMgmtActionFailed.
  ///
  /// In en, this message translates to:
  /// **'That did not work: {detail}'**
  String deviceMgmtActionFailed(String detail);

  /// No description provided for @deviceMgmtTerminateShiftNote.
  ///
  /// In en, this message translates to:
  /// **'Its register has an open shift. The shift stays open for a manager to close; the device is locked out at once.'**
  String get deviceMgmtTerminateShiftNote;

  /// No description provided for @deviceMgmtReinstate.
  ///
  /// In en, this message translates to:
  /// **'Reinstate'**
  String get deviceMgmtReinstate;

  /// No description provided for @deviceMgmtReinstateTitle.
  ///
  /// In en, this message translates to:
  /// **'Reinstate {name}?'**
  String deviceMgmtReinstateTitle(String name);

  /// No description provided for @deviceMgmtReinstateBody.
  ///
  /// In en, this message translates to:
  /// **'This device will be able to sign in again. It comes back bound to no register; a system administrator assigns one before it can sell.'**
  String get deviceMgmtReinstateBody;

  /// No description provided for @deviceMgmtReinstateConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reinstate'**
  String get deviceMgmtReinstateConfirm;

  /// No description provided for @deviceMgmtReinstated.
  ///
  /// In en, this message translates to:
  /// **'Device reinstated'**
  String get deviceMgmtReinstated;

  /// No description provided for @terminalStoreSwitchBack.
  ///
  /// In en, this message translates to:
  /// **'Switch back to {store}'**
  String terminalStoreSwitchBack(String store);

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get navHome;

  /// No description provided for @drawerSectionOperations.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get drawerSectionOperations;

  /// No description provided for @drawerSectionInventoryCatalog.
  ///
  /// In en, this message translates to:
  /// **'Inventory & Catalog'**
  String get drawerSectionInventoryCatalog;

  /// No description provided for @drawerSectionReportsFinance.
  ///
  /// In en, this message translates to:
  /// **'Reports & Finance'**
  String get drawerSectionReportsFinance;

  /// No description provided for @drawerSectionAdministration.
  ///
  /// In en, this message translates to:
  /// **'Administration'**
  String get drawerSectionAdministration;

  /// No description provided for @dashboardStoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Store Dashboard'**
  String get dashboardStoreTitle;

  /// No description provided for @dashboardGlobalTitle.
  ///
  /// In en, this message translates to:
  /// **'Global Dashboard'**
  String get dashboardGlobalTitle;

  /// No description provided for @dashboardAllStoresSubtitle.
  ///
  /// In en, this message translates to:
  /// **'All stores combined'**
  String get dashboardAllStoresSubtitle;

  /// No description provided for @dashboardOpenRegister.
  ///
  /// In en, this message translates to:
  /// **'Open Register'**
  String get dashboardOpenRegister;

  /// No description provided for @dashboardOpenRegisterHint.
  ///
  /// In en, this message translates to:
  /// **'You can also sell: open the register for this store.'**
  String get dashboardOpenRegisterHint;

  /// No description provided for @dashboardTodaySales.
  ///
  /// In en, this message translates to:
  /// **'Today\'s sales'**
  String get dashboardTodaySales;

  /// No description provided for @dashboardOrdersCount.
  ///
  /// In en, this message translates to:
  /// **'{count} orders'**
  String dashboardOrdersCount(int count);

  /// No description provided for @dashboardOpenShifts.
  ///
  /// In en, this message translates to:
  /// **'Open shifts'**
  String get dashboardOpenShifts;

  /// No description provided for @dashboardPendingApprovals.
  ///
  /// In en, this message translates to:
  /// **'{count} awaiting approval'**
  String dashboardPendingApprovals(int count);

  /// No description provided for @dashboardNoPendingApprovals.
  ///
  /// In en, this message translates to:
  /// **'Nothing awaiting approval'**
  String get dashboardNoPendingApprovals;

  /// No description provided for @dashboardHeldTickets.
  ///
  /// In en, this message translates to:
  /// **'Held tickets'**
  String get dashboardHeldTickets;

  /// No description provided for @dashboardPurchasesMonth.
  ///
  /// In en, this message translates to:
  /// **'Purchases this month'**
  String get dashboardPurchasesMonth;

  /// No description provided for @dashboardPurchaseOrdersCount.
  ///
  /// In en, this message translates to:
  /// **'{count} purchase orders'**
  String dashboardPurchaseOrdersCount(int count);

  /// No description provided for @dashboardFinanceMonth.
  ///
  /// In en, this message translates to:
  /// **'Finance this month'**
  String get dashboardFinanceMonth;

  /// No description provided for @dashboardExpensesLine.
  ///
  /// In en, this message translates to:
  /// **'Expenses {amount}'**
  String dashboardExpensesLine(String amount);

  /// No description provided for @dashboardIncomeLine.
  ///
  /// In en, this message translates to:
  /// **'Other income {amount}'**
  String dashboardIncomeLine(String amount);

  /// No description provided for @dashboardPickStoreHint.
  ///
  /// In en, this message translates to:
  /// **'Shifts and held tickets belong to one store: pick a store in the bar above to see them.'**
  String get dashboardPickStoreHint;

  /// No description provided for @dashboardNothingToShow.
  ///
  /// In en, this message translates to:
  /// **'Your permissions give this dashboard nothing to show. Use the menu to open the pages you can use.'**
  String get dashboardNothingToShow;

  /// No description provided for @dashboardTileFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load'**
  String get dashboardTileFailed;

  /// No description provided for @noAccessTitle.
  ///
  /// In en, this message translates to:
  /// **'No access'**
  String get noAccessTitle;

  /// No description provided for @noAccessBody.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to open this page. Use the menu to go to a page you can use, or ask a manager to give your role the permissions you need.'**
  String get noAccessBody;

  /// No description provided for @noAccessNothingBody.
  ///
  /// In en, this message translates to:
  /// **'Your account has no page it can open yet. Ask a manager to give your role the permissions you need.'**
  String get noAccessNothingBody;

  /// No description provided for @noAccessGoToStart.
  ///
  /// In en, this message translates to:
  /// **'Go to my start page'**
  String get noAccessGoToStart;

  /// No description provided for @deviceSecurityTitle.
  ///
  /// In en, this message translates to:
  /// **'Device security'**
  String get deviceSecurityTitle;

  /// No description provided for @deviceSecurityEnrolled.
  ///
  /// In en, this message translates to:
  /// **'This POS is enrolled: only this device can sign in with its terminal id.'**
  String get deviceSecurityEnrolled;

  /// No description provided for @deviceSecurityNotEnrolled.
  ///
  /// In en, this message translates to:
  /// **'This POS is not enrolled yet: anyone who learns its terminal id could sign in as it.'**
  String get deviceSecurityNotEnrolled;

  /// No description provided for @deviceSecurityEnrollThis.
  ///
  /// In en, this message translates to:
  /// **'Enroll this device'**
  String get deviceSecurityEnrollThis;

  /// No description provided for @deviceSecurityCodeForOther.
  ///
  /// In en, this message translates to:
  /// **'Code for another device'**
  String get deviceSecurityCodeForOther;

  /// No description provided for @deviceSecurityEnrolledDone.
  ///
  /// In en, this message translates to:
  /// **'This device is now enrolled'**
  String get deviceSecurityEnrolledDone;

  /// No description provided for @deviceSecurityFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not enroll this device: {error}'**
  String deviceSecurityFailed(String error);

  /// No description provided for @deviceSecurityCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Enrollment code'**
  String get deviceSecurityCodeTitle;

  /// No description provided for @deviceSecurityCodeBody.
  ///
  /// In en, this message translates to:
  /// **'Type this code on the new device when it asks for one. It works once, for {minutes} minutes.'**
  String deviceSecurityCodeBody(int minutes);

  /// No description provided for @deviceSecurityAskManager.
  ///
  /// In en, this message translates to:
  /// **'Ask a system administrator to enroll this device.'**
  String get deviceSecurityAskManager;

  /// No description provided for @enrollPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Enroll this device'**
  String get enrollPromptTitle;

  /// No description provided for @enrollPromptNotEnrolled.
  ///
  /// In en, this message translates to:
  /// **'This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (Register & POS Device, Code for another device) and type it here.'**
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

  /// No description provided for @deviceMgmtEnrolled.
  ///
  /// In en, this message translates to:
  /// **'Enrolled'**
  String get deviceMgmtEnrolled;

  /// No description provided for @permUsersUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock Locked Accounts'**
  String get permUsersUnlock;

  /// No description provided for @permUsersCredentialsManage.
  ///
  /// In en, this message translates to:
  /// **'Change User Username & Password'**
  String get permUsersCredentialsManage;

  /// No description provided for @permAuditLogsView.
  ///
  /// In en, this message translates to:
  /// **'View Activity Audit Log'**
  String get permAuditLogsView;

  /// No description provided for @permRolesCreate.
  ///
  /// In en, this message translates to:
  /// **'Create Roles'**
  String get permRolesCreate;

  /// No description provided for @permDeviceSelfRegister.
  ///
  /// In en, this message translates to:
  /// **'Register & Bind Own Device'**
  String get permDeviceSelfRegister;

  /// No description provided for @shiftCashDrawerSourceNote.
  ///
  /// In en, this message translates to:
  /// **'Physical cash drawer only — Bank / KHQR / Card sales do not change drawer cash and appear under Non-cash in X/Z Reports.'**
  String get shiftCashDrawerSourceNote;

  /// No description provided for @shiftCloseDrawerCashOnlyHelper.
  ///
  /// In en, this message translates to:
  /// **'Count physical cash in drawer only (exclude Bank / KHQR / Card).'**
  String get shiftCloseDrawerCashOnlyHelper;

  /// No description provided for @shiftCashOutDrawerOnlyHelper.
  ///
  /// In en, this message translates to:
  /// **'Withdraws physical cash from the drawer only (not Bank).'**
  String get shiftCashOutDrawerOnlyHelper;

  /// No description provided for @shiftCashInDrawerOnlyHelper.
  ///
  /// In en, this message translates to:
  /// **'Adds physical cash into the drawer only (not Bank).'**
  String get shiftCashInDrawerOnlyHelper;

  /// No description provided for @cashDrawerSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Cash Drawer'**
  String get cashDrawerSectionTitle;

  /// No description provided for @cashDrawerEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Use cash drawer'**
  String get cashDrawerEnableTitle;

  /// No description provided for @cashDrawerEnableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Open the connected cash drawer automatically for cash payments (OFF by default).'**
  String get cashDrawerEnableSubtitle;

  /// No description provided for @cashDrawerOpenTimingLabel.
  ///
  /// In en, this message translates to:
  /// **'When to open cash drawer'**
  String get cashDrawerOpenTimingLabel;

  /// No description provided for @cashDrawerOpenOnPaymentTitle.
  ///
  /// In en, this message translates to:
  /// **'Open on payment button'**
  String get cashDrawerOpenOnPaymentTitle;

  /// No description provided for @cashDrawerOpenOnPaymentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Opens immediately when clicking Charge Cash, Split Payment, or Pay Full Amount.'**
  String get cashDrawerOpenOnPaymentSubtitle;

  /// No description provided for @cashDrawerOpenOnPrintTitle.
  ///
  /// In en, this message translates to:
  /// **'Open on Print receipt'**
  String get cashDrawerOpenOnPrintTitle;

  /// No description provided for @cashDrawerOpenOnPrintSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Opens when clicking Print on the receipt screen after payment.'**
  String get cashDrawerOpenOnPrintSubtitle;

  /// No description provided for @cashDrawerCashOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'Cash payments only — Card, ABA PayWay, KHQR, and Bank transfers never open the drawer.'**
  String get cashDrawerCashOnlyNote;

  /// No description provided for @cashDrawerTestOpen.
  ///
  /// In en, this message translates to:
  /// **'Test open cash drawer'**
  String get cashDrawerTestOpen;

  /// No description provided for @cashDrawerConnectWebSerial.
  ///
  /// In en, this message translates to:
  /// **'Connect USB / Serial drawer'**
  String get cashDrawerConnectWebSerial;

  /// No description provided for @cashDrawerWebSerialConnected.
  ///
  /// In en, this message translates to:
  /// **'Browser USB/Serial drawer connected.'**
  String get cashDrawerWebSerialConnected;

  /// No description provided for @cashDrawerTestSuccess.
  ///
  /// In en, this message translates to:
  /// **'Cash drawer kick pulse sent.'**
  String get cashDrawerTestSuccess;

  /// No description provided for @profitModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Profit mode'**
  String get profitModeLabel;

  /// No description provided for @profitModeCogs.
  ///
  /// In en, this message translates to:
  /// **'COGS (Item cost)'**
  String get profitModeCogs;

  /// No description provided for @profitModePurchases.
  ///
  /// In en, this message translates to:
  /// **'Purchases (Spend)'**
  String get profitModePurchases;

  /// No description provided for @profitModePurchasesHint.
  ///
  /// In en, this message translates to:
  /// **'PURCHASES mode: COGS is 0 and supplier goods received (net of returns) subtract in Operating expenses instead.'**
  String get profitModePurchasesHint;

  /// No description provided for @profitSupplierPurchases.
  ///
  /// In en, this message translates to:
  /// **'Supplier purchases'**
  String get profitSupplierPurchases;

  /// No description provided for @profitInventoryContextTitle.
  ///
  /// In en, this message translates to:
  /// **'Inventory & supplier activity'**
  String get profitInventoryContextTitle;

  /// No description provided for @profitInventoryOrdered.
  ///
  /// In en, this message translates to:
  /// **'Ordered'**
  String get profitInventoryOrdered;

  /// No description provided for @profitInventoryReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get profitInventoryReceived;

  /// No description provided for @profitInventoryBilled.
  ///
  /// In en, this message translates to:
  /// **'Billed'**
  String get profitInventoryBilled;

  /// No description provided for @profitInventoryPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get profitInventoryPaid;

  /// No description provided for @profitInventoryOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Outstanding'**
  String get profitInventoryOutstanding;

  /// No description provided for @profitInventoryStockValuation.
  ///
  /// In en, this message translates to:
  /// **'Stock valuation'**
  String get profitInventoryStockValuation;

  /// No description provided for @posSettingsProfitModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Profit calculation mode'**
  String get posSettingsProfitModeTitle;

  /// No description provided for @posSettingsProfitModeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Default mode for Profit & Loss (COGS by item cost vs Purchases spent)'**
  String get posSettingsProfitModeSubtitle;

  /// No description provided for @itemManagementCostOptionalHint.
  ///
  /// In en, this message translates to:
  /// **'Optional — leave blank if unknown (appears as uncosted until received or adjusted)'**
  String get itemManagementCostOptionalHint;

  /// No description provided for @itemManagementCostNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get itemManagementCostNotSet;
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
      'that was used.');
}
