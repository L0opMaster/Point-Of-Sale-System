// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Khmer Central Khmer (`km`).
class AppLocalizationsKm extends AppLocalizations {
  AppLocalizationsKm([String locale = 'km']) : super(locale);

  @override
  String get appTitle => 'ផ្ទាំងបង្ហាញផ្ទះបាយ';

  @override
  String get commonRequired => 'ចាំបាច់';

  @override
  String get loginTitle => 'ផ្ទាំងបង្ហាញផ្ទះបាយ';

  @override
  String get loginSubtitle => 'ចូលប្រើដោយប្រើគណនីបុគ្គលិករបស់អ្នក។';

  @override
  String get loginEmailLabel => 'អ៊ីមែល';

  @override
  String get loginPasswordLabel => 'ពាក្យសម្ងាត់';

  @override
  String get loginButton => 'ចូលប្រើ';

  @override
  String get loginFailedPrefix => 'ចូលប្រើមិនជោគជ័យ';

  @override
  String get kitchenLogout => 'ចាកចេញ';

  @override
  String get kitchenPrinterSettings => 'ការកំណត់ម៉ាស៊ីនបោះពុម្ពផ្ទះបាយ';

  @override
  String get kitchenPrintTicket => 'បោះពុម្ពសំបុត្រ';

  @override
  String get kitchenAccountSettings => 'ការកំណត់គណនី';

  @override
  String get commonCancel => 'បោះបង់';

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
  String get statusWaiting => 'កំពុងរង់ចាំ';

  @override
  String get statusCooking => 'កំពុងចម្អិន';

  @override
  String get statusFinished => 'រួចរាល់';

  @override
  String get actionStartCooking => 'ចាប់ផ្តើមចម្អិន';

  @override
  String get actionFinish => 'រួចរាល់';

  @override
  String get ticketNoTickets => 'គ្មានសំបុត្រទេ';

  @override
  String ticketTable(String table) {
    return 'តុ $table';
  }

  @override
  String get ticketTakeaway => 'យកទៅ';

  @override
  String get ticketNote => 'ចំណាំ';

  @override
  String ticketQuantityShort(String qty) {
    return '${qty}x';
  }

  @override
  String get languageEnglish => 'English';

  @override
  String get languageKhmer => 'ខ្មែរ';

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
  String get kitchenModuleDisabledTitle => 'មុខងារអេក្រង់ផ្ទះបាយត្រូវបានបិទ';

  @override
  String get kitchenModuleDisabledBody =>
      'សូមទាក់ទងអ្នកផ្គត់ផ្គង់ប្រព័ន្ធដើម្បីបើកមុខងារអេក្រង់ផ្ទះបាយ (KDS)។';

  @override
  String get kitchenRefreshStatus => 'ផ្ទុកស្ថានភាពឡើងវិញ';

  @override
  String kitchenOrderCancelled(String saleNumber) {
    return 'ការបញ្ជាទិញ #$saleNumber ត្រូវបានបោះបង់';
  }

  @override
  String kitchenPrintFailed(String error) {
    return 'ការបោះពុម្ពបរាជ័យ៖ $error';
  }

  @override
  String get kitchenLiveConnected => 'បានភ្ជាប់ការធ្វើបច្ចុប្បន្នភាពផ្ទាល់';

  @override
  String get kitchenOfflineReconnecting => 'គ្មានអ៊ីនធឺណិត — កំពុងភ្ជាប់ឡើងវិញ';

  @override
  String get kitchenConnectedSemantic => 'បានភ្ជាប់';

  @override
  String get kitchenDisconnectedSemantic => 'បានផ្តាច់';

  @override
  String get kitchenRefreshTooltip => 'ផ្ទុកឡើងវិញ';

  @override
  String get kitchenOfflineBanner =>
      'ដាច់ការតភ្ជាប់ផ្ទាល់ — កំពុងភ្ជាប់ឡើងវិញដោយស្វ័យប្រវត្តិ…';

  @override
  String get kitchenSyncErrorBanner =>
      'មិនអាចផ្ទុកសំបុត្រផ្ទះបាយឡើងវិញបានទេ — ចុចផ្ទុកឡើងវិញដើម្បីសាកល្បងម្ដងទៀត។';

  @override
  String kitchenQueueNumber(String number) {
    return 'លេខរង់ចាំ #$number';
  }

  @override
  String kitchenActionFailed(String action, String error) {
    return 'បរាជ័យក្នុងការ $action៖ $error';
  }

  @override
  String get kitchenMuteSound => 'បិទសំឡេងជួង';

  @override
  String get kitchenUnmuteSound => 'បើកសំឡេងជួង';

  @override
  String get kitchenDismiss => 'បិទ';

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
