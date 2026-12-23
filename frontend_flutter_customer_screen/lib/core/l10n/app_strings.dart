import '../providers/language_provider.dart';

/// Hand-rolled English/Khmer string lookup for this app's handful of
/// user-facing strings. Deliberately not ARB/flutter_localizations-based —
/// see `pairing_qr_scan_screen.dart`'s doc comment on why this app skips
/// that infrastructure.
class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  String _t(String en, String km) => language.isKhmer ? km : en;

  // ── App bar actions ──
  String get languageTooltip => _t('Language', 'ភាសា');
  String get colorTooltip => _t('Theme Color', 'ពណ៌រូបរាង');
  String get disconnectTooltip => _t('Disconnect', 'ផ្តាច់ការតភ្ជាប់');
  String get chooseColorTitle => _t('Choose a color', 'ជ្រើសរើសពណ៌');

  // ── Connect screen ──
  String get connectTitle => _t('Connect to Register', 'ភ្ជាប់ទៅកាន់ម៉ាស៊ីនគិតលុយ');
  String get connectSubtitle => _t(
        'Enter this store\'s server address and the pairing code '
            'shown on the register\'s Customer Display button.',
        'បញ្ចូលអាសយដ្ឋានម៉ាស៊ីនមេនៃហាងនេះ និងលេខកូដភ្ជាប់'
            'ដែលបង្ហាញនៅលើប៊ូតុងអេក្រង់អតិថិជននៃម៉ាស៊ីនគិតលុយ។',
      );
  String get scanQrCode => _t('Scan QR Code', 'ស្កេនកូដ QR');
  String get orDivider => _t('OR', 'ឬ');
  String get serverAddressLabel => _t('Server address', 'អាសយដ្ឋានម៉ាស៊ីនមេ');
  String get pairingCodeLabel => _t('Pairing code', 'លេខកូដភ្ជាប់');
  String get pairingCodeHint => _t('e.g. AB23CD45', 'ឧទាហរណ៍៖ AB23CD45');
  String get colorOptionSemantics => _t('Theme color option', 'ជម្រើសពណ៌រូបរាង');
  String get connect => _t('Connect', 'ភ្ជាប់');
  String get connecting => _t('Connecting...', 'កំពុងភ្ជាប់...');
  String get enterServerAddress =>
      _t('Enter the store server address', 'សូមបញ្ចូលអាសយដ្ឋានម៉ាស៊ីនមេរបស់ហាង');
  String get enterPairingCode => _t(
        'Enter the 8-character code shown on the register',
        'សូមបញ្ចូលលេខកូដ ៨ តួដែលបង្ហាញនៅលើម៉ាស៊ីនគិតលុយ',
      );
  String get connectFailed => _t(
        'Could not connect — check the address and code',
        'មិនអាចភ្ជាប់បានទេ — សូមពិនិត្យអាសយដ្ឋាន និងលេខកូដ',
      );

  // ── Display screen ──
  String get displayTitle => _t('Customer Display', 'អេក្រង់អតិថិជន');
  String get waitingForRegister =>
      _t('Waiting for the register to connect...', 'កំពុងរង់ចាំម៉ាស៊ីនគិតលុយភ្ជាប់...');
  String get disconnectConfirmTitle =>
      _t('Disconnect display?', 'ផ្តាច់អេក្រង់អតិថិជន?');
  String get disconnectConfirmBody => _t(
        'This will return the screen to the pairing form.',
        'សកម្មភាពនេះនឹងត្រឡប់អេក្រង់ទៅទម្រង់ភ្ជាប់វិញ។',
      );
  String get cancel => _t('Cancel', 'បោះបង់');
  String get disconnect => _t('Disconnect', 'ផ្តាច់');

  // ── Idle view ──
  String get idleTitle => _t('No Order Yet', 'មិនទាន់មានការបញ្ជាទិញ');
  String get idleSubtitle => _t(
        'Your order will appear here\nwhen items are added.',
        'ការបញ្ជាទិញរបស់អ្នកនឹងបង្ហាញនៅទីនេះ\nនៅពេលបន្ថែមទំនិញ។',
      );
  String get idleMarquee => _t(
        'Welcome to our store!   •   '
            'Your order will appear here once items are added.   •   ',
        'សូមស្វាគមន៍មកកាន់ហាងរបស់យើង!   •   '
            'ការបញ្ជាទិញរបស់អ្នកនឹងបង្ហាញនៅទីនេះពេលបន្ថែមទំនិញ។   •   ',
      );

  // ── Cart view ──
  String get yourOrder => _t('YOUR ORDER', 'ការបញ្ជាទិញរបស់អ្នក');
  String get notYetPaid => _t(
        'Not yet paid — please review your items below.',
        'មិនទាន់ទូទាត់ — សូមពិនិត្យទំនិញរបស់អ្នកខាងក្រោម។',
      );
  String get waitingForItems => _t('Waiting for items…', 'កំពុងរង់ចាំទំនិញ…');
  String get subtotal => _t('Subtotal', 'សរុបរង');
  String get discount => _t('Discount', 'បញ្ចុះតម្លៃ');
  String get rewardApplied => _t('Reward Applied', 'បានប្រើរង្វាន់');
  String get rewardAppliedInline => _t('Reward applied', 'បានប្រើរង្វាន់');
  String rewardWithName(String name) => _t('Reward: $name', 'រង្វាន់៖ $name');
  String get tax => _t('Tax', 'ពន្ធ');
  String get total => _t('Total', 'សរុប');
  String get unpaid => _t('UNPAID', 'មិនទាន់ទូទាត់');
  String orderModeLabel(String raw) {
    switch (raw) {
      case 'dineIn':
        return _t('Dine In', 'ញ៉ាំនៅហាង');
      case 'takeaway':
        return _t('Takeaway', 'ខ្ចប់យកទៅ');
      case 'delivery':
        return _t('Delivery', 'ដឹកជញ្ជូន');
      default:
        return raw;
    }
  }

  // ── Payment pending view ──
  String get amountDue => _t('Amount Due', 'ទឹកប្រាក់ត្រូវទូទាត់');
  String get remaining => _t('Remaining', 'នៅសល់');
  String paymentMethodLabel(String rawCode) {
    switch (rawCode.trim().toUpperCase()) {
      case 'CASH':
        return _t('Cash', 'សាច់ប្រាក់');
      case 'CARD':
        return _t('Card', 'កាត');
      case 'QR_KHQR':
      case 'KHQR':
        return _t('KHQR', 'KHQR');
      case 'TRANSFER':
      case 'BANK_TRANSFER':
        return _t('Bank Transfer', 'ផ្ទេរប្រាក់តាមធនាគារ');
      case 'STORE_CREDIT':
      case 'CREDIT':
        return _t('Store Credit', 'ឥណទានហាង');
      default:
        return rawCode;
    }
  }

  // ── Thank you view ──
  String get thankYou => _t('Thank You!', 'សូមអរគុណ!');
  String get change => _t('Change', 'ប្រាក់អាប់');
  String receiptLabel(String number) => _t('Receipt $number', 'វិក្កយបត្រ $number');

  // ── QR Scanner ──
  String get scanPairingQrTitle => _t('Scan Pairing QR Code', 'ស្កេនកូដ QR ភ្ជាប់');
  String get flashlightTooltip => _t('Flashlight', 'ពិល');
  String get invalidPairingQr => _t('Invalid pairing QR code.', 'កូដ QR ភ្ជាប់មិនត្រឹមត្រូវទេ។');
  String wrongPairingQrType(String found, String expected) => _t(
        'This QR code is for $found, not $expected.',
        'កូដ QR នេះសម្រាប់ $found មិនមែនសម្រាប់ $expected ទេ។',
      );
  String get qrTypePhoneScanner => _t('Phone Scanner', 'ម៉ាស៊ីនស្កេនកូដទូរស័ព្ទ');
  String get qrTypeCustomerDisplay => _t('Customer Display', 'អេក្រង់អតិថិជន');
  String get pointCameraAtQr => _t(
        'Point the camera at the QR code shown on the register',
        'តម្រង់កាមេរ៉ាទៅកាន់កូដ QR ដែលបង្ហាញលើម៉ាស៊ីនគិតលុយ',
      );
  String get cameraUnavailable => _t(
        'Camera unavailable — check camera permissions.',
        'មិនអាចប្រើកាមេរ៉ាបានទេ — សូមពិនិត្យសិទ្ធិកាមេរ៉ា។',
      );

  // ── Display relay errors ──
  String get pairingSessionExpiredOrRejected => _t(
        'Pairing session expired or rejected',
        'សម័យភ្ជាប់បានផុតកំណត់ ឬត្រូវបានបដិសេធ',
      );
  String get registerDisconnected => _t(
        'The register disconnected',
        'ម៉ាស៊ីនគិតលុយបានផ្តាច់ការតភ្ជាប់',
      );
  String get invalidCartUpdate => _t(
        'Invalid cart update from register',
        'ទិន្នន័យកន្ត្រកទំនិញពីម៉ាស៊ីនគិតលុយមិនត្រឹមត្រូវទេ',
      );
  String get invalidPaymentUpdate => _t(
        'Invalid payment update from register',
        'ទិន្នន័យការទូទាត់ពីម៉ាស៊ីនគិតលុយមិនត្រឹមត្រូវទេ',
      );
  String get invalidSplitPaymentUpdate => _t(
        'Invalid split payment update',
        'ទិន្នន័យការបំបែកការទូទាត់មិនត្រឹមត្រូវទេ',
      );
  String get invalidReceiptUpdate => _t(
        'Invalid receipt update from register',
        'ទិន្នន័យវិក្កយបត្រពីម៉ាស៊ីនគិតលុយមិនត្រឹមត្រូវទេ',
      );
  String get displayRelayError => _t(
        'Display relay error',
        'កំហុសក្នុងការតភ្ជាប់អេក្រង់អតិថិជន',
      );
}

