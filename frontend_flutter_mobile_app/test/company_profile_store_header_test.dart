// The company profile every receipt / bill / report header reads has the header of the STORE this app works in laid over it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/company_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/settings_service.dart';

class _FakeSettings extends SettingsService {
  _FakeSettings() : super(ApiService());
  final List<int> storeCalls = [];

  @override
  Future<Map<String, dynamic>> getCompanyProfile() async =>
      {'businessName': 'Company Cafe', 'address': 'Company street 1', 'phone': '011 111', 'receiptFooter': 'Company thanks', 'website': 'co.example'};

  @override
  Future<Map<String, dynamic>> getStoreBusinessHeader(int storeId) async {
    storeCalls.add(storeId);
    return {'businessName': 'Cafe Riverside', 'address': 'A road 7', 'phone': '011 111', 'receiptFooter': null, 'taxIdLine': 'VAT A-123'};
  }
}

void main() {
  tearDown(StoreScopedReads.reset);

  test('with a known store, its header is laid over the company profile', () async {
    StoreScopedReads.deviceStoreId = 2;
    final fake = _FakeSettings();
    final c = ProviderContainer(overrides: [settingsServiceProvider.overrideWithValue(fake)]);
    addTearDown(c.dispose);
    final profile = await c.read(companyProfileProvider.future);
    expect(fake.storeCalls, [2]);
    expect(profile['businessName'], 'Cafe Riverside');
    expect(profile['address'], 'A road 7');
    expect(profile['taxIdLine'], 'VAT A-123');
    expect(profile['receiptFooter'], 'Company thanks', reason: 'a value the store does not set stays the company\'s');
    expect(profile['website'], 'co.example', reason: 'fields outside the header are untouched');
  });

  test('with no known store, the company profile is returned as it is (and no store is asked for)', () async {
    final fake = _FakeSettings();
    final c = ProviderContainer(overrides: [settingsServiceProvider.overrideWithValue(fake)]);
    addTearDown(c.dispose);
    final profile = await c.read(companyProfileProvider.future);
    expect(fake.storeCalls, isEmpty);
    expect(profile['businessName'], 'Company Cafe');
    expect(profile.containsKey('taxIdLine'), isFalse);
  });
}
