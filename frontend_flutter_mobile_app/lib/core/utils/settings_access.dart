import '../models/auth_models.dart';
import 'permissions.dart';

/// What the Settings screens offer a user: level 2 (a category opens with its `_VIEW`) and level 3 (a field or button needs its action
/// permission). Mirrors the server's guards (`SettingsPermissions` and the `@PreAuthorize` lists on the backend).
///
/// Every check takes the granular permission only; maintenance (`SETTINGS_MAINTENANCE_RUN`) has no screen here. The server decides every
/// request; this only decides what is offered. Permissions only: no role name is consulted.
class SettingsAccess {
  const SettingsAccess._();

  // category views
  static const String generalView = 'SETTINGS_GENERAL_VIEW';
  static const String companyView = 'SETTINGS_COMPANY_VIEW';
  static const String taxView = 'SETTINGS_TAX_VIEW';
  static const String paymentMethodsView = 'SETTINGS_PAYMENT_METHODS_VIEW';
  static const String currenciesView = 'SETTINGS_CURRENCIES_VIEW';
  static const String printersView = 'SETTINGS_PRINTERS_VIEW';
  static const String posView = 'SETTINGS_POS_VIEW';
  static const String storeView = 'SETTINGS_STORE_VIEW';

  // actions
  static const String generalManage = 'SETTINGS_GENERAL_MANAGE';
  static const String companyManage = 'SETTINGS_COMPANY_MANAGE';
  static const String taxManage = 'SETTINGS_TAX_MANAGE';
  static const String paymentMethodsManage = 'SETTINGS_PAYMENT_METHODS_MANAGE';
  static const String currenciesManage = 'SETTINGS_CURRENCIES_MANAGE';
  static const String currenciesRateManage = 'SETTINGS_CURRENCIES_RATE_MANAGE';
  static const String printersManage = 'SETTINGS_PRINTERS_MANAGE';
  static const String posManage = 'SETTINGS_POS_MANAGE';
  static const String posSecurityManage = 'SETTINGS_POS_SECURITY_MANAGE';
  static const String storeManage = 'SETTINGS_STORE_MANAGE';
  static const String companyDefaultsManage = 'SETTINGS_COMPANY_DEFAULTS_MANAGE';
  static const String limitsManage = 'SETTINGS_LIMITS_MANAGE';

  /// The rewards permission of the Customers menu: the server's guard for the loyalty fields of the POS settings.
  static const String rewardsManage = 'CUSTOMERS_REWARDS_MANAGE';

  /// The eight category views, in the hub's order.
  static const List<String> views = <String>[
    generalView, companyView, taxView, paymentMethodsView, currenciesView, printersView, posView, storeView,
  ];

  /// The Settings drawer entry (any-of): any category view.
  static const List<String> menu = views;

  /// The company and store values screen (`/store-settings`): the store view or manage (the screen reads the store's own values first).
  static const List<String> storeValues = <String>[storeView, storeManage];

  /// The permissions that let a caller write COMPANY-WIDE data (company profile, tax, payment methods, currencies, general defaults, printers):
  /// `SETTINGS_COMPANY_DEFAULTS_MANAGE`, or the endpoint's own `_MANAGE`. Together with the all-stores scope this is the
  /// server's `requireTopManagement` (see [isTopManagement]).
  static const List<String> companyWrite = <String>[
    companyDefaultsManage, generalManage, companyManage, taxManage, paymentMethodsManage, currenciesManage, printersManage,
  ];

  /// True when [user] holds [permission].
  static bool can(final User? user, final String permission) => Permissions.has(user, permission);

  /// A category is offered with its `_VIEW` or its `_MANAGE` (a manage always implies seeing it).
  static bool _view(final User? user, final String view, final String manage) => Permissions.hasAny(user, <String>[view, manage]);

  static bool canViewGeneral(final User? user) => _view(user, generalView, generalManage);
  static bool canViewCompany(final User? user) => _view(user, companyView, companyManage);
  static bool canViewTax(final User? user) => _view(user, taxView, taxManage);
  static bool canViewPaymentMethods(final User? user) => _view(user, paymentMethodsView, paymentMethodsManage);
  static bool canViewCurrencies(final User? user) => _view(user, currenciesView, currenciesManage);
  static bool canViewPrinters(final User? user) => _view(user, printersView, printersManage);
  static bool canViewPos(final User? user) => _view(user, posView, posManage);
  static bool canViewStore(final User? user) => _view(user, storeView, storeManage);

  /// True when the user may open the Settings menu at all.
  static bool canOpenMenu(final User? user) => Permissions.hasAny(user, menu);

  static bool canManageGeneral(final User? user) => can(user, generalManage);
  static bool canManageCompany(final User? user) => can(user, companyManage);
  static bool canManageTax(final User? user) => can(user, taxManage);
  static bool canManagePaymentMethods(final User? user) => can(user, paymentMethodsManage);
  static bool canManageCurrencies(final User? user) => can(user, currenciesManage);
  static bool canManagePrinters(final User? user) => can(user, printersManage);
  static bool canManagePos(final User? user) => can(user, posManage);
  static bool canManageStore(final User? user) => can(user, storeManage);

  /// Field-level rules inside one screen (the server refuses the same fields without them, even with the base permission).
  /// The PIN and discount-reason requirements and the discount presets.
  static bool canChangePosSecurity(final User? user) => can(user, posSecurityManage);

  /// The loyalty options of the POS settings.
  static bool canChangeLoyalty(final User? user) => Permissions.has(user, rewardsManage);

  /// The approval limits (discount, cash out, refund) of the company or of a store.
  static bool canChangeLimits(final User? user) => can(user, limitsManage);

  /// An exchange rate (the rest of a currency needs only [currenciesManage]).
  static bool canChangeExchangeRate(final User? user) => can(user, currenciesRateManage);

  /// The company defaults every store inherits.
  static bool canChangeCompanyDefaults(final User? user) => can(user, companyDefaultsManage);

  /// Top Management, exactly as the server decides it for the company-wide writes (`requireTopManagement`): a permission that writes
  /// company-wide data AND the all-stores scope (`allStoresAccess` from `GET /api/auth/me`, which is true for the OWNER role and for a caller
  /// who may use every store). No role name is consulted here.
  static bool isTopManagement(final User? user, {required final bool allStoresAccess}) =>
      allStoresAccess && Permissions.hasAny(user, companyWrite);
}