/// True when [symbol] formats as 0 decimal places (e.g. KHR, VND, JPY, KRW).
bool isZeroDecimalDisplayCurrency(String symbol) {
  final upper = symbol.toUpperCase();
  return symbol.contains('៛') ||
      upper.contains('KHR') ||
      upper.contains('VND') ||
      symbol.contains('₫') ||
      upper.contains('JPY') ||
      symbol.contains('¥') ||
      upper.contains('KRW') ||
      symbol.contains('₩');
}

/// True when [amount] exceeds half of the smallest displayed currency unit.
bool isPositiveDisplayAmount(String symbol, double amount) {
  final double threshold = isZeroDecimalDisplayCurrency(symbol) ? 0.5 : 0.005;
  return amount >= threshold;
}

/// Formats a display amount: 0 decimals + thousands separators for zero-decimal
/// currencies (e.g. KHR/VND/JPY/KRW), 2 decimals + thousands separators otherwise.
String formatDisplayMoney(String symbol, double amount) {
  final bool zeroDecimal = isZeroDecimalDisplayCurrency(symbol);
  final double absVal = amount.abs();
  final double threshold = zeroDecimal ? 0.5 : 0.005;
  final bool negative = amount < 0 && absVal >= threshold;
  final String fixed =
      zeroDecimal ? absVal.round().toString() : absVal.toStringAsFixed(2);
  final List<String> parts = fixed.split('.');
  final String intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  final String formatted = parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  return '${negative ? '-' : ''}$symbol$formatted';
}
