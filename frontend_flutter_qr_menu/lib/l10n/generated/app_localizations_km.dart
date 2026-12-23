// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Khmer Central Khmer (`km`).
class AppLocalizationsKm extends AppLocalizations {
  AppLocalizationsKm([String locale = 'km']) : super(locale);

  @override
  String get appName => 'ម៉ឺនុយ QR';

  @override
  String get commonRetry => 'ព្យាយាមម្ដងទៀត';

  @override
  String get commonCancel => 'បោះបង់';

  @override
  String get commonClose => 'បិទ';

  @override
  String get commonConfirm => 'បញ្ជាក់';

  @override
  String get commonBack => 'ថយក្រោយ';

  @override
  String get commonLoading => 'កំពុងផ្ទុក...';

  @override
  String get commonSearch => 'ស្វែងរកម៉ឺនុយ';

  @override
  String get commonDone => 'រួចរាល់';

  @override
  String get commonRequired => 'ត្រូវការ';

  @override
  String get commonOptional => 'ស្រេចចិត្ត';

  @override
  String get commonAdd => 'បន្ថែម';

  @override
  String get commonRemove => 'លុប';

  @override
  String get commonNote => 'កំណត់ចំណាំ';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageKhmer => 'ខ្មែរ';

  @override
  String get tableLoadingTitle => 'កំពុងស្វែងរកតុរបស់អ្នក...';

  @override
  String get tableLoadingSubtitle => 'សូមរង់ចាំបន្តិច។';

  @override
  String get tableInvalidTitle => 'កូដ QR នេះមិនត្រឹមត្រូវទេ';

  @override
  String get tableInvalidSubtitle =>
      'កូដ QR នេះប្រហែលជាហួសសុពលភាព ឬត្រូវបានជំនួសរួចហើយ។ សូមសុំកូដ QR ថ្មីពីបុគ្គលិកសម្រាប់តុរបស់អ្នក។';

  @override
  String get tableInactiveTitle => 'តុនេះមិនអាចប្រើបានទេ';

  @override
  String get tableInactiveSubtitle => 'សូមសុំជំនួយពីបុគ្គលិក។';

  @override
  String get tableNetworkErrorTitle => 'មិនអាចភ្ជាប់បានទេឥឡូវនេះ';

  @override
  String get tableNetworkErrorSubtitle =>
      'សូមពិនិត្យការតភ្ជាប់អ៊ីនធឺណិតរបស់អ្នក ហើយព្យាយាមម្ដងទៀត។';

  @override
  String get tableCannotOrderBanner =>
      'តុនេះមិនទទួលការកម្មង់ទេឥឡូវនេះ។ សូមសុំជំនួយពីបុគ្គលិក។';

  @override
  String get tableHeaderFallback => 'តុ';

  @override
  String branchLabel(String name) {
    return 'សាខា៖ $name';
  }

  @override
  String tableSection(String section) {
    return '$section';
  }

  @override
  String get menuTitle => 'ម៉ឺនុយ';

  @override
  String get menuSearchHint => 'ស្វែងរកមុខម្ហូប...';

  @override
  String get menuCategoryAll => 'ទាំងអស់';

  @override
  String get menuNoResults =>
      'រកមិនឃើញមុខម្ហូបដែលត្រូវនឹងការស្វែងរករបស់អ្នកទេ។';

  @override
  String get menuEmpty => 'ម៉ឺនុយទទេឥឡូវនេះ។';

  @override
  String get menuViewCart => 'មើលកន្ត្រក';

