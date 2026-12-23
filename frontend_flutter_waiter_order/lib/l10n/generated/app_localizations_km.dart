// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Khmer Central Khmer (`km`).
class AppLocalizationsKm extends AppLocalizations {
  AppLocalizationsKm([String locale = 'km']) : super(locale);

  @override
  String get appTitle => 'អ្នកបម្រើ';

  @override
  String get commonCancel => 'បោះបង់';

  @override
  String get commonClose => 'បិទ';

  @override
  String get commonOk => 'យល់ព្រម';

  @override
  String get commonRetry => 'ព្យាយាមម្តងទៀត';

  @override
  String get commonBack => 'ថយក្រោយ';

  @override
  String get commonLoading => 'កំពុងផ្ទុក...';

  @override
  String get commonNote => 'ចំណាំ';

  @override
  String get commonRequired => 'ចាំបាច់';

  @override
  String get commonOptional => 'ជាជម្រើស';

  @override
  String get loginTitle => 'ចូលប្រើគណនីអ្នកបម្រើ';

  @override
  String get loginEmailLabel => 'អ៊ីមែល';

  @override
  String get loginPasswordLabel => 'ពាក្យសម្ងាត់';

  @override
  String get loginButton => 'ចូលប្រើ';

  @override
  String get loginFailed =>
      'ចូលប្រើមិនជោគជ័យទេ។ សូមពិនិត្យព័ត៌មានរបស់អ្នកម្តងទៀត។';

  @override
  String get homeTitle => 'អ្នកបម្រើ';

  @override
  String homeWelcome(String name) {
    return 'សូមស្វាគមន៍ $name';
  }

  @override
  String get homeLogout => 'ចាកចេញ';

  @override
  String get homeAccountSettings => 'ការកំណត់គណនី';

  @override
  String get homeCreateNewOrder => 'បង្កើតការកម្មង់ថ្មី';

  @override
  String get homeCreateNewOrderSubtitle => 'ជ្រើសរើសតុ ហើយចាប់ផ្តើមកម្មង់';

  @override
  String get homeTables => 'តុ';

  @override
  String get homeTablesSubtitle => 'មើលស្ថានភាពតុ';

  @override
  String get homeOrderTickets => 'សំបុត្រកម្មង់';

  @override
  String get homeOrderTicketsSubtitle => 'មើលការកម្មង់សកម្មទាំងអស់';

  @override
  String get homeOrdersByStatus => 'កម្មង់តាមស្ថានភាព';

  @override
  String get homeOrdersByStatusSubtitle => 'តម្រងការកម្មង់តាមស្ថានភាពផ្ទះបាយ';

  @override
  String get tableSelectionTitle => 'ជ្រើសរើសតុ';

  @override
  String get tableSelectionEmpty => 'រកមិនឃើញតុទេ';

  @override
  String get tableStatusAvailable => 'ទំនេរ';

  @override
  String get tableStatusOccupied => 'កំពុងប្រើ';

  @override
  String get tableStatusReserved => 'បានកក់';

  @override
  String get tableStatusOutOfOrder => 'ខូច';

  @override
  String get tableActiveSessionTitle => 'តុនេះមានការកម្ម៉ង់រួចហើយ';

  @override
  String tableActiveSessionMessage(
    Object table,
    Object count,
    Object ticketNumber,
    Object total,
  ) {
    return '$table មានការកម្ម៉ង់ $count រួចហើយសម្រាប់សំបុត្រនេះ ($ticketNumber) សរុប $total។ ការកម្ម៉ង់ថ្មីរបស់អ្នកនឹងបញ្ចូលទៅក្នុងសំបុត្រតែមួយនេះ។';
  }

  @override
  String get tableActiveSessionContinue => 'បន្ថែមការកម្ម៉ង់';

  @override
  String get categoryAll => 'ទាំងអស់';

  @override
  String productSelectionTitle(String table) {
    return 'តុ $table';
  }

  @override
  String get productSearchHint => 'ស្វែងរកម្ហូប';

  @override
  String get productSelectionEmpty => 'រកមិនឃើញម្ហូបទេ';

  @override
  String get productViewCart => 'មើលកន្ត្រក';

  @override
  String get modifierSheetTitle => 'ជ្រើសរើសជម្រើស';

  @override
  String get modifierQuantity => 'ចំនួន';

  @override
  String get modifierNoteHint => 'បន្ថែមចំណាំ (ជាជម្រើស)';

  @override
  String get modifierAddToCart => 'បន្ថែមទៅកន្ត្រក';

