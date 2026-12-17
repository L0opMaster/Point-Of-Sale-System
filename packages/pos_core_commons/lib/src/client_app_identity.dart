/// Canonical `X-Client-App` header and application IDs sent by every KAKNNEA app
/// so the two-tier Audit Log records which app originated every trigger.
class ClientAppIdentity {
  const ClientAppIdentity._();

  static const String headerName = 'X-Client-App';

  static const String adminWeb = 'ADMIN_WEB';
  static const String posDesktop = 'POS_DESKTOP';
  static const String mobilePos = 'MOBILE_POS';
  static const String waiterApp = 'WAITER_APP';
  static const String kitchenDisplay = 'KITCHEN_DISPLAY';
  static const String qrMenu = 'QR_MENU';
  static const String barcodeScanner = 'BARCODE_SCANNER';
  static const String customerScreen = 'CUSTOMER_SCREEN';

  static const List<String> allApps = <String>[
    adminWeb,
    posDesktop,
    mobilePos,
    waiterApp,
    kitchenDisplay,
    qrMenu,
    barcodeScanner,
    customerScreen,
  ];
}
