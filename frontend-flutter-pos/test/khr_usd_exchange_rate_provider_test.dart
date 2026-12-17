// Verifies KhrUsdExchangeRateNotifier (khr_usd_exchange_rate_provider.dart)
// actually persists the Settings → "Display Exchange Rate" value to
// SharedPreferences under exchange_rate_khr — the device-local, display-only
// rate used by ReceiptViewModel.khrToUsdDisplay. Same pattern as
// print_font_scale_persistence_test.dart: each test builds its own
// ProviderContainer, and "app restart" is simulated via
// SharedPreferences.setMockInitialValues *before* anything calls
// getInstance().
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/providers/khr_usd_exchange_rate_provider.dart';

const _key = 'exchange_rate_khr';

/// Polls [read] until it satisfies [expected] instead of a fixed delay —
/// see print_font_scale_persistence_test.dart's identical helper for why.
Future<T> _waitFor<T>(T Function() read, bool Function(T) expected,
    {int maxTicks = 100}) async {
  T value = read();
  for (var i = 0; i < maxTicks && !expected(value); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    value = read();
  }
  return value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('with nothing saved yet, starts at null (exchange-rate block hidden)',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(container.read(khrUsdExchangeRateProvider), isNull);
  });

  test('loads a previously-saved rate on startup (simulated app restart)',
      () async {
    SharedPreferences.setMockInitialValues({_key: 4000.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final loaded = await _waitFor(
        () => container.read(khrUsdExchangeRateProvider), (v) => v == 4000);
    expect(loaded, 4000);
  });

  test('setRate() updates state and writes through to SharedPreferences',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    await container.read(khrUsdExchangeRateProvider.notifier).setRate(4000);
    expect(container.read(khrUsdExchangeRateProvider), 4000);

    final prefs = await SharedPreferences.getInstance();
    final saved = await _waitFor(() => prefs.getDouble(_key), (v) => v == 4000);
    expect(saved, 4000);
  });

  test(
      'changing the rate in Settings (4000 -> 4100) is reflected immediately '
      'so every receipt/bill picks up the new value', () async {
    SharedPreferences.setMockInitialValues({_key: 4000.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await _waitFor(
        () => container.read(khrUsdExchangeRateProvider), (v) => v == 4000);

    await container.read(khrUsdExchangeRateProvider.notifier).setRate(4100);

    expect(container.read(khrUsdExchangeRateProvider), 4100);
    final prefs = await SharedPreferences.getInstance();
    final saved = await _waitFor(() => prefs.getDouble(_key), (v) => v == 4100);
    expect(saved, 4100);
  });

  test('setRate(null) clears the saved rate (hides the block again)',
      () async {
    SharedPreferences.setMockInitialValues({_key: 4000.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await _waitFor(
        () => container.read(khrUsdExchangeRateProvider), (v) => v == 4000);

    await container.read(khrUsdExchangeRateProvider.notifier).setRate(null);
    expect(container.read(khrUsdExchangeRateProvider), isNull);

    final prefs = await SharedPreferences.getInstance();
    final saved =
        await _waitFor(() => prefs.getDouble(_key), (v) => v == null);
    expect(saved, isNull);
  });
}