  @override
  String get modifierSheetApplyToAll => 'អនុវត្តលើទាំងអស់';

  @override
  String get modifierSheetCustomizeEach => 'កំណត់ដោយឡែកនីមួយៗ';

  @override
  String modifierSheetUnitNumber(Object number) {
    return 'ឯកតា $number';
  }

  @override
  String get modifierSheetLineTotal => 'សរុបបន្ទាត់';

  @override
  String get cartTitle => 'កន្ត្រក';

  @override
  String get cartEmpty => 'កន្ត្រករបស់អ្នកទទេ';

  @override
  String get cartTotal => 'សរុប';

  @override
  String get cartSubtotal => 'សរុបរង';

  @override
  String get cartTax => 'ពន្ធ';

  @override
  String get cartSubmitOrder => 'ដាក់ស្នើការកម្មង់';

  @override
  String get cartOrderSubmittedTitle => 'បានដាក់ស្នើការកម្មង់';

  @override
  String cartOrderSubmittedMessage(String number) {
    return 'ការកម្មង់ $number ត្រូវបានផ្ញើទៅផ្ទះបាយដើម្បីត្រួតពិនិត្យ។';
  }

  @override
  String get orderStatusTitle => 'ស្ថានភាពការកម្មង់';

  @override
  String get orderStatusBackToTables => 'ត្រឡប់ទៅជ្រើសរើសតុ';

  @override
  String get orderStatusWaitingForAcceptance =>
      'បានដាក់ស្នើ — កំពុងរង់ចាំបុគ្គលិកទទួលយក';

  @override
  String get statusSubmitted => 'បានដាក់ស្នើ';

  @override
  String get statusAccepted => 'បានទទួលយក';

  @override
  String get statusWaiting => 'កំពុងរង់ចាំ';

  @override
  String get statusCooking => 'កំពុងចម្អិន';

  @override
  String get statusFinished => 'រួចរាល់';

  @override
  String get statusCustomerReceived => 'បានប្រគល់ជូន';

  @override
  String get statusCancelled => 'បានលុបចោល';

  @override
  String get statusRejected => 'បានបដិសេធ';

  @override
  String get orderStatusRejectedHint =>
      'ផ្ទះបាយមិនអាចទទួលយកការកម្មង់នេះបានទេ។ សូមព្យាយាមដាក់ការកម្មង់ម្តងទៀត។';

  @override
  String get statusUnknown => 'មិនស្គាល់';

  @override
  String get customerReceivedButton => 'អតិថិជនបានទទួល';

  @override
  String get customerReceivedConfirmed => 'បានកត់ត្រាថាអតិថិជនទទួលបានម្ហូបហើយ។';

  @override
  String get ticketListTitle => 'សំបុត្រកម្មង់';

  @override
  String get ticketListEmpty => 'មិនមានការកម្មង់ក្នុងស្ថានភាពនេះទេ';

  @override
  String get ticketFilterAll => 'ទាំងអស់';

  @override
  String ticketOrderNumber(String number) {
    return 'កម្មង់លេខ $number';
  }

  @override
  String ticketTable(String table) {
    return 'តុ $table';
  }

  @override
  String get ticketNoTable => 'យកទៅ';

  @override
  String ticketQuantityShort(String qty) {
    return 'x$qty';
  }

  @override
  String get languageEnglish => 'English';

  @override
  String get languageKhmer => 'ខ្មែរ';

  @override
  String get accountSettingsTitle => 'គណនី';

  @override
  String get myAccountNameLabel => 'ឈ្មោះ';

  @override
  String get myAccountEmailLabel => 'អ៊ីមែល';

  @override
  String get myAccountRoleLabel => 'តួនាទី';

  @override
  String get changePasswordSectionTitle => 'ប្តូរពាក្យសម្ងាត់';

  @override
  String get changePasswordCurrentLabel => 'ពាក្យសម្ងាត់បច្ចុប្បន្ន';

  @override
  String get changePasswordNewLabel => 'ពាក្យសម្ងាត់ថ្មី';

  @override
  String get changePasswordConfirmLabel => 'បញ្ជាក់ពាក្យសម្ងាត់ថ្មី';

  @override
  String get changePasswordMismatch => 'ពាក្យសម្ងាត់ថ្មីមិនត្រូវគ្នាទេ';

  @override
  String get changePasswordSuccess => 'ប្តូរពាក្យសម្ងាត់បានជោគជ័យ';

