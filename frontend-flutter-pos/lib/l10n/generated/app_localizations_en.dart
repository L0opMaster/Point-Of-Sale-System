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
  String get printerBluetoothUnsupportedWindows =>
      'Bluetooth printing is not supported on Windows. Please use Windows printer, Network or USB.';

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
      Object remaining, Object reward) {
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
      Object first, Object last, Object total) {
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
      Object first, Object last, Object total) {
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
      Object first, Object last, Object total) {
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
  String shiftScreenRegister(String name) {
    return 'Register: $name';
  }

  @override
  String get shiftScreenRegisterNotAssigned =>
      'This POS device is not assigned to a register.';

  @override
  String get registerDeviceTitle => 'Register & POS Device';

  @override
  String get registerDeviceSettingsSubtitle => 'Which register this POS uses';

  @override
  String get registerDevicePosDevice => 'POS Device';

  @override
  String get registerDeviceTerminalId => 'Terminal ID';

  @override
  String get registerDeviceCopyTerminal => 'Copy terminal ID';

  @override
  String get registerDeviceCopied => 'Terminal ID copied';

  @override
  String get registerDeviceAssignedRegister => 'Assigned Register';

  @override
  String get registerDeviceRegister => 'Register';

  @override
  String get registerDeviceNotAssigned => 'Not assigned';

  @override
  String get registerDeviceStore => 'Store';

  @override
  String get registerDeviceStatus => 'Status';

  @override
  String get registerDeviceStatusAssigned => 'Assigned';

  @override
  String get registerDeviceUnassignedInfo =>
      'This POS device is not assigned to a register.';

  @override
  String get registerDeviceContactManager =>
      'Contact a system administrator to assign this POS to a register.';

  @override
  String get registerDeviceUnknownDevice =>
      'This POS has not been registered with the server yet. Sign out and sign in again.';

  @override
  String get registerDeviceAssign => 'Assign Register';

  @override
  String get registerDeviceChange => 'Change Register';

  @override
  String get registerDeviceRemove => 'Remove Assignment';

  @override
  String get registerDeviceAssigning => 'Assigning...';

  @override
  String get registerDeviceChanging => 'Changing...';

  @override
  String get registerDeviceRemoving => 'Removing...';

  @override
  String get registerDevicePickTitle => 'Choose a register';

  @override
  String get registerDeviceNoRegisters =>
      'No registers are available to assign.';

  @override
  String get registerDeviceInUseTag => 'shift in progress';

  @override
  String registerDeviceConfirmAssignTitle(String register) {
    return 'Assign this POS to $register?';
  }

  @override
  String get registerDeviceConfirmAssignBody =>
      'This device will use this Register for Shift and payment operations.';

  @override
  String get registerDeviceConfirmAssignAction => 'Assign';

  @override
  String get registerDeviceConfirmChangeTitle => 'Change Register assignment?';

  @override
  String registerDeviceConfirmChangeBody(String current, String next) {
    return 'Current:\n$current\n\nNew:\n$next\n\nThe new Register will be used for future Shift and payment operations.';
  }

  @override
  String get registerDeviceConfirmChangeAction => 'Change Register';

  @override
  String get registerDeviceConfirmRemoveTitle =>
      'Remove this Register assignment?';

  @override
  String get registerDeviceConfirmRemoveBody =>
      'This POS will no longer have a Register assigned.';

  @override
  String get registerDeviceConfirmRemoveAction => 'Remove Assignment';

  @override
  String get registerDeviceAssigned => 'Register assigned';

  @override
  String get registerDeviceChanged => 'Register changed';

  @override
  String get registerDeviceRemoved => 'Assignment removed';

  @override
  String get registerDeviceErrForbidden =>
      'You do not have permission to change this POS Register.';

  @override
  String get registerDeviceErrActiveShift =>
      'This Register cannot be changed while its Shift is active (open or waiting for manager approval). Close or approve the current Shift first, then try again.';

  @override
  String get registerDeviceErrAlreadyAssigned =>
      'This Register is already assigned to another POS device.';

  @override
  String get registerDeviceErrInactive =>
      'This Register is inactive and cannot be assigned.';

  @override
  String get registerDeviceErrMismatch =>
      'The POS Register assignment has changed. The current assignment has been refreshed.';

  @override
  String get registerDeviceErrNotFound =>
      'The device or register was not found. Refresh and try again.';

  @override
  String get registerDeviceErrNetwork =>
      'Could not reach the server. Check the connection and try again.';

  @override
  String get registerDeviceErrServer =>
      'The server could not complete the request. Try again later.';

  @override
  String registerDeviceErrOther(String error) {
    return 'Could not change the register: $error';
  }

  @override
  String get registerDeviceLoadFailed =>
      'Could not load the register information.';

  @override
  String get registerDeviceForceUnbind => 'Force Unbind';

  @override
  String get registerDeviceForceUnbinding => 'Unbinding...';

  @override
  String get registerDeviceForceUnbindTitle => 'Force unbind the other device?';

  @override
  String get registerDeviceForceUnbindBody =>
      'The POS device that currently holds this Register will lose it and must be assigned a Register again. This POS will then be assigned to the Register.';

  @override
  String get registerDeviceForceUnbindAction => 'Force Unbind';

  @override
  String shiftScreenCashier(String name) {
    return 'Cashier: $name';
  }

  @override
  String shiftScreenCounted(String amount) {
    return 'Counted cash: $amount';
  }

  @override
  String get shiftScreenStatusOpen => 'Status: Open';

  @override
  String get shiftScreenPendingTitle => 'Pending Manager Approval';

  @override
  String get shiftScreenPendingBody =>
      'This register is locked until a manager approves the count or asks for a recount.';

  @override
  String shiftScreenPendingBodyOther(String name) {
    return 'This register is locked: the shift of $name is waiting for manager approval.';
  }

  @override
  String shiftScreenClosedByLine(String name) {
    return 'Counted by $name';
  }

  @override
  String get shiftScreenCloseCountLabel => 'Actual cash counted';

  @override
  String get shiftScreenCloseEnterCount =>
      'Enter the cash you counted to see the result.';

  @override
  String get shiftScreenCloseWithinLimit =>
      'Within the allowed difference. The shift will close.';

  @override
  String shiftScreenCloseNeedsApproval(String limit) {
    return 'The difference is more than $limit. A manager must approve the count before the shift closes.';
  }

  @override
  String get shiftScreenCloseReview => 'Review';

  @override
  String get shiftScreenCloseSentForApproval =>
      'Sent for manager approval. The register stays locked until a manager decides.';

  @override
  String get shiftScreenPrintZReport => 'Print Z Report';

  @override
  String get shiftScreenClosedOk => 'Shift closed';

  @override
  String get shiftApprovalsTitle => 'Waiting for approval';

  @override
  String get shiftApprovalsEmpty => 'No shifts are waiting for approval.';

  @override
  String get shiftApprovalsLoadFailed =>
      'Could not load the shifts waiting for approval.';

  @override
  String shiftApprovalShiftLine(String id, String cashier, String register) {
    return 'Shift #$id · $cashier · $register';
  }

  @override
  String shiftApprovalFigures(
      String expected, String counted, String variance) {
    return 'Expected $expected · Counted $counted · Difference $variance';
  }

  @override
  String get shiftApprovalApprove => 'Approve';

  @override
  String get shiftApprovalReject => 'Request recount';

  @override
  String get shiftApprovalApproveTitle => 'Approve this count?';

  @override
  String shiftApprovalApproveBody(
      String counted, String expected, String variance) {
    return 'The shift will close with the counted cash of $counted (expected $expected, difference $variance).';
  }

  @override
  String get shiftApprovalRejectTitle => 'Send back for a recount?';

  @override
  String get shiftApprovalRejectBody =>
      'The shift reopens so the cashier can count the drawer again.';

  @override
  String get shiftApprovalReasonLabel => 'Reason (required)';

  @override
  String get shiftApprovalNoteLabel => 'Note (optional)';

  @override
  String get shiftApprovalManagerEmail => 'Manager e-mail';

  @override
  String get shiftScreenForceCloseShift => 'Force Close Shift';

  @override
  String shiftForceCloseBody(String cashier) {
    return 'You are closing $cashier\'s shift on their behalf. Count the drawer, give a reason and confirm with your manager password. This is recorded in the audit log.';
  }

  @override
  String get shiftForceCloseReasonLabel => 'Reason (required)';

  @override
  String get shiftForceCloseNotAllowed =>
      'You do not have permission to force close this shift.';

  @override
  String get shiftForceCloseNoLongerActive =>
      'This shift is no longer open - it was closed or changed in the meantime. The screen has been refreshed.';

  @override
  String get shiftForceCloseDone => 'Shift force closed';

  @override
  String get xReportTitle => 'X Report';

  @override
  String get xReportReadOnlyBadge => 'READ ONLY';

  @override
  String get xReportReadOnlyNote =>
      'A snapshot of the current shift. Viewing it does not close the shift or change any figure.';

  @override
  String get xReportHubSubtitle =>
      'Read-only snapshot of the current shift on this register';

  @override
  String xReportShiftNumber(String id) {
    return 'Shift #$id';
  }

  @override
  String get xReportStore => 'Store';

  @override
  String get xReportRegister => 'Register';

  @override
  String get xReportCashier => 'Cashier';

  @override
  String get xReportOpenedAt => 'Opened at';

  @override
  String get xReportStatus => 'Status';

  @override
  String get xReportStatusOpen => 'Open';

  @override
  String get xReportStatusPending => 'Waiting for manager approval';

  @override
  String get xReportStatusClosed => 'Closed';

  @override
  String xReportUpdatedAt(String time) {
    return 'Updated $time';
  }

  @override
  String get xReportCashDrawer => 'Cash Drawer';

  @override
  String get xReportOpeningCash => 'Opening cash';

  @override
  String get xReportCashSales => 'Cash sales';

  @override
  String get xReportCashRepayments => 'Cash repayments';

  @override
  String get xReportCashRefunds => 'Cash refunds';

  @override
  String get xReportCashIn => 'Cash in';

  @override
  String get xReportPaidIn => 'Paid in';

  @override
  String get xReportCashOut => 'Cash out';

  @override
  String get xReportPaidOut => 'Paid out';

  @override
  String get xReportExpectedCash => 'Expected cash';

  @override
  String get xReportCountedCash => 'Counted cash';

  @override
  String get xReportVariance => 'Variance';

  @override
  String get xReportSales => 'Sales';

  @override
  String get xReportSalesCount => 'Sales count';

  @override
  String get xReportGrossSales => 'Gross sales';

  @override
  String get xReportDiscounts => 'Discounts';

  @override
  String get xReportTax => 'Tax';

  @override
  String get xReportNetSales => 'Net sales';

  @override
  String xReportCreditSales(String count) {
    return 'Credit sales (not cash received): $count';
  }

  @override
  String get xReportRefundedSales => 'Sales refunded or partly refunded';

  @override
  String get xReportCreditReturns => 'Credit returns already deducted';

  @override
  String get xReportPayments => 'Payments';

  @override
  String get xReportPaymentsNote =>
      'Money received by this shift, not including credit repayments.';

  @override
  String get xReportNoPayments => 'No payments received yet';

  @override
  String get xReportRefunds => 'Refunds';

  @override
  String get xReportRefundsNote =>
      'Cash refunds reduce expected cash. Non-cash refunds do not.';

  @override
  String get xReportNonCashRefunds => 'Non-cash refunds';

  @override
  String get xReportTotalRefunds => 'Total refunds';

  @override
  String get xReportNoRefunds => 'No refunds';

  @override
  String get xReportRepayments => 'Repayments';

  @override
  String get xReportRepaymentsNote =>
      'Credit repayments received by this shift, shown apart from sales payments.';

  @override
  String get xReportNonCashRepayments => 'Non-cash repayments';

  @override
  String get xReportTotalRepayments => 'Total repayments';

  @override
  String get xReportNoRepayments => 'No repayments';

  @override
  String get xReportTotal => 'Total';

  @override
  String get xReportNoActiveShift =>
      'No active shift is available for this register.';

  @override
  String get xReportPermissionDenied =>
      'You do not have permission to view the X Report.';

  @override
  String xReportLoadFailed(String error) {
    return 'Failed to load X Report: $error';
  }

  @override
  String get xReportMalformed =>
      'The server sent an incomplete X Report, so nothing is shown instead of wrong numbers.';

  @override
  String get xReportShowingPrevious => 'Showing the last report loaded.';

  @override
  String get xReportPrint80 => 'Print 80mm';

  @override
  String get xReportPrintA4 => 'Print A4';

  @override
  String get xReportPrinting => 'Printing…';

  @override
  String xReportPrintFailed(String error) {
    return 'Print failed: $error';
  }

  @override
  String get xReportAmount => 'Amount';

  @override
  String get xReportItem => 'Item';

  @override
  String get shiftApprovalManagerPassword => 'Manager password';

  @override
  String get shiftApprovalApproved => 'Shift approved and closed';

  @override
  String get shiftApprovalRejected => 'Shift reopened for a recount';

  @override
  String shiftApprovalFailed(String error) {
    return 'Could not complete: $error';
  }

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
  String get reportsHubDailyReportTitle => 'Daily Report';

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
      Object page, Object totalPages, Object total) {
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
  String get inventoryStoreUnboundTitle =>
      'This device is not assigned to a register';

  @override
  String get inventoryStoreUnboundMessage =>
      'Inventory belongs to a store, and this POS gets its store from its register. Ask a system administrator to assign this device to an active register, then try again.';

  @override
  String get inventoryStoreErrorTitle => 'Couldn\'t load this device\'s store';

  @override
  String inventoryStoreBanner(String name) {
    return 'Store: $name';
  }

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
  String get cogsCostUnknown => 'Cost not recorded';

  @override
  String get cogsProfit => 'Profit';

  @override
  String get cogsReturned => 'returned';

  @override
  String get cogsRevenue => 'Revenue';

  @override
  String get cogsUnitCost => 'Unit cost';

  @override
  String get costBasisBilled => 'Billed';

  @override
  String get costBasisHint =>
      'Billed = what suppliers invoiced. Received = goods that arrived. Only one is counted.';

  @override
  String get costBasisLabel => 'Supplier cost counted as';

  @override
  String get costBasisReceived => 'Received';

  @override
  String get financeAddExpense => 'Add expense';

  @override
  String get financeAddIncome => 'Add other income';

  @override
  String get financeAmount => 'Amount';

  @override
  String get financeCategory => 'Category';

  @override
  String get financeCategoryNameEn => 'Name (English)';

  @override
  String get financeCategoryNameKm => 'Name (Khmer)';

  @override
  String financeCount(int count) {
    return '$count entries';
  }

  @override
  String get financeDate => 'Date';

  @override
  String financeDeleteMessage(String item) {
    return '$item will be removed from the list and the reports.';
  }

  @override
  String get financeDeleteTitle => 'Delete this entry?';

  @override
  String get financeDeleted => 'Deleted';

  @override
  String get financeDescription => 'Description';

  @override
  String get financeEditExpense => 'Edit expense';

  @override
  String get financeEditIncome => 'Edit other income';

  @override
  String get financeExpensesTitle => 'Expenses';

  @override
  String get financeInvalidAmount => 'Enter an amount';

  @override
  String get financeNewCategory => 'New category';

  @override
  String get financeNoCategories => 'Add a category first';

  @override
  String get financeNoEntries => 'Nothing recorded for this period';

  @override
  String get financeNote => 'Note';

  @override
  String get financeOtherIncomeTitle => 'Other income';

  @override
  String get financePayer => 'Received from';

  @override
  String get financePaymentMethod => 'Payment method';

  @override
  String get financeReference => 'Reference';

  @override
  String get financeRequired => 'Required';

  @override
  String get financeSaved => 'Saved';

  @override
  String get financeStatusDraft => 'Draft';

  @override
  String get financeTotal => 'Total';

  @override
  String get incomeByChannel => 'By channel';

  @override
  String get incomeCashReceived => 'Cash received on these sales';

  @override
  String get incomeChannelOther => 'Other income';

  @override
  String get incomeChannelPOS => 'POS';

  @override
  String get incomeChannelQR => 'QR menu';

  @override
  String get incomeChannelWaiter => 'Waiter';

  @override
  String get incomeCollectionsTitle =>
      'Customer cash received (by payment date)';

  @override
  String get incomeCreditRepayments => 'Credit repayments — cash, not income';

  @override
  String get incomeCreditSales =>
      'Credit sales this period (already in revenue)';

  @override
  String get incomeEntries => 'Entries';

  @override
  String get incomeImmediatePayments => 'Paid at the time of sale';

  @override
  String get incomeNetCash => 'Net cash from customers';

  @override
  String get incomeNote =>
      'Revenue is counted when the sale is made. A customer paying a credit sale later is cash received, not new revenue. Tax is not revenue.';

  @override
  String get incomeOwed => 'Still owed by customers';

  @override
  String get incomeReceivableNow => 'Customers owe now';

  @override
  String get incomeRefundsPaid => 'Refunds paid out';

  @override
  String get profitByDay => 'By day';

  @override
  String get profitCogs => 'Cost of goods sold';

  @override
  String profitCostIncomplete(int count, String amount) {
    return '$count sale lines have no recorded cost, so cost of goods sold is incomplete and gross profit is overstated by up to $amount.';
  }

  @override
  String get profitCostNote =>
      'Cost of goods sold is the weighted-average cost frozen on each sale line when it was sold. Buying stock is not a cost until it is sold.';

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
  String get profitEmployeeExpenses => 'Employee expenses';

  @override
  String get profitExpenses => 'Operating expenses';

  @override
  String get profitExpensesByCategory => 'Expenses by category';

  @override
  String get profitExpensesRecorded => 'Recorded expenses';

  @override
  String get profitGrossMargin => 'Gross margin';

  @override
  String get profitGrossProfit => 'Gross profit';

  @override
  String get profitNetMargin => 'Net margin';

  @override
  String get profitNetProfit => 'Net profit';

  @override
  String get profitNoData => 'Nothing recorded for this period';

  @override
  String get profitOtherIncome => 'Other income';

  @override
  String get profitPayroll => 'Payroll';

  @override
  String get profitRefunds => 'Refunds';

  @override
  String get profitSalesRevenue => 'Sales revenue';

  @override
  String get profitSupplierCost => 'Supplier cost';

  @override
  String get profitTaxMemo => 'Tax collected (not revenue)';

  @override
  String get profitTotalIncome => 'Total income';

  @override
  String get purchaseCostBilled => 'Billed';

  @override
  String get purchaseCostByDay => 'By day';

  @override
  String get purchaseCostBySupplier => 'By supplier';

  @override
  String get purchaseCostCounted => 'Counted as cost';

  @override
  String get purchaseCostOutstanding => 'Outstanding';

  @override
  String get purchaseCostPaid => 'Paid';

  @override
  String get purchaseCostSupplier => 'Supplier';

  @override
  String get purchaseCostSupplierTotal => 'Supplier total';

  @override
  String get purchaseCostTotal => 'Total purchase cost';

  @override
  String get reportsCogsTitle => 'Cost of goods sold';

  @override
  String get reportsIncomeTitle => 'Income';

  @override
  String get reportsProfitLossTitle => 'Profit & Loss';

  @override
  String get reportsPurchaseCostTitle => 'Purchase Cost';

  @override
  String get customerManagementReturnedGoods => 'Goods returned';

  @override
  String get financeMenuGroup => 'Profit & costs';

  @override
  String get reportsHubProfitCostSection => 'Profit & Costs';

  @override
  String get reportsPurchaseCostSubtitle =>
      'What purchasing cost, by supplier and by day';

  @override
  String get reportsProfitLossSubtitle =>
      'Income, costs and profit for a period';

  @override
  String get reportsIncomeSubtitle =>
      'Sales revenue and other income, kept apart';

  @override
  String get reportsCogsSubtitle =>
      'What the items you sold cost, from each sale\'s own cost';

  @override
  String get financeExpensesSubtitle =>
      'Rent, electricity, salaries, marketing and other costs';

  @override
  String get financeOtherIncomeSubtitle => 'Money earned outside sales';

  @override
  String get profitMargin => 'Margin';

  @override
  String get creditCollectionTitle => 'Collect customer payment';

  @override
  String get creditCollectionAmount => 'Amount received';

  @override
  String get creditCollectionPayAll => 'All';

  @override
  String get creditCollectionNote =>
      'Cash received against existing debt, oldest first. It is not new sales income.';

  @override
  String get creditCollectionAppliedTitle => 'How it will be applied';

  @override
  String get creditCollectionOpeningBalance => 'Opening balance';

  @override
  String get creditCollectionAfter => 'Owed afterwards';

  @override
  String get creditCollectionConfirm => 'Collect';

  @override
  String creditCollectionExceeds(String amount) {
    return 'More than the customer owes ($amount)';
  }

  @override
  String get creditCollectionDone => 'Payment collected';

  @override
  String get creditCollectionButton => 'Collect payment';

  @override
  String get financeStatus => 'Status';

  @override
  String get zReportTitle => 'Z Report';

  @override
  String get zReportHubSubtitle => 'Final, stored report of a closed shift';

  @override
  String get zReportFinalBadge => 'FINAL';

  @override
  String get zReportFinalTitle => 'FINAL SHIFT REPORT';

  @override
  String get zReportFinalNote =>
      'Final and unchangeable. These figures were frozen when the shift was finalized.';

  @override
  String get zReportNumber => 'Report number';

  @override
  String get zReportClosedAt => 'Closed at';

  @override
  String get zReportFinalizedAt => 'Finalized at';

  @override
  String get zReportCountedAt => 'Counted at';

  @override
  String get zReportClosure => 'Closure';

  @override
  String get zReportClosedBy => 'Closed by';

  @override
  String get zReportApprovedBy => 'Approved by';

  @override
  String get zReportApprovedAt => 'Approved at';

  @override
  String get zReportApprovalNote => 'Approval note';

  @override
  String get zReportClosePath => 'Close path';

  @override
  String get zReportPathCashierClose => 'Cashier close';

  @override
  String get zReportPathManagerClose => 'Manager close';

  @override
  String get zReportPathApprovedAfterPending => 'Approved after pending';

  @override
  String get zReportPathForceClose => 'Force close';

  @override
  String get zReportVarianceOverThreshold => 'Variance was over the threshold';

  @override
  String get zReportForceClosedBy => 'Force closed by';

  @override
  String get zReportAuthorisedBy => 'Authorised by';

  @override
  String get zReportForceReason => 'Reason';

  @override
  String get zReportFiguresBasis => 'Figures basis';

  @override
  String get zReportBasisCashierCount => 'Counted at cashier close';

  @override
  String get zReportBasisClose => 'Captured at direct shift close';

  @override
  String get zReportBasisFallback => 'Captured using approval-time fallback';

  @override
  String get zReportOpenItems => 'OPEN ITEMS AT CLOSE';

  @override
  String get zReportOpenItemsNote =>
      'Frozen at the cashier\'s count. Not the current state.';

  @override
  String get zReportHeldTickets => 'Held tickets';

  @override
  String get zReportInProgress => 'In progress';

  @override
  String get zReportOutstandingCredit => 'Outstanding credit';

  @override
  String get zReportCashReconciliation => 'Cash reconciliation';

  @override
  String get zReportReconciled => 'Reconciled';

  @override
  String get zReportNotReconciled => 'Not reconciled';

  @override
  String get zReportNotFinalizedTitle => 'Z Report not available';

  @override
  String get zReportNotFinalized => 'This shift has not been finalized yet.';

  @override
  String get zReportNotFound => 'Z Report not found for this shift.';

  @override
  String get zReportPermissionDenied =>
      'You do not have permission to view this Z Report.';

  @override
  String get zReportLoadFailed => 'Unable to load Z Report.\nPlease try again.';

  @override
  String get zReportMalformed =>
      'The server sent an incomplete Z Report, so nothing is shown instead of wrong numbers.';

  @override
  String get zReportShowingPrevious => 'Showing the last report loaded.';

  @override
  String get zReportSelectTitle => 'Z Report - choose a shift';

  @override
  String get zReportSelectHint => 'Only closed shifts have a Z Report.';

  @override
  String get zReportSelectEmpty => 'No finalized shifts yet';

  @override
  String get zReportListLoadFailed =>
      'Unable to load the list of Z Reports.\nPlease try again.';

  @override
  String get zReportListPermissionDenied =>
      'You do not have permission to list Z Reports.';

  @override
  String get zReportPrintFooter => 'FINAL Z REPORT';

  @override
  String dailyReportBusinessDay(Object date) {
    return 'Business Day: $date';
  }

  @override
  String get dailyReportLiveNote =>
      'Live business-day report. Figures follow the activity recorded on this date.';

  @override
  String get dailyReportLoading => 'Loading Daily Report...';

  @override
  String get dailyReportLoadFailed =>
      'The Daily Report could not be loaded.\nPlease try again.';

  @override
  String get dailyReportPermissionDenied =>
      'You do not have permission to view reports.';

  @override
  String get dailyReportMalformed =>
      'The server sent a Daily Report this app cannot read.';

  @override
  String get dailyReportEmpty => 'No business activity for this date.';

  @override
  String get dailyReportFilterDate => 'Date';

  @override
  String get dailyReportFilterStore => 'Store';

  @override
  String get dailyReportFilterRegister => 'Register';

  @override
  String get dailyReportFilterShift => 'Shift';

  @override
  String get dailyReportFilterMethod => 'Payment method';

  @override
  String get dailyReportFilterAll => 'All';

  @override
  String get dailyReportSummary => 'Summary';

  @override
  String get dailyReportSalesSection => 'Sales';

  @override
  String get dailyReportTotalSales => 'Total Sales (incl. tax)';

  @override
  String get dailyReportBeforeTax => 'Before Tax';

  @override
  String get dailyReportTax => 'Tax';

  @override
  String get dailyReportDiscounts => 'Discounts';

  @override
  String get dailyReportGrossSales => 'Gross Sales';

  @override
  String get dailyReportCharges => 'Charges';

  @override
  String get dailyReportSalesCount => 'Sales count';

  @override
  String get dailyReportCreditSales => 'Credit Sales';

  @override
  String get dailyReportSalesNotFiltered =>
      'All sales - not filtered by payment method';

  @override
  String get dailyReportPayments => 'Payments Received';

  @override
  String get dailyReportRefunds => 'Refunds';

  @override
  String get dailyReportRefundsHint => 'Money paid back to customers';

  @override
  String get dailyReportRepayments => 'Customer Repayments';

  @override
  String get dailyReportRepaymentsHint =>
      'Credit repayments received on this date';

  @override
  String get dailyReportCash => 'Cash';

  @override
  String get dailyReportNonCash => 'Non-cash';

  @override
  String get dailyReportTotal => 'Total';

  @override
  String get dailyReportNoneRecorded => 'None recorded';

  @override
  String get dailyReportCashMovement => 'Cash Movement';

  @override
  String get dailyReportSaleCash => 'Cash sales';

  @override
  String get dailyReportCashRepayments => 'Cash repayments';

  @override
  String get dailyReportCashRefunds => 'Cash refunds';

  @override
  String get dailyReportCashIn => 'Cash in';

  @override
  String get dailyReportPaidIn => 'Paid in';

  @override
  String get dailyReportCashOut => 'Cash out';

  @override
  String get dailyReportPaidOut => 'Paid out';

  @override
  String get dailyReportNetMovement => 'Net cash movement';

  @override
  String get dailyReportCashMovementPaymentOnly => 'Cash payment events only';

  @override
  String get dailyReportCashMovementEmpty =>
      'No cash movement applies to this payment method';

  @override
  String get dailyReportCreditReturns => 'Credit Returns';

  @override
  String get dailyReportCreditReturnsNotFiltered =>
      'All credit returns - not filtered by payment method';

  @override
  String get dailyReportReturned => 'Returned';

  @override
  String get dailyReportReturnedTax => 'Returned tax';

  @override
  String get dailyReportCashRefunded => 'Cash refunded';

  @override
  String get dailyReportIncludedInRefunds =>
      'Included in Refunds - not an additional outflow';

  @override
  String get dailyReportSourceLive => 'Live';

  @override
  String get dailyReportSourceAudit => 'Historical audit backfill';

  @override
  String get dailyReportSourceUndated => 'Historical date fallback';

  @override
  String dailyReportSourceOther(Object source) {
    return 'Other source: $source';
  }

  @override
  String get dailyReportPrecisionExact => 'Exact date';

  @override
  String get dailyReportPrecisionFallback =>
      'Shown on the sale\'s day - the real return date is unknown';

  @override
  String get dailyReportPrecisionUnknown => 'Date precision unknown';

  @override
  String get dailyReportLateCompletions => 'Late Completions';

  @override
  String get dailyReportLateHint =>
      'Completed after the originating shift was closed.';

  @override
  String dailyReportLateCount(Object count) {
    return '$count sales';
  }

  @override
  String get dailyReportUnassigned => 'Unassigned / Legacy';

  @override
  String get dailyReportUnassignedIncluded =>
      'Records with no shift. Included in the totals above.';

  @override
  String get dailyReportUnassignedOutside =>
      'Outside selected scope - not included in the totals above.';

  @override
  String get dailyReportShifts => 'Shifts';

  @override
  String dailyReportShiftTitle(Object id) {
    return 'Shift #$id';
  }

  @override
  String get dailyReportShiftsNoRegister => 'Shifts without a register';

  @override
  String dailyReportOpenedBy(Object name) {
    return 'Opened by $name';
  }

  @override
  String get dailyReportAppearsActivity => 'Had activity';

  @override
  String get dailyReportAppearsOpened => 'Opened this day';

  @override
  String get dailyReportAppearsClosed => 'Closed this day';

  @override
  String get dailyReportAppearsApproved => 'Approved this day';

  @override
  String get dailyReportAppearsCounted => 'Counted this day';

  @override
  String get dailyReportSpansDates => 'Spans several dates';

  @override
  String get dailyReportDateSlice => 'Figures are this date\'s slice only';

  @override
  String get dailyReportReconciliation => 'Shift Reconciliation';

  @override
  String get dailyReportReconciliationHint =>
      'Drawer count facts. Not part of the daily totals.';

  @override
  String get dailyReportOpeningCash => 'Opening cash';

  @override
  String get dailyReportCountedCash => 'Counted cash';

  @override
  String get dailyReportExpectedCash => 'Expected cash';

  @override
  String get dailyReportVariance => 'Variance';

  @override
  String get dailyReportCountedAt => 'Counted at';

  @override
  String get dailyReportZReport => 'Z Report';

  @override
  String get dailyReportReconLive => 'Live (shift still open)';

  @override
  String get dailyReportReconPending => 'Pending approval (frozen count)';

  @override
  String get dailyReportReconFinal => 'Final (Z Report)';

  @override
  String get dailyReportReconStored => 'Stored shift figures';

  @override
  String get dailyReportPickDate => 'Change date';

  @override
  String get dailyReportExportCsv => 'Export CSV';

  @override
  String get dailyReportExportPdf => 'Export PDF';

  @override
  String get dailyReportExporting => 'Exporting...';

  @override
  String dailyReportExportSaved(Object path) {
    return 'Saved to $path';
  }

  @override
  String get dailyReportExportPdfDone => 'The PDF was saved or shared.';

  @override
  String get dailyReportExportNotCompleted => 'The export was not completed.';

  @override
  String dailyReportExportFailed(Object error) {
    return 'Export failed: $error';
  }

  @override
  String get dailyReportExportUnsupported =>
      'Saving files is not supported on this device.';

  @override
  String get dailyReportAllStores => 'All Stores';

  @override
  String get dailyReportAllRegisters => 'All Registers';

  @override
  String get dailyReportAllShifts => 'All Shifts';

  @override
  String get dailyReportCsvMetric => 'Metric';

  @override
  String get dailyReportCsvMethod => 'Method';

  @override
  String get dailyReportCsvCount => 'Count';

  @override
  String get dailyReportCsvValue => 'Value';

  @override
  String get dailyReportCsvSource => 'Source';

  @override
  String get dailyReportCsvDatePrecision => 'Date precision';

  @override
  String get dailyReportCsvAccountingNote => 'Accounting note';

  @override
  String get dailyReportCsvIncludedInRefundsFlag => 'Included in refunds';

  @override
  String get dailyReportCsvAdditionalOutflowFlag => 'Additional cash outflow';

  @override
  String get dailyReportCsvScope => 'Scope';

  @override
  String get dailyReportCsvIncludedInTotals => 'Included in totals';

  @override
  String get dailyReportCsvAppearsBecause => 'Appears because';

  @override
  String get dailyReportCsvSpansDates => 'Spans dates';

  @override
  String get dailyReportCsvDateSlice => 'Date slice';

  @override
  String get dailyReportCsvStatus => 'Status';

  @override
  String get dailyReportCsvBasis => 'Basis';

  @override
  String get dailyReportCsvCompletedAfterClose => 'Completed after shift close';

  @override
  String get dailyReportCsvNotPartOfTotals => 'NOT PART OF DAILY TOTALS';

  @override
  String get dailyReportCsvCurrency => 'Currency';

  @override
  String get dailyReportCsvTimezone => 'Timezone';

  @override
  String get dailyReportCsvBusinessDay => 'Business Day';

  @override
  String get dailyReportCsvOpenedBy => 'Opened by';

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
  String get storesRegistersTitle => 'Stores & Registers';

  @override
  String get storesRegistersSettingsSubtitle =>
      'Create and edit stores and registers';

  @override
  String get storesRegistersNotAllowed =>
      'Only a system administrator can manage stores and registers.';

  @override
  String get storesRegistersAddStore => 'Add store';

  @override
  String get storesRegistersEditStore => 'Edit store';

  @override
  String get storesRegistersAddRegister => 'Add register';

  @override
  String get storesRegistersEditRegister => 'Edit register';

  @override
  String get storesRegistersName => 'Name *';

  @override
  String get storesRegistersAddress => 'Address';

  @override
  String get storesRegistersPhone => 'Phone';

  @override
  String get storesRegistersCode => 'Code *';

  @override
  String get storesRegistersCodeHint => 'For example REG1';

  @override
  String get storesRegistersRequired => 'Required';

  @override
  String get storesRegistersNoStores => 'No stores yet. Add the first store.';

  @override
  String get storesRegistersNoRegisters => 'No registers in this store yet.';

  @override
  String get storesRegistersActive => 'Active';

  @override
  String get storesRegistersInUse => 'shift in progress';

  @override
  String get storesRegistersSaved => 'Saved';

  @override
  String get storesRegistersLoadFailed =>
      'Could not load stores and registers.';

  @override
  String get storesRegistersForbidden =>
      'You do not have permission to do this.';

  @override
  String storesRegistersSaveFailed(String detail) {
    return 'Could not save: $detail';
  }

  @override
  String get storesRegistersUnbindAll => 'Unbind all devices';

  @override
  String storesRegistersUnbindAllTitle(String store) {
    return 'Unbind all devices in $store?';
  }

  @override
  String get storesRegistersUnbindAllBody =>
      'Every POS device in this store will lose its register and must be assigned one again before it can sell. This cannot be undone.\n\nIt is refused, and nothing is unbound, while any register in this store has an open shift or one waiting for manager approval. Close or approve those shifts first.';

  @override
  String get storesRegistersUnbindAllAction => 'Unbind all';

  @override
  String storesRegistersUnbindAllDone(int count) {
    return 'Devices unbound: $count';
  }

  @override
  String storesRegistersUnbindAllFailed(String detail) {
    return 'Could not unbind devices: $detail';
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
  String get storePickerTitle => 'Select a store';

  @override
  String get storePickerMessage =>
      'Choose the store you are working in. Stock and reports are for this store.';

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
  String get dailyCloseTitle => 'Store daily close';

  @override
  String get dailyCloseDate => 'Date';

  @override
  String get dailyCloseShifts => 'Shifts closed';

  @override
  String get dailyCloseZReports => 'Z Reports';

  @override
  String get dailyCloseVoids => 'Voids';

  @override
  String get dailyCloseNoShifts => 'No shift was closed on this day.';

  @override
  String get dailyCloseLoadFailed => 'Could not load the daily close.';

  @override
  String get dailyCloseNote =>
      'Added up from the Z Reports of this store\'s shifts';

  @override
  String get dailyCloseAddress => 'Address';

  @override
  String get dailyClosePhone => 'Phone';

  @override
  String get settingsCatAccountTitle => 'My account';

  @override
  String get settingsCatAccountSubtitle =>
      'Your profile, password and sign-out';

  @override
  String get settingsCatGeneralTitle => 'General';

  @override
  String get settingsCatGeneralSubtitle =>
      'Language, default currency, shifts and appearance';

  @override
  String get settingsCatBusinessTitle => 'Business & Tax';

  @override
  String get settingsCatBusinessSubtitle =>
      'Company profile, logo, contact details and tax';

  @override
  String get settingsCatPaymentsTitle => 'Payments & Currency';

  @override
  String get settingsCatPaymentsSubtitle =>
      'Payment methods, currencies and exchange rates';

  @override
  String get settingsCatHardwareTitle => 'Printers & Hardware';

  @override
  String get settingsCatHardwareSubtitle =>
      'Receipt printers (USB, Bluetooth, Wi-Fi), paper size and test print';

  @override
  String get settingsCatNetworkTitle => 'Network & Sync';

  @override
  String get settingsCatNetworkSubtitle =>
      'Pairing server address for customer and kitchen screens';

  @override
  String get settingsCatPosTitle => 'POS, Stores & Rewards';

  @override
  String get settingsCatPosSubtitle =>
      'POS options, register devices, stores and rewards';

  @override
  String get storeContextSelectTitle => 'Select a store';

  @override
  String get storeSwitcherAllStores => 'All stores';

  @override
  String get storeBadgeFixedTooltip => 'Store is fixed for your account';

  @override
  String get storeRegisterBadgeNoRegister => 'No Register';

  @override
  String get ownerEodTitle => 'Owner end of day';

  @override
  String get ownerEodRun => 'Run end of day';

  @override
  String ownerEodRunConfirm(String date) {
    return 'Run the end of day for $date? This saves the day\'s figures.';
  }

  @override
  String get ownerEodRunDone => 'End of day saved';

  @override
  String get ownerEodDate => 'Date';

  @override
  String get ownerEodNetSales => 'Net sales';

  @override
  String get ownerEodCashCollected => 'Cash collected';

  @override
  String get ownerEodNewCredit => 'New credit';

  @override
  String get ownerEodArBalance => 'Receivables balance';

  @override
  String get ownerEodOverdue => 'Overdue over 30 days';

  @override
  String get ownerEodSalesCount => 'Sales';

  @override
  String get ownerEodPaymentsCount => 'Payments';

  @override
  String get ownerEodCollections => 'Collected by payment method';

  @override
  String get ownerEodAging => 'Receivables aging';

  @override
  String get ownerEodCustomerCredit => 'Customer credit';

  @override
  String get ownerEodInvoices => 'Open invoices';

  @override
  String get ownerEodSnapshot => 'Saved end of day';

  @override
  String get ownerEodLive => 'Live figures (not yet run)';

  @override
  String get ownerEodNoData => 'Nothing for this day';

  @override
  String ownerEodInvoiceCount(String count) {
    return '$count invoices';
  }

  @override
  String ownerEodDaysOutstanding(String days) {
    return '$days days';
  }

  @override
  String terminalStoreMismatch(String terminalStore, String activeStore) {
    return 'Terminal is bound to $terminalStore. Cannot process checkout for $activeStore.';
  }

  @override
  String get storeSwitchDiscardTitle => 'Discard Cart?';

  @override
  String get storeSwitchDiscardMessage =>
      'Switching stores will clear the current cart items. Do you want to proceed?';

  @override
  String get storeSwitchDiscardConfirm => 'Discard & Switch';

  @override
  String get createEmployeeAddNewPosition => 'Add new position…';

  @override
  String get createEmployeeAddNewDepartment => 'Add new department…';

  @override
  String get createEmployeeNewPositionTitle => 'New position';

  @override
  String get createEmployeeNewDepartmentTitle => 'New department';

  @override
  String get createEmployeePositionDepartmentLabel => 'Department (optional)';

  @override
  String get storeAssignmentLabel => 'Store Assignment';

  @override
  String get storeAssignmentChoose => 'Choose a store';

  @override
  String get storeAssignmentNone => 'No store';

  @override
  String storeAssignmentSaveFailed(String error) {
    return 'Saved, but the store assignment failed: $error';
  }

  @override
  String employeeAssignedStore(String name) {
    return 'Assigned Store: $name';
  }

  @override
  String get storeSettingThemeColor => 'Theme Color';

  @override
  String get storeSettingColorCustom => 'Custom';

  @override
  String get storeSettingColorHint => 'Hex colour, e.g. #00897B';

  @override
  String get storeSettingColorInvalid =>
      'Enter a colour like #00897B (six hex digits).';

  @override
  String get storeSettingColorTeal => 'Teal';

  @override
  String get storeSettingColorBlue => 'Blue';

  @override
  String get storeSettingColorRed => 'Red';

  @override
  String get storeSettingColorOrange => 'Orange';

  @override
  String get storeSettingColorPurple => 'Purple';

  @override
  String get storeSettingColorDark => 'Dark';

  @override
  String get settingsCatStoreProfileTitle => 'Store profile';

  @override
  String get settingsCatStoreProfileSubtitle =>
      'Name, address, phone and tax line printed for your store';

  @override
  String get settingsStoreProfile => 'Store profile';

  @override
  String settingsStoreOnlyHint(String name) {
    return 'These settings apply to your store only: $name';
  }

  @override
  String get settingsNoStoreForSettings =>
      'No store is assigned to this account or device, so there is nothing to configure.';

  @override
  String get userPermissionsButtonTooltip => 'Permissions';

  @override
  String userPermissionsDialogTitle(String name) {
    return 'Permissions - $name';
  }

  @override
  String userPermissionsRoleHint(String roles) {
    return 'Role: $roles. You can only give permissions you have yourself.';
  }

  @override
  String get userPermissionsNoneToGive => 'You have no permissions to give.';

  @override
  String get userPermissionsGroupSale => 'Till & service';

  @override
  String get userPermissionsGroupManagement => 'Management';

  @override
  String get userPermissionsFromRole => 'From role';

  @override
  String get roleTopManagementOnlyEdit =>
      'Only Top Management can modify global role templates. Please assign individual user permissions instead.';

  @override
  String get inventoryAllStoresReadOnly =>
      'All stores - read only. Pick one store to create or change anything.';

  @override
  String permRecommendedFor(String roles) {
    return 'Recommended for $roles';
  }

  @override
  String get permInvPurchasesCreate =>
      'Create and edit purchase orders (submit, send, close)';

  @override
  String get permInvPurchasesApprove => 'Approve purchase orders';

  @override
  String get permInvPurchasesCancel => 'Cancel purchase orders';

  @override
  String get permInvPurchasesReceive => 'Receive goods';

  @override
  String get permInvPurchasesReturn => 'Return goods to a supplier';

  @override
  String get permInvTransfersCreate => 'Create transfers';

  @override
  String get permInvTransfersComplete => 'Complete transfers';

  @override
  String get permInvTransfersCancel => 'Cancel transfers';

  @override
  String get permInvAdjustmentsCreate => 'Create adjustments';

  @override
  String get permInvAdjustmentsStockIn => 'Add stock directly (stock-in)';

  @override
  String get permInvAdjustmentsConvert => 'Convert products';

  @override
  String get permInvCountsStart => 'Start a count';

  @override
  String get permInvCountsEnter => 'Enter counted quantities';

  @override
  String get permInvCountsPost => 'Post a count';

  @override
  String get permInvProductionRecipeManage => 'Manage recipes';

  @override
  String get permInvProductionCreate => 'Create production orders';

  @override
  String get permInvProductionStart => 'Start production orders';

  @override
  String get permInvProductionComplete => 'Complete production orders';

  @override
  String get permInvProductionCancel => 'Cancel production orders';

  @override
  String get permInvSuppliersManage => 'Add and edit suppliers';

  @override
  String get permInvSuppliersDelete => 'Delete suppliers';

  @override
  String get permInvDailyPurchaseManage => 'Add and edit daily purchases';

  @override
  String get permInvDailyPurchaseDelete => 'Delete daily purchases';

  @override
  String get permCatalogItemsCreate => 'Add Item';

  @override
  String get permCatalogItemsEdit => 'Edit Item';

  @override
  String get permCatalogItemsCostAdjust => 'Adjust Cost';

  @override
  String get permCatalogItemsDelete => 'Delete Item';

  @override
  String get permCatalogCategoriesCreate => 'Add Category';

  @override
  String get permCatalogCategoriesEdit => 'Edit Category';

  @override
  String get permCatalogModifiersCreate => 'Add Modifier';

  @override
  String get permCatalogModifiersEdit => 'Edit Modifier';

  @override
  String get permCatalogModifiersDelete => 'Delete Modifier';

  @override
  String get permCatalogModifiersAssign => 'Assign Modifiers to Items';

  @override
  String get permCatalogUnitsCreate => 'Add Unit';

  @override
  String get permCatalogUnitsEdit => 'Edit Unit (and switch on / off)';

  @override
  String get permCatalogDiscountsCreate => 'Add Discount';

  @override
  String get permCatalogDiscountsEdit => 'Edit Discount';

  @override
  String get permCatalogDiscountsDelete => 'Delete Discount';

  @override
  String get permCatalogPriceLists => 'Price Lists';

  @override
  String get permCatalogPriceListsManage => 'Manage Price Lists';

  @override
  String get permRoleCashiers => 'Cashiers';

  @override
  String get permRoleManagers => 'Managers';

  @override
  String get permRoleAccountants => 'Accountants';

  @override
  String get permRoleOwners => 'Owners';

  @override
  String permOpens(String items) {
    return 'Opens: $items';
  }

  @override
  String get permGroupOther => 'Other permissions';

  @override
  String get permPaymentProcess => 'Take payments';

  @override
  String get permDiscountApply => 'Give discounts at the till';

  @override
  String get permDiscountOverLimit => 'Give discounts above the limit';

  @override
  String get permPriceOverride => 'Change a price at the till';

  @override
  String get permVoidSale => 'Void a sale';

  @override
  String get permRefund => 'Refund a sale';

  @override
  String get permHeldTicketRelease => 'Release a held ticket';

  @override
  String get permKitchen => 'Kitchen and waiter orders';

  @override
  String get permDiningView => 'See dining sessions';

  @override
  String get permDiningManage => 'Manage dining sessions';

  @override
  String get permExpenseManage => 'Add and edit expenses and other income';

  @override
  String get permExpenseApprove => 'Approve expenses and other income';

  @override
  String get permEmployeeManage => 'Add and edit employees';

  @override
  String get permPayrollView => 'See payroll';

  @override
  String get permPayrollManage => 'Create, approve and pay payroll runs';

  @override
  String get permCustomerCredit => 'Customer credit';

  @override
  String get permReservationManage => 'Create and change reservations';

  @override
  String get permShiftOpen => 'Open a shift';

  @override
  String get permShiftClose => 'Close your own shift';

  @override
  String get permCashEvent => 'Cash in and cash out';

  @override
  String get permGroupPosSales => 'POS & Sales';

  @override
  String get permPosRegisterSell => 'Sell';

  @override
  String get permPosRegisterPay => 'Pay';

  @override
  String get permPosRegisterPayLater => 'Pay Later';

  @override
  String get permPosRegisterDiscount => 'Discount';

  @override
  String get permPosRegisterDiscountOverLimit => 'Discount Over Limit';

  @override
  String get permPosRegisterPriceOverride => 'Price Override';

  @override
  String get permPosReceiptsViewAll => 'View All Stores';

  @override
  String get permPosReceiptsReprintAny => 'Reprint Any Date';

  @override
  String get permPosReceiptsRefund => 'Refund';

  @override
  String get permPosReceiptsRefundApprove => 'Refund Approver';

  @override
  String get permPosReceiptsVoid => 'Void';

  @override
  String get permPosReceiptsRestore => 'Restore';

  @override
  String get navDiningTickets => 'Dining & Tickets';

  @override
  String get permDiningKitchen => 'Kitchen';

  @override
  String get permDiningTablesEdit => 'Edit / Status';

  @override
  String get permDiningTablesDelete => 'Delete';

  @override
  String get permDiningTablesQr => 'Generate QR';

  @override
  String get permDiningTablesQrRegenerate => 'Regenerate QR';

  @override
  String get permDiningTablesAssignStore => 'Assign Store';

  @override
  String get permDiningReservationsCreate => 'Create';

  @override
  String get permDiningReservationsArrive => 'Arrive / Seat';

  @override
  String get permDiningReservationsCancel => 'Cancel / No-show';

  @override
  String get permDiningTicketsRelease => 'Release Stuck Ticket';

  @override
  String get permDiningTicketsVoid => 'Void';

  @override
  String get permDiningTicketsMove => 'Move Table';

  @override
  String get permDiningTicketsSplitMerge => 'Split / Merge';

  @override
  String get permDiningTicketsCloseSession => 'Close Session';

  @override
  String get permDiningKitchenSend => 'Send to Kitchen';

  @override
  String get permDiningKitchenOperate => 'Operate / Bump';

  @override
  String get permDiningKitchenCancel => 'Cancel';

  @override
  String get permDiningKitchenDeliver => 'Mark Delivered';

  @override
  String get navShiftsCash => 'Shifts & Cash';

  @override
  String get permShiftsCurrent => 'Current Shift';

  @override
  String get permShiftsCurrentOpen => 'Open Shift';

  @override
  String get permShiftsCurrentClose => 'Close Own Shift';

  @override
  String get permShiftsCurrentForceClose => 'Force Close Others';

  @override
  String get permShiftsVarianceApprove => 'Approve Variances';

  @override
  String get permShiftsCash => 'Cash Events';

  @override
  String get permShiftsCashIn => 'Cash In / Paid In';

  @override
  String get permShiftsCashOut => 'Cash Out / Paid Out';

  @override
  String get permShiftsCashOutOverLimit => 'Cash Out Over Limit';

  @override
  String get permShiftsCashOpenDrawer => 'Open Drawer';

  @override
  String get permShiftsReportsViewAll => 'View All Cashiers';

  @override
  String get permShiftsZreportDailyClose => 'Store Daily Close';

  @override
  String get permShiftsRegisters => 'Registers & Devices';

  @override
  String get permShiftsRegistersManage => 'Manage Registers';

  @override
  String get permShiftsRegistersBindDevice => 'Bind Devices';

  @override
  String get permSettingsStoreValues => 'Store Values & Limits';

  @override
  String get permSettingsGeneralManage => 'Change General Settings';

  @override
  String get permSettingsCompanyManage => 'Edit Company Profile';

  @override
  String get permSettingsTaxManage => 'Change Tax Settings';

  @override
  String get permSettingsPaymentMethodsManage => 'Manage Payment Methods';

  @override
  String get permSettingsCurrenciesManage => 'Manage Currencies';

  @override
  String get permSettingsCurrenciesRateManage => 'Change Exchange Rates';

  @override
  String get permSettingsPrintersManage => 'Change Printer Settings';

  @override
  String get permSettingsPosManage => 'Change POS Settings';

  @override
  String get permSettingsPosSecurityManage => 'PIN, Discount Reason & Presets';

  @override
  String get permSettingsStoreManage => 'Edit Store Values';

  @override
  String get permSettingsCompanyDefaultsManage => 'Edit Company Defaults';

  @override
  String get permSettingsLimitsManage => 'Change Approval Limits';

  @override
  String get settingsNoPermissionToChange =>
      'You don\'t have permission to change this.';

  @override
  String get permGroupCustomersLoyalty => 'Customers & Loyalty';

  @override
  String get permCustomersCreditAccounts => 'Credit Accounts';

  @override
  String get permCustomersLoyaltyPoints => 'Loyalty Points';

  @override
  String get permCustomersListEdit => 'Edit Customer';

  @override
  String get permCustomersListDelete => 'Delete Customer';

  @override
  String get permCustomersCreditLimit => 'Credit Limit';

  @override
  String get permCustomersCreditHold => 'Credit Hold';

  @override
  String get permCustomersCreditCollect => 'Collect Payment';

  @override
  String get permCustomersCreditOpeningBalance => 'Opening Balance';

  @override
  String get permCustomersCreditAdjust => 'Credit/Debit Notes';

  @override
  String get permCustomersLoyaltyAdjustPoints => 'Adjust Points';

  @override
  String get permCustomersRewardsManage => 'Manage Rewards';

  @override
  String get customerManagementCreditHoldLabel => 'Credit hold';

  @override
  String get customerManagementCreditHoldHint =>
      'Blocks new credit sales for this customer';

  @override
  String get navReportsHub => 'Reports Hub';

  @override
  String get permReportsDaily => 'Daily Reports';

  @override
  String get permReportsSales => 'Sales Reports';

  @override
  String get permReportsStaff => 'Staff Reports';

  @override
  String get permReportsTaxes => 'Taxes';

  @override
  String get permReportsInventory => 'Inventory Reports';

  @override
  String get permReportsFinance => 'Finance Reports';

  @override
  String get permReportsProfit => 'Profit & Cost';

  @override
  String get permReportsAudit => 'Audit';

  @override
  String get permReportsExport => 'Export';

  @override
  String get navFinance => 'Finance';

  @override
  String get permFinanceExpensesCreate => 'Add Expense';

  @override
  String get permFinanceExpensesEdit => 'Edit Expense';

  @override
  String get permFinanceExpensesDelete => 'Delete Expense';

  @override
  String get permFinanceExpensesApprove => 'Approve Expense';

  @override
  String get permFinanceIncomeCreate => 'Add Income';

  @override
  String get permFinanceIncomeEdit => 'Edit Income';

  @override
  String get permFinanceIncomeDelete => 'Delete Income';

  @override
  String get permFinanceIncomeApprove => 'Approve Income';

  @override
  String get permFinanceCategoriesManage => 'Manage Categories';

  @override
  String get permGroupEmployeesIdentity => 'Employees & Identity';

  @override
  String get permHrEmployeesSalaryView => 'See Salary';

  @override
  String get permHrEmployeesCreate => 'Add Employee';

  @override
  String get permHrEmployeesEdit => 'Edit Employee';

  @override
  String get permHrEmployeesDelete => 'Delete Employee';

  @override
  String get permHrPositionsManage => 'Manage Positions';

  @override
  String get permHrDepartmentsManage => 'Manage Departments';

  @override
  String get permUsersCreate => 'Add User';

  @override
  String get permUsersStatusManage => 'Enable / Disable User';

  @override
  String get permUsersRoleAssign => 'Assign Roles';

  @override
  String get permUsersPermissionsManage => 'Edit User Permissions';

  @override
  String get permUsersStoresManage => 'Assign Stores';

  @override
  String get permRolesPermissionsEdit => 'Edit Role Permissions';

  @override
  String get permRolesGrantAll => 'Grant All Permissions';

  @override
  String get permRolesAuditView => 'Audit Log';

  @override
  String get roleEditNeedsPermission =>
      'You do not have permission to edit role permissions.';

  @override
  String get deviceGateUnboundTitle => 'Device Not Bound';

  @override
  String get deviceGateUnboundBody =>
      'This POS device is not assigned to a register yet. Assign it to a register before selling or opening a shift.';

  @override
  String get deviceGateOpenSetup => 'Open Register & POS Device';

  @override
  String get deviceGateNotRegisteredTitle => 'Device not registered';

  @override
  String get deviceGateNotRegisteredBody =>
      'This device is not registered to a POS terminal. Please ask a system administrator.';

  @override
  String get deviceGateRefresh => 'Check again';

  @override
  String get deviceGateLoadFailedBody =>
      'Could not check this device\'s register. Check the connection and try again.';

  @override
  String get deviceMgmtTitle => 'Devices';

  @override
  String get deviceMgmtSettingsSubtitle =>
      'See the connected devices, rename them or terminate one';

  @override
  String get deviceMgmtNotAllowed =>
      'You do not have access to the device list.';

  @override
  String get deviceMgmtLoadFailed => 'Could not load the devices.';

  @override
  String get deviceMgmtEmpty => 'No devices to show.';

  @override
  String get deviceMgmtStatusActive => 'Active';

  @override
  String get deviceMgmtStatusTerminated => 'Terminated';

  @override
  String get deviceMgmtInUse => 'In use';

  @override
  String get deviceMgmtThisDevice => 'This device';

  @override
  String deviceMgmtTerminalId(String id) {
    return 'Terminal ID: $id';
  }

  @override
  String deviceMgmtStore(String store) {
    return 'Store: $store';
  }

  @override
  String get deviceMgmtNoStore => 'No store (not bound to a register)';

  @override
  String deviceMgmtRegister(String register) {
    return 'Register: $register';
  }

  @override
  String deviceMgmtLastUser(String name) {
    return 'Last signed in: $name';
  }

  @override
  String get deviceMgmtRename => 'Rename device';

  @override
  String get deviceMgmtNameLabel => 'Device name';

  @override
  String get deviceMgmtNameRequired => 'Enter a name';

  @override
  String get deviceMgmtTerminate => 'Terminate device';

  @override
  String deviceMgmtTerminateTitle(String name) {
    return 'Terminate $name?';
  }

  @override
  String get deviceMgmtTerminateBody =>
      'This device will be signed out and can no longer sign in. The register it holds is freed for another device.\n\nOnly top management can reinstate it afterwards.';

  @override
  String get deviceMgmtTerminateConfirm => 'Terminate';

  @override
  String get deviceMgmtRenamed => 'Device renamed';

  @override
  String get deviceMgmtTerminated => 'Device terminated';

  @override
  String get deviceMgmtForbidden =>
      'You may not do this on a device of another store.';

  @override
  String deviceMgmtActionFailed(String detail) {
    return 'That did not work: $detail';
  }

  @override
  String get deviceMgmtTerminateShiftNote =>
      'Its register has an open shift. The shift stays open for a manager to close; the device is locked out at once.';

  @override
  String get deviceMgmtReinstate => 'Reinstate';

  @override
  String deviceMgmtReinstateTitle(String name) {
    return 'Reinstate $name?';
  }

  @override
  String get deviceMgmtReinstateBody =>
      'This device will be able to sign in again. It comes back bound to no register; a system administrator assigns one before it can sell.';

  @override
  String get deviceMgmtReinstateConfirm => 'Reinstate';

  @override
  String get deviceMgmtReinstated => 'Device reinstated';

  @override
  String terminalStoreSwitchBack(String store) {
    return 'Switch back to $store';
  }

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
  String get noAccessTitle => 'No access';

  @override
  String get noAccessBody =>
      'You do not have permission to open this page. Use the menu to go to a page you can use, or ask a manager to give your role the permissions you need.';

  @override
  String get noAccessNothingBody =>
      'Your account has no page it can open yet. Ask a manager to give your role the permissions you need.';

  @override
  String get noAccessGoToStart => 'Go to my start page';

  @override
  String get deviceSecurityTitle => 'Device security';

  @override
  String get deviceSecurityEnrolled =>
      'This POS is enrolled: only this device can sign in with its terminal id.';

  @override
  String get deviceSecurityNotEnrolled =>
      'This POS is not enrolled yet: anyone who learns its terminal id could sign in as it.';

  @override
  String get deviceSecurityEnrollThis => 'Enroll this device';

  @override
  String get deviceSecurityCodeForOther => 'Code for another device';

  @override
  String get deviceSecurityEnrolledDone => 'This device is now enrolled';

  @override
  String deviceSecurityFailed(String error) {
    return 'Could not enroll this device: $error';
  }

  @override
  String get deviceSecurityCodeTitle => 'Enrollment code';

  @override
  String deviceSecurityCodeBody(int minutes) {
    return 'Type this code on the new device when it asks for one. It works once, for $minutes minutes.';
  }

  @override
  String get deviceSecurityAskManager =>
      'Ask a system administrator to enroll this device.';

  @override
  String get enrollPromptTitle => 'Enroll this device';

  @override
  String get enrollPromptNotEnrolled =>
      'This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (Register & POS Device, Code for another device) and type it here.';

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
  String get deviceMgmtEnrolled => 'Enrolled';

  @override
  String get permUsersUnlock => 'Unlock Locked Accounts';

  @override
  String get permUsersCredentialsManage => 'Change User Username & Password';

  @override
  String get permAuditLogsView => 'View Activity Audit Log';

  @override
  String get permRolesCreate => 'Create Roles';

  @override
  String get permDeviceSelfRegister => 'Register & Bind Own Device';

  @override
  String get shiftCashDrawerSourceNote =>
      'Physical cash drawer only — Bank / KHQR / Card sales do not change drawer cash and appear under Non-cash in X/Z Reports.';

  @override
  String get shiftCloseDrawerCashOnlyHelper =>
      'Count physical cash in drawer only (exclude Bank / KHQR / Card).';

  @override
  String get shiftCashOutDrawerOnlyHelper =>
      'Withdraws physical cash from the drawer only (not Bank).';

  @override
  String get shiftCashInDrawerOnlyHelper =>
      'Adds physical cash into the drawer only (not Bank).';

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
  String get cashDrawerConnectWebSerial => 'Connect USB / Serial drawer';

  @override
  String get cashDrawerWebSerialConnected =>
      'Browser USB/Serial drawer connected.';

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