  @override
  String menuItemsInCart(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count មុខ',
      one: '១ មុខ',
      zero: 'កន្ត្រក',
    );
    return '$_temp0';
  }

  @override
  String get productAddToOrder => 'បន្ថែមទៅការកម្មង់';

  @override
  String get productQuantity => 'ចំនួន';

  @override
  String get productSelectOne => 'ជ្រើសរើស ១';

  @override
  String get productSelectMultiple => 'ជ្រើសរើសបានច្រើន';

  @override
  String get productDescriptionEmpty => '';

  @override
  String get modifierSheetApplyToAll => 'អនុវត្តលើទាំងអស់';

  @override
  String get modifierSheetCustomizeEach => 'កំណត់ដោយឡែកនីមួយៗ';

  @override
  String modifierSheetUnitNumber(num number) {
    return 'ឯកតា $number';
  }

  @override
  String get productCardOutOfStock => 'អស់ពីស្តុក';

  @override
  String cartOnlyStockAvailable(num count) {
    return 'នៅសល់តែ $count ប៉ុណ្ណោះ';
  }

  @override
  String get cartTitle => 'ការកម្មង់របស់អ្នក';

  @override
  String get cartEmptyTitle => 'កន្ត្រករបស់អ្នកទទេ';

  @override
  String get cartEmptySubtitle =>
      'សូមបន្ថែមមុខម្ហូបឆ្ងាញ់ៗពីម៉ឺនុយដើម្បីចាប់ផ្ដើម។';

  @override
  String get cartContinueOrdering => 'បន្តកម្មង់';

  @override
  String get cartConfirmOrder => 'បញ្ជាក់ការកម្មង់';

  @override
  String get cartSubtotal => 'សរុបរង';

  @override
  String get cartTotal => 'សរុប';

  @override
  String get cartTax => 'ពន្ធ';

  @override
  String get cartRemoveItem => 'លុបមុខម្ហូប';

  @override
  String get cartClearAll => 'សម្អាតកន្ត្រក';

  @override
  String get confirmTitle => 'ពិនិត្យការកម្មង់របស់អ្នក';

  @override
  String get confirmTableLabel => 'តុ';

  @override
  String confirmItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count មុខ',
      one: '១ មុខ',
    );
    return '$_temp0';
  }

  @override
  String get confirmTotalLabel => 'សរុប';

  @override
  String get confirmButton => 'បញ្ជាក់ការកម្មង់';

  @override
  String get confirmSubmitting => 'កំពុងផ្ញើការកម្មង់របស់អ្នក...';

  @override
  String get confirmSubmitError =>
      'មិនអាចផ្ញើការកម្មង់របស់អ្នកបានទេ។ សូមពិនិត្យការតភ្ជាប់របស់អ្នក ហើយព្យាយាមម្ដងទៀត។';

  @override
  String get confirmProductUnavailable =>
      'មុខម្ហូបមួយ ឬច្រើនលែងមានទៀតហើយ។ សូមពិនិត្យកន្ត្រករបស់អ្នក។';

  @override
  String get orderSentTitleNew => 'ការកម្មង់ត្រូវបានផ្ញើ!';

  @override
  String get orderSentTitleUpdated => 'ការកម្មង់ត្រូវបានទទួលរួចហើយ';

  @override
  String get orderSentSubtitleNew => 'ភោជនីយដ្ឋានបានទទួលការកម្មង់របស់អ្នកហើយ។';

  @override
  String get orderSentSubtitleUpdated =>
      'ការកម្មង់របស់អ្នកត្រូវបានបញ្ជូនរួចរាល់ហើយ។';

  @override
  String get orderSentNumberLabel => 'លេខការកម្មង់';

  @override
  String get orderSentTableLabel => 'តុ';

  @override
  String get orderSentTotalLabel => 'សរុប';

  @override
  String get orderSentAddMore => 'បន្ថែមមុខម្ហូបទៀត';

  @override
  String get orderSentViewStatus => 'មើលស្ថានភាពការកម្មង់';

  @override
  String get orderStatusTitle => 'ស្ថានភាពការកម្មង់';

  @override
  String get orderStatusSent => 'បានផ្ញើការកម្មង់';

  @override
  String get orderStatusSentDesc =>
      'ភោជនីយដ្ឋានបានទទួលការកម្មង់របស់អ្នក ហើយកំពុងរៀបចំ។';

  @override
  String get orderStatusCompleted => 'បានបញ្ចប់';

  @override
  String get orderStatusCompletedDesc => 'ការកម្មង់នេះបានបញ្ចប់ហើយ។ សូមអរគុណ!';

  @override
  String get orderStatusCancelled => 'បានលុបចោល';

  @override
  String get orderStatusCancelledDesc => 'ការកម្មង់នេះត្រូវបានលុបចោល។';

  @override
  String get orderStatusRejected => 'ការកម្មង់ត្រូវបានបដិសេធ';

  @override
  String get orderStatusRejectedDesc =>
      'ភោជនីយដ្ឋានមិនអាចទទួលយកការកម្មង់នេះបានទេ។ សូមព្យាយាមម្តងទៀត។';

  @override
  String get orderStatusRefresh => 'ធ្វើបច្ចុប្បន្នភាពស្ថានភាព';

  @override
  String get orderStatusBackToMenu => 'ត្រឡប់ទៅម៉ឺនុយ';

  @override
  String get errorGeneric => 'មានបញ្ហាកើតឡើង។ សូមព្យាយាមម្ដងទៀត។';

  @override
  String get errorNetwork =>
      'មិនអាចភ្ជាប់បានទេ។ សូមពិនិត្យការតភ្ជាប់អ៊ីនធឺណិតរបស់អ្នក ហើយព្យាយាមម្ដងទៀត។';

  @override
  String get errorTryAgain => 'ព្យាយាមម្ដងទៀត';

  @override
  String get noTableTitle => 'មិនទាន់ជ្រើសរើសតុទេ';

  @override
  String get noTableSubtitle =>
      'សូមស្កេនកូដ QR នៅលើតុរបស់អ្នកដើម្បីចាប់ផ្ដើមកម្មង់។';

  @override
  String get tableModuleDisabledTitle => 'ការកម្មង់តាម QR ត្រូវបានបិទ';

  @override
  String get tableModuleDisabledSubtitle =>
      'ការកម្មង់តាម QR ដោយខ្លួនឯងមិនអាចប្រើបាននៅហាងនេះទេ។ សូមសួររកជំនួយពីបុគ្គលិក។';
}
