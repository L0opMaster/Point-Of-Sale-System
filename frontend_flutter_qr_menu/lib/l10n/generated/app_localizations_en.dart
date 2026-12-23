// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'QR Menu';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonConfirm => 'Confirm';

  @override
  String get commonBack => 'Back';

  @override
  String get commonLoading => 'Loading...';

  @override
  String get commonSearch => 'Search menu';

  @override
  String get commonDone => 'Done';

  @override
  String get commonRequired => 'Required';

  @override
  String get commonOptional => 'Optional';

  @override
  String get commonAdd => 'Add';

  @override
  String get commonRemove => 'Remove';

  @override
  String get commonNote => 'Note';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageKhmer => 'ខ្មែរ';

  @override
  String get tableLoadingTitle => 'Finding your table...';

  @override
  String get tableLoadingSubtitle => 'Please wait a moment.';

  @override
  String get tableInvalidTitle => 'This QR code isn\'t recognized';

  @override
  String get tableInvalidSubtitle =>
      'This QR may be outdated or already replaced. Please ask a staff member for the current QR code for your table.';

  @override
  String get tableInactiveTitle => 'This table isn\'t available';

  @override
  String get tableInactiveSubtitle =>
      'Please ask a staff member for assistance.';

  @override
  String get tableNetworkErrorTitle => 'Can\'t connect right now';

  @override
  String get tableNetworkErrorSubtitle =>
      'Check your internet connection and try again.';

  @override
  String get tableCannotOrderBanner =>
      'This table isn\'t accepting orders right now. Please ask a staff member for assistance.';

  @override
  String get tableHeaderFallback => 'Table';

  @override
  String branchLabel(String name) {
    return 'Branch: $name';
  }

  @override
  String tableSection(String section) {
    return '$section';
  }

  @override
  String get menuTitle => 'Menu';

  @override
  String get menuSearchHint => 'Search for a dish...';

  @override
  String get menuCategoryAll => 'All';

  @override
  String get menuNoResults => 'No items match your search.';

  @override
  String get menuEmpty => 'The menu is empty right now.';

  @override
  String get menuViewCart => 'View Cart';

  @override
  String menuItemsInCart(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
      zero: 'Cart',
    );
    return '$_temp0';
  }

  @override
  String get productAddToOrder => 'Add to Order';

  @override
  String get productQuantity => 'Quantity';

  @override
  String get productSelectOne => 'Select 1';

  @override
  String get productSelectMultiple => 'Select any';

  @override
  String get productDescriptionEmpty => '';

  @override
  String get modifierSheetApplyToAll => 'Apply to all';

  @override
  String get modifierSheetCustomizeEach => 'Customize each';

  @override
  String modifierSheetUnitNumber(num number) {
    return 'Unit $number';
  }

  @override
  String get productCardOutOfStock => 'Out of Stock';

  @override
  String cartOnlyStockAvailable(num count) {
    return 'Only $count available';
  }

  @override
  String get cartTitle => 'Your Order';

  @override
  String get cartEmptyTitle => 'Your cart is empty';

  @override
  String get cartEmptySubtitle =>
      'Add some delicious items from the menu to get started.';

  @override
  String get cartContinueOrdering => 'Continue Ordering';

  @override
  String get cartConfirmOrder => 'Confirm Order';

  @override
  String get cartSubtotal => 'Subtotal';

  @override
  String get cartTotal => 'Total';

  @override
  String get cartTax => 'Tax';

  @override
  String get cartRemoveItem => 'Remove item';

  @override
  String get cartClearAll => 'Clear cart';

  @override
  String get confirmTitle => 'Review Your Order';

  @override
  String get confirmTableLabel => 'Table';

  @override
  String confirmItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get confirmTotalLabel => 'Total';

  @override
  String get confirmButton => 'Confirm Order';

  @override
  String get confirmSubmitting => 'Sending your order...';

  @override
  String get confirmSubmitError =>
      'Unable to send your order. Please check your connection and try again.';

  @override
  String get confirmProductUnavailable =>
      'One or more items are no longer available. Please review your cart.';

  @override
  String get orderSentTitleNew => 'Order Sent!';

  @override
  String get orderSentTitleUpdated => 'Order Already Received';

  @override
  String get orderSentSubtitleNew => 'The restaurant has received your order.';

  @override
  String get orderSentSubtitleUpdated =>
      'Your order has already been submitted.';

  @override
  String get orderSentNumberLabel => 'Order Number';

  @override
  String get orderSentTableLabel => 'Table';

  @override
  String get orderSentTotalLabel => 'Total';

  @override
  String get orderSentAddMore => 'Add More Items';

  @override
  String get orderSentViewStatus => 'View Order Status';

  @override
  String get orderStatusTitle => 'Order Status';

  @override
  String get orderStatusSent => 'Order Sent';

  @override
  String get orderStatusSentDesc =>
      'The restaurant has received your order and is preparing it.';

  @override
  String get orderStatusCompleted => 'Completed';

  @override
  String get orderStatusCompletedDesc =>
      'This order has been completed. Thank you!';

  @override
  String get orderStatusCancelled => 'Cancelled';

  @override
  String get orderStatusCancelledDesc => 'This order was cancelled.';

  @override
  String get orderStatusRejected => 'Order Rejected';

  @override
  String get orderStatusRejectedDesc =>
      'The restaurant was unable to accept this order. Please try again.';

  @override
  String get orderStatusRefresh => 'Refresh Status';

  @override
  String get orderStatusBackToMenu => 'Back to Menu';

  @override
  String get errorGeneric => 'Something went wrong. Please try again.';

  @override
  String get errorNetwork =>
      'Unable to connect. Please check your internet connection and try again.';

  @override
  String get errorTryAgain => 'Try Again';

  @override
  String get noTableTitle => 'No table selected';

  @override
  String get noTableSubtitle =>
      'Please scan the QR code on your table to start ordering.';

  @override
  String get tableModuleDisabledTitle => 'QR Ordering Is Currently Disabled';

  @override
  String get tableModuleDisabledSubtitle =>
      'Self-service QR ordering is currently unavailable at this store. Please ask staff for assistance.';
}
