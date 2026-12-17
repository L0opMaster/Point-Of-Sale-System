// A bill/receipt header must show the REAL business name, address and phone —
// including for a cashier, who cannot read the manage-only settings endpoint.
//
// Reported: "on bill table session and combine table company name don't follow
// name change and it don't have address, phone number under name company".
//
// Root cause: two separate defects that looked like one.
//
//  1. `companyProfileProvider` read only `/api/settings/company-profile`, which
//     requires `PERM_SETTINGS_MANAGE`. A cashier's request 403'd, the failure
//     was swallowed, and the header fell back to the hardcoded app name — so a
//     later business-name change never appeared.
//  2. The session/combined bill builders (`_billViewModel`, the session receipt
//     printer) passed NO business fields at all, so address and phone were null
//     and therefore never rendered, even for an admin.
//
// These tests pin the provider's fallback (defect 1) and the rendered header
// (defect 2), since fixing only one leaves the reported symptom.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_labels.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/receipt_paper_view.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

late AppLocalizations _l10n;

/// A SettingsService stand-in whose manage-only call fails the way a cashier's
/// does (403 → thrown), while the authenticated one succeeds.
class _CashierSettingsService extends SettingsService {
  _CashierSettingsService(this.business) : super(ApiService());

  final Map<String, dynamic> business;
  int profileCalls = 0;
  int businessCalls = 0;

  @override
  Future<Map<String, dynamic>> getCompanyProfile() async {
    profileCalls++;
    // What a cashier gets: PERM_SETTINGS_MANAGE is not held. Must be an
    // ApiException carrying 403 — the provider deliberately falls back only for
    // 401/403, so a bare Exception here would (correctly) be rethrown.
    throw ApiException('Forbidden', statusCode: 403);
  }

  @override
  Future<Map<String, dynamic>> getBusinessSettings() async {
    businessCalls++;
    return business;
  }
}

/// Both endpoints succeed — the admin case.
class _AdminSettingsService extends SettingsService {
  _AdminSettingsService(this.profile) : super(ApiService());

  final Map<String, dynamic> profile;
  int profileCalls = 0;
  int businessCalls = 0;

  @override
  Future<Map<String, dynamic>> getCompanyProfile() async {
    profileCalls++;
    return profile;
  }

  @override
  Future<Map<String, dynamic>> getBusinessSettings() async {
    businessCalls++;
    return profile;
  }
}

Future<void> _pump(WidgetTester tester, ReceiptViewModel r) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(width: 300, child: ReceiptContent(receipt: r)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    _l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('companyProfileProvider — a cashier still gets the real profile', () {
    test('falls back to /settings/business when company-profile is denied',
        () async {
      final service = _CashierSettingsService({
        'businessName': 'KAKNNEA COFFEE',
        'address': 'Phnom Penh, Cambodia',
        'phone': '+855 23 123 456',
      });
      final container = ProviderContainer(overrides: [
        settingsServiceProvider.overrideWithValue(service),
      ]);
      addTearDown(container.dispose);

      final company = await container.read(companyProfileProvider.future);

      expect(company['businessName'], 'KAKNNEA COFFEE',
          reason: 'a cashier must get the real business name, not the app '
              'name — this is the "name change does not follow" symptom');
      expect(company['address'], 'Phnom Penh, Cambodia');
      expect(company['phone'], '+855 23 123 456');

      expect(service.profileCalls, 1);
      expect(service.businessCalls, 1,
          reason: 'the fallback endpoint must actually be called');
    });

    test('an admin uses the richer endpoint and never falls back', () async {
      final service = _AdminSettingsService({
        'businessName': 'KAKNNEA COFFEE',
        'address': 'Phnom Penh, Cambodia',
        'phone': '+855 23 123 456',
        'website': 'kaknnea.com',
      });
      final container = ProviderContainer(overrides: [
        settingsServiceProvider.overrideWithValue(service),
      ]);
      addTearDown(container.dispose);

      final company = await container.read(companyProfileProvider.future);

      expect(company['businessName'], 'KAKNNEA COFFEE');
      expect(company['website'], 'kaknnea.com',
          reason: 'the manage-only endpoint carries website; preferring it '
              'keeps that available for an admin');
      expect(service.businessCalls, 0,
          reason: 'no need to fall back when the first call succeeds');
    });

    test('watchers pick up a name change after invalidation', () async {
      // The "does not follow a name change" half: `_saveCompany()` invalidates
      // this provider, so a watcher must see the NEW name with no reload.
      final service = _AdminSettingsService({
        'businessName': 'OLD NAME',
        'address': 'A',
        'phone': '1',
      });
      final container = ProviderContainer(overrides: [
        settingsServiceProvider.overrideWithValue(service),
      ]);
      addTearDown(container.dispose);

      expect(
          (await container.read(companyProfileProvider.future))['businessName'],
          'OLD NAME');

      // Simulate the save: the backend now returns the new name.
      service.profile['businessName'] = 'NEW NAME';
      container.invalidate(companyProfileProvider);

      expect(
          (await container.read(companyProfileProvider.future))['businessName'],
          'NEW NAME',
          reason: 'a watcher must see the saved name, not a stale cached one');
    });
  });

  group('a bill header renders the name, address and phone', () {
    ReceiptViewModel bill({
      required String name,
      String? address,
      String? phone,
    }) =>
        ReceiptViewModel.fromSessionBill(
          language: AppLanguage.km,
          l10n: _l10n,
          items: const [],
          tickets: const [],
          subtotal: 0,
          total: 0,
          paidAmount: 0,
          invoiceNumber: 'BILL-2026-0004',
          businessName: name,
          businessAddress: address,
          businessPhone: phone,
          tableNumber: 'T1',
        );

    testWidgets('shows address and phone UNDER the company name',
        (tester) async {
      await _pump(
          tester,
          bill(
            name: 'KAKNNEA COFFEE',
            address: 'Phnom Penh, Cambodia',
            phone: '+855 23 123 456',
          ));

      expect(find.text('KAKNNEA COFFEE'), findsOneWidget,
          reason: 'the bill must carry the real business name');
      expect(find.text('Phnom Penh, Cambodia'), findsOneWidget,
          reason: 'the address must appear under the company name');
      expect(find.textContaining('+855 23 123 456'), findsOneWidget,
          reason: 'the phone must appear under the company name');

      // Order: name, then address, then phone — all in that vertical order.
      final nameY = tester.getRect(find.text('KAKNNEA COFFEE')).top;
      final addrY = tester.getRect(find.text('Phnom Penh, Cambodia')).top;
      final phoneY = tester.getRect(find.textContaining('+855 23 123 456')).top;
      expect(addrY, greaterThan(nameY),
          reason: 'the address must sit BELOW the company name');
      expect(phoneY, greaterThan(addrY),
          reason: 'the phone must sit below the address');
    });

    testWidgets(
        'a bill with no profile falls back to a name but no blank lines',
        (tester) async {
      // Defensive: a missing profile must not print empty address/phone rows.
      await _pump(tester, bill(name: _l10n.appName));

      expect(find.text(_l10n.appName), findsOneWidget);
      // No address/phone line at all — the header is just the name. (Asserting
      // on `find.text('')` would be meaningless here: the items header's Qty
      // cell and the unused amount cell are legitimately empty strings.)
      expect(find.textContaining('Tel:'), findsNothing,
          reason: 'no phone line should be rendered when there is no phone');
    });
  });
}