  @override
  String get changePasswordSubmitButton => 'កែប្រែពាក្យសម្ងាត់';

  @override
  String get deviceGateAwaitingTitle => 'កំពុងរង់ចាំការកំណត់ទៅសាខា';

  @override
  String get deviceGateAwaitingBody =>
      'កំពុងរង់ចាំអ្នកគ្រប់គ្រងកំណត់ឧបករណ៍នេះទៅសាខាមួយ។';

  @override
  String deviceGateDeviceId(String id) {
    return 'លេខសម្គាល់ឧបករណ៍៖ $id';
  }

  @override
  String get deviceGateLoadFailedTitle => 'មិនអាចពិនិត្យឧបករណ៍នេះបានទេ';

  @override
  String get deviceGateLoadFailedBody =>
      'សូមពិនិត្យការតភ្ជាប់ រួចព្យាយាមម្តងទៀត។';

  @override
  String get deviceGateRefresh => 'ផ្ទុកឡើងវិញ';

  @override
  String get deviceGateLogout => 'ចាកចេញ';

  @override
  String get deviceRevokedTitle => 'ឧបករណ៍ត្រូវបានដកសិទ្ធិ';

  @override
  String get deviceRevokedBody =>
      'អ្នកគ្រប់គ្រងបានដកឧបករណ៍នេះចេញ ដូច្នេះវាមិនអាចចូលប្រើបានទៀតទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យបើកវាឡើងវិញ។';

  @override
  String get enrollPromptTitle => 'ចុះឈ្មោះឧបករណ៍នេះ';

  @override
  String get enrollPromptNotEnrolled =>
      'ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (នៅលើ POS៖ កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។';

  @override
  String get enrollPromptSecretInvalid =>
      'ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។';

  @override
  String get enrollCodeLabel => 'លេខកូដចុះឈ្មោះ';

  @override
  String get enrollSubmit => 'ចុះឈ្មោះ និងចូល';

  @override
  String get enrollCodeInvalid =>
      'លេខកូដនោះមិនត្រឹមត្រូវទេ (មិនស្គាល់ ប្រើរួចហើយ ឬផុតកំណត់)។';

  @override
  String get deviceGateCopyId => 'ចម្លងលេខសម្គាល់ឧបករណ៍';

  @override
  String get deviceGateIdCopied => 'បានចម្លងលេខសម្គាល់ឧបករណ៍';

  @override
  String get loginEmailOrUsernameLabel => 'ឈ្មោះអ្នកប្រើប្រាស់ ឬអ៊ីមែល';

  @override
  String get waiterModuleDisabledTitle => 'មុខងារបម្រើអតិថិជនត្រូវបានបិទ';

  @override
  String get waiterModuleDisabledBody =>
      'សូមទាក់ទងអ្នកផ្គត់ផ្គង់ប្រព័ន្ធដើម្បីបើកមុខងារតុ និងបុគ្គលិកបម្រើ។';

  @override
  String get waiterRefreshStatus => 'ផ្ទុកស្ថានភាពឡើងវិញ';

  @override
  String get productOutOfStockBadge => 'អស់ស្តុក';

  @override
  String productStockLimitReached(String qty) {
    return 'មាននៅសល់ក្នុងស្តុកត្រឹមតែ $qty ប៉ុណ្ណោះ';
  }

  @override
  String get accountUsernameLabel => 'ឈ្មោះអ្នកប្រើប្រាស់';

  @override
  String get accountChangeUsernameTitle => 'ប្ដូរឈ្មោះអ្នកប្រើប្រាស់';

  @override
  String get accountNewUsernameLabel => 'ឈ្មោះអ្នកប្រើប្រាស់ថ្មី';

  @override
  String get accountUsernameHelper => '៣-៥០ តួអក្សរ៖ អក្សរតូច លេខ . _ -';

  @override
  String get accountUpdateUsernameButton =>
      'ធ្វើបច្ចុប្បន្នភាពឈ្មោះអ្នកប្រើប្រាស់';

  @override
  String get accountUsernameRequired =>
      'សូមបញ្ចូលឈ្មោះអ្នកប្រើប្រាស់ថ្មី និងពាក្យសម្ងាត់បច្ចុប្បន្ន។';

  @override
  String accountUsernameUpdated(String username) {
    return 'បានធ្វើបច្ចុប្បន្នភាពឈ្មោះអ្នកប្រើប្រាស់ទៅ @$username';
  }

  @override
  String get accountReloginPrompt => 'សូមចូលគណនីម្ដងទៀត។';
}
