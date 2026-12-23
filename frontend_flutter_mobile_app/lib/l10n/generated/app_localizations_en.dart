// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'KAKNNEA';

  @override
  String get commonName => 'Name';

  @override
  String get commonSave => 'Save';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonEdit => 'Edit';

  @override
  String get commonAdd => 'Add';

  @override
  String get commonSearch => 'Search';

  @override
  String get commonConfirm => 'Confirm';

  @override
  String get commonClose => 'Close';

  @override
  String get commonOk => 'OK';

  @override
  String get commonYes => 'Yes';

  @override
  String get commonNo => 'No';

  @override
  String get commonBack => 'Back';

  @override
  String get commonNext => 'Next';

  @override
  String get commonDone => 'Done';

  @override
  String get commonLoading => 'Loading...';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonRefresh => 'Refresh';

  @override
  String get commonPrint => 'Print';

  @override
  String get commonSavePdf => 'Save PDF';

  @override
  String get commonExportExcel => 'Export Excel';

  @override
  String dailyReportExportSaved(String path) {
    return 'Saved to $path';
  }

  @override
  String dailyReportExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get dailyReportExportUnsupported =>
      'Saving files is not supported on this device.';

  @override
  String get commonGeneratingPdf => 'Generating PDF...';

  @override
  String get commonSubmit => 'Submit';

  @override
  String get commonApply => 'Apply';

  @override
  String get commonClear => 'Clear';

  @override
  String get commonReset => 'Reset';

  @override
  String get commonSelect => 'Select';

  @override
  String get commonSelectAll => 'Select All';

  @override
  String get commonRequired => 'Required';

  @override
  String get commonOptional => 'Optional';

  @override
  String get commonNone => 'None';

  @override
  String get commonAll => 'All';

  @override
  String get commonSeeAll => 'See all';

  @override
  String get commonHide => 'Hide';

  @override
  String get commonBackToTop => 'Back to top';

  @override
  String get commonActive => 'Active';

  @override
  String get commonInactive => 'Inactive';

  @override
  String get commonEnabled => 'Enabled';

  @override
  String get commonDisabled => 'Disabled';

  @override
  String get commonError => 'Error';

  @override
  String get commonSuccess => 'Success';

  @override
  String get commonWarning => 'Warning';

  @override
  String get commonInfo => 'Info';

  @override
  String get errorGeneric => 'An error occurred';

  @override
  String get errorNetwork => 'Network error';

  @override
  String get errorUnauthorized => 'You are not authorized';

  @override
  String get errorNotFound => 'Not found';

  @override
  String get errorValidation => 'Please check the highlighted fields';

  @override
  String get errorSomethingWentWrong => 'Something went wrong';

  @override
  String get errorTryAgain => 'Please try again';

  @override
  String get navPos => 'POS';

  @override
  String get navSettings => 'Settings';

  @override
  String get navInventory => 'Inventory';

  @override
  String get navReports => 'Reports';

  @override
  String get navCustomers => 'Customers';

  @override
  String get navItems => 'Items';

  @override
  String get navCategories => 'Categories';

  @override
  String get navTables => 'Tables';

  @override
  String get navShifts => 'Shifts';

  @override
  String get navReceipts => 'Receipts';

  @override
  String get languageLabel => 'Language';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageKhmer => 'Khmer';

  @override
  String languageSwitchTo(String language) {
    return 'Switch to $language';
  }

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsGeneral => 'General';

  @override
  String get settingsCompanyProfile => 'Company Profile';

  @override
  String get settingsTax => 'Tax';

  @override
  String get settingsPrinters => 'Printers';

  @override
  String get settingsPaymentMethods => 'Payment Methods';

  @override
  String get settingsPosSettings => 'POS Settings';

  @override
  String get settingsCurrencies => 'Currencies';

  @override
  String get settingsCurrencySymbol => 'Symbol';

  @override
  String get settingsExchangeRatePerUsd => 'Exchange rate (per 1 USD)';

  @override
  String get settingsDisplayExchangeRate => 'Display Exchange Rate (KHR)';

  @override
  String get settingsDisplayExchangeRateHelp =>
      'Shown as an informational USD amount on KHR receipts and bills. Saved on this device only — does not affect payment totals.';

  @override
  String get settingsDarkMode => 'Dark mode';

  @override
  String get settingsLanguage => 'App language';

  @override
  String get settingsMainColor => 'Main Color';

  @override
  String get settingsMainColorGreen => 'Green';

  @override
  String get settingsMainColorBlue => 'Blue';

  @override
  String get settingsMainColorPurple => 'Purple';

  @override
  String get settingsMainColorOrange => 'Orange';

  @override
  String get settingsMainColorRed => 'Red';

  @override
  String get settingsMainColorTeal => 'Teal';

  @override
  String get settingsSave => 'Save';

  @override
  String get settingsSaveGeneral => 'Save General';

  @override
  String get settingsSaveCompany => 'Save Company';

  @override
  String get settingsSaveTax => 'Save Tax';

  @override
  String get settingsSavePrinters => 'Save Printers';

  @override
  String get settingsPairing => 'Pairing';

  @override
  String get settingsPairingServerAddress => 'Server Address (LAN)';

  @override
  String get settingsPairingServerAddressHint =>
      'e.g. http://192.168.1.10:8081 — leave blank to auto-detect';

  @override
  String get settingsPairingServerAddressHelp =>
      'Overrides the auto-detected LAN address used in the Phone Scanner and Customer Display pairing QR codes. Leave blank to auto-detect.';

  @override
  String get settingsSavePairing => 'Save Pairing';

  @override
  String get settingsTaxRateLabel => 'Tax rate';

  @override
  String get itemManagementTaxable => 'Taxable';

  @override
  String get itemManagementTaxableHint =>
      'Charge tax on this item at the rate below. Turn off to keep the rate on file but never tax this item.';

  @override
  String get settingsGlobalTaxTitle => 'Charge tax';

  @override
  String get settingsItemTaxTitle => 'Item Tax';

  @override
  String get settingsItemTaxHint =>
      'Each product is taxed at its own Taxable switch and rate (set on the product). Turning this on turns Global Tax off.';

  @override
  String get settingsGlobalTaxRateTitle => 'Global Tax';

  @override
  String get settingsGlobalTaxRateHint =>
      'Every product is taxed at ONE flat rate below, ignoring each product\'s own Taxable switch and rate. Turning this on turns Item Tax off.';

  @override
  String get settingsGlobalTaxRateLabel => 'Global tax rate';

  @override
  String get settingsTaxModeBothOffHint =>
      'Both off: no tax is charged anywhere. It only affects new sales — completed sales keep the tax they were made with.';

  @override
  String get settingsGlobalTaxHint =>
      'Master switch. When off, no tax is charged anywhere, whatever each item\'s own settings say. It only affects new sales — completed sales keep the tax they were made with.';

  @override
  String get settingsDefaultLanguage => 'Default language';

  @override
  String get settingsReceiptFooter => 'Receipt footer';

  @override
  String get settingsRequireShiftForSales => 'Require shift for sales';

  @override
  String get settingsKitchenSendTitle => 'Send order to kitchen';

  @override
  String get settingsKitchenSendHint =>
      'Off: an order can still be accepted/held, but nothing reaches the kitchen display. On: orders are sent as usual. Turning it back on doesn\'t resend what was held back — press Send to Kitchen for that.';

  @override
  String get settingsShowKhqrOnReceipts => 'Show KHQR on receipts';

  @override
  String get printerTransportType => 'Connection type';

  @override
  String get printerPdfDriver => 'PDF / Driver printer';

  @override
  String get printerBluetooth => 'Bluetooth';

  @override
  String get printerUsb => 'USB';

  @override
  String get printerNetwork => 'Network';

  @override
  String get printerPaperSize => 'Paper size';

  @override
  String get printerPaper58mm => '58mm';

  @override
  String get printerPaper80mm => '80mm';

  @override
  String get printerIpAddress => 'IP address';

  @override
  String get printerPort => 'Port';

  @override
  String get printerSelectDevice => 'Select device';

  @override
  String get printerTestPrint => 'Test print';

  @override
  String get printerConnect => 'Connect';

  @override
  String get printerDisconnect => 'Disconnect';

  @override
  String get printerConnected => 'Connected';

  @override
  String get printerNotConnected => 'Not connected';

  @override
  String get printerScanDevices => 'Scan devices';

  @override
  String get printerPrintSuccess => 'Print succeeded';

  @override
  String get printerPrintFailed => 'Print failed';

  @override
  String get posTitle => 'POS';

  @override
  String get posSearchProducts => 'Search products';

  @override
  String get posSearchHint => 'Search by name or SKU';

  @override
  String get posBarcodeHint => 'Scan or enter barcode';

  @override
  String get posCategories => 'Categories';

  @override
  String get posCart => 'Cart';

  @override
  String get posEmptyCart => 'Cart is empty';

  @override
  String get posCheckout => 'Checkout';

  @override
  String get posHoldTicket => 'Hold ticket';

  @override
  String get posOpenTickets => 'Open tickets';

  @override
  String get posCustomer => 'Customer';

  @override
  String get posTable => 'Table';

  @override
  String get posNotifications => 'Notifications';

  @override
  String get posScannerReady =>
      'Scanner ready — scan a code or type it and press Enter';

  @override
  String get posConnectScanner => 'Connect / focus barcode scanner';

  @override
  String get posNotificationsComingSoon => 'Notifications coming soon';

  @override
  String get orderNotificationsEmpty => 'No new orders yet';

  @override
  String get orderNotificationsTableLabel => 'Table';

  @override
  String get orderNotificationsOrderLabel => 'Order';

  @override
  String orderNotificationsItemsCount(Object count) {
    return '$count item(s)';
  }

  @override
  String get orderNotificationsSourceCustomer => 'Customer';

  @override
  String get orderNotificationsSourceWaiter => 'Waiter';

  @override
  String get orderNotificationsSourcePos => 'POS';

  @override
  String get orderNotificationsClose => 'Close';

  @override
  String get orderNotificationsAccept => 'Accept';

  @override
  String get orderNotificationsReject => 'Reject';

  @override
  String get orderNotificationsRejectConfirmTitle => 'Reject this order?';

  @override
  String get orderNotificationsRejectConfirmBody =>
      'The customer\'s order will be marked as rejected. This cannot be undone.';

  @override
  String get orderNotificationsAccepted => 'Order accepted';

  @override
  String get orderNotificationsRejected => 'Order rejected';

  @override
  String get orderNotificationsActionFailed =>
      'Couldn\'t update this order. Please try again.';

  @override
  String get cartSubtotal => 'Subtotal';

  @override
  String get cartDiscount => 'Discount';

  @override
  String get cartTax => 'Tax';

  @override
  String get cartTotal => 'Total';

  @override
  String get cartQty => 'Qty';

  @override
  String get cartPrice => 'Price';

  @override
  String get cartRemove => 'Remove';

  @override
  String get cartClear => 'Clear';

  @override
  String get cartAddNote => 'Add note';

  @override
  String get cartSelectCustomer => 'Select customer';

  @override
  String get combinedBillCustomerScreenTitle => 'Who is paying?';

  @override
  String get combinedBillCustomerScreenSubtitle =>
      'These tables don\'t already share one customer — pick who this combined bill is charged to, or continue as walk-in.';

  @override
  String get cartSelectTable => 'Select table';

  @override
  String get cartPayment => 'Payment';

  @override
  String get cartCash => 'Cash';

  @override
  String get cartCard => 'Card';

  @override
  String get cartKhqr => 'KHQR';

  @override
  String get cartAmountPaid => 'Amount paid';

  @override
  String get cartChange => 'Change';

  @override
  String get cartCompleteSale => 'Complete sale';

  @override
  String get receiptTitle => 'Receipt';

  @override
  String get receiptSaleReceipt => 'Sale Receipt';

  @override
  String get receiptInvoiceNumber => 'Invoice No.';

  @override
  String get receiptDate => 'Date';

  @override
  String get receiptTime => 'Time';

  @override
  String get receiptCashier => 'Cashier';

  @override
  String get receiptCustomer => 'Customer';

  @override
  String get receiptTable => 'Table';

  @override
  String get receiptItem => 'Item';

  @override
  String get receiptQty => 'Qty';

  @override
  String get receiptPrice => 'Price';

  @override
  String get receiptAmount => 'Amount';

  @override
  String get receiptSubtotal => 'Subtotal';

  @override
  String get receiptDiscount => 'Discount';

  @override
  String get receiptDelivery => 'Delivery';

  @override
  String get receiptOtherCharge => 'Other Charge';

  @override
  String get receiptTax => 'Tax';

  @override
  String get receiptTotal => 'Total';

  @override
  String get receiptTotalUsd => 'Total \$';

  @override
  String get receiptPaid => 'Paid';

  @override
  String get receiptChange => 'Change';

  @override
  String get receiptPaymentMethod => 'Payment Method';

  @override
  String get receiptThankYou => 'Thank you for your purchase!';

  @override
  String get receiptPrint => 'Print';

  @override
  String get receiptReprint => 'Reprint';

  @override
  String get receiptExchangeRate => 'Exchange rate';

  @override
  String get receiptTicketNumber => 'Ticket';

  @override
  String get receiptBillHeaderTitle => '*** PRE-PAYMENT BILL ***';

  @override
  String get receiptPaymentStatus => 'Payment Status';

  @override
  String get receiptUnpaid => 'UNPAID';

  @override
  String get receiptBillDisclaimer =>
      'This is a bill for payment. It is NOT a payment receipt.';

  @override
  String get receiptBillCashierNotice =>
      'Please present this bill at the cashier.';

  @override
  String get receiptDineIn => 'Dine In';

  @override
  String get receiptTakeaway => 'Takeaway';

  @override
  String get receiptOrderType => 'Order Type';

  @override
  String receiptOrderRound(Object roundNumber) {
    return 'Order $roundNumber';
  }

  @override
  String get navReservations => 'Reservations';

  @override
  String get reservationsTitle => 'Reservations';

  @override
  String get reservationsEmpty => 'No reservations found';

  @override
  String get reservationNew => 'New Reservation';

  @override
  String get reservationCreate => 'Create Reservation';

  @override
  String get reservationCustomerName => 'Customer Name';

  @override
  String get reservationPhone => 'Phone Number';

  @override
  String get reservationDate => 'Date';

  @override
  String get reservationTime => 'Time';

  @override
  String get reservationGuests => 'Guests';

  @override
  String reservationGuestsCount(Object count) {
    return '$count guests';
  }

  @override
  String get reservationTable => 'Table';

  @override
  String get reservationNotes => 'Notes';

  @override
  String get reservationCreatedBy => 'Created By';

  @override
  String get reservationCreatedAt => 'Created At';

  @override
  String get reservationDetailTitle => 'Reservation Details';

  @override
  String get reservationNotFound => 'Reservation not found';

  @override
  String get reservationFormIncomplete =>
      'Please fill in date, time, and table';

  @override
  String get reservationStatusPending => 'Pending';

  @override
  String get reservationStatusConfirmed => 'Confirmed';

  @override
  String get reservationStatusArrived => 'Arrived';

  @override
  String get reservationStatusSeated => 'Seated';

  @override
  String get reservationStatusCompleted => 'Completed';

  @override
  String get reservationStatusCancelled => 'Cancelled';

  @override
  String get reservationStatusNoShow => 'No-show';

  @override
  String get reservationStatusExpired => 'Expired';

  @override
  String get reservationMarkArrived => 'Mark Arrived';

  @override
  String get reservationSeatCustomer => 'Seat Customer';

  @override
  String get reservationComplete => 'Complete';

  @override
  String get reservationCancel => 'Cancel Reservation';

  @override
  String get reservationCancelConfirmTitle => 'Cancel reservation?';

  @override
  String reservationCancelConfirmMessage(Object table, Object time) {
    return 'Are you sure you want to cancel the reservation for $table at $time?';
  }

  @override
  String get reservationKeepReservation => 'Keep Reservation';

  @override
  String get reservationMarkNoShow => 'Mark No-show';

  @override
  String reservationBadgeLabel(Object time) {
    return 'Reserved $time';
  }

  @override
  String get reservationGracePeriodExpired =>
      'Grace period has expired. The table may be released.';

  @override
  String reservationArriveBefore(Object time) {
    return 'Please arrive before $time to keep this reservation.';
  }

  @override
  String get reservationFilterToday => 'Today';

  @override
  String get reservationFilterUpcoming => 'Upcoming';

  @override
  String get reservationFilterAll => 'All';

  @override
  String get reservationSearchHint => 'Search by name or phone';

  @override
  String get dialogConfirmTitle => 'Confirm';

  @override
  String get dialogConfirmDeleteTitle => 'Confirm Delete';

  @override
  String get dialogConfirmDeleteMessage =>
      'Are you sure you want to delete this item? This action cannot be undone.';

  @override
  String get dialogUnsavedChangesTitle => 'Unsaved changes';

  @override
  String get dialogUnsavedChangesMessage =>
      'You have unsaved changes. Discard them?';

  @override
  String get formName => 'Name';

  @override
  String get formNameEn => 'Name (English)';

  @override
  String get formNameKm => 'Name (Khmer)';

  @override
  String get formPrice => 'Price';

  @override
  String get formCost => 'Cost';

  @override
  String get formSku => 'SKU';

  @override
  String get formBarcode => 'Barcode';

  @override
  String get formCategory => 'Category';

  @override
  String get formPhone => 'Phone';

  @override
  String get formEmail => 'Email';

  @override
  String get formAddress => 'Address';

  @override
  String get formWebsite => 'Website';

  @override
  String get formMenuUrl => 'Menu URL';

  @override
  String get formMenuUrlHint =>
      'e.g. https://menu.example.com — used to build each table\'s QR code';

  @override
  String get formPleaseEnterValue => 'Please enter a value';

  @override
  String get formInvalidValue => 'Invalid value';

  @override
  String get reportsTitle => 'Reports';

  @override
  String get reportsSalesSummary => 'Sales Summary';

  @override
  String get reportsSalesByItem => 'Sales by Item';

  @override
  String get reportsSalesByCategory => 'Sales by Category';

  @override
  String get reportsSalesByEmployee => 'Sales by Employee';

  @override
  String get reportsSalesByPaymentType => 'Sales by Payment Type';

  @override
  String get reportsDiscounts => 'Discounts';

  @override
  String get reportsTaxes => 'Taxes';

  @override
  String get reportsDateRange => 'Date range';

  @override
  String get reportsExport => 'Export';

  @override
  String get authLogin => 'Login';

  @override
  String get authUsername => 'Username';

  @override
  String get authPassword => 'Password';

  @override
  String get authLoginFailed => 'Login failed';

  @override
  String get authLogout => 'Logout';

  @override
  String get loginScreenBadge => 'Smart Restaurant POS';

  @override
  String get loginScreenHeadline => 'Modern POS\nFor Fast Business';

  @override
  String get loginScreenDescription =>
      'Manage restaurant orders, inventory, kitchen workflow,\ncustomer management, payments, and business reports\nfrom one complete POS platform.';

  @override
  String get loginScreenFeatureRestaurant => 'Restaurant';

  @override
  String get loginScreenFeatureMultiBranch => 'Multi Branch';

  @override
  String get loginScreenCopyright => '© 2026 KAKNNEA Technologies';

  @override
  String get loginScreenWelcomeBack => 'Welcome Back';

  @override
  String get loginScreenSubtitle =>
      'Login to access your dashboard and manage\nyour restaurant or retail business operations.';

  @override
  String get loginScreenEnterUsernameHint => 'Enter username';

  @override
  String get loginScreenEmailRequired => 'Please enter your email';

  @override
  String get loginScreenEnterPasswordHint => 'Enter password';

  @override
  String get loginScreenPasswordRequired => 'Please enter your password';

  @override
  String get loginScreenPasswordMinLength => 'Min 6 characters';

  @override
  String get loginScreenRememberMe => 'Remember me';

  @override
  String get loginScreenForgotPassword => 'Forgot Password?';

  @override
  String get loginScreenNoAccount => 'Don\'t have an account?';

  @override
  String get loginScreenRegisterLink => 'Register';

  @override
  String get createEmployeeSelectExistingAccountError =>
      'Select an existing user account to link';

  @override
  String get createEmployeeAccountFieldsRequiredError =>
      'Email, password, and role are required to create a user account';

  @override
  String get createEmployeeUpdatedMessage => 'Employee updated';

  @override
  String get createEmployeeCreatedMessage => 'Employee created';

  @override
  String get createEmployeeSaveFailedPrefix => 'Failed to save';

  @override
  String get createEmployeeHasUserAccountTitle => 'Has User Account';

  @override
  String get createEmployeeHasUserAccountSubtitle =>
      'Allow this employee to log into the POS with a role';

  @override
  String get createEmployeeLinkedAccountPrefix => 'Linked to user account:';

  @override
  String get createEmployeeLinkedAccountManageHint =>
      'Manage its role or password from User Accounts.';

  @override
  String get createEmployeeCreateNewOption => 'Create New';

  @override
  String get createEmployeeLinkExistingOption => 'Link Existing';

  @override
  String get createEmployeeLoginEmailLabel => 'Login Email *';

  @override
  String get createEmployeeAccountPasswordLabel => 'Password *';

  @override
  String get createEmployeeSelectRoleHint => 'Select role';

  @override
  String get createEmployeeRoleLabel => 'Role *';

  @override
  String get createEmployeeExistingUserAccountLabel =>
      'Existing User Account *';

  @override
  String get createEmployeeSelectUserHint => 'Select user';

  @override
  String get createEmployeeNoUnlinkedAccountsMessage =>
      'No unlinked user accounts available. Create one instead.';

  @override
  String get createEmployeeEditTitle => 'Edit Employee';

  @override
  String get createEmployeeNewTitle => 'New Employee';

  @override
  String get createEmployeeFullNameLabel => 'Full Name *';

  @override
  String get createEmployeeCodeLabel => 'Employee Code';

  @override
  String get createEmployeeCodeHint => 'Leave blank to auto-generate';

  @override
  String get createEmployeePositionLabel => 'Position';

  @override
  String get createEmployeePositionHint => 'Cashier, Chef, Manager...';

  @override
  String get createEmployeeDepartmentLabel => 'Department';

  @override
  String get createEmployeeHireDateLabel => 'Hire Date';

  @override
  String get createEmployeeNotSetLabel => 'Not set';

  @override
  String get createEmployeeBaseSalaryLabel => 'Base Salary *';

  @override
  String get createEmployeeInvalidAmountError => 'Enter a valid amount';

  @override
  String get createEmployeeNegativeAmountError => 'Cannot be negative';

  @override
  String get createEmployeePayTypeLabel => 'Pay Type';

  @override
  String get createEmployeeStatusLabel => 'Status';

  @override
  String get createEmployeeNotesLabel => 'Notes';

  @override
  String get createEmployeeSavingLabel => 'Saving...';

  @override
  String get createEmployeeSaveChangesLabel => 'Save Changes';

  @override
  String get createEmployeeCreateButtonLabel => 'Create Employee';

  @override
  String get createModifierMinOneOptionError =>
      'A modifier must have at least one option.';

  @override
  String get createModifierDiscardChangesMessage =>
      'Are you sure you want to leave this page and discard changes?';

  @override
  String get createModifierContinueEditingButton => 'CONTINUE EDITING';

  @override
  String get createModifierDiscardChangesButton => 'DISCARD CHANGES';

  @override
  String get createModifierEditTitle => 'Edit Modifier';

  @override
  String get createModifierCreateTitle => 'Create Modifier';

  @override
  String get createModifierAddOptionButton => 'ADD OPTION';

  @override
  String get createModifierRequiredSubtitle =>
      'Customer must select an option.';

  @override
  String get createModifierMultiSelectTitle => 'Allow multiple selections';

  @override
  String get createModifierMultiSelectSubtitle =>
      'Customer can select more than one option.';

  @override
  String get createModifierNameLabel => 'Modifier name';

  @override
  String get createModifierNameRequiredError => 'Modifier name cannot be blank';

  @override
  String get createModifierDeleteOptionTooltip => 'Delete option';

  @override
  String get createModifierOptionNameLabel => 'Option name';

  @override
  String get createModifierOptionNameRequiredError => 'Option name is required';

  @override
  String get createModifierPriceRequiredError => 'Price is required';

  @override
  String get createModifierInvalidPriceError => 'Enter a valid price';

  @override
  String get createModifierNegativePriceError => 'Price cannot be negative';

  @override
  String get createModifierDeleteTitle => 'Delete modifier';

  @override
  String get createModifierDeleteConfirmPrefix =>
      'Are you sure you want to delete';

  @override
  String get createModifierUpdatedMessage => 'Modifier updated successfully.';

  @override
  String get createModifierCreatedMessage => 'Modifier created successfully.';

  @override
  String get createModifierSaveFailedFallback => 'Failed to save modifier.';

  @override
  String get createModifierDeletedMessage => 'Modifier deleted successfully.';

  @override
  String get createModifierDeleteFailedFallback => 'Failed to delete modifier.';

  @override
  String get createTableUpdatedMessage => 'Table updated';

  @override
  String get createTableCreatedMessage => 'Table created';

  @override
  String get createTableSaveFailedPrefix => 'Failed to save';

  @override
  String get createTableEditTitle => 'Edit Table';

  @override
  String get createTableNewTitle => 'New Table';

  @override
  String get createTableNumberLabel => 'Table Number *';

  @override
  String get createTableNumberHint => 'A1, B2, T-01...';

  @override
  String get createTableNumberLockedHint => 'Table number cannot be changed';

  @override
  String get createTableDisplayNameLabel => 'Display Name';

  @override
  String get createTableDisplayNameHint =>
      'Leave blank to use the table number';

  @override
  String get createTableCapacityLabel => 'Capacity (seats) *';

  @override
  String get createTableInvalidNumberError => 'Enter a valid number';

  @override
  String get createTableMinCapacityError => 'Must be at least 1';

  @override
  String get createTableSectionLabel => 'Section';

  @override
  String get createTableSectionHint => 'Main Hall, Patio, VIP...';

  @override
  String get createTableStatusLabel => 'Status';

  @override
  String get createTableActiveSubtitle =>
      'Table is available for use in the POS';

  @override
  String get createTableNotesLabel => 'Notes';

  @override
  String get createTableSavingLabel => 'Saving...';

  @override
  String get createTableSaveChangesLabel => 'Save Changes';

  @override
  String get createTableCreateButtonLabel => 'Create Table';

  @override
  String get categoryManagementUpdateFailedPrefix => 'Failed to update';

  @override
  String get categoryManagementEmptyTitle => 'No categories yet';

  @override
  String get categoryManagementEmptyHint => 'Tap + to add a category';

  @override
  String get categoryManagementAddButton => 'Add Category';

  @override
  String get categoryManagementEditTitle => 'Edit Category';

  @override
  String get categoryManagementNewTitle => 'New Category';

  @override
  String get categoryManagementColorLabel => 'Color';

  @override
  String get categoryManagementActiveSubtitle => 'Show in POS category filter';

  @override
  String get categoryManagementPreviewNamePlaceholder => 'Category Name';

  @override
  String get categoryManagementUpdatedSuffix => 'updated';

  @override
  String get categoryManagementCreatedSuffix => 'created';

  @override
  String get categoryManagementSaveFailedPrefix => 'Failed to save';

  @override
  String get unitManagementUpdateFailedPrefix => 'Failed to update';

  @override
  String get unitManagementSaveFailedPrefix => 'Failed to save';

  @override
  String get unitManagementEmptyTitle => 'No units yet';

  @override
  String get unitManagementEmptyHint => 'Tap + to add a unit';

  @override
  String get unitManagementAddButton => 'Add Unit';

  @override
  String get unitManagementEditTitle => 'Edit Unit';

  @override
  String get unitManagementNewTitle => 'New Unit';

  @override
  String get unitManagementUpdatedSuffix => 'updated';

  @override
  String get unitManagementCreatedSuffix => 'created';

  @override
  String get unitManagementCodeLabel => 'Code';

  @override
  String get unitManagementSymbolLabel => 'Symbol';

  @override
  String get unitManagementGroupLabel => 'Unit group';

  @override
  String get unitManagementGroupHelper =>
      'Units that convert to each other share the same group, e.g. \"weight\"';

  @override
  String get unitManagementBaseUnitGroupLabel => 'Group';

  @override
  String get unitManagementBaseUnitLabel => 'Base unit';

  @override
  String get unitManagementBaseUnitSubtitle =>
      'The reference unit other units in this group convert against';

  @override
  String get unitManagementBaseUnitPickerLabel => 'Convert to';

  @override
  String get unitManagementNoCandidatesHelper =>
      'No other units in this group yet — add the base unit first';

  @override
  String get unitManagementConversionFactorLabel => 'Conversion factor';

  @override
  String unitManagementConversionFactorHelper(Object symbol) {
    return 'How many $symbol equal 1 of the base unit';
  }

  @override
  String get unitManagementPickBaseUnitError =>
      'Choose which unit this converts to';

  @override
  String get customerManagementDeleteTitle => 'Delete customers';

  @override
  String get customerManagementDeleteConfirmPrefix =>
      'Are you sure you want to delete';

  @override
  String get customerManagementDeleteConfirmSuffix => 'selected customer(s)?';

  @override
  String get customerManagementDeletedSuffix =>
      'customer(s) deleted successfully.';

  @override
  String get customerManagementDeleteFailedPrefix =>
      'Failed to delete customers';

  @override
  String get customerManagementAddButton => 'ADD CUSTOMER';

  @override
  String get customerManagementDeleteSelectedTooltip =>
      'Delete selected customers';

  @override
  String get customerManagementSelectedSuffix => 'selected';

  @override
  String get customerManagementSearchHint =>
      'Search by name, phone or email...';

  @override
  String get customerManagementSortAll => 'Sort: All';

  @override
  String get customerManagementSortPoints => 'Sort: Points';

  @override
  String get customerManagementSortName => 'Sort: Name';

  @override
  String get customerManagementSortCredit => 'Sort: Credit';

  @override
  String get customerManagementShowingPrefix => 'Showing';

  @override
  String get customerManagementOfLabel => 'of';

  @override
  String get customerManagementNoResultsTitle => 'No customers found';

  @override
  String get customerManagementNoContactInfo => 'No contact info';

  @override
  String get customerManagementPagePrefix => 'Page';

  @override
  String get customerManagementFirstPageTooltip => 'First page';

  @override
  String get customerManagementPreviousPageTooltip => 'Previous page';

  @override
  String get customerManagementNextPageTooltip => 'Next page';

  @override
  String get customerManagementLastPageTooltip => 'Last page';

  @override
  String get customerManagementEmptyDescription =>
      'Keep track of customers and their credit balances.';

  @override
  String get customerManagementEditTitle => 'Edit Customer';

  @override
  String get customerManagementNewTitle => 'New Customer';

  @override
  String get customerManagementNameLabel => 'Customer Name *';

  @override
  String get customerManagementCreditLimitLabel => 'Credit Limit (៛)';

  @override
  String get customerManagementNotesLabel => 'Notes';

  @override
  String get customerManagementSavingLabel => 'Saving...';

  @override
  String get customerManagementUpdateButtonLabel => 'Update Customer';

  @override
  String get customerManagementCreateButtonLabel => 'Create Customer';

  @override
  String get customerManagementCreatedMessage => 'Customer created';

  @override
  String get customerManagementUpdatedMessage => 'Customer updated';

  @override
  String get customerManagementSaveFailedPrefix => 'Failed to save';

  @override
  String get customerManagementDetailFallbackTitle => 'Customer';

  @override
  String get customerManagementCreditAccountTitle => 'Credit Account';

  @override
  String get customerManagementBalanceLabel => 'Balance';

  @override
  String get customerManagementLoyaltyTitle => 'Loyalty Points';

  @override
  String get customerManagementLoyaltyBalanceLabel => 'Points Balance';

  @override
  String get customerManagementLoyaltyNoActivity => 'No point activity yet';

  @override
  String get customerManagementLoyaltyRecentActivity => 'Recent Activity';

  @override
  String get customerManagementLoyaltyViewHistory => 'View history';

  @override
  String get customerManagementLoyaltyHistoryTitle => 'Points History';

  @override
  String get customerManagementLoyaltyRewardsSection => 'Rewards';

  @override
  String get customerManagementLoyaltyHistorySection => 'History';

  @override
  String customerManagementLoyaltyBalanceAfter(Object points) {
    return 'Balance $points';
  }

  @override
  String customerManagementLoyaltyRewardProgressTotal(Object cost) {
    return '/$cost Points';
  }

  @override
  String customerManagementLoyaltyRewardPointsMore(
    Object remaining,
    Object reward,
  ) {
    return '$remaining points more to reach $reward';
  }

  @override
  String customerManagementLoyaltyRewardReady(Object reward) {
    return 'Enough points to redeem $reward';
  }

  @override
  String customerManagementLoyaltyRewardDiscountOff(Object value) {
    return '$value off';
  }

  @override
  String get customerManagementLoyaltyTxEarned => 'Earned';

  @override
  String get customerManagementLoyaltyTxRedeemed => 'Redeemed';

  @override
  String get customerManagementLoyaltyTxAdjusted => 'Manual adjustment';

  @override
  String get customerManagementLoyaltyTxEarnReverse => 'Refund reversal';

  @override
  String get customerManagementLoyaltyTxRedeemReverse => 'Reward restored';

  @override
  String get customerManagementLimitPrefix => 'Limit:';

  @override
  String get customerManagementUsedSuffix => 'used';

  @override
  String get customerManagementNoPurchaseHistory => 'No purchase history';

  @override
  String get customerManagementPurchaseHistoryTitle => 'Purchase History';

  @override
  String get customerManagementSalePrefix => 'Sale #';

  @override
  String get debugSettingsUpdatedMessage => 'Settings updated';

  @override
  String get debugSettingsUnavailableMessage => 'Unavailable in release mode';

  @override
  String get debugSettingsTitle => 'Debug Settings';

  @override
  String get debugSettingsUseApiCartLabel => 'Use API cart service';

  @override
  String get debugSettingsHeldTicketSyncLabel => 'Enable held-ticket sync';

  @override
  String get createPurchaseOrderSelectSupplier => 'Select a supplier';

  @override
  String get inventoryLinesAddAtLeastOne => 'Add at least one line';

  @override
  String get createPurchaseOrderCreated => 'Purchase order created';

  @override
  String inventoryFailedToSave(Object error) {
    return 'Failed to save: $error';
  }

  @override
  String get createPurchaseOrderTitle => 'New Purchase Order';

  @override
  String get createPurchaseOrderSupplierLabel => 'Supplier *';

  @override
  String get createPurchaseOrderDeliverToStore => 'Deliver to Store';

  @override
  String get inventoryNotSet => 'Not set';

  @override
  String get createPurchaseOrderOrderDeadline => 'Order Deadline';

  @override
  String get createPurchaseOrderExpectedArrival => 'Expected Arrival';

  @override
  String get createPurchaseOrderTaxRate => 'Tax Rate (%)';

  @override
  String get inventoryNotesLabel => 'Notes';

  @override
  String get inventoryLinesLabel => 'Lines';

  @override
  String get inventoryAddLine => 'Add Line';

  @override
  String get inventoryProductLabel => 'Product';

  @override
  String get createPurchaseOrderUnitCost => 'Unit Cost';

  @override
  String get createRecipeEnterName => 'Enter a recipe name';

  @override
  String get createRecipeSelectOutputProduct => 'Select an output product';

  @override
  String get createRecipeEnterValidQuantity => 'Enter a valid output quantity';

  @override
  String get createRecipeAddAtLeastOneComponent => 'Add at least one component';

  @override
  String get createRecipeUpdated => 'Recipe updated';

  @override
  String get createRecipeCreated => 'Recipe created';

  @override
  String get createRecipeEditTitle => 'Edit Recipe';

  @override
  String get createRecipeNewTitle => 'New Recipe';

  @override
  String get createRecipeNameLabel => 'Recipe Name *';

  @override
  String get createRecipeOutputProductLabel => 'Output Product';

  @override
  String createRecipeProductNumber(Object id) {
    return 'Product #$id';
  }

  @override
  String get createRecipeOutputProductRequiredLabel => 'Output Product *';

  @override
  String get createRecipeOutputQtyLabel => 'Output Quantity *';

  @override
  String get createRecipeComponentsLabel => 'Components';

  @override
  String get createRecipeAddComponent => 'Add Component';

  @override
  String get createRecipeComponentLabel => 'Component';

  @override
  String get createSupplierUpdated => 'Supplier updated';

  @override
  String get createSupplierCreated => 'Supplier created';

  @override
  String get createSupplierEditTitle => 'Edit Supplier';

  @override
  String get createSupplierNewTitle => 'New Supplier';

  @override
  String get createSupplierNameLabel => 'Supplier Name *';

  @override
  String get createSupplierContactPerson => 'Contact Person';

  @override
  String get createSupplierPaymentTerms => 'Payment Terms';

  @override
  String get createSupplierPaymentTermsHint => 'Net 30, COD...';

  @override
  String get createSupplierLeadTime => 'Lead Time (days)';

  @override
  String get createSupplierTaxId => 'Tax ID';

  @override
  String get createSupplierDefaultCurrency => 'Default Currency';

  @override
  String get createSupplierActiveSubtitle =>
      'Available when creating purchase orders';

  @override
  String get createSupplierSaving => 'Saving...';

  @override
  String get createSupplierSaveChanges => 'Save Changes';

  @override
  String get createSupplierCreateButton => 'Create Supplier';

  @override
  String get createTransferOrderSelectBothStores => 'Select both stores';

  @override
  String get createTransferOrderStoresMustDiffer =>
      'From and To store must be different';

  @override
  String get createTransferOrderCreated => 'Transfer created';

  @override
  String get createTransferOrderTitle => 'New Transfer';

  @override
  String get createTransferOrderFromStore => 'From Store *';

  @override
  String get createTransferOrderToStore => 'To Store *';

  @override
  String get createTransferOrderDestinationsLoading => 'Loading stores...';

  @override
  String get createTransferOrderDestinationsEmpty =>
      'No destination stores available';

  @override
  String get createTransferOrderDestinationsForbidden =>
      'You don\'t have permission to choose a destination store';

  @override
  String get createTransferOrderDestinationsError =>
      'Couldn\'t load the stores. Check the connection and try again.';

  @override
  String inventoryCountsFailedToStart(Object error) {
    return 'Failed to start count: $error';
  }

  @override
  String get inventoryCountsEnterValidQuantity => 'Enter a valid quantity';

  @override
  String get inventoryCountsExpectedPrefix => 'Expected';

  @override
  String get inventoryCountsCountedQtyLabel => 'Counted quantity *';

  @override
  String get inventoryCountsPostDialogTitle => 'Post count';

  @override
  String get inventoryCountsPostDialogMessage =>
      'This applies every counted variance to stock on hand and cannot be undone. Continue?';

  @override
  String get inventoryCountsPostAction => 'Post';

  @override
  String get inventoryCountsPostedSuccess => 'Count posted successfully';

  @override
  String inventoryCountsFailedToPost(Object error) {
    return 'Failed to post count: $error';
  }

  @override
  String get inventoryCountsTitle => 'Inventory Counts';

  @override
  String inventoryCountsForDate(Object date) {
    return 'Count for $date';
  }

  @override
  String get inventoryCountsStartCount => 'Start Count';

  @override
  String get inventoryCountsPostCountButton => 'Post Count';

  @override
  String get inventoryCountsEmptyTitle => 'No count started for today';

  @override
  String get inventoryCountsEmptySubtitle =>
      'Tap Start Count to snapshot expected quantities';

  @override
  String inventoryCountsProductsCount(Object count) {
    return '$count products';
  }

  @override
  String get inventoryCountsEnterCountTooltip => 'Enter count';

  @override
  String get inventoryHistoryTitle => 'Inventory History';

  @override
  String get inventoryHistoryFilterByProduct => 'Filter by product';

  @override
  String get inventoryHistoryAllProducts => 'All products';

  @override
  String get inventoryHistoryMovementsLabel => 'Movements';

  @override
  String inventoryHistoryShowingCount(Object shown, Object total) {
    return 'Showing $shown of $total';
  }

  @override
  String get inventoryHistoryNoMovements => 'No movements found';

  @override
  String inventoryHistoryPaginationRange(
    Object first,
    Object last,
    Object total,
  ) {
    return '$first–$last of $total';
  }

  @override
  String get inventoryHistoryFirstPage => 'First page';

  @override
  String get inventoryHistoryPrevPage => 'Previous page';

  @override
  String inventoryHistoryPageOf(Object page, Object total) {
    return 'Page $page of $total';
  }

  @override
  String get inventoryHistoryNextPage => 'Next page';

  @override
  String get inventoryHistoryLastPage => 'Last page';

  @override
  String inventoryActionFailed(Object error) {
    return 'Failed: $error';
  }

  @override
  String get inventoryCancelOrderButton => 'CANCEL ORDER';

  @override
  String get inventoryFirstPageTooltip => 'First page';

  @override
  String get inventoryHubLowStockLabel => 'Low Stock';

  @override
  String get inventoryHubOutOfStockLabel => 'Out';

  @override
  String get inventoryHubTitle => 'Stock Lookup';

  @override
  String get inventoryHubTotalLabel => 'Total';

  @override
  String get inventoryKeepButton => 'KEEP';

  @override
  String get inventoryLastPageTooltip => 'Last page';

  @override
  String inventoryLineCount(Object count) {
    return '$count line(s)';
  }

  @override
  String get inventoryNextPageTooltip => 'Next page';

  @override
  String get inventoryNoProductsFound => 'No products found';

  @override
  String inventoryOrderCount(Object count) {
    return '$count order(s)';
  }

  @override
  String inventoryPaginationPage(Object page, Object total) {
    return 'Page $page of $total';
  }

  @override
  String inventoryPaginationRange(Object start, Object end, Object total) {
    return '$start–$end of $total';
  }

  @override
  String get inventoryPreviousPageTooltip => 'Previous page';

  @override
  String inventoryShowingCount(Object shown, Object total) {
    return 'Showing $shown of $total';
  }

  @override
  String inventoryValuationAsOf(Object date) {
    return 'As of $date';
  }

  @override
  String get inventoryValuationColProduct => 'Product';

  @override
  String get inventoryValuationColStock => 'Stock';

  @override
  String get inventoryValuationColValue => 'Value';

  @override
  String get inventoryValuationProductsLabel => 'Products';

  @override
  String get inventoryValuationStockByProduct => 'Stock Value by Product';

  @override
  String get inventoryValuationTitle => 'Inventory Valuation';

  @override
  String get inventoryValuationTotalValue => 'Total Inventory Value';

  @override
  String get productionsActionComplete => 'Complete';

  @override
  String get productionsActionStart => 'Start';

  @override
  String get productionsAllComponentsAvailable => 'All components available';

  @override
  String productionsCancelOrderConfirm(Object name) {
    return 'Cancel $name?';
  }

  @override
  String get productionsCancelOrderTitle => 'Cancel production order';

  @override
  String get productionsCheckAvailabilityButton =>
      'Check Component Availability';

  @override
  String productionsCheckAvailabilityFailed(Object error) {
    return 'Failed to check availability: $error';
  }

  @override
  String get productionsCompleteButton => 'COMPLETE';

  @override
  String get productionsCompleteOrderTitle => 'Complete Production Order';

  @override
  String productionsComponentCount(Object count) {
    return '$count component(s)';
  }

  @override
  String productionsComponentNeedHave(Object required, Object onHand) {
    return 'need $required, have $onHand';
  }

  @override
  String get productionsCreateButton => 'CREATE';

  @override
  String get productionsDeactivateButton => 'DEACTIVATE';

  @override
  String productionsDeactivateRecipeConfirm(Object name) {
    return 'Deactivate \"$name\"? It will no longer be usable for new production orders.';
  }

  @override
  String get productionsDeactivateRecipeTitle => 'Deactivate recipe';

  @override
  String get productionsDeactivateTooltip => 'Deactivate';

  @override
  String get productionsInsufficientStock => 'Insufficient stock';

  @override
  String get productionsInvalidProducedQtyError =>
      'Enter a valid produced quantity';

  @override
  String get productionsMakesLabel => 'Makes';

  @override
  String get productionsNewOrderButton => 'NEW ORDER';

  @override
  String get productionsNewOrderTitle => 'New Production Order';

  @override
  String get productionsNewRecipeButton => 'NEW RECIPE';

  @override
  String get productionsNoOrdersFound => 'No production orders found';

  @override
  String get productionsNoRecipesFound => 'No recipes found';

  @override
  String get productionsNotesLabel => 'Notes';

  @override
  String productionsOrderFallback(Object id) {
    return 'Order #$id';
  }

  @override
  String get productionsOrdersTab => 'Orders';

  @override
  String get productionsPickRecipeQtyError =>
      'Pick a recipe and enter a valid quantity';

  @override
  String get productionsPlannedLabel => 'Planned';

  @override
  String get productionsPlannedQuantityLabel => 'Planned Quantity *';

  @override
  String get productionsProducedLabel => 'Produced';

  @override
  String get productionsProducedQuantityLabel => 'Produced Quantity *';

  @override
  String productionsProductFallback(Object id) {
    return 'Product #$id';
  }

  @override
  String productionsRecipeCount(Object count) {
    return '$count recipe(s)';
  }

  @override
  String productionsRecipeFallback(Object id) {
    return 'Recipe #$id';
  }

  @override
  String get productionsRecipeLabel => 'Recipe *';

  @override
  String get productionsRecipesTab => 'Recipes';

  @override
  String get productionsTitle => 'Productions';

  @override
  String get productionsWasteQuantityLabel => 'Waste Quantity';

  @override
  String get purchaseOrdersActionApprove => 'Approve';

  @override
  String get purchaseOrdersActionReceive => 'Receive Goods';

  @override
  String receiveGoodsTitle(String po) {
    return 'Receive Goods — $po';
  }

  @override
  String get receiveGoodsColItem => 'Item';

  @override
  String get receiveGoodsColOrdered => 'Ordered';

  @override
  String get receiveGoodsColReceived => 'Received';

  @override
  String get receiveGoodsColRemaining => 'Remaining';

  @override
  String get receiveGoodsColReceiveNow => 'Receive now';

  @override
  String get receiveGoodsNotesLabel => 'Notes (optional)';

  @override
  String get receiveGoodsFillRemaining => 'Fill all remaining';

  @override
  String get receiveGoodsConfirm => 'Receive';

  @override
  String get receiveGoodsNothingToReceive =>
      'Enter a quantity for at least one item.';

  @override
  String get receiveGoodsTooMany =>
      'You cannot receive more than is still open on an item.';

  @override
  String receiveGoodsDone(String ref) {
    return 'Goods received ($ref)';
  }

  @override
  String purchaseOrdersActionDoneSnackbar(Object action) {
    return '$action done';
  }

  @override
  String get purchaseOrdersActionSendToSupplier => 'Send to Supplier';

  @override
  String purchaseOrdersCancelConfirm(Object name) {
    return 'Cancel $name?';
  }

  @override
  String get purchaseOrdersCancelTitle => 'Cancel purchase order';

  @override
  String get purchaseOrdersEmptySubtitle => 'Order stock from your suppliers.';

  @override
  String get purchaseOrdersNewButton => 'NEW PURCHASE ORDER';

  @override
  String get purchaseOrdersNoOrdersFound => 'No purchase orders found';

  @override
  String purchaseOrdersPoFallback(Object id) {
    return 'PO #$id';
  }

  @override
  String purchaseOrdersSupplierFallback(Object id) {
    return 'Supplier #$id';
  }

  @override
  String get purchaseOrdersTitle => 'Purchase Orders';

  @override
  String get stockAdjustmentReasonDamaged => 'Damaged';

  @override
  String get stockAdjustmentReasonFound => 'Found';

  @override
  String get stockAdjustmentReasonLost => 'Lost';

  @override
  String get stockAdjustmentReasonManualCount => 'Manual Count';

  @override
  String get stockAdjustmentReasonOther => 'Other';

  @override
  String get stockAdjustmentReasonReceived => 'Received';

  @override
  String get stockAdjustmentReasonReturned => 'Returned';

  @override
  String get stockAdjustmentsEmptySubtitle =>
      'Record manual stock corrections — damaged, lost, found, or recounted items.';

  @override
  String get stockAdjustmentsMovementsHeader => 'Movements';

  @override
  String get stockAdjustmentsNewButton => 'NEW ADJUSTMENT';

  @override
  String get stockAdjustmentsNewTitle => 'New Stock Adjustment';

  @override
  String get stockAdjustmentsNoMatchingMovements =>
      'No matching movements found';

  @override
  String get stockAdjustmentsNoMovements => 'No movements found';

  @override
  String get stockAdjustmentsPickProductError =>
      'Pick a product and enter a non-zero quantity';

  @override
  String get stockAdjustmentsProductLabel => 'Product *';

  @override
  String get stockAdjustmentsQuantityChangeLabel => 'Quantity change *';

  @override
  String get stockAdjustmentsQuantityHint => 'e.g. 10 or -5';

  @override
  String get stockAdjustmentsReasonLabel => 'Reason';

  @override
  String get stockAdjustmentsSearchHint => 'Search by product or reason...';

  @override
  String get stockAdjustmentsTitle => 'Stock Adjustments';

  @override
  String get suppliersAddButton => 'ADD SUPPLIER';

  @override
  String suppliersDeleteConfirm(Object count) {
    return 'Are you sure you want to delete $count selected supplier(s)?';
  }

  @override
  String suppliersDeleteFailed(Object error) {
    return 'Failed to delete suppliers: $error';
  }

  @override
  String get suppliersDeleteSelectedTooltip => 'Delete selected suppliers';

  @override
  String suppliersDeleteSuccess(Object count) {
    return '$count supplier(s) deleted successfully.';
  }

  @override
  String get suppliersDeleteTitle => 'Delete suppliers';

  @override
  String get suppliersEmptySubtitle => 'Keep track of who you buy stock from.';

  @override
  String get suppliersNoContactSet => 'No contact set';

  @override
  String get suppliersNoMatchingSuppliersFound => 'No matching suppliers found';

  @override
  String get suppliersNoSuppliersFound => 'No suppliers found';

  @override
  String suppliersOwedAmount(Object amount) {
    return 'Owed $amount';
  }

  @override
  String get suppliersSearchHint => 'Search suppliers...';

  @override
  String suppliersSelectedCount(Object count) {
    return '$count selected';
  }

  @override
  String get suppliersTitle => 'Suppliers';

  @override
  String transferOrdersCancelConfirm(Object name) {
    return 'Cancel transfer $name?';
  }

  @override
  String get transferOrdersCancelTitle => 'Cancel transfer';

  @override
  String get transferOrdersCancelTransferButton => 'CANCEL TRANSFER';

  @override
  String get transferOrdersCompletedSnackbar => 'Transfer completed';

  @override
  String transferOrdersCount(Object count) {
    return '$count transfer(s)';
  }

  @override
  String get transferOrdersEmptySubtitle =>
      'Move stock between store locations.';

  @override
  String transferOrdersFailedToCancel(Object error) {
    return 'Failed to cancel: $error';
  }

  @override
  String transferOrdersFailedToComplete(Object error) {
    return 'Failed to complete: $error';
  }

  @override
  String get transferOrdersMarkComplete => 'Mark Complete';

  @override
  String get transferOrdersNewButton => 'NEW TRANSFER';

  @override
  String get transferOrdersNoTransfersFound => 'No transfers found';

  @override
  String get transferOrdersTitle => 'Transfer Orders';

  @override
  String transferOrdersTransferFallback(Object id) {
    return 'Transfer #$id';
  }

  @override
  String get paymentScreenMethodAba => 'ABA Pay';

  @override
  String get paymentScreenMethodBankTransfer => 'Bank Transfer';

  @override
  String get paymentScreenMethodWing => 'Wing';

  @override
  String get paymentScreenMethodAcleda => 'ACLEDA';

  @override
  String get paymentScreenMethodCheck => 'Check';

  @override
  String get paymentScreenMethodOther => 'Other';

  @override
  String paymentScreenSplitAmountTitle(Object number) {
    return 'Split $number Amount';
  }

  @override
  String get paymentScreenSplitPayment => 'Split Payment';

  @override
  String get paymentScreenPaymentComplete => 'Payment Complete';

  @override
  String get paymentScreenPaymentFailed => 'Payment Failed';

  @override
  String paymentScreenCartCount(Object count) {
    return 'Cart ($count)';
  }

  @override
  String paymentScreenBaseModifierLine(Object base, Object modifier) {
    return 'Base: $base + Modifier: $modifier';
  }

  @override
  String get paymentScreenTotalDue => 'Total Due';

  @override
  String get paymentScreenCashReceived => 'Cash Received';

  @override
  String get paymentScreenExact => 'Exact';

  @override
  String get paymentScreenShort => 'Short';

  @override
  String get paymentScreenChargeCash => 'Charge Cash';

  @override
  String get paymentScreenPayFullAmount => 'Pay Full Amount';

  @override
  String get paymentScreenPayLater => 'Pay Later / Credit';

  @override
  String get paymentScreenCreditRequiresCustomer =>
      'Select a customer first to sell on credit';

  @override
  String get paymentScreenCreditDialogTitle => 'Credit Sale';

  @override
  String get paymentScreenCreditDueDateLabel => 'Due Date';

  @override
  String get paymentScreenCreditExpiresLabel => 'Expiration Date (optional)';

  @override
  String get paymentScreenCreditNotesLabel => 'Notes (optional)';

  @override
  String get paymentScreenCreditConfirm => 'Create Credit Sale';

  @override
  String get paymentScreenCreditDueDateInvalid =>
      'Due date cannot be before today';

  @override
  String get paymentScreenCreditExpiresInvalid =>
      'Expiration date cannot be before the due date';

  @override
  String get paymentScreenCreditSaleCreated => 'Credit Sale Created';

  @override
  String get paymentScreenCreditStatusLabel => 'Status';

  @override
  String get paymentScreenCreditDueLabel => 'Due';

  @override
  String paymentScreenCreditSaleFailed(Object error) {
    return 'Credit sale failed: $error';
  }

  @override
  String get creditRepaymentDialogTitle => 'Record Payment';

  @override
  String get creditPaymentReceiptTitle => 'CREDIT PAYMENT';

  @override
  String get creditPaymentReceiptCreditSaleLabel => 'Credit Sale';

  @override
  String get creditPaymentReceiptPreviousBalanceLabel => 'Previous Balance';

  @override
  String get creditPaymentReceiptPaymentLabel => 'Payment';

  @override
  String get creditRepaymentRemainingLabel => 'Remaining Balance';

  @override
  String get creditRepaymentAmountLabel => 'Payment Amount';

  @override
  String get creditRepaymentPayFullButton => 'Pay Full Balance';

  @override
  String get creditRepaymentMethodLabel => 'Payment Method';

  @override
  String get creditRepaymentNotesLabel => 'Notes (optional)';

  @override
  String creditRepaymentConfirmButton(Object amount) {
    return 'Pay $amount';
  }

  @override
  String get creditRepaymentAmountInvalid => 'Enter a valid amount';

  @override
  String get creditRepaymentExceedsBalance =>
      'Amount exceeds remaining balance';

  @override
  String get creditRepaymentSuccess => 'Payment recorded';

  @override
  String creditRepaymentFailed(Object error) {
    return 'Payment failed: $error';
  }

  @override
  String get customerManagementCreditSalesTitle => 'Credit Sales';

  @override
  String get customerManagementTotalCreditLabel => 'Total Credit';

  @override
  String get customerManagementTotalPaidLabel => 'Total Paid';

  @override
  String get customerManagementOutstandingLabel => 'Outstanding';

  @override
  String get customerManagementRecordPaymentButton => 'Record Payment';

  @override
  String get customerManagementPaymentHistoryTitle => 'Payment History';

  @override
  String get customerManagementNoCreditSales => 'No credit sales';

  @override
  String get customerManagementNoPaymentHistory => 'No payments recorded yet';

  @override
  String get receiptsScreenRecordPaymentAction => 'Record Payment';

  @override
  String get creditStatusOpen => 'Open';

  @override
  String get creditStatusPartiallyPaid => 'Partially Paid';

  @override
  String get creditStatusPaid => 'Paid';

  @override
  String get creditStatusOverdue => 'Overdue';

  @override
  String get creditStatusExpired => 'Expired';

  @override
  String get creditStatusCancelled => 'Cancelled';

  @override
  String paymentScreenTotalLabel(Object amount) {
    return 'Total: $amount';
  }

  @override
  String paymentScreenRemainingLabel(Object amount) {
    return 'Remaining: $amount';
  }

  @override
  String get paymentScreenAllPaid => 'All paid';

  @override
  String get paymentScreenRemaining => 'Remaining';

  @override
  String paymentScreenOfAmount(Object amount) {
    return 'of $amount';
  }

  @override
  String get paymentScreenCharge => 'Charge';

  @override
  String get paymentScreenSubmitting => 'Submitting…';

  @override
  String paymentScreenInvoiceNumber(Object number) {
    return 'Invoice #$number';
  }

  @override
  String paymentScreenWaitingNumber(Object number) {
    return 'Waiting Number  #$number';
  }

  @override
  String get paymentScreenReceiptHeader => 'KAKNNEA POS';

  @override
  String get paymentScreenPayments => 'Payments';

  @override
  String get paymentScreenPrintReceipt => 'Print Receipt';

  @override
  String get paymentScreenEmailReceipt => 'Email Receipt';

  @override
  String get paymentScreenNewSale => 'New Sale';

  @override
  String get paymentScreenPrinting => 'Printing…';

  @override
  String get paymentScreenAutoPrintFailed =>
      'Auto-print failed. Check the printer, then tap Print Receipt to try again.';

  @override
  String get paymentScreenTryAgain => 'Try Again';

  @override
  String paymentScreenTotalChanged(String total) {
    return 'The total changed to $total — please review it and charge again.';
  }

  @override
  String paymentScreenWaitingTicketSaveFailed(Object error) {
    return 'Payment succeeded, but waiting ticket was not saved: $error';
  }

  @override
  String paymentScreenHeldTicketReleaseFailed(Object ticketId) {
    return 'Payment succeeded, but held ticket #$ticketId could not be closed automatically — please delete it manually from Held Tickets.';
  }

  @override
  String paymentScreenSaleFailed(Object error) {
    return 'Sale failed: $error';
  }

  @override
  String get itemManagementDeleteItemsTitle => 'Delete items';

  @override
  String itemManagementDeleteItemsMessage(Object count) {
    return 'Are you sure you want to delete $count selected item(s)?';
  }

  @override
  String itemManagementItemsDeletedSuccess(Object count) {
    return '$count item(s) deleted successfully.';
  }

  @override
  String itemManagementFailedToDeleteItems(Object error) {
    return 'Failed to delete items: $error';
  }

  @override
  String get itemManagementAddItem => 'Add Item';

  @override
  String get itemManagementDeleteSelectedItemsTooltip =>
      'Delete selected items';

  @override
  String itemManagementSelectedCount(Object count) {
    return '$count selected';
  }

  @override
  String get itemManagementSearchHint => 'Search items by name or SKU...';

  @override
  String get itemManagementSortByLabel => 'Sort by';

  @override
  String get itemManagementSortPrice => 'Price';

  @override
  String get itemManagementSortStock => 'Stock';

  @override
  String get itemManagementSortName => 'Name';

  @override
  String get itemManagementStatusFilterAll => 'All statuses';

  @override
  String get itemManagementCategoryFilterAll => 'All categories';

  @override
  String itemManagementShowingCount(Object shown, Object total) {
    return 'Showing $shown of $total';
  }

  @override
  String get itemManagementNoItemsFound => 'No items found';

  @override
  String get itemManagementNoCategorySet => 'No category set';

  @override
  String get itemManagementFirstPage => 'First page';

  @override
  String get itemManagementPreviousPage => 'Previous page';

  @override
  String itemManagementPageOfPages(Object current, Object total) {
    return 'Page $current of $total';
  }

  @override
  String get itemManagementNextPage => 'Next page';

  @override
  String get itemManagementLastPage => 'Last page';

  @override
  String itemManagementRangeOfTotal(Object first, Object last, Object total) {
    return '$first–$last of $total';
  }

  @override
  String get itemManagementEmptyStateDescription =>
      'Create and manage the items sold at the POS.';

  @override
  String get itemManagementProductImageTitle => 'Product Image';

  @override
  String get itemManagementImageUrlLabel => 'Image URL';

  @override
  String get itemManagementUseUrl => 'Use URL';

  @override
  String get itemManagementOrUploadFromDevice => 'Or upload from device';

  @override
  String get itemManagementUploadImage => 'Upload Image';

  @override
  String get itemManagementImageUploadFailed => 'Image upload failed';

  @override
  String get itemManagementGenerateFailed => 'Couldn\'t generate a value';

  @override
  String get itemManagementGenerateSkuTooltip => 'Generate SKU';

  @override
  String get itemManagementGenerateBarcodeTooltip => 'Generate barcode';

  @override
  String get itemManagementSkuRequired => 'SKU is required';

  @override
  String get itemManagementBarcodeRequired => 'Barcode is required';

  @override
  String get itemManagementKhmerNameRequired => 'Khmer name is required';

  @override
  String get itemManagementPleaseSelectCategory => 'Please select a category';

  @override
  String itemManagementItemUpdated(Object name) {
    return '\"$name\" updated';
  }

  @override
  String itemManagementItemCreated(Object name) {
    return '\"$name\" created';
  }

  @override
  String itemManagementFailedToSave(Object error) {
    return 'Failed to save: $error';
  }

  @override
  String itemManagementModifiersNotUpdated(Object error) {
    return 'Item saved, but modifiers were not updated: $error';
  }

  @override
  String get itemManagementEditItemTitle => 'Edit Item';

  @override
  String get itemManagementNewItemTitle => 'New Item';

  @override
  String get itemManagementSectionBasicInfo => 'Basic Info';

  @override
  String get itemManagementSelectCategoryHint => 'Select a category';

  @override
  String get itemManagementSectionDescriptionOptional =>
      'Description (optional)';

  @override
  String get itemManagementDescriptionHint =>
      'Additional details visible in POS ticket';

  @override
  String get itemManagementSectionPricing => 'Pricing';

  @override
  String get itemManagementSellPriceLabel => 'Sell Price *';

  @override
  String get itemManagementInvalidNumber => 'Invalid number';

  @override
  String get itemManagementSectionInventory => 'Inventory';

  @override
  String get itemManagementTrackInventoryTitle => 'Track inventory';

  @override
  String get itemManagementManageStockQuantitySubtitle =>
      'Manage stock quantity';

  @override
  String get itemManagementPurchasableTitle => 'Allow purchasing from supplier';

  @override
  String get itemManagementPurchasableSubtitle =>
      'Can be added to a Purchase Order';

  @override
  String get itemManagementInitialStockLabel => 'Initial Stock';

  @override
  String get itemManagementLowStockAlertLabel => 'Low Stock Alert';

  @override
  String get itemManagementSectionStatus => 'Status';

  @override
  String get itemManagementProductAvailableSubtitle =>
      'Product is available for sale';

  @override
  String get itemManagementSellableTitle => 'Sellable';

  @override
  String get itemManagementCanBeSoldInPosSubtitle => 'Can be sold in POS';

  @override
  String get itemManagementSectionModifiers => 'Modifiers';

  @override
  String get itemManagementNoModifiersYet =>
      'No modifiers yet. Create one from Modifiers management first.';

  @override
  String get itemManagementNoOptions => 'No options';

  @override
  String get itemManagementSectionImage => 'Image';

  @override
  String get itemManagementSavingEllipsis => 'Saving...';

  @override
  String get itemManagementUpdateItem => 'Update Item';

  @override
  String get itemManagementCreateItem => 'Create Item';

  @override
  String get employeeManagementTitle => 'Employee List';

  @override
  String get employeeManagementDeleteDialogTitle => 'Delete employees';

  @override
  String employeeManagementDeleteDialogMessage(Object count) {
    return 'Are you sure you want to delete $count selected employee(s)?';
  }

  @override
  String employeeManagementDeleteSuccess(Object count) {
    return '$count employee(s) deleted successfully.';
  }

  @override
  String employeeManagementDeleteFailed(Object error) {
    return 'Failed to delete employees: $error';
  }

  @override
  String get employeeManagementAddEmployee => 'ADD EMPLOYEE';

  @override
  String get employeeManagementDeleteSelectedTooltip =>
      'Delete selected employees';

  @override
  String employeeManagementSelectedCount(Object count) {
    return '$count selected';
  }

  @override
  String get employeeManagementSearchHint => 'Search employees...';

  @override
  String get employeeManagementStatusFilterAll => 'All statuses';

  @override
  String get employeeManagementSortByLabel => 'Sort by';

  @override
  String get employeeManagementSortSalary => 'Salary';

  @override
  String get employeeManagementEmployeesHeader => 'Employees';

  @override
  String employeeManagementShowingCount(Object shown, Object total) {
    return 'Showing $shown of $total';
  }

  @override
  String get employeeManagementNoEmployeesFound => 'No employees found';

  @override
  String get employeeManagementNoPositionSet => 'No position set';

  @override
  String employeeManagementRangeOfTotal(
    Object first,
    Object last,
    Object total,
  ) {
    return '$first–$last of $total';
  }

  @override
  String get employeeManagementFirstPage => 'First page';

  @override
  String get employeeManagementPreviousPage => 'Previous page';

  @override
  String employeeManagementPageOf(Object current, Object total) {
    return 'Page $current of $total';
  }

  @override
  String get employeeManagementNextPage => 'Next page';

  @override
  String get employeeManagementLastPage => 'Last page';

  @override
  String get employeeManagementEmptyTitle => 'Employee';

  @override
  String get employeeManagementEmptyDescription =>
      'Create sets of options that can be applied to employees.';

  @override
  String get modifierManagementTitle => 'Modifiers';

  @override
  String get modifierManagementDeleteDialogTitle => 'Delete modifiers';

  @override
  String modifierManagementDeleteDialogMessage(Object count) {
    return 'Are you sure you want to delete $count selected modifier(s)?';
  }

  @override
  String modifierManagementDeleteSuccess(Object count) {
    return '$count modifier(s) deleted successfully.';
  }

  @override
  String get modifierManagementDeleteFailedDefault =>
      'Failed to delete modifiers.';

  @override
  String get modifierManagementEmptyTitle => 'Item modifiers';

  @override
  String get modifierManagementEmptyDescription =>
      'Create sets of options that can be applied to items.';

  @override
  String get modifierManagementAddModifier => 'ADD MODIFIER';

  @override
  String get modifierManagementDeleteSelectedTooltip =>
      'Delete selected modifiers';

  @override
  String modifierManagementSelectedCount(Object count) {
    return '$count selected';
  }

  @override
  String get modifierManagementSearchHint => 'Search modifiers...';

  @override
  String get modifierManagementFilterRequiredAll => 'Required: All';

  @override
  String get modifierManagementFilterMultiAll => 'Multiple: All';

  @override
  String get modifierManagementFilterMulti => 'Allow multiple';

  @override
  String get modifierManagementFilterSingle => 'Single choice';

  @override
  String get modifierManagementSectionHeader => 'Modifier';

  @override
  String modifierManagementShowingCount(Object shown, Object total) {
    return 'Showing $shown of $total';
  }

  @override
  String get modifierManagementNoModifiersFound => 'No modifiers found';

  @override
  String get modifierManagementNoOptions => 'No options';

  @override
  String get modifierManagementApplyToProductsTooltip => 'Apply to products';

  @override
  String modifierManagementProductsUpdated(Object name) {
    return 'Updated products for \"$name\".';
  }

  @override
  String modifierManagementRangeOfTotal(
    Object first,
    Object last,
    Object total,
  ) {
    return '$first–$last of $total';
  }

  @override
  String get modifierManagementFirstPage => 'First page';

  @override
  String get modifierManagementPreviousPage => 'Previous page';

  @override
  String modifierManagementPageOf(Object current, Object total) {
    return 'Page $current of $total';
  }

  @override
  String get modifierManagementNextPage => 'Next page';

  @override
  String get modifierManagementLastPage => 'Last page';

  @override
  String modifierProductAssignmentSearchFailed(Object error) {
    return 'Search failed: $error';
  }

  @override
  String modifierProductAssignmentTitle(Object groupName) {
    return 'Apply \"$groupName\" to products';
  }

  @override
  String get modifierProductAssignmentDescription =>
      'Customers will be able to choose from this modifier whenever a checked product is added to the cart.';

  @override
  String modifierProductAssignmentSelectedCount(Object count) {
    return '$count product(s) selected';
  }

  @override
  String get modifierProductAssignmentNoProducts => 'No products found';

  @override
  String get openTicketPageEmptyTitle => 'No held tickets';

  @override
  String get openTicketPageEmptySubtitle =>
      'Tap \"Hold\" on the POS screen to save a sale here';

  @override
  String openTicketPageTicketNumber(Object number) {
    return 'Ticket #$number';
  }

  @override
  String openTicketPageItemCount(Object count) {
    return '$count items';
  }

  @override
  String get openTicketPageJustNow => 'Just now';

  @override
  String openTicketPageMinutesAgo(Object minutes) {
    return '${minutes}m ago';
  }

  @override
  String openTicketPageHoursAgo(Object hours) {
    return '${hours}h ago';
  }

  @override
  String openTicketPageDaysAgo(Object days) {
    return '${days}d ago';
  }

  @override
  String get openTicketPageRestore => 'Restore';

  @override
  String get openTicketPageCombineTables => 'Combine Tables';

  @override
  String get openTicketPageCombineTablesHint =>
      'Select 2 or more tables to pay together';

  @override
  String openTicketPagePayCombinedButton(Object count) {
    return 'Pay Combined ($count)';
  }

  @override
  String openTicketPageCreditCombinedButton(Object count) {
    return 'Credit Combined ($count)';
  }

  @override
  String get paginationFirstPage => 'First page';

  @override
  String get paginationLastPage => 'Last page';

  @override
  String get paginationNextPage => 'Next page';

  @override
  String paginationPageOf(Object current, Object total) {
    return 'Page $current of $total';
  }

  @override
  String get paginationPreviousPage => 'Previous page';

  @override
  String paginationRangeOfTotal(Object first, Object last, Object total) {
    return '$first–$last of $total';
  }

  @override
  String paginationShowingOfTotal(Object shown, Object total) {
    return 'Showing $shown of $total';
  }

  @override
  String get permissionScreenEmpty => 'No permissions found';

  @override
  String get permissionScreenListHeader => 'Permission List';

  @override
  String get permissionScreenNoMatch => 'No matching permissions found';

  @override
  String get permissionScreenSearchHint => 'Search permissions...';

  @override
  String get permissionScreenTitle => 'Permissions';

  @override
  String phoneScanScreenBarcodeSent(Object value) {
    return '$value sent to POS';
  }

  @override
  String get phoneScanScreenConnectButton => 'Connect to POS';

  @override
  String get phoneScanScreenConnectedReady =>
      'Connected — point the camera at a 1D barcode';

  @override
  String get phoneScanScreenConnectFailed =>
      'Could not connect. Check the server URL, Wi-Fi and code.';

  @override
  String get phoneScanScreenConnectHeadline =>
      'Connect this phone to the active POS';

  @override
  String get phoneScanScreenConnecting => 'Connecting...';

  @override
  String get phoneScanScreenConnectSubtitle =>
      'The phone and POS must use the same Wi-Fi and backend server.';

  @override
  String phoneScanScreenDetectedSending(Object value) {
    return '$value detected — sending to POS';
  }

  @override
  String get phoneScanScreenDisconnected => 'Disconnected';

  @override
  String get phoneScanScreenDisconnectTooltip => 'Disconnect';

  @override
  String get phoneScanScreenEnterCode =>
      'Enter the 8-character code shown on the POS';

  @override
  String get phoneScanScreenFlashlight => 'Flashlight';

  @override
  String phoneScanScreenLastBarcode(Object barcode) {
    return 'Last barcode: $barcode';
  }

  @override
  String get phoneScanScreenPosEndedSession =>
      'The POS ended this scanner session';

  @override
  String get phoneScanScreenReadyToScan => 'Ready to scan';

  @override
  String get phoneScanScreenRelayError => 'Scanner relay error';

  @override
  String get phoneScanScreenServerUrlLabel => 'POS server URL';

  @override
  String get phoneScanScreenSessionCodeHint => 'Example: 7KMX4P2R';

  @override
  String get phoneScanScreenSessionCodeLabel => 'POS session code';

  @override
  String get phoneScanScreenTitle => 'Phone 1D Scanner';

  @override
  String get posDrawerAddCustomer => 'Add Customer';

  @override
  String get posDrawerAddItem => 'Add Item';

  @override
  String get posDrawerAddTable => 'Add Table';

  @override
  String get posDrawerCustomerList => 'Customer List';

  @override
  String get posDrawerEmployees => 'Employees';

  @override
  String get posDrawerEmployeesList => 'Employees List';

  @override
  String get posDrawerHeldTickets => 'Held Tickets';

  @override
  String get posDrawerHeldTicketsColumnTicket => 'Ticket #';

  @override
  String get posDrawerInventoryCounts => 'Inventory Counts';

  @override
  String get posDrawerInventoryHistory => 'Inventory History';

  @override
  String get posDrawerInventoryManagement => 'Inventory Management';

  @override
  String get posDrawerInventoryValuation => 'Inventory Valuation';

  @override
  String get posDrawerDailyPurchases => 'Daily Purchases';

  @override
  String get dailyPurchasesShowAll => 'Show all';

  @override
  String get dailyPurchasesCountLabel => 'Purchases';

  @override
  String get dailyPurchasesAdd => 'Add Purchase';

  @override
  String get dailyPurchasesEdit => 'Edit Purchase';

  @override
  String get dailyPurchasesDate => 'Date';

  @override
  String get dailyPurchasesItemName => 'Item name';

  @override
  String get dailyPurchasesQuantity => 'Qty';

  @override
  String get dailyPurchasesUnit => 'Unit';

  @override
  String get dailyPurchasesUnitPrice => 'Price';

  @override
  String get dailyPurchasesTotalPrice => 'Total price';

  @override
  String get dailyPurchasesNote => 'Note (optional)';

  @override
  String get dailyPurchasesEmpty => 'No purchases for this period';

  @override
  String get dailyPurchasesTotalSpent => 'Total spent';

  @override
  String dailyPurchasesCount(int count) {
    return '$count purchases';
  }

  @override
  String get dailyPurchasesDeleteTitle => 'Delete this purchase?';

  @override
  String dailyPurchasesDeleteConfirm(String item) {
    return '$item will be removed from the list and the totals.';
  }

  @override
  String get dailyPurchasesSaved => 'Purchase saved';

  @override
  String get dailyPurchasesNameRequired => 'Enter the item name';

  @override
  String get dailyPurchasesQtyInvalid => 'Enter a quantity above 0';

  @override
  String get dailyPurchasesPriceInvalid => 'Enter a price (0 or more)';

  @override
  String get posDrawerInventorySummary => 'Inventory Summary';

  @override
  String get inventorySummaryPurchaseOrders => 'Purchase Orders';

  @override
  String get inventorySummaryOrderedValue => 'Ordered value';

  @override
  String get inventorySummaryGoodsReceived => 'Goods Received';

  @override
  String get inventorySummaryReceivedValue => 'Received value';

  @override
  String get inventorySummaryStockIn => 'Stock in';

  @override
  String get inventorySummaryStockOut => 'Stock out';

  @override
  String get inventorySummaryNetChange => 'Net change';

  @override
  String get inventorySummaryMovements => 'Movements';

  @override
  String get inventorySummaryByType => 'By movement type';

  @override
  String get inventorySummaryByDay => 'Purchases by day';

  @override
  String get inventorySummaryOrders => 'Orders';

  @override
  String get inventorySummaryReceipts => 'Receipts';

  @override
  String get reportsHubProfitCostSection => 'Profit & Costs';

  @override
  String get reportsProfitLossTitle => 'Profit & Loss';

  @override
  String get reportsProfitLossSubtitle =>
      'Income, costs and profit for a period';

  @override
  String get reportsPurchaseCostTitle => 'Purchase Cost';

  @override
  String get reportsPurchaseCostSubtitle =>
      'What purchasing cost, by supplier and by day';

  @override
  String get costBasisLabel => 'Supplier cost counted as';

  @override
  String get costBasisBilled => 'Billed';

  @override
  String get costBasisReceived => 'Received';

  @override
  String get costBasisHint =>
      'Billed = what suppliers invoiced. Received = goods that arrived. Only one is counted.';

  @override
  String get profitIncome => 'Income';

  @override
  String get profitSales => 'Sales';

  @override
  String get profitOtherIncome => 'Other income';

  @override
  String get profitSupplierCost => 'Supplier cost';

  @override
  String get profitIncludeDailyPurchases => 'Include Daily Purchases';

  @override
  String get profitDailyPurchasesOn => 'ON';

  @override
  String get profitDailyPurchasesOff => 'OFF';

  @override
  String get profitDailyPurchasesIncluded => 'Daily Purchases: Included';

  @override
  String get profitDailyPurchasesExcluded => 'Daily Purchases: Excluded';

  @override
  String get profitDailyPurchasesHint =>
      'Turn OFF if a product\'s cost already covers the same ingredients you also enter as Daily Purchases; otherwise that cost is counted twice and net profit is understated.';

  @override
  String get profitDailyPurchases => 'Daily purchases';

  @override
  String get profitDirectCost => 'Direct cost';

  @override
  String get profitGrossProfit => 'Gross profit';

  @override
  String get profitExpenses => 'Operating expenses';

  @override
  String get profitNetProfit => 'Net profit';

  @override
  String get profitMargin => 'Margin';

  @override
  String get profitByDay => 'By day';

  @override
  String get profitNoData => 'Nothing recorded for this period';

  @override
  String get purchaseCostBilled => 'Billed';

  @override
  String get purchaseCostPaid => 'Paid';

  @override
  String get purchaseCostOutstanding => 'Outstanding';

  @override
  String get purchaseCostCounted => 'Counted as cost';

  @override
  String get purchaseCostBySupplier => 'By supplier';

  @override
  String get purchaseCostByDay => 'By day';

  @override
  String get purchaseCostTotal => 'Total purchase cost';

  @override
  String get purchaseCostSupplier => 'Supplier';

  @override
  String get purchaseCostSupplierTotal => 'Supplier total';

  @override
  String get inventorySummaryModeSupplier => 'Supplier';

  @override
  String get inventorySummaryModeSupplierDaily => 'Supplier + Daily purchases';

  @override
  String get inventorySummaryDailyPurchases => 'Daily Purchases';

  @override
  String get inventorySummaryDailyTotal => 'Total';

  @override
  String get inventorySummaryTotalPurchases => 'Total purchases';

  @override
  String inventorySummaryTotalPurchasesSub(String supplier, String daily) {
    return 'Received $supplier + Daily $daily';
  }

  @override
  String get inventorySummaryDaily => 'Daily';

  @override
  String get posDrawerItemList => 'Item List';

  @override
  String get posDrawerLogoutConfirm => 'Are you sure you want to logout?';

  @override
  String get posDrawerModifiers => 'Modifiers';

  @override
  String get posDrawerOnlineStatus => 'Online · Cashier';

  @override
  String get posDrawerPermission => 'Permission';

  @override
  String get posDrawerProductions => 'Productions';

  @override
  String get posDrawerPurchaseOrders => 'Purchase Orders';

  @override
  String get posDrawerRegister => 'Register';

  @override
  String get posDrawerRole => 'Role';

  @override
  String get posDrawerSalesByCashier => 'Sales by Cashier';

  @override
  String get posDrawerSalesByModifier => 'Sales by Modifier';

  @override
  String get posDrawerStockAdjustments => 'Stock Adjustments';

  @override
  String get posDrawerStockLookup => 'Stock Lookup';

  @override
  String get posDrawerStoreName => 'Kaknnea Store';

  @override
  String get posDrawerSuppliers => 'Suppliers';

  @override
  String get posDrawerTableList => 'Table List';

  @override
  String get posDrawerTransferOrders => 'Transfer Orders';

  @override
  String get posDrawerUnits => 'Units';

  @override
  String get posDrawerUserAccount => 'User Account';

  @override
  String get posSettingsScreenAlertEmailLabel => 'Alert email (optional)';

  @override
  String get posSettingsScreenAutoPrint => 'Auto-print after payment';

  @override
  String get posSettingsScreenCashRounding => 'Cash Rounding';

  @override
  String get posSettingsScreenColumns => 'Columns';

  @override
  String get posSettingsScreenDefaultLayout => 'Default layout';

  @override
  String get posSettingsScreenDiscount => 'Discount';

  @override
  String get posSettingsScreenEnableFavorites => 'Enable favorites';

  @override
  String get posSettingsScreenEnableKitchenDisplay => 'Enable kitchen display';

  @override
  String get posSettingsScreenKitchenDisplay => 'Kitchen Display';

  @override
  String get posSettingsScreenKitchenPrinterLabel => 'Kitchen printer name/IP';

  @override
  String get posSettingsScreenKitchenSubtitle =>
      'Send orders to kitchen printer';

  @override
  String get posSettingsScreenLowStockAlert => 'Low stock alert';

  @override
  String get posSettingsScreenLoyalty => 'Loyalty';

  @override
  String get posSettingsScreenLoyaltyEnabled => 'Enable loyalty points';

  @override
  String get posSettingsScreenLoyaltyEnabledSubtitle =>
      'Turns off earning and redemption everywhere in the POS without losing any existing balances or history';

  @override
  String get posSettingsScreenLoyaltyEarnRateLabel =>
      'Currency units per 1 point earned';

  @override
  String get posSettingsScreenLoyaltyMinRedeemLabel =>
      'Minimum points balance required to redeem any reward';

  @override
  String get posSettingsScreenLoyaltyCombinedRedeemLabel =>
      'Allow loyalty on combined-table payments';

  @override
  String get posSettingsScreenLoyaltyCombinedRedeemSubtitle =>
      'When off, paying several tables together never shows a customer/reward step and never earns points, even if a table already has a customer';

  @override
  String get posSettingsScreenPaperWidth => 'Paper width (mm)';

  @override
  String get posSettingsScreenPinFavoriteProducts => 'Pin favourite products';

  @override
  String get posSettingsScreenPinSubtitle => 'Cashier must enter PIN on launch';

  @override
  String posSettingsScreenQuickPresets(Object presets) {
    return 'Quick presets: $presets';
  }

  @override
  String get posSettingsScreenRequireDiscountReason =>
      'Require reason for discount';

  @override
  String get posSettingsScreenRequirePin => 'Require PIN to open POS';

  @override
  String get posSettingsScreenRoundingInterval => 'Rounding interval';

  @override
  String get posSettingsScreenRoundingMode => 'Rounding mode';

  @override
  String get posSettingsScreenSaleScreen => 'Sale Screen';

  @override
  String get posSettingsScreenSaveAll => 'Save All Settings';

  @override
  String get posSettingsScreenSaveAllTooltip => 'Save all settings';

  @override
  String get posSettingsScreenSaved => 'POS settings saved';

  @override
  String posSettingsScreenSaveFailed(Object error) {
    return 'Failed to save: $error';
  }

  @override
  String get posSettingsScreenSaving => 'Saving...';

  @override
  String get posSettingsScreenSecurity => 'Security';

  @override
  String get posSettingsScreenShowBarcodes => 'Show barcodes';

  @override
  String get posSettingsScreenShowCustomerInfo => 'Show customer info';

  @override
  String get posSettingsScreenShowNewOrderButton =>
      'Show \"New order\" button on table sessions';

  @override
  String get posSettingsScreenShowNewOrderButtonHint =>
      'The + button on an occupied table\'s Held Tickets card that starts another order for that table. Off by default; this device only.';

  @override
  String get posSettingsScreenStockAlerts => 'Stock Alerts';

  @override
  String get posSettingsScreenTableSessions => 'Table Sessions';

  @override
  String receiptsScreenBaseWithUnit(Object amount, Object unit) {
    return 'Base: $amount/$unit';
  }

  @override
  String get receiptsScreenConfirmRefundButton => 'Confirm Refund';

  @override
  String receiptsScreenDaysAgo(Object days) {
    return '${days}d ago';
  }

  @override
  String get receiptsScreenDeliveryLabel => 'Delivery';

  @override
  String get receiptsScreenDescriptionHeader => 'Description';

  @override
  String get receiptsScreenEachUnitFallback => 'ea';

  @override
  String get receiptsScreenEmailDialogBody =>
      'Enter the customer\'s email address:';

  @override
  String get receiptsScreenEmailDialogTitle => 'Email Receipt';

  @override
  String get receiptsScreenEmailHint => 'customer@example.com';

  @override
  String get receiptsScreenEmptySubtitle => 'Complete a sale to see it here';

  @override
  String get receiptsScreenEmptyTitle => 'No receipts yet';

  @override
  String receiptsScreenExchangeRateValue(Object rate) {
    return '1 USD = $rate KHR';
  }

  @override
  String receiptsScreenHoursAgo(Object hours) {
    return '${hours}h ago';
  }

  @override
  String get receiptsScreenItemFallback => 'Item';

  @override
  String get receiptsScreenJustNow => 'just now';

  @override
  String get receiptsScreenManagerEmailLabel => 'Manager email';

  @override
  String get receiptsScreenManagerPasswordLabel => 'Manager password';

  @override
  String receiptsScreenMinutesAgo(Object minutes) {
    return '${minutes}m ago';
  }

  @override
  String get receiptsScreenModeLabel => 'Mode';

  @override
  String receiptsScreenModifiersWithUnit(Object amount, Object unit) {
    return 'Modifiers: $amount/$unit';
  }

  @override
  String get receiptsScreenOtherLabel => 'Other';

  @override
  String get receiptsScreenPaymentFallback => 'Payment';

  @override
  String get receiptsScreenPoweredBy => 'Powered by KAKNNEA';

  @override
  String get receiptsScreenPrintNotConnected =>
      'Print receipt - connect a printer';

  @override
  String get receiptsScreenPrintReceipt => 'Print Receipt';

  @override
  String get receiptsScreenPrintAll => 'Print All';

  @override
  String get receiptsScreenPrintAllTooltip => 'Print all receipts';

  @override
  String get receiptsScreenPrintAllConfirmTitle => 'Print all receipts?';

  @override
  String receiptsScreenPrintAllConfirmBody(Object count) {
    return 'Print all $count receipts?';
  }

  @override
  String get receiptsScreenPreparingReceipts => 'Preparing receipts...';

  @override
  String get receiptsScreenPrintingReceipts => 'Printing receipts...';

  @override
  String receiptsScreenPrintAllProgress(Object done, Object total) {
    return '$done / $total';
  }

  @override
  String receiptsScreenLoadReceiptFailed(Object invoice) {
    return 'Unable to load receipt $invoice.';
  }

  @override
  String get receiptsScreenPrintReceiptFailed => 'Unable to print receipt.';

  @override
  String receiptsScreenPrintAllDone(Object printed, Object total) {
    return 'Printed $printed of $total receipts.';
  }

  @override
  String receiptsScreenPrintAllPartialFailure(Object count) {
    return '$count receipt(s) could not be printed.';
  }

  @override
  String get receiptsScreenSavePdf => 'Save PDF';

  @override
  String get receiptsScreenReasonOptionalLabel => 'Reason (optional)';

  @override
  String receiptsScreenReceiptCount(Object count) {
    return '$count receipt(s)';
  }

  @override
  String get receiptsScreenReceiptNoLabel => 'Receipt No.';

  @override
  String receiptsScreenReceiptSentTo(Object email) {
    return 'Receipt sent to $email';
  }

  @override
  String receiptsScreenRefundAlreadyRefundedLine(Object amount) {
    return 'Already refunded: $amount';
  }

  @override
  String get receiptsScreenRefundAmountOnlyNotice =>
      'Amount Refund: refunds money only. Inventory and cost of goods sold (COGS) are not returned.';

  @override
  String receiptsScreenRefundAmountLine(Object amount) {
    return 'Refund amount: $amount';
  }

  @override
  String receiptsScreenRefundConfirmPrefix(Object reference) {
    return 'Issue a refund for $reference?';
  }

  @override
  String get receiptsScreenRefund => 'Refund';

  @override
  String get receiptsScreenRestoreAction => 'Restore';

  @override
  String get receiptsScreenConfirmRestoreButton => 'Confirm Restore';

  @override
  String receiptsScreenRestoreConfirmPrefix(Object reference) {
    return 'Restore $reference back to an active ticket?';
  }

  @override
  String get receiptsScreenRestoreSubmitted => 'Ticket restored';

  @override
  String get receiptsScreenStatusVoid => 'Void';

  @override
  String get receiptsScreenStatusRefunded => 'Refunded';

  @override
  String get receiptsScreenStatusPartiallyRefunded => 'Partially Refunded';

  @override
  String get receiptsScreenStatusCredit => 'Credit';

  @override
  String get receiptsScreenStatusDraft => 'Draft';

  @override
  String get receiptsScreenStatusHold => 'On Hold';

  @override
  String receiptsScreenRefundReceiptFallback(Object id) {
    return 'receipt #$id';
  }

  @override
  String get receiptsScreenRefundSubmitted => 'Refund submitted';

  @override
  String receiptsScreenRefundTotalLine(Object amount) {
    return 'Total: $amount';
  }

  @override
  String receiptsScreenSaleFallback(Object id) {
    return 'Sale #$id';
  }

  @override
  String get receiptsScreenSearchHint => 'Search by invoice, customer...';

  @override
  String get receiptsScreenSelectHint => 'Tap a receipt to view details';

  @override
  String get receiptsScreenSendButton => 'Send';

  @override
  String get receiptsScreenSendByEmail => 'Send by Email';

  @override
  String get receiptsScreenShiftSegment => 'Shift';

  @override
  String receiptsScreenTelLabel(Object phone) {
    return 'Tel: $phone';
  }

  @override
  String get receiptsScreenThankYouFooter => 'Thank you ❤️';

  @override
  String get receiptsScreenTotalRielLabel => 'Total (Riel)';

  @override
  String get receiptsScreenWalkIn => 'Walk-in';

  @override
  String receiptsScreenBillNumber(String billNumber) {
    return 'Bill: $billNumber';
  }

  @override
  String get receiptsScreenViewModeTicket => 'Ticket';

  @override
  String get receiptsScreenViewModeBill => 'Bill';

  @override
  String get receiptsScreenViewModeCombinedBill => 'CBill';

  @override
  String receiptsScreenCombinedBillTableCount(Object count) {
    return '$count tables';
  }

  @override
  String receiptsScreenBillTicketCount(Object count) {
    return '$count tickets';
  }

  @override
  String receiptsScreenBillTableLabel(Object tableNumber) {
    return 'Table $tableNumber';
  }

  @override
  String get roleManagementScreenEmpty => 'No roles found';

  @override
  String get roleManagementScreenListHeader => 'Role List';

  @override
  String get roleManagementScreenNoMatch => 'No matching roles found';

  @override
  String roleManagementScreenPermissionsFor(Object role) {
    return 'Permissions for $role';
  }

  @override
  String roleManagementScreenPermissionsGranted(Object count) {
    return '$count permission(s) granted';
  }

  @override
  String roleManagementScreenSaveFailed(Object error) {
    return 'Failed to save: $error';
  }

  @override
  String get roleManagementScreenSearchHint => 'Search roles...';

  @override
  String get roleManagementScreenTitle => 'Roles';

  @override
  String shiftScreenBlockers(Object list) {
    return 'Blockers: $list';
  }

  @override
  String get shiftScreenCashEvents => 'Cash Events';

  @override
  String get shiftScreenCashIn => 'Cash In';

  @override
  String get shiftScreenCashOut => 'Cash Out';

  @override
  String shiftScreenCloseShiftFailed(Object error) {
    return 'Failed to close shift: $error';
  }

  @override
  String get shiftScreenCloseShift => 'Close Shift';

  @override
  String get shiftScreenClosingCashLabel => 'Closing cash';

  @override
  String shiftScreenExpectedCash(Object amount) {
    return 'Expected cash: $amount';
  }

  @override
  String get shiftScreenNoCashEvents => 'No cash events yet';

  @override
  String get shiftScreenNoOpenShiftSubtitle =>
      'Open a shift before taking sales.';

  @override
  String get shiftScreenNoOpenShiftTitle => 'No open shift';

  @override
  String shiftScreenOpened(Object time) {
    return 'Opened $time';
  }

  @override
  String shiftScreenOpeningCash(Object amount) {
    return 'Opening cash: $amount';
  }

  @override
  String get shiftScreenOpeningCashLabel => 'Opening cash';

  @override
  String get shiftScreenOpen => 'Open';

  @override
  String shiftScreenOpenShiftFailed(Object error) {
    return 'Failed to open shift: $error';
  }

  @override
  String get shiftScreenOpenShift => 'Open Shift';

  @override
  String shiftScreenPrecheckFailed(Object error) {
    return 'Failed to load close precheck: $error';
  }

  @override
  String get shiftScreenReasonLabel => 'Reason';

  @override
  String shiftScreenSaveCashEventFailed(Object error) {
    return 'Failed to save cash event: $error';
  }

  @override
  String shiftScreenShiftNumber(Object id) {
    return 'Shift #$id';
  }

  @override
  String get shiftScreenTitle => 'Shift Management';

  @override
  String shiftScreenVariance(Object amount) {
    return 'Variance: $amount';
  }

  @override
  String get posDrawerManageShift => 'Manage Shift';

  @override
  String get posDrawerShiftHistory => 'Shift History';

  @override
  String get posDrawerOrderAuditLog => 'Order Audit Log';

  @override
  String get orderAuditLogScreenTitle => 'Order Audit Log';

  @override
  String get orderAuditLogSearchHint =>
      'Search by employee, email, or ticket #';

  @override
  String get orderAuditLogEmpty => 'No orders logged yet';

  @override
  String get orderAuditLogColumnTicket => 'Ticket #';

  @override
  String get orderAuditLogColumnEmployee => 'Employee';

  @override
  String get orderAuditLogColumnSource => 'Source';

  @override
  String get orderAuditLogColumnTime => 'Time';

  @override
  String get orderAuditLogSourceWaiterApp => 'Waiter App';

  @override
  String get orderAuditLogSourcePosApp => 'POS';

  @override
  String get shiftHistoryScreenTitle => 'Shift History';

  @override
  String get shiftHistoryEmpty => 'No shifts yet';

  @override
  String shiftHistoryLoadFailed(Object error) {
    return 'Failed to load shift history: $error';
  }

  @override
  String shiftHistoryClosed(Object time) {
    return 'Closed $time';
  }

  @override
  String shiftHistoryClosingCash(Object amount) {
    return 'Closing cash: $amount';
  }

  @override
  String shiftHistorySales(Object amount) {
    return 'Sales: $amount';
  }

  @override
  String get shiftHistoryStatusOpen => 'Open';

  @override
  String get shiftHistoryStatusClosed => 'Closed';

  @override
  String get shiftHistoryStatusPendingApproval => 'Pending approval';

  @override
  String paginationPageOfTotal(Object page, Object totalPages) {
    return 'Page $page of $totalPages';
  }

  @override
  String get tableManagementDeleteTablesTitle => 'Delete tables';

  @override
  String tableManagementDeleteTablesMessage(Object count) {
    return 'Are you sure you want to delete $count selected table(s)? Occupied tables cannot be deleted.';
  }

  @override
  String tableManagementDeleteSuccess(Object count) {
    return '$count table(s) deleted successfully.';
  }

  @override
  String tableManagementDeleteFailed(Object error) {
    return 'Failed to delete tables: $error';
  }

  @override
  String get tableManagementAddTable => 'Add Table';

  @override
  String get tableManagementDeleteSelectedTooltip => 'Delete selected tables';

  @override
  String get tableManagementGenerateQrTooltip => 'Generate QR code';

  @override
  String tableManagementSelectedCount(Object count) {
    return '$count selected';
  }

  @override
  String get tableManagementSearchHint => 'Search tables...';

  @override
  String get tableManagementNoResults => 'No tables found';

  @override
  String get tableManagementStatusFilterAll => 'All statuses';

  @override
  String get tableManagementStatusAvailable => 'Available';

  @override
  String get tableManagementStatusOccupied => 'Occupied';

  @override
  String get tableManagementStatusReserved => 'Reserved';

  @override
  String get tableManagementStatusOutOfOrder => 'Out of order';

  @override
  String tableManagementSeatsCount(Object count) {
    return '$count seats';
  }

  @override
  String get tableManagementEmptyStateDescription =>
      'Set up the tables available for dine-in orders.';

  @override
  String get userAccountAllFieldsRequired => 'All fields are required';

  @override
  String userAccountCreateFailed(Object error) {
    return 'Failed to create user: $error';
  }

  @override
  String get userAccountAddTitle => 'Add User Account';

  @override
  String get userAccountFullNameLabel => 'Full Name *';

  @override
  String get userAccountEmailLabel => 'Email *';

  @override
  String get userAccountPasswordLabel => 'Password *';

  @override
  String get userAccountRoleLabel => 'Role *';

  @override
  String get userAccountCreateButton => 'Create';

  @override
  String userAccountUpdateStatusFailed(Object error) {
    return 'Failed to update status: $error';
  }

  @override
  String get userAccountScreenTitle => 'User Accounts';

  @override
  String get userAccountAddButton => 'Add User';

  @override
  String get userAccountSearchHint => 'Search users...';

  @override
  String get userAccountEmptyMessage => 'No user accounts yet';

  @override
  String get userAccountNoResultsMessage => 'No user accounts found';

  @override
  String get cartActionsApplyDiscountTitle => 'Apply Discount';

  @override
  String get cartActionsAmountHint => 'Amount';

  @override
  String get cartActionsClearCart => 'Clear Cart';

  @override
  String cartFooterTotalAmount(Object amount) {
    return 'Total: $amount';
  }

  @override
  String cartFooterDiscountAmount(Object amount) {
    return 'Discount: -$amount';
  }

  @override
  String cartFooterLoyaltyAmount(Object amount) {
    return 'Loyalty: -$amount';
  }

  @override
  String cartFooterFinalAmount(Object amount) {
    return 'Final: $amount';
  }

  @override
  String get cartFooterClearDiscount => 'Clear Discount';

  @override
  String get cartFooterClearLoyalty => 'Clear Loyalty';

  @override
  String get cartItemsListTapToAdd => 'Tap a product to add it';

  @override
  String get cartItemsListOpenHeldTickets => 'Open Held Tickets';

  @override
  String get cartItemsListDescriptionHeader => 'Description';

  @override
  String cartItemsListEditItemTitle(Object name) {
    return 'Edit $name';
  }

  @override
  String get cartItemsListQuantityLabel => 'Quantity';

  @override
  String get cartItemsListNoteLabel => 'Note';

  @override
  String get cartItemsListNoteHint => 'e.g. extra sauce, no ice';

  @override
  String get cartItemsListDiscountPerUnitLabel => 'Discount per unit';

  @override
  String cartItemsListMaxDiscountHint(Object amount) {
    return 'Max $amount';
  }

  @override
  String cartItemsListRemovedItem(Object name) {
    return 'Removed $name';
  }

  @override
  String get cartItemsListUndoAction => 'Undo';

  @override
  String cartItemsListBaseModifierBreakdown(Object base, Object modifier) {
    return 'Base: $base + Modifier: $modifier';
  }

  @override
  String get cartItemsListModifierLink => 'Modifier';

  @override
  String get cartItemsListPrintItemTooltip =>
      'Print this item to the kitchen now';

  @override
  String cartItemsListPrintItemSuccess(Object name) {
    return 'Printed $name';
  }

  @override
  String get cartPanelCancelTicketTitle => 'Cancel ticket';

  @override
  String cartPanelCancelTicketMessage(Object ticketId) {
    return 'Are you sure you want to cancel Ticket #$ticketId? This cannot be undone.';
  }

  @override
  String get cartPanelKeepButton => 'Keep';

  @override
  String get cartPanelCancelTicketButton => 'Cancel Ticket';

  @override
  String cartPanelCancelTicketFailed(Object error) {
    return 'Failed to cancel ticket: $error';
  }

  @override
  String get cartPanelTicketCancelled => 'Ticket cancelled';

  @override
  String get cartPanelTicketLabel => 'Ticket';

  @override
  String get cartPanelWalkIn => 'Walk-in';

  @override
  String cartPanelCustomerFallback(Object id) {
    return 'Customer #$id';
  }

  @override
  String get cartPanelSearchCustomerHint => 'Search name or phone';

  @override
  String get cartPanelWalkInNoCustomerButton => 'Walk-in (no customer)';

  @override
  String cartPanelLoadCustomersFailed(Object error) {
    return 'Failed to load customers: $error';
  }

  @override
  String get cartPanelNoCustomersFound => 'No customers found';

  @override
  String get loyaltyRedeemRewardTitle => 'Redeem a Reward';

  @override
  String loyaltyPointsBalance(Object points) {
    return 'Points balance: $points';
  }

  @override
  String loyaltyLoadRewardsFailed(Object error) {
    return 'Failed to load rewards: $error';
  }

  @override
  String get loyaltyNoRewardsAvailable => 'No rewards available';

  @override
  String loyaltyRewardCost(Object points) {
    return '$points points';
  }

  @override
  String loyaltyRewardMinOrderRequirement(Object amount) {
    return 'Requires $amount order total';
  }

  @override
  String get loyaltyRedeemRewardButton => 'Redeem Reward';

  @override
  String get loyaltyRewardDiscountLabel => 'Reward';

  @override
  String get loyaltyClearRewardButton => 'Remove reward';

  @override
  String get loyaltyPointsEarnedReceipt => 'Points Earned';

  @override
  String get loyaltyUpdatedBalanceReceipt => 'Updated Balance';

  @override
  String get loyaltyRewardRedeemedReceipt => 'Reward Redeemed';

  @override
  String get rewardsManagementTitle => 'Rewards';

  @override
  String get rewardsManagementAddTooltip => 'Add reward';

  @override
  String get rewardsManagementEmpty => 'No rewards yet';

  @override
  String rewardsManagementLoadFailed(Object error) {
    return 'Failed to load rewards: $error';
  }

  @override
  String get rewardsManagementPointsCostLabel => 'Points Cost';

  @override
  String get rewardsManagementDiscountTypeLabel => 'Discount Type';

  @override
  String get rewardsManagementDiscountTypeFixed => 'Fixed Amount';

  @override
  String get rewardsManagementDiscountTypePercent => 'Percentage';

  @override
  String get rewardsManagementDiscountValueLabel => 'Discount Value';

  @override
  String get rewardsManagementMinOrderLabel => 'Require minimum order amount';

  @override
  String get rewardsManagementMinOrderAmountLabel => 'Minimum Order Amount';

  @override
  String rewardsManagementMinOrderSubtitle(Object amount) {
    return '$amount+ order';
  }

  @override
  String get rewardsManagementEditTitle => 'Edit Reward';

  @override
  String get rewardsManagementAddTitle => 'Add Reward';

  @override
  String rewardsManagementSaveFailed(Object error) {
    return 'Failed to save reward: $error';
  }

  @override
  String rewardsManagementPointsCostSubtitle(Object points) {
    return '$points points';
  }

  @override
  String get posDrawerDiscounts => 'Discounts';

  @override
  String get discountManagementTitle => 'Discounts';

  @override
  String get discountManagementAddTooltip => 'Add discount';

  @override
  String get discountManagementEmpty => 'No discounts yet';

  @override
  String discountManagementLoadFailed(Object error) {
    return 'Failed to load discounts: $error';
  }

  @override
  String get discountManagementDiscountTypeLabel => 'Discount Type';

  @override
  String get discountManagementDiscountTypeFixed => 'Fixed Amount';

  @override
  String get discountManagementDiscountTypePercent => 'Percentage';

  @override
  String get discountManagementDiscountValueLabel => 'Discount Value';

  @override
  String get discountManagementEditTitle => 'Edit Discount';

  @override
  String get discountManagementAddTitle => 'Add Discount';

  @override
  String discountManagementSaveFailed(Object error) {
    return 'Failed to save discount: $error';
  }

  @override
  String get discountManagementDeleteTitle => 'Delete Discount?';

  @override
  String discountManagementDeleteMessage(Object name) {
    return 'This will permanently delete \"$name\". This cannot be undone.';
  }

  @override
  String discountManagementDeleteFailed(Object error) {
    return 'Failed to delete discount: $error';
  }

  @override
  String get cartPanelFooterCharge => 'Charge';

  @override
  String get cartPanelFooterHold => 'Hold';

  @override
  String get cartTotalsItemDiscounts => 'Item Discounts';

  @override
  String cartTotalsTicketHeld(Object ticketNumber) {
    return 'Ticket #$ticketNumber held';
  }

  @override
  String cartTotalsHoldFailed(Object error) {
    return 'Could not hold order: $error';
  }

  @override
  String get cartTotalsHold => 'Hold';

  @override
  String get cartTotalsAddDiscount => 'Add Discount';

  @override
  String cartTotalsFixedAmount(String symbol) {
    return 'Fixed $symbol';
  }

  @override
  String get cartTotalsPercentAmount => 'Percent %';

  @override
  String cartTotalsAmountLabel(String symbol) {
    return 'Amount ($symbol)';
  }

  @override
  String get cartTotalsPercentLabel => 'Percent (%)';

  @override
  String get cartTotalsQuickSelect => 'Quick select:';

  @override
  String get cartTotalsPickFromCatalog => 'Pick from discount list';

  @override
  String cartTotalsDiscountApplied(Object name) {
    return 'Discount: $name';
  }

  @override
  String get discountPickerTitle => 'Select Discount';

  @override
  String get discountPickerEmpty => 'No active discounts available';

  @override
  String discountPickerLoadFailed(Object error) {
    return 'Failed to load discounts: $error';
  }

  @override
  String get cartTotalsRemoveDiscount => 'Remove';

  @override
  String get categoryTabsAllItems => 'All Items';

  @override
  String get heldTicketsCancelTitle => 'Cancel ticket';

  @override
  String heldTicketsCancelConfirm(Object ticketId) {
    return 'Are you sure you want to cancel Ticket #$ticketId? This cannot be undone.';
  }

  @override
  String get heldTicketsKeep => 'KEEP';

  @override
  String get heldTicketsCancelTicketButton => 'CANCEL TICKET';

  @override
  String heldTicketsCancelFailed(Object error) {
    return 'Failed to cancel ticket: $error';
  }

  @override
  String heldTicketsCancelled(Object ticketId) {
    return 'Ticket #$ticketId cancelled';
  }

  @override
  String get heldTicketsTitle => 'Held Tickets';

  @override
  String get heldTicketsSearchHint => 'Search tickets...';

  @override
  String get heldTicketsEmpty => 'No held tickets';

  @override
  String get heldTicketsEmptyHint => 'Tap \"Hold\" on a sale to save it here';

  @override
  String heldTicketsTicketLabel(Object ticketNumber) {
    return 'Ticket #$ticketNumber';
  }

  @override
  String get heldTicketsTapToRestore => 'Tap to restore';

  @override
  String heldTicketsItemsCount(Object count) {
    return '$count items';
  }

  @override
  String get heldTicketsResumeOrder => 'Resume Order';

  @override
  String get heldTicketsPrintBill => 'Print Bill';

  @override
  String get heldTicketsPrintBillAgain => 'Print Bill Again';

  @override
  String get heldTicketsUnpaidBadge => 'UNPAID';

  @override
  String get heldTicketsBillPrintedBadge => 'BILL PRINTED';

  @override
  String get heldTicketsQrOrderBadge => 'QR ORDER';

  @override
  String get heldTicketsBillPreviewTitle => 'Bill Preview';

  @override
  String get heldTicketsSessionBadge => 'SESSION';

  @override
  String heldTicketsSessionTitle(Object table) {
    return 'Table $table';
  }

  @override
  String heldTicketsSessionOrdersCount(Object count) {
    return '$count orders';
  }

  @override
  String get heldTicketsSessionPayButton => 'Pay Bill';

  @override
  String get heldTicketsSessionCreditButton => 'Credit';

  @override
  String get heldTicketsPrintEachButton => 'Print Each Ticket';

  @override
  String heldTicketsPrintOneTooltip(Object label) {
    return 'Print bill for ticket $label';
  }

  @override
  String heldTicketsPrintOneSuccess(Object label) {
    return 'Printed bill for $label';
  }

  @override
  String get heldTicketsNoTicketsToPrint =>
      'This session has no tickets to print.';

  @override
  String heldTicketsPrintEachSuccess(Object count) {
    return 'Printed $count ticket bill(s)';
  }

  @override
  String heldTicketsPrintEachFailed(Object done, Object total, Object ticket) {
    return 'Printed $done of $total ticket bills — stopped at $ticket. Check the printer and print the rest again.';
  }

  @override
  String get heldTicketsSessionNewOrderTooltip => 'New order for this table';

  @override
  String get heldTicketsSessionNewOrderConfirmTitle => 'Start a new order?';

  @override
  String heldTicketsSessionNewOrderConfirmBody(Object table) {
    return 'Your current cart has items that haven\'t been held or sent yet. Starting a new order for $table will clear them. Continue?';
  }

  @override
  String heldTicketsSessionNewOrderFailed(Object error) {
    return 'Couldn\'t start a new order: $error';
  }

  @override
  String get heldTicketsSendToKitchenButton => 'Send to Kitchen';

  @override
  String heldTicketsSendToKitchenSuccess(Object count) {
    return 'Sent $count order(s) to kitchen';
  }

  @override
  String get heldTicketsUnsentOrderBadge => 'NEW';

  @override
  String get heldTicketsRejectedOrderBadge => 'REJECTED';

  @override
  String get modifierSheetQuantity => 'Quantity';

  @override
  String get modifierSheetNoteHint => 'Add a note...';

  @override
  String get modifierSheetValidationError =>
      'Please select an option for all required modifiers.';

  @override
  String get modifierSheetLineTotal => 'Line Total';

  @override
  String get modifierSheetUpdate => 'Update';

  @override
  String get modifierSheetApplyToAll => 'Apply to all';

  @override
  String get modifierSheetCustomizeEach => 'Customize each';

  @override
  String modifierSheetUnitNumber(Object number) {
    return 'Unit $number';
  }

  @override
  String get phoneScannerConnecting => 'Connecting POS to scanner relay...';

  @override
  String get phoneScannerWaiting => 'Waiting for phone scanner';

  @override
  String get phoneScannerStartFailed => 'Could not start phone scanner session';

  @override
  String get phoneScannerStopped => 'Scanner session stopped';

  @override
  String get phoneScannerDialogTitle => 'Phone scanner';

  @override
  String get phoneScannerInstructions =>
      'On the phone, open Phone 1D Scanner. Enter the Windows computer/server LAN address and this code:';

  @override
  String get phoneScannerUnavailable => 'Unavailable';

  @override
  String get phoneScannerCopyCode => 'Copy session code';

  @override
  String get phoneScannerExampleUrl =>
      'Example phone URL: http://192.168.1.10:8081\nDo not enter localhost on the phone.';

  @override
  String get phoneScannerStopSession => 'Stop session';

  @override
  String get phoneScannerKeepRunning => 'Keep running';

  @override
  String get phoneScannerPhoneReady => 'Phone connected and ready';

  @override
  String get phoneScannerPhoneDisconnected =>
      'Phone disconnected — session stopped';

  @override
  String get phoneScannerRelayError => 'Scanner relay error';

  @override
  String get phoneScannerConnectedTooltip => 'Phone scanner connected';

  @override
  String get phoneScannerConnectTooltip => 'Connect phone scanner';

  @override
  String get phoneScannerSessionStoppedStatus => 'Scanner session is stopped';

  @override
  String get phoneScannerScanQrLabel => 'Scan this QR code';

  @override
  String get phoneScannerOrManualLabel => 'Or enter manually';

  @override
  String phoneScannerServerLabel(Object server) {
    return 'Server: $server';
  }

  @override
  String get phoneScannerQrUnavailable =>
      'Couldn\'t detect a LAN address automatically. Connect this computer to Wi-Fi/LAN, or enter the address manually on the phone.';

  @override
  String get productCardOutOfStock => 'Out of Stock';

  @override
  String cartOnlyStockAvailable(Object count) {
    return 'Only $count available';
  }

  @override
  String get statusBarToggleMenu => 'Toggle menu';

  @override
  String get statusBarShiftLabel => 'Shift';

  @override
  String get statusBarOnline => 'Online';

  @override
  String get statusBarOffline => 'Offline';

  @override
  String get statusBarTransactions => 'Trans';

  @override
  String get statusBarBills => 'Bills';

  @override
  String get tableSelectorTitle => 'Select Table';

  @override
  String get tableSelectorEmpty => 'No tables available';

  @override
  String get tableSelectorInUseBadge => 'IN USE';

  @override
  String tableSelectorInUse(Object table) {
    return '$table is in use';
  }

  @override
  String get tableSelectorNoTable => 'No Table';

  @override
  String tableSelectorSelectedLabel(Object table) {
    return 'Selected: $table';
  }

  @override
  String get tableSelectorNoneSelected => 'No table selected';

  @override
  String get waitingTicketsTitle => 'Waiting Numbers';

  @override
  String get waitingTicketsEmpty => 'No waiting customers';

  @override
  String waitingTicketsItemsCount(Object count) {
    return '$count items';
  }

  @override
  String get waitingTicketsReady => 'Ready';

  @override
  String get waitingTicketsCollected => 'Collected';

  @override
  String get waitingTicketsPrintYourNumber => 'Your Number';

  @override
  String get waitingTicketsPrintInstruction =>
      'Please come to the counter when your number is called';

  @override
  String get cashierPerformanceTitle => 'Sales by Cashier';

  @override
  String get reportsNoDataForPeriod => 'No data for this period';

  @override
  String reportsTxCount(Object count) {
    return '$count tx';
  }

  @override
  String get categoryPerformanceTopByRevenue => 'Top Categories by Revenue';

  @override
  String categoryPerformanceFallbackName(Object id) {
    return 'Category #$id';
  }

  @override
  String categoryPerformanceItemsSoldCount(Object count) {
    return '$count items sold';
  }

  @override
  String get discountsScreenSummary => 'Summary';

  @override
  String get discountsScreenDiscountsGiven => 'Discounts Given';

  @override
  String get discountsScreenTotalDiscountAmount => 'Total Discount Amount';

  @override
  String get discountsScreenNoData => 'No discounts for this period';

  @override
  String get discountsScreenChartTitle => 'Discount Amount';

  @override
  String get discountsScreenTransactionsTitle => 'Discount Transactions';

  @override
  String monthlySalesTitle(Object year) {
    return 'Monthly Sales — $year';
  }

  @override
  String get monthlySalesPreviousYear => 'Previous year';

  @override
  String get monthlySalesNextYear => 'Next year';

  @override
  String get monthlySalesNoData => 'No data for this year';

  @override
  String get monthlySalesTotalRevenue => 'Total Revenue';

  @override
  String get paymentMixShareByMethod => 'Share by Payment Method';

  @override
  String get paymentMixTotalLabel => 'Total:';

  @override
  String get reportsHubSalesReportsSection => 'Sales Reports';

  @override
  String get reportsHubSalesSummarySubtitle =>
      'Daily sales totals with filters by store & cashier';

  @override
  String get reportsHubSalesByItemSubtitle =>
      'Quantity sold, gross, discount & net per product';

  @override
  String get reportsHubSalesByCategorySubtitle =>
      'Revenue & quantity per product category';

  @override
  String get reportsHubSalesByCashierSubtitle =>
      'Sales totals & transaction counts per cashier';

  @override
  String get reportsHubPaymentMixSubtitle =>
      'Revenue breakdown by payment method';

  @override
  String get reportsHubReceiptsSubtitle =>
      'In-depth sales with items, customers & payments';

  @override
  String get reportsHubSalesByModifierTitle => 'Sales by Modifier';

  @override
  String get reportsHubSalesByModifierSubtitle =>
      'Revenue & quantity per modifier option';

  @override
  String get reportsHubDiscountsSubtitle => 'Discounts applied across receipts';

  @override
  String get reportsHubTaxesSubtitle => 'Taxable sales & tax collected per day';

  @override
  String get reportsHubOtherReportsSection => 'Other Reports';

  @override
  String get reportsHubDailyReportTitle => 'Daily / X-Report';

  @override
  String get reportsHubDailyReportSubtitle =>
      'Today\'s sales snapshot with top products & payments';

  @override
  String get reportsHubTopProductsTitle => 'Top Products';

  @override
  String get reportsHubTopProductsSubtitle =>
      'Best-selling items by quantity & revenue';

  @override
  String get reportsHubPerformanceSection => 'Performance';

  @override
  String get reportsHubMonthlySalesTitle => 'Monthly Sales';

  @override
  String get reportsHubMonthlySalesSubtitle =>
      'Revenue trend across months in a year';

  @override
  String get reportsHubStockMovementsTitle => 'Stock Movements';

  @override
  String get reportsHubStockMovementsSubtitle =>
      'In/out movements within a date range';

  @override
  String get reportsHubChangeDateTooltip => 'Change date';

  @override
  String get reportsHubGrossSales => 'Gross Sales';

  @override
  String get reportsHubNetSales => 'Net Sales';

  @override
  String get reportsHubTransactions => 'Transactions';

  @override
  String get reportsHubAvgPerSale => 'Avg per Sale';

  @override
  String get reportsHubPaymentBreakdown => 'Payment Breakdown';

  @override
  String reportsHubQuantitySold(Object count) {
    return '$count sold';
  }

  @override
  String get reportsHubCashierPerformanceSection => 'Cashier Performance';

  @override
  String get reportsHubNotAvailable => 'N/A';

  @override
  String get salesByItemSortByRevenue => 'By Revenue';

  @override
  String get salesByItemSortByQuantity => 'By Quantity';

  @override
  String get salesByItemTopItems => 'Top Items';

  @override
  String get salesByItemSkuLabel => 'SKU:';

  @override
  String get salesByItemGrossLabel => 'Gross';

  @override
  String get salesByItemNetLabel => 'Net';

  @override
  String get reportsSalesByModifier => 'Sales by Modifier';

  @override
  String get salesByModifierTopOptionsTitle =>
      'Top Modifier Options by Revenue';

  @override
  String get reportsRevenue => 'Revenue';

  @override
  String get reportsSummary => 'Summary';

  @override
  String get reportsGrossSales => 'Gross Sales';

  @override
  String get reportsNetSales => 'Net Sales';

  @override
  String get reportsSalesCountLabel => 'Sales Count';

  @override
  String get reportsItemsSold => 'Items Sold';

  @override
  String get reportsAvgSale => 'Avg Sale';

  @override
  String get reportsPaymentMethods => 'Payment Methods';

  @override
  String reportsTransactionsCount(Object count) {
    return '$count tx';
  }

  @override
  String get reportsNoReceiptsForPeriod => 'No receipts for this period';

  @override
  String get reportsGross => 'Gross';

  @override
  String get reportsBalance => 'Balance';

  @override
  String get reportsCreditSale => 'Credit Sale';

  @override
  String get reportsTransactions => 'Transactions';

  @override
  String get reportsAvgPerSale => 'Avg per Sale';

  @override
  String get reportsNetSalesPerDay => 'Net Sales per Day';

  @override
  String get reportsSalesByCashier => 'Sales by Cashier';

  @override
  String get reportsDailyBreakdown => 'Daily Breakdown';

  @override
  String get reportsOrders => 'Orders';

  @override
  String get reportsNet => 'Net';

  @override
  String reportsSalesCountSingular(Object count) {
    return '$count sale';
  }

  @override
  String reportsSalesCountPlural(Object count) {
    return '$count sales';
  }

  @override
  String get reportsStockMovements => 'Stock Movements';

  @override
  String get reportsNoMovementsForPeriod => 'No movements for this period';

  @override
  String reportsProductFallback(Object id) {
    return 'Product #$id';
  }

  @override
  String get reportsTotalTaxCollected => 'Total Tax Collected';

  @override
  String get reportsNoTaxDataForPeriod => 'No tax data for this period';

  @override
  String get reportsTaxCollectedPerDay => 'Tax Collected per Day';

  @override
  String get reportsTaxableSales => 'Taxable Sales';

  @override
  String get reportsTaxCollected => 'Tax Collected';

  @override
  String get reportsSalesLabel => 'Sales';

  @override
  String get reportsTopProducts => 'Top Products';

  @override
  String reportsQuantitySold(Object qty) {
    return '$qty sold';
  }

  @override
  String get reportFilterToday => 'Today';

  @override
  String get reportFilterYesterday => 'Yesterday';

  @override
  String get reportFilterThisWeek => 'This week';

  @override
  String get reportFilterLastWeek => 'Last week';

  @override
  String get reportFilterThisMonth => 'This month';

  @override
  String get reportFilterLastMonth => 'Last month';

  @override
  String get reportFilterLast7Days => 'Last 7 days';

  @override
  String get reportFilterLast30Days => 'Last 30 days';

  @override
  String get reportFilterThisYear => 'This Year';

  @override
  String get reportFilterCustomRange => 'Custom range…';

  @override
  String get reportFilterAllDay => 'All day';

  @override
  String get reportFilterCustomPeriod => 'Custom period';

  @override
  String get reportFilterStart => 'Start';

  @override
  String get reportFilterEnd => 'End';

  @override
  String get reportFilterAllCashiers => 'All cashiers';

  @override
  String get reportPaginationPreviousPage => 'Previous page';

  @override
  String get reportPaginationNextPage => 'Next page';

  @override
  String reportPaginationPageInfo(
    Object page,
    Object totalPages,
    Object total,
  ) {
    return 'Page $page of $totalPages ($total total)';
  }

  @override
  String get customerDisplayTooltipConnected => 'Customer display connected';

  @override
  String get customerDisplayTooltipConnect => 'Connect customer display';

  @override
  String get customerDisplayDialogTitle => 'Customer Display';

  @override
  String get customerDisplayDialogInstructions =>
      'On the customer-screen device, enter this store\'s server address and the code below to connect.';

  @override
  String get customerDisplayCopyCode => 'Copy code';

  @override
  String get customerDisplayStopSession => 'Stop session';

  @override
  String get customerDisplayKeepRunning => 'Keep running';

  @override
  String get customerDisplayStatusStarting => 'Starting session...';

  @override
  String get customerDisplayStatusStopped => 'Session stopped';

  @override
  String get customerDisplayStatusConnected => 'Customer display connected';

  @override
  String get customerDisplayStatusWaiting =>
      'Waiting for the customer display to connect...';

  @override
  String get customerDisplayScanQrLabel => 'Scan this QR code';

  @override
  String get customerDisplayOrManualLabel => 'Or enter manually';

  @override
  String customerDisplayServerLabel(Object server) {
    return 'Server: $server';
  }

  @override
  String get customerDisplayQrUnavailable =>
      'Couldn\'t detect a LAN address automatically. Connect this computer to Wi-Fi/LAN, or enter the address manually on the display.';

  @override
  String get pairingQrScanTitle => 'Scan Pairing QR Code';

  @override
  String get pairingQrScanInstructions =>
      'Point the camera at the QR code shown on the POS screen';

  @override
  String get pairingQrScanInvalid => 'Invalid pairing QR code.';

  @override
  String pairingQrScanWrongType(Object actual, Object expected) {
    return 'This QR code is for $actual, not $expected.';
  }

  @override
  String get pairingQrTypePhoneScanner => 'Phone Scanner';

  @override
  String get pairingQrTypeCustomerDisplay => 'Customer Display';

  @override
  String get phoneScanScreenScanQrButton => 'Scan QR Code';

  @override
  String get phoneScanScreenOrDivider => 'OR';

  @override
  String get reportPdfGeneratedLabel => 'Generated';

  @override
  String get reportPdfPageLabel => 'Page';

  @override
  String get salesSummaryPdfTitle => 'Sales Summary Report';

  @override
  String get salesSummaryPdfColDate => 'Date';

  @override
  String get salesSummaryPdfColOrders => 'Orders';

  @override
  String get salesSummaryPdfColQty => 'Qty';

  @override
  String get salesSummaryPdfColGross => 'Gross';

  @override
  String get salesSummaryPdfColDiscount => 'Discount';

  @override
  String get salesSummaryPdfColTax => 'Tax';

  @override
  String get salesSummaryPdfColNet => 'Net';

  @override
  String get salesSummaryPdfGrossSalesLabel => 'Gross Sales';

  @override
  String get salesSummaryPdfDiscountsLabel => 'Discounts';

  @override
  String get salesSummaryPdfNetSalesLabel => 'Net Sales';

  @override
  String get salesSummaryPdfTransactionsLabel => 'Transactions';

  @override
  String get salesSummaryPdfItemsSoldLabel => 'Items Sold';

  @override
  String get salesReportPdfColReceiptNo => 'Receipt #';

  @override
  String get salesReportPdfColPayment => 'Payment';

  @override
  String get stockMovementPdfColType => 'Type';

  @override
  String get stockMovementPdfMovementsLabel => 'Movements';

  @override
  String get inventoryValuationPdfTotalValueLabel => 'Total Value';

  @override
  String get salesByModifierPdfColGroup => 'Group';

  @override
  String get salesByModifierPdfColOption => 'Option';

  @override
  String get commonLocation => 'Location';

  @override
  String get commonUser => 'User';

  @override
  String get commonStatus => 'Status';

  @override
  String get formSupplier => 'Supplier';

  @override
  String get formFromStore => 'From Store';

  @override
  String get formToStore => 'To Store';

  @override
  String get formStore => 'Store';

  @override
  String get formRecipe => 'Recipe';

  @override
  String get inventoryHubInStockLabel => 'In Stock';

  @override
  String inventoryHistoryPdfFilterProduct(Object name) {
    return 'Product: $name';
  }

  @override
  String stockAdjustmentsPdfFilterQuery(Object query) {
    return 'Search: $query';
  }

  @override
  String get purchaseOrderPdfTitle => 'Purchase Order';

  @override
  String get purchaseOrderPdfNumberLabel => 'PO Number';

  @override
  String get purchaseOrderPdfLineTotalLabel => 'Line Total';

  @override
  String get transferOrderPdfTitle => 'Stock Transfer';

  @override
  String get transferOrderPdfNumberLabel => 'Transfer Number';

  @override
  String get productionOrderPdfTitle => 'Production Order';

  @override
  String get productionOrderPdfNumberLabel => 'Production Order #';

  @override
  String get productionOrderPdfStartedLabel => 'Started';

  @override
  String get productionOrderPdfCompletedLabel => 'Completed';

  @override
  String get productionOrderPdfYieldLabel => 'Yield %';

  @override
  String get productionOrderPdfWasteLabel => 'Waste Qty';

  @override
  String get productionOrderPdfComponentLabel => 'Component';

  @override
  String get productionOrderPdfRequiredLabel => 'Required';

  @override
  String get productionOrderPdfConsumedLabel => 'Consumed';

  @override
  String get inventoryCountPdfSheetTitle => 'Count Sheet';

  @override
  String get inventoryCountPdfReportTitle => 'Count Report';

  @override
  String get inventoryCountPdfExpectedLabel => 'Expected';

  @override
  String get inventoryCountPdfCountedLabel => 'Counted';

  @override
  String get inventoryCountPdfVarianceLabel => 'Variance';

  @override
  String get inventoryCountPdfPrintSheet => 'Print Count Sheet';

  @override
  String get inventoryCountPdfSaveSheet => 'Save Count Sheet PDF';

  @override
  String get inventoryCountPdfPrintReport => 'Print Count Report';

  @override
  String get inventoryCountPdfSaveReport => 'Save Count Report PDF';

  @override
  String get inventoryCountSystemAtStart => 'System at start';

  @override
  String get inventoryCountExpectedAtCount => 'Expected at count';

  @override
  String get inventoryCountAppliedVariance => 'Applied variance';

  @override
  String get inventoryCountCountedBy => 'Counted by';

  @override
  String get inventoryCountCountedAt => 'Counted at';

  @override
  String get inventoryCountPostedBy => 'Posted by';

  @override
  String get inventoryCountPostedAt => 'Posted at';

  @override
  String get inventoryCountExpectedCapturedOnSave =>
      'captured when you save the count';

  @override
  String get inventoryCountExpectedRecapturedOnSave =>
      'captured again when you save the count';

  @override
  String get inventoryCountNetVariance => 'Net variance';

  @override
  String get inventoryCountGrossVariance => 'Gross variance';

  @override
  String get inventoryCountCountedLines => 'Counted lines';

  @override
  String inventoryCountSummaryProductsCounted(String products, String counted) {
    return '$products products • $counted counted';
  }

  @override
  String inventoryCountSummaryNetGross(String net, String gross) {
    return 'Net variance: $net • Gross variance: $gross';
  }

  @override
  String get inventoryDocumentActionsTooltip => 'Print / Save PDF';

  @override
  String get itemManagementProductTypeLabel => 'Product Type';

  @override
  String get itemManagementProductTypeSubtitle =>
      'What kind of item this is — determines how it can be sold, stocked, and purchased.';

  @override
  String get itemManagementProductTypeSaleItem => 'Sale Item';

  @override
  String get itemManagementProductTypeStockItem => 'Stock Item';

  @override
  String get itemManagementProductTypeService => 'Service';

  @override
  String get itemManagementProductTypeIngredient => 'Ingredient';

  @override
  String get itemManagementProductTypeConversionOnly => 'Conversion Only';

  @override
  String get itemManagementSectionUnits => 'Units';

  @override
  String get itemManagementSaleUnitLabel => 'Sale Unit';

  @override
  String get itemManagementPurchaseUnitLabel => 'Purchase Unit';

  @override
  String get itemManagementStockUnitLabel => 'Stock Unit';

  @override
  String get itemManagementUnitDefaultOption => 'Default (EACH)';

  @override
  String get tableQrScreenTitle => 'Table QR Code';

  @override
  String get tableQrScanToOrderEn => 'Scan to Order';

  @override
  String get tableQrScanToOrderKm => 'ស្កេនដើម្បីកម្មង់';

  @override
  String get tableQrLoading => 'Preparing QR code...';

  @override
  String tableQrLoadFailed(Object error) {
    return 'Failed to load the QR code: $error';
  }

  @override
  String get tableQrMenuUrlNotConfigured =>
      'Menu URL not configured — ask an admin to set it in Settings.';

  @override
  String get tableQrPrintButton => 'Print';

  @override
  String get tableQrSharePdfButton => 'Share PDF';

  @override
  String get tableQrRegenerateButton => 'Regenerate';

  @override
  String get tableQrRegenerateConfirmTitle => 'Regenerate QR code?';

  @override
  String get tableQrRegenerateConfirmMessage =>
      'The previous QR code will stop working immediately — any copies already printed will no longer open the ordering page for this table.';

  @override
  String get tableQrRegenerateConfirmButton => 'Regenerate';

  @override
  String get tableQrRegenerateSuccess =>
      'A new QR code was generated. Reprint it for this table.';

  @override
  String tableQrRegenerateFailed(Object error) {
    return 'Failed to regenerate the QR code: $error';
  }

  @override
  String tableQrPrintFailed(Object error) {
    return 'Failed to print the QR code: $error';
  }

  @override
  String get settingsMyAccount => 'My Account';

  @override
  String get myAccountNameLabel => 'Name';

  @override
  String get myAccountEmailLabel => 'Email';

  @override
  String get myAccountRoleLabel => 'Role';

  @override
  String get myAccountChangePasswordButton => 'Change Password';

  @override
  String get changePasswordDialogTitle => 'Change Password';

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
  String get openTicketPageStuckTicketsSectionTitle =>
      'Stuck tickets (in progress)';

  @override
  String get openTicketPageStuckTicketsSectionSubtitle =>
      'These tickets were checked out on a device that disconnected before finishing. Release one to make it available again.';

  @override
  String get openTicketPageReleaseAction => 'Release';

  @override
  String get openTicketPageReleaseDialogTitle => 'Release Ticket?';

  @override
  String get openTicketPageReleaseDialogMessage =>
      'This will make the ticket available again as an open ticket.';

  @override
  String get openTicketPageReleaseSuccess =>
      'Ticket released — it\'s available again';

  @override
  String openTicketPageReleaseFailed(Object error) {
    return 'Failed to release ticket: $error';
  }

  @override
  String get heldTicketsMoveTableButton => 'Move Table';

  @override
  String moveTableDialogTitle(Object table) {
    return 'Move $table to which table?';
  }

  @override
  String get moveTableNoFreeTables => 'No free tables available';

  @override
  String moveTableSuccess(Object from, Object to) {
    return 'Moved $from to $to';
  }

  @override
  String get printerWindowsRaw => 'Windows printer (raw ESC/POS)';

  @override
  String get printerWindowsPrinterName => 'Windows printer';

  @override
  String get printerWindowsRawHint =>
      'Sends the receipt straight to the printer with no page size, so the driver cannot add blank paper. Pick the printer exactly as it is named in Windows.';

  @override
  String get printerWindowsNoPrinters => 'No printers found';

  @override
  String get posSettingsScreenDisplay => 'Display';

  @override
  String get posSettingsScreenShowLanguageButton =>
      'Show language button on the POS screen';

  @override
  String get posSettingsScreenShowLanguageButtonHint =>
      'Adds the language switch to the POS top bar. Off by default; the language can still be changed in Settings.';

  @override
  String get mobileServerAddress => 'Server address';

  @override
  String get mobileServerHint => 'e.g. http://192.168.1.10:8081';

  @override
  String get mobileServerInvalid =>
      'Enter a full address starting with http:// or https://';

  @override
  String get mobileTestConnection => 'Test connection';

  @override
  String get mobileConnectionOk => 'Server reachable';

  @override
  String get mobileConnectionFailed =>
      'Cannot reach the server. Check the address and that the phone is on the same network.';

  @override
  String get mobileServerSaved => 'Server address saved';

  @override
  String get mobileNavMore => 'More';

  @override
  String get mobileNavTickets => 'Tickets';

  @override
  String get mobileComingSoon => 'Coming in a later stage';

  @override
  String get mobileLoginSubtitle => 'Sign in to continue';

  @override
  String get mobileLogoutConfirm => 'Log out of this device?';

  @override
  String get mobilePrinterTitle => 'Printers';

  @override
  String get mobilePrinterType => 'Connection';

  @override
  String get mobilePrinterBluetooth => 'Bluetooth';

  @override
  String get mobilePrinterWifi => 'Wi-Fi';

  @override
  String get mobilePrinterSystem => 'System print';

  @override
  String get mobilePrinterIosNoBluetooth =>
      'Bluetooth thermal printers are not supported on iPhone. Use Wi-Fi or System print.';

  @override
  String get mobilePrinterPairHint =>
      'Pair the printer in the phone\'s Bluetooth settings first, then pick it here.';

  @override
  String get mobilePrinterRefresh => 'Refresh';

  @override
  String get mobilePrinterNoPaired => 'No paired Bluetooth devices found';

  @override
  String get mobilePrinterPermissionDenied =>
      'Bluetooth permission was denied. Allow it in the phone settings.';

  @override
  String get mobilePrinterIp => 'Printer IP address';

  @override
  String get mobilePrinterPort => 'Port';

  @override
  String get mobilePrinterPaper => 'Paper width';

  @override
  String get mobilePrinterAdvanced => 'Advanced';

  @override
  String get mobilePrinterReverseFeed => 'Pull paper back before printing';

  @override
  String get mobilePrinterReverseFeedHint =>
      'Trims the blank gap at the top. Off by default: some printers print garbage with it. Turn on only if your printer supports it.';

  @override
  String get mobilePrinterSave => 'Save printer';

  @override
  String get mobilePrinterSaved => 'Printer saved';

  @override
  String get mobilePrinterPrintTest => 'Print test';

  @override
  String get mobilePrinterTestSent => 'Test sent to the printer';

  @override
  String mobilePrinterTestFailed(String error) {
    return 'Test print failed: $error';
  }

  @override
  String get mobilePrinterNeedThermal =>
      'Test print needs a Bluetooth or Wi-Fi printer. Choose one and save it first.';

  @override
  String get mobilePrinterConnectOk => 'Printer reachable';

  @override
  String get mobilePrinterConnectFailed =>
      'Cannot reach the printer at that address';

  @override
  String get mobilePrinterSystemHint =>
      'Uses the phone\'s own print dialog. Receipts print as pages, not as thermal rolls.';

  @override
  String get mobilePrinterFontSize => 'Print text size';

  @override
  String get mobilePrintDone => 'Sent to the printer';

  @override
  String get mobilePrintNotConfigured =>
      'No printer set up yet. Choose a Bluetooth or Wi-Fi printer first.';

  @override
  String get mobilePrintPermissionDenied =>
      'Bluetooth permission was denied. Allow it in the phone settings.';

  @override
  String get mobilePrintBluetoothFailed =>
      'Cannot reach the Bluetooth printer. Check it is on, in range and paired.';

  @override
  String get mobilePrintWifiFailed =>
      'Cannot reach the Wi-Fi printer. Check it is on and on the same network.';

  @override
  String mobilePrintFailed(String error) {
    return 'Print failed: $error';
  }

  @override
  String get mobilePrintOpenSettings => 'Printer settings';

  @override
  String get mobilePrintPdfSaved => 'PDF ready to save or share';

  @override
  String get mobilePrintAutoFailed =>
      'Auto-print failed. Check the printer, then print from the receipt page.';

  @override
  String get mobileReportSaveShareHint =>
      'Save the A4 report as a PDF file or share it';

  @override
  String get mobileReportPrintA4 => 'Print A4';

  @override
  String get profitSalesRevenue => 'Sales revenue';

  @override
  String get profitTotalIncome => 'Total income';

  @override
  String get profitCogs => 'Cost of goods sold';

  @override
  String get profitTaxMemo => 'Tax collected (not revenue)';

  @override
  String get profitRefunds => 'Refunds';

  @override
  String get profitPayroll => 'Payroll';

  @override
  String get profitEmployeeExpenses => 'Employee expenses';

  @override
  String get profitGrossMargin => 'Gross margin';

  @override
  String get profitNetMargin => 'Net margin';

  @override
  String get profitExpensesByCategory => 'Expenses by category';

  @override
  String get profitCostNote =>
      'Cost of goods sold is the weighted-average cost frozen on each sale line when it was sold. Buying stock is not a cost until it is sold.';

  @override
  String profitCostIncomplete(int count, String amount) {
    return '$count sale lines have no recorded cost, so cost of goods sold is incomplete and gross profit is overstated by up to $amount.';
  }

  @override
  String get profitDailyPurchasesToggle => 'Count daily purchases as expenses';

  @override
  String get reportsCogsTitle => 'Cost of goods sold';

  @override
  String get reportsCogsSubtitle =>
      'What the items you sold cost, from each sale\'s own cost';

  @override
  String get reportsIncomeTitle => 'Income';

  @override
  String get reportsIncomeSubtitle =>
      'Sales revenue and other income, kept apart';

  @override
  String get cogsUnitCost => 'Unit cost';

  @override
  String get cogsCostUnknown => 'Cost not recorded';

  @override
  String get cogsRevenue => 'Revenue';

  @override
  String get cogsProfit => 'Profit';

  @override
  String get cogsReturned => 'returned';

  @override
  String get incomeCashReceived => 'Cash received on these sales';

  @override
  String get incomeOwed => 'Still owed by customers';

  @override
  String get incomeByChannel => 'By channel';

  @override
  String get incomeEntries => 'Entries';

  @override
  String get incomeChannelPOS => 'POS';

  @override
  String get incomeChannelQR => 'QR menu';

  @override
  String get incomeChannelWaiter => 'Waiter';

  @override
  String get incomeChannelOther => 'Other income';

  @override
  String get incomeNote =>
      'Revenue is counted when the sale is made. A customer paying a credit sale later is cash received, not new revenue. Tax is not revenue.';

  @override
  String get financeExpensesTitle => 'Expenses';

  @override
  String get financeExpensesSubtitle =>
      'Rent, electricity, salaries, marketing and other costs';

  @override
  String get financeOtherIncomeTitle => 'Other income';

  @override
  String get financeOtherIncomeSubtitle => 'Money earned outside sales';

  @override
  String get financeAddExpense => 'Add expense';

  @override
  String get financeEditExpense => 'Edit expense';

  @override
  String get financeAddIncome => 'Add other income';

  @override
  String get financeEditIncome => 'Edit other income';

  @override
  String get financeCategory => 'Category';

  @override
  String get financeAmount => 'Amount';

  @override
  String get financeDescription => 'Description';

  @override
  String get financeReference => 'Reference';

  @override
  String get financePaymentMethod => 'Payment method';

  @override
  String get financeDate => 'Date';

  @override
  String get financePayer => 'Received from';

  @override
  String get financeNote => 'Note';

  @override
  String get financeStatus => 'Status';

  @override
  String get financeStatusApproved => 'Approved';

  @override
  String get financeStatusDraft => 'Draft';

  @override
  String get financeNoEntries => 'Nothing recorded for this period';

  @override
  String get financeTotal => 'Total';

  @override
  String financeCount(int count) {
    return '$count entries';
  }

  @override
  String get financeDeleteTitle => 'Delete this entry?';

  @override
  String financeDeleteMessage(String item) {
    return '$item will be removed from the list and the reports.';
  }

  @override
  String get financeNewCategory => 'New category';

  @override
  String get financeCategoryNameEn => 'Name (English)';

  @override
  String get financeCategoryNameKm => 'Name (Khmer)';

  @override
  String get financeNoCategories => 'Add a category first';

  @override
  String get financeRequired => 'Required';

  @override
  String get financeInvalidAmount => 'Enter an amount';

  @override
  String get financeSaved => 'Saved';

  @override
  String get financeDeleted => 'Deleted';

  @override
  String get profitExpensesRecorded => 'Recorded expenses';

  @override
  String get incomeCollectionsTitle =>
      'Customer cash received (by payment date)';

  @override
  String get incomeImmediatePayments => 'Paid at the time of sale';

  @override
  String get incomeCreditRepayments => 'Credit repayments — cash, not income';

  @override
  String get incomeRefundsPaid => 'Refunds paid out';

  @override
  String get incomeNetCash => 'Net cash from customers';

  @override
  String get incomeReceivableNow => 'Customers owe now';

  @override
  String get incomeCreditSales =>
      'Credit sales this period (already in revenue)';

  @override
  String get customerManagementReturnedGoods => 'Goods returned';

  @override
  String get storeContextSelectTitle => 'Select a store';

  @override
  String get storeContextSelectMessage =>
      'Choose the store you are working in. Inventory and shifts are recorded for this store.';

  @override
  String get storeContextNoStoresTitle => 'No store access';

  @override
  String get storeContextNoStoresMessage =>
      'Your account has not been given access to any store. Ask an administrator to grant you a store, then refresh.';

  @override
  String get storeContextAccountTitle => 'This account can\'t use stores';

  @override
  String get storeContextAccountMessage =>
      'The server refused to list your stores. Your account may be deactivated or not authorized. Contact an administrator or sign in again.';

  @override
  String get storeContextLoadFailedTitle => 'Couldn\'t load your stores';

  @override
  String get storeContextLoading => 'Loading your stores...';

  @override
  String storeContextRevoked(String store) {
    return 'Your access to \"$store\" may have been revoked. Choose another store, or ask an administrator.';
  }

  @override
  String storeContextBanner(String store) {
    return 'Store: $store';
  }

  @override
  String get storeContextChange => 'Change store';

  @override
  String storeContextForbidden(String store) {
    return 'You don\'t have permission to do this in $store.';
  }

  @override
  String get storeContextSelectFirst => 'Select a store first.';

  @override
  String get shiftOpenNeedsRegister =>
      'This store has several registers. Choosing a register isn\'t available in the mobile app yet - ask a manager to open the shift from the POS.';

  @override
  String get unitAllowsFractionTitle => 'Allows fractions';

  @override
  String get unitAllowsFractionSubtitle =>
      'Off = whole numbers only (e.g. boxes). Quantities allow up to 3 decimals when on.';

  @override
  String get quantityErrorInvalid => 'Enter a valid number';

  @override
  String get quantityErrorTooManyDecimals => 'At most 3 decimal places';

  @override
  String get quantityErrorWholeOnly => 'This unit allows whole numbers only';

  @override
  String get quantityErrorNotPositive => 'Must be greater than 0';

  @override
  String get quantityErrorTooLarge => 'Number is too large';

  @override
  String get itemManagementAdjustCost => 'Adjust cost';

  @override
  String get itemManagementAdjustCostTitle => 'Adjust cost';

  @override
  String itemManagementAdjustCostCurrent(String cost) {
    return 'Current cost: $cost';
  }

  @override
  String get itemManagementAdjustCostNewLabel => 'New cost *';

  @override
  String get itemManagementAdjustCostReasonLabel => 'Reason *';

  @override
  String get itemManagementAdjustCostReasonHint => 'Why is the cost changing?';

  @override
  String get itemManagementCostReadOnlyHint =>
      'Set by purchases. Use \"Adjust cost\" to correct it.';

  @override
  String get itemManagementAdjustCostForbidden =>
      'You do not have permission to adjust product cost. Ask an owner or a manager who can manage products.';

  @override
  String itemManagementAdjustCostDone(String cost) {
    return 'Cost adjusted to $cost';
  }

  @override
  String get approvalDialogTitle => 'Manager approval';

  @override
  String approvalDialogExplain(String action) {
    return '$action needs a manager\'s approval. Ask a manager to enter their e-mail and password.';
  }

  @override
  String approvalDialogAmount(String amount) {
    return 'Amount: $amount';
  }

  @override
  String get approvalApproverEmail => 'Manager e-mail';

  @override
  String get approvalApproverPassword => 'Manager password';

  @override
  String get approvalReasonOptional => 'Reason (optional)';

  @override
  String get approvalApprove => 'Approve';

  @override
  String get approvalCredentialsRequired =>
      'Enter the manager\'s e-mail and password.';

  @override
  String get approvalCancelled => 'Approval cancelled. Nothing was done.';

  @override
  String get approvalActionVoidSale => 'Voiding this sale';

  @override
  String get approvalActionRestoreSale => 'Restoring this sale';

  @override
  String get approvalActionRefund => 'This refund';

  @override
  String get approvalActionDiscount => 'A discount above the limit';

  @override
  String get approvalActionPriceOverride => 'A change of price';

  @override
  String get approvalActionCashOut => 'A cash-out above the limit';

  @override
  String get approvalActionUnknown => 'This action';

  @override
  String get permissionDeniedMessage =>
      'You do not have permission to do this.';

  @override
  String get sessionEndedNotice => 'Your session ended, please log in again.';

  @override
  String get shiftScreenReasonRequired =>
      'A reason is required for cash in and cash out.';

  @override
  String get approvalLimitsTitle => 'Approval limits';

  @override
  String get approvalLimitsHint =>
      'Above these limits, a cashier needs a manager\'s approval. Cash-out is in the store currency.';

  @override
  String get approvalLimitDiscountLabel => 'Discount limit (% of the bill)';

  @override
  String approvalLimitCashOutLabel(String currency) {
    return 'Cash-out limit ($currency)';
  }

  @override
  String get approvalLimitDiscountInvalid =>
      'The discount limit must be a number from 0 to 100.';

  @override
  String get approvalLimitCashOutInvalid =>
      'The cash-out limit must be a number of 0 or more.';

  @override
  String get approvalLimitsReadOnly =>
      'You can see these limits but only someone who manages settings can change them.';

  @override
  String get roleGroupSale => 'Sale (till)';

  @override
  String get roleGroupManagement => 'Management';

  @override
  String get roleGroupBoth => 'Both';

  @override
  String get roleLockedOwner =>
      'The OWNER role always holds every permission and cannot be edited.';

  @override
  String get roleOwnerOnlyEdit => 'Only an owner can edit this role.';

  @override
  String get rolePermissionSystemAdminOnly =>
      'Only a system administrator can change this.';

  @override
  String get roleReadOnlyBadge => 'Read only';

  @override
  String get roleEditorReasonLabel =>
      'Why are you changing this? (optional, kept in the history)';

  @override
  String get roleSaved => 'Role saved.';

  @override
  String get roleAuditButton => 'History';

  @override
  String get roleAuditTitle => 'Role change history';

  @override
  String get roleAuditEmpty => 'No role changes recorded yet.';

  @override
  String roleAuditGrant(String permission, String role) {
    return '$permission was granted to $role';
  }

  @override
  String roleAuditRevoke(String permission, String role) {
    return '$permission was removed from $role';
  }

  @override
  String roleAuditAssign(String user, String role) {
    return '$user was given the role $role';
  }

  @override
  String roleAuditRemoveRole(String user, String role) {
    return '$user no longer has the role $role';
  }

  @override
  String roleAuditOther(String action, String role) {
    return '$action on $role';
  }

  @override
  String roleAuditBy(String actor) {
    return 'by $actor';
  }

  @override
  String roleAuditReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get roleChangeAction => 'Change role';

  @override
  String roleChangeTitle(String user) {
    return 'Change the role of $user';
  }

  @override
  String roleChangeConfirm(String user, String from, String to) {
    return 'Change $user from $from to $to? Their permissions change at once.';
  }

  @override
  String get roleChangeDone => 'The role was changed.';

  @override
  String get roleChangeNotAllowed => 'Only an owner can change this account.';

  @override
  String get roleChangeConfirmButton => 'Change role';

  @override
  String get myAccountDeviceTitle => 'My account & device';

  @override
  String get myAccountDevicePreferences => 'Language and appearance';

  @override
  String get myAccountDevicePrinter => 'This device\'s printer';

  @override
  String get voidTicketReasonTitle => 'Why is this ticket being deleted?';

  @override
  String get voidTicketReasonHint =>
      'This ticket was already sent to the kitchen or paid on, so a reason is kept and a manager approves.';

  @override
  String get voidReasonLabel => 'Reason (required)';

  @override
  String get voidReasonRequired => 'A reason is required.';

  @override
  String get voidTicketDone =>
      'The ticket was deleted and kept as a voided record.';

  @override
  String get receiptsScreenVoidAction => 'Void';

  @override
  String get receiptsScreenVoidTitle => 'Void this sale';

  @override
  String receiptsScreenVoidConfirm(String sale) {
    return 'Void $sale? Everything paid is given back (a full refund), the items return to stock, and a manager\'s approval is recorded.';
  }

  @override
  String get receiptsScreenVoidConfirmButton => 'Void sale';

  @override
  String get receiptsScreenVoidDone =>
      'The sale was voided and the payment given back.';

  @override
  String get approvalActionVoidTicket => 'Deleting this ticket';

  @override
  String approvalLimitRefundLabel(String currency) {
    return 'Refund limit without a second person ($currency)';
  }

  @override
  String get approvalLimitRefundInvalid =>
      'The refund limit must be a number of 0 or more.';

  @override
  String get refundConfirmNoApproval =>
      'This refund is within your limit: no approval is needed.';

  @override
  String get refundConfirmNeedsApproval =>
      'This refund is above your limit: another user who may refund will be asked to approve it.';

  @override
  String get receiptVoidedLabel => 'VOIDED';

  @override
  String receiptVoidedDetail(String when, String reason) {
    return 'Voided $when. Reason: $reason';
  }

  @override
  String receiptVoidedBy(String user, String approver) {
    return 'By $user, approved by $approver';
  }

  @override
  String get needsStoreTitle => 'Needs a store';

  @override
  String get needsStoreIntro =>
      'These were created before their store was known. Choose a store for each one; nothing here is ever voided automatically.';

  @override
  String get needsStoreTickets => 'Open tickets';

  @override
  String get needsStoreTables => 'Tables';

  @override
  String get needsStoreReservations => 'Reservations';

  @override
  String get needsStoreEmpty => 'Nothing needs a store.';

  @override
  String get needsStoreAssign => 'Assign store';

  @override
  String get needsStoreChoose => 'Choose a store';

  @override
  String get needsStoreAssigned => 'Store assigned';

  @override
  String needsStoreOverdueHours(int hours) {
    return '$hours h without a store';
  }

  @override
  String get needsStoreAssignHere => 'Assign to this store';

  @override
  String get needsStoreLoadFailed => 'Could not load the list.';

  @override
  String get storeSettingsTitle => 'Company & store settings';

  @override
  String get storeSettingsCompanySection => 'Company';

  @override
  String get storeSettingsCompanyHint =>
      'These values apply to every store that has not set its own.';

  @override
  String storeSettingsThisStore(String name) {
    return 'This store: $name';
  }

  @override
  String storeSettingsInherited(String value) {
    return 'Company value: $value';
  }

  @override
  String get storeSettingsOwn => 'This store\'s own value';

  @override
  String get storeSettingsUseCompany => 'Use company value';

  @override
  String get storeSettingsSave => 'Save';

  @override
  String get storeSettingsSaved => 'Saved';

  @override
  String get storeSettingsChooseStore =>
      'Choose the store you are working in first.';

  @override
  String get storeSettingsLoadFailed => 'Could not load or save the settings.';

  @override
  String get storeSettingsOn => 'On';

  @override
  String get storeSettingsOff => 'Off';

  @override
  String get storeSettingDiscountLimit => 'Discount without approval (%)';

  @override
  String get storeSettingCashOutLimit => 'Cash-out without approval';

  @override
  String get storeSettingRefundLimit => 'Cash refund without approval';

  @override
  String get storeSettingAlertHours =>
      'Hours before an unplaced ticket is highlighted';

  @override
  String get storeSettingStaleTimeout =>
      'Minutes before an abandoned held ticket is released';

  @override
  String get storeSettingRequireShift => 'Require an open shift for sales';

  @override
  String get storeSettingDisplayName => 'Receipt: shop name';

  @override
  String get storeSettingAddress => 'Receipt: address';

  @override
  String get storeSettingPhone => 'Receipt: phone';

  @override
  String get storeSettingTaxIdLine => 'Receipt: tax id line';

  @override
  String get storeSettingFooter => 'Receipt: footer text';

  @override
  String get settingsLimitsMoved =>
      'Approval limits are company settings. Change them in Company & store settings.';

  @override
  String get storeSettingInvoicePrefix => 'Document number prefix';

  @override
  String get storeSettingInvoicePrefixHint =>
      'e.g. A- gives A-00001. Only new documents use it; documents already issued keep their numbers.';

  @override
  String get storeSettingsNotSet => 'Not set';

  @override
  String get storeSettingsNotSetPrefix => 'Not set (standard number format)';

  @override
  String get financeStoreField => 'Store';

  @override
  String get financeCompanyWideOption => 'Company-wide (not allocated)';

  @override
  String reportStoreLine(String name) {
    return 'Store: $name';
  }

  @override
  String get reportCompanyWideTitle => 'Company-wide (not allocated)';

  @override
  String get reportByStoreTitle => 'By store';

  @override
  String get storeSwitcherAllStores => 'All stores';

  @override
  String get deviceRevokedTitle => 'Device Revoked';

  @override
  String get deviceRevokedBody =>
      'This device was removed, so it can no longer sign in. Ask a system administrator to reinstate it.';

  @override
  String get navHome => 'Dashboard';

  @override
  String get drawerSectionOperations => 'Operations';

  @override
  String get drawerSectionInventoryCatalog => 'Inventory & Catalog';

  @override
  String get drawerSectionReportsFinance => 'Reports & Finance';

  @override
  String get drawerSectionAdministration => 'Administration';

  @override
  String get dashboardStoreTitle => 'Store Dashboard';

  @override
  String get dashboardGlobalTitle => 'Global Dashboard';

  @override
  String get dashboardAllStoresSubtitle => 'All stores combined';

  @override
  String get dashboardOpenRegister => 'Open Register';

  @override
  String get dashboardOpenRegisterHint =>
      'You can also sell: open the register for this store.';

  @override
  String get dashboardTodaySales => 'Today\'s sales';

  @override
  String dashboardOrdersCount(int count) {
    return '$count orders';
  }

  @override
  String get dashboardOpenShifts => 'Open shifts';

  @override
  String dashboardPendingApprovals(int count) {
    return '$count awaiting approval';
  }

  @override
  String get dashboardNoPendingApprovals => 'Nothing awaiting approval';

  @override
  String get dashboardHeldTickets => 'Held tickets';

  @override
  String get dashboardPurchasesMonth => 'Purchases this month';

  @override
  String dashboardPurchaseOrdersCount(int count) {
    return '$count purchase orders';
  }

  @override
  String get dashboardFinanceMonth => 'Finance this month';

  @override
  String dashboardExpensesLine(String amount) {
    return 'Expenses $amount';
  }

  @override
  String dashboardIncomeLine(String amount) {
    return 'Other income $amount';
  }

  @override
  String get dashboardPickStoreHint =>
      'Shifts and held tickets belong to one store: pick a store in the bar above to see them.';

  @override
  String get dashboardNothingToShow =>
      'Your permissions give this dashboard nothing to show. Use the menu to open the pages you can use.';

  @override
  String get dashboardTileFailed => 'Could not load';

  @override
  String get navFinance => 'Finance';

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
  String get authShowPassword => 'Show password';

  @override
  String get authHidePassword => 'Hide password';

  @override
  String get offlineStatusOnline => 'Online';

  @override
  String get offlineStatusOffline => 'Offline';

  @override
  String offlineStatusOfflinePending(int count) {
    return 'Offline · $count';
  }

  @override
  String offlineStatusSyncing(int count) {
    return 'Syncing ($count)';
  }

  @override
  String offlineStatusReLogin(int count) {
    return 'Re-Login · $count';
  }

  @override
  String offlineStatusConflict(int count) {
    return 'Conflict · $count';
  }

  @override
  String offlineStatusPending(int count) {
    return 'Pending · $count';
  }

  @override
  String offlineStatusChipTooltip(String label) {
    return 'Offline sync & cache status: $label';
  }

  @override
  String get offlineLocalBadge => 'Offline Local';

  @override
  String get offlineSyncTitle => 'Offline Sync & Cache';

  @override
  String get offlinePinUnlockTitle => 'Offline PIN Unlock';

  @override
  String get offlinePinUnlockDescription =>
      'Unlock with your saved Quick PIN to keep selling offline. Queued sales will sync automatically when internet returns.';

  @override
  String get offlinePinStaffAccount => 'Staff Account';

  @override
  String get offlinePinInputLabel => 'Quick PIN (4-8 digits)';

  @override
  String get offlinePinHelper => 'Enter 4 to 8 digits';

  @override
  String get offlinePinUnlockAction => 'Unlock';

  @override
  String get offlinePinExpiredError =>
      'Offline PIN expired after 7 days — sign in online to refresh.';

  @override
  String get offlinePinLockedOutError =>
      'Too many wrong attempts. Try again later or sign in online.';

  @override
  String offlinePinInvalidError(int attempts) {
    return 'Invalid PIN ($attempts attempts left)';
  }

  @override
  String get offlinePinSetTitle => 'Set Offline Quick PIN';

  @override
  String get offlinePinUpdateTitle => 'Update Offline Quick PIN';

  @override
  String get offlinePinNewLabel => 'New PIN (4-8 digits)';

  @override
  String get offlinePinConfirmLabel => 'Confirm PIN';

  @override
  String get offlinePinRangeError => 'PIN must be 4 to 8 digits';

  @override
  String get offlinePinMismatchError => 'PINs do not match';

  @override
  String get offlinePinSaveAction => 'Save PIN';

  @override
  String get offlinePinSavedSnackbar => 'Offline Quick PIN saved securely.';

  @override
  String get offlineReauthBanner =>
      'Your sign-in session expired while offline. Your queued sales are safely preserved — sign in online to resume syncing.';

  @override
  String get offlineReLoginAction => 'Re-Login';

  @override
  String get offlineServerReachable => 'Server Reachable';

  @override
  String get offlineModeLabel => 'Offline Mode';

  @override
  String offlinePendingSummary(int count, String total) {
    return 'Pending: $count ($total)';
  }

  @override
  String offlineConflictsSummary(int count) {
    return 'Conflicts: $count';
  }

  @override
  String get offlinePinConfiguredSummary => 'Offline PIN Configured';

  @override
  String get offlinePinMissingSummary => 'No Offline PIN Set';

  @override
  String offlineLastCatalogSync(String timestamp) {
    return 'Last catalog sync: $timestamp';
  }

  @override
  String get offlineNeverSynced => 'Never synced for offline yet';

  @override
  String get offlineSyncNow => 'Sync Now';

  @override
  String get offlineWarmCatalog => 'Warm Offline Catalog';

  @override
  String get offlineSetPinButton => 'Set Offline PIN';

  @override
  String get offlineChangePinButton => 'Change Offline PIN';

  @override
  String get offlineExportUnsyncedJson => 'Export Unsynced JSON';

  @override
  String offlineCopiedUnsyncedSnackbar(int count) {
    return 'Copied $count unsynced receipt(s) JSON to clipboard.';
  }

  @override
  String get offlineCatalogUpdatedSnackbar =>
      'Offline catalog & settings cache updated.';

  @override
  String get offlineCatalogFailedSnackbar =>
      'Could not reach server to refresh offline cache.';

  @override
  String get offlineLedgerHeading => 'Offline Checkout Ledger';

  @override
  String get offlineNoReceipts =>
      'No offline receipts recorded on this device yet.';

  @override
  String get offlineStatusSyncedLabel => 'Synced';

  @override
  String get offlineStatusPendingLabel => 'Pending sync';

  @override
  String get offlineStatusSyncingLabel => 'Syncing';

  @override
  String get offlineStatusConflictLabel => 'Sync conflict';

  @override
  String get offlineRetryAction => 'Retry';

  @override
  String offlineLogoutUnsyncedWarning(int total, int pending, int conflict) {
    return 'Warning: $total offline sale(s) have not finished syncing to the server yet ($pending pending, $conflict conflict). They stay safely on this device and will sync on next sign-in.';
  }

  @override
  String get offlineCheckoutBanner =>
      'Offline mode: sale will be saved locally and synced when online.';

  @override
  String get offlineTableBillBlocked =>
      'Online connection required to settle table bill.';

  @override
  String offlineServerTicketBlocked(int ticketId) {
    return 'Server held ticket #$ticketId requires an internet connection to settle.';
  }

  @override
  String get offlineLoyaltyBlocked =>
      'Loyalty reward redemption requires internet. Tap \"Clear\" on the reward or reconnect to finish checkout.';

  @override
  String get offlineStatusReLoginNoCount => 'Re-Login';

  @override
  String get offlineNoStoreSelected =>
      'No active store selected for offline checkout. Reconnect and select a store.';

  @override
  String shiftUnsyncedWarning(int pending, int conflict) {
    return 'Warning: $pending pending and $conflict conflicted offline sale(s) have not synced yet. Sync them before closing if possible.';
  }

  @override
  String get offlineDiscountApprovalBlocked =>
      'Discount exceeds your offline limit. Connect to the internet for manager approval or lower the discount.';

  @override
  String offlineServerSalePendingPayment(String invoice) {
    return 'Sale $invoice was already created on the server before the connection dropped. Reconnect and tap Retry to finish payment.';
  }

  @override
  String get offlineTableSelectionBlocked =>
      'Table selection requires an internet connection.';

  @override
  String get offlineShiftRequiredBlocked =>
      'An open shift is required before selling offline. Connect to open a shift.';

  @override
  String get financeNonCash => 'Non-cash';

  @override
  String get moreDeviceId => 'Device ID';

  @override
  String get moreCopyDeviceId => 'Copy Device ID';

  @override
  String get moreDeviceIdCopied => 'Device ID copied';

  @override
  String get moreChangeUsername => 'Change Username';

  @override
  String get moreActivityAuditLog => 'Activity Audit Log';

  @override
  String get cashDrawerSectionTitle => 'Cash Drawer';

  @override
  String get cashDrawerEnableTitle => 'Use cash drawer';

  @override
  String get cashDrawerEnableSubtitle =>
      'Open the connected cash drawer automatically for cash payments (OFF by default).';

  @override
  String get cashDrawerOpenTimingLabel => 'When to open cash drawer';

  @override
  String get cashDrawerOpenOnPaymentTitle => 'Open on payment button';

  @override
  String get cashDrawerOpenOnPaymentSubtitle =>
      'Opens immediately when clicking Charge Cash, Split Payment, or Pay Full Amount.';

  @override
  String get cashDrawerOpenOnPrintTitle => 'Open on Print receipt';

  @override
  String get cashDrawerOpenOnPrintSubtitle =>
      'Opens when clicking Print on the receipt screen after payment.';

  @override
  String get cashDrawerCashOnlyNote =>
      'Cash payments only — Card, ABA PayWay, KHQR, and Bank transfers never open the drawer.';

  @override
  String get cashDrawerTestOpen => 'Test open cash drawer';

  @override
  String get cashDrawerTestSuccess => 'Cash drawer kick pulse sent.';

  @override
  String get profitModeLabel => 'Profit mode';

  @override
  String get profitModeCogs => 'COGS (Item cost)';

  @override
  String get profitModePurchases => 'Purchases (Spend)';

  @override
  String get profitModePurchasesHint =>
      'PURCHASES mode: COGS is 0 and supplier goods received (net of returns) subtract in Operating expenses instead.';

  @override
  String get profitSupplierPurchases => 'Supplier purchases';

  @override
  String get profitInventoryContextTitle => 'Inventory & supplier activity';

  @override
  String get profitInventoryOrdered => 'Ordered';

  @override
  String get profitInventoryReceived => 'Received';

  @override
  String get profitInventoryBilled => 'Billed';

  @override
  String get profitInventoryPaid => 'Paid';

  @override
  String get profitInventoryOutstanding => 'Outstanding';

  @override
  String get profitInventoryStockValuation => 'Stock valuation';

  @override
  String get posSettingsProfitModeTitle => 'Profit calculation mode';

  @override
  String get posSettingsProfitModeSubtitle =>
      'Default mode for Profit & Loss (COGS by item cost vs Purchases spent)';

  @override
  String get itemManagementCostOptionalHint =>
      'Optional — leave blank if unknown (appears as uncosted until received or adjusted)';

  @override
  String get itemManagementCostNotSet => 'Not set';
}
