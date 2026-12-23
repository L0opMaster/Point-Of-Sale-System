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

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'QR Menu'**
  String get appName;

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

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

  /// No description provided for @commonConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get commonConfirm;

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

  /// No description provided for @commonSearch.
  ///
  /// In en, this message translates to:
  /// **'Search menu'**
  String get commonSearch;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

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

  /// No description provided for @commonAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get commonAdd;

  /// No description provided for @commonRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get commonRemove;

  /// No description provided for @commonNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get commonNote;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageKhmer.
  ///
  /// In en, this message translates to:
  /// **'ខ្មែរ'**
  String get languageKhmer;

  /// No description provided for @tableLoadingTitle.
  ///
  /// In en, this message translates to:
  /// **'Finding your table...'**
  String get tableLoadingTitle;

  /// No description provided for @tableLoadingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Please wait a moment.'**
  String get tableLoadingSubtitle;

  /// No description provided for @tableInvalidTitle.
  ///
  /// In en, this message translates to:
  /// **'This QR code isn\'t recognized'**
  String get tableInvalidTitle;

  /// No description provided for @tableInvalidSubtitle.
  ///
  /// In en, this message translates to:
  /// **'This QR may be outdated or already replaced. Please ask a staff member for the current QR code for your table.'**
  String get tableInvalidSubtitle;

  /// No description provided for @tableInactiveTitle.
  ///
  /// In en, this message translates to:
  /// **'This table isn\'t available'**
  String get tableInactiveTitle;

  /// No description provided for @tableInactiveSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Please ask a staff member for assistance.'**
  String get tableInactiveSubtitle;

  /// No description provided for @tableNetworkErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Can\'t connect right now'**
  String get tableNetworkErrorTitle;

  /// No description provided for @tableNetworkErrorSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Check your internet connection and try again.'**
  String get tableNetworkErrorSubtitle;

  /// No description provided for @tableCannotOrderBanner.
  ///
  /// In en, this message translates to:
  /// **'This table isn\'t accepting orders right now. Please ask a staff member for assistance.'**
  String get tableCannotOrderBanner;

  /// No description provided for @tableHeaderFallback.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get tableHeaderFallback;

  /// No description provided for @branchLabel.
  ///
  /// In en, this message translates to:
  /// **'Branch: {name}'**
  String branchLabel(String name);

  /// No description provided for @tableSection.
  ///
  /// In en, this message translates to:
  /// **'{section}'**
  String tableSection(String section);

  /// No description provided for @menuTitle.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get menuTitle;

  /// No description provided for @menuSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search for a dish...'**
  String get menuSearchHint;

  /// No description provided for @menuCategoryAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get menuCategoryAll;

  /// No description provided for @menuNoResults.
  ///
  /// In en, this message translates to:
  /// **'No items match your search.'**
  String get menuNoResults;

  /// No description provided for @menuEmpty.
  ///
  /// In en, this message translates to:
  /// **'The menu is empty right now.'**
  String get menuEmpty;

  /// No description provided for @menuViewCart.
  ///
  /// In en, this message translates to:
  /// **'View Cart'**
  String get menuViewCart;

  /// No description provided for @menuItemsInCart.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Cart} =1{1 item} other{{count} items}}'**
  String menuItemsInCart(num count);

  /// No description provided for @productAddToOrder.
  ///
  /// In en, this message translates to:
  /// **'Add to Order'**
  String get productAddToOrder;

  /// No description provided for @productQuantity.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get productQuantity;

  /// No description provided for @productSelectOne.
  ///
  /// In en, this message translates to:
  /// **'Select 1'**
  String get productSelectOne;

  /// No description provided for @productSelectMultiple.
  ///
  /// In en, this message translates to:
  /// **'Select any'**
  String get productSelectMultiple;

  /// No description provided for @productDescriptionEmpty.
  ///
  /// In en, this message translates to:
  /// **''**
  String get productDescriptionEmpty;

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
  String modifierSheetUnitNumber(num number);

  /// No description provided for @productCardOutOfStock.
  ///
  /// In en, this message translates to:
  /// **'Out of Stock'**
  String get productCardOutOfStock;

  /// No description provided for @cartOnlyStockAvailable.
  ///
  /// In en, this message translates to:
  /// **'Only {count} available'**
  String cartOnlyStockAvailable(num count);

  /// No description provided for @cartTitle.
  ///
  /// In en, this message translates to:
  /// **'Your Order'**
  String get cartTitle;

  /// No description provided for @cartEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your cart is empty'**
  String get cartEmptyTitle;

  /// No description provided for @cartEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add some delicious items from the menu to get started.'**
  String get cartEmptySubtitle;

  /// No description provided for @cartContinueOrdering.
  ///
  /// In en, this message translates to:
  /// **'Continue Ordering'**
  String get cartContinueOrdering;

  /// No description provided for @cartConfirmOrder.
  ///
  /// In en, this message translates to:
  /// **'Confirm Order'**
  String get cartConfirmOrder;

  /// No description provided for @cartSubtotal.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get cartSubtotal;

  /// No description provided for @cartTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get cartTotal;

  /// No description provided for @cartTax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get cartTax;

  /// No description provided for @cartRemoveItem.
  ///
  /// In en, this message translates to:
  /// **'Remove item'**
  String get cartRemoveItem;

  /// No description provided for @cartClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear cart'**
  String get cartClearAll;

  /// No description provided for @confirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Review Your Order'**
  String get confirmTitle;

  /// No description provided for @confirmTableLabel.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get confirmTableLabel;

  /// No description provided for @confirmItemCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item} other{{count} items}}'**
  String confirmItemCount(num count);

  /// No description provided for @confirmTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get confirmTotalLabel;

  /// No description provided for @confirmButton.
  ///
  /// In en, this message translates to:
  /// **'Confirm Order'**
  String get confirmButton;

  /// No description provided for @confirmSubmitting.
  ///
  /// In en, this message translates to:
  /// **'Sending your order...'**
  String get confirmSubmitting;

  /// No description provided for @confirmSubmitError.
  ///
  /// In en, this message translates to:
  /// **'Unable to send your order. Please check your connection and try again.'**
  String get confirmSubmitError;

  /// No description provided for @confirmProductUnavailable.
  ///
  /// In en, this message translates to:
  /// **'One or more items are no longer available. Please review your cart.'**
  String get confirmProductUnavailable;

  /// No description provided for @orderSentTitleNew.
  ///
  /// In en, this message translates to:
  /// **'Order Sent!'**
  String get orderSentTitleNew;

  /// No description provided for @orderSentTitleUpdated.
  ///
  /// In en, this message translates to:
  /// **'Order Already Received'**
  String get orderSentTitleUpdated;

  /// No description provided for @orderSentSubtitleNew.
  ///
  /// In en, this message translates to:
  /// **'The restaurant has received your order.'**
  String get orderSentSubtitleNew;

  /// No description provided for @orderSentSubtitleUpdated.
  ///
  /// In en, this message translates to:
  /// **'Your order has already been submitted.'**
  String get orderSentSubtitleUpdated;

  /// No description provided for @orderSentNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Order Number'**
  String get orderSentNumberLabel;

  /// No description provided for @orderSentTableLabel.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get orderSentTableLabel;

  /// No description provided for @orderSentTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get orderSentTotalLabel;

  /// No description provided for @orderSentAddMore.
  ///
  /// In en, this message translates to:
  /// **'Add More Items'**
  String get orderSentAddMore;

  /// No description provided for @orderSentViewStatus.
  ///
  /// In en, this message translates to:
  /// **'View Order Status'**
  String get orderSentViewStatus;

  /// No description provided for @orderStatusTitle.
  ///
  /// In en, this message translates to:
  /// **'Order Status'**
  String get orderStatusTitle;

  /// No description provided for @orderStatusSent.
  ///
  /// In en, this message translates to:
  /// **'Order Sent'**
  String get orderStatusSent;

  /// No description provided for @orderStatusSentDesc.
  ///
  /// In en, this message translates to:
  /// **'The restaurant has received your order and is preparing it.'**
  String get orderStatusSentDesc;

  /// No description provided for @orderStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get orderStatusCompleted;

  /// No description provided for @orderStatusCompletedDesc.
  ///
  /// In en, this message translates to:
  /// **'This order has been completed. Thank you!'**
  String get orderStatusCompletedDesc;

  /// No description provided for @orderStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get orderStatusCancelled;

  /// No description provided for @orderStatusCancelledDesc.
  ///
  /// In en, this message translates to:
  /// **'This order was cancelled.'**
  String get orderStatusCancelledDesc;

  /// No description provided for @orderStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Order Rejected'**
  String get orderStatusRejected;

  /// No description provided for @orderStatusRejectedDesc.
  ///
  /// In en, this message translates to:
  /// **'The restaurant was unable to accept this order. Please try again.'**
  String get orderStatusRejectedDesc;

  /// No description provided for @orderStatusRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh Status'**
  String get orderStatusRefresh;

  /// No description provided for @orderStatusBackToMenu.
  ///
  /// In en, this message translates to:
  /// **'Back to Menu'**
  String get orderStatusBackToMenu;

  /// No description provided for @errorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorGeneric;

  /// No description provided for @errorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect. Please check your internet connection and try again.'**
  String get errorNetwork;

  /// No description provided for @errorTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get errorTryAgain;

  /// No description provided for @noTableTitle.
  ///
  /// In en, this message translates to:
  /// **'No table selected'**
  String get noTableTitle;

  /// No description provided for @noTableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Please scan the QR code on your table to start ordering.'**
  String get noTableSubtitle;

  /// No description provided for @tableModuleDisabledTitle.
  ///
  /// In en, this message translates to:
  /// **'QR Ordering Is Currently Disabled'**
  String get tableModuleDisabledTitle;

  /// No description provided for @tableModuleDisabledSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Self-service QR ordering is currently unavailable at this store. Please ask staff for assistance.'**
  String get tableModuleDisabledSubtitle;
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
