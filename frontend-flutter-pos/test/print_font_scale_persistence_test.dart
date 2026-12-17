// Verifies PrintFontScaleNotifier (print_typography.dart) actually persists
// the A−/A+ stepper's offset to SharedPreferences — the behavior this file
// exists to add over the old StateProvider, which reset to 0 on every app
// launch. Each test constructs its own ProviderContainer, matching how the
// app itself only ever has one live container for the notifier's whole
// lifetime. "App restart" is simulated the way the plugin itself expects:
// pre-seeding SharedPreferences' backing store via setMockInitialValues
// *before* anything calls getInstance(), not by racing a live write against
// a second, independently-constructed instance.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/services/printing/print_typography.dart';

const _key = 'print_font_scale_offset';

/// Polls [read] every 20ms until it satisfies [expected] (or [maxTicks]
/// elapses) instead of a fixed delay — the notifier's `_loadPreference()`
/// awaits `SharedPreferences.getInstance()`'s mocked platform-channel round
/// trip, whose completion timing relative to a bare `test()`'s (not
/// `testWidgets()`'s) own timers isn't guaranteed, so a fixed
/// `Future.delayed` was observed to sometimes read before the load lands.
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

  test('with nothing saved yet, starts at 0 (the "A" default)', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Nothing to wait for a specific value to appear (0 is already the
    // synchronous default) — just drain the load so it can't bleed a
    // stray "Bad state: disposed" into a later test.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(container.read(printFontScaleOffsetProvider), 0);
  });

  test('loads a previously-saved offset on startup (simulated app restart)',
      () async {
    SharedPreferences.setMockInitialValues({_key: 5.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final loaded = await _waitFor(
        () => container.read(printFontScaleOffsetProvider), (v) => v == 5);
    expect(loaded, 5);
  });

  test('a saved value outside the clamp range is clamped on load', () async {
    SharedPreferences.setMockInitialValues({_key: 999.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final loaded = await _waitFor(
        () => container.read(printFontScaleOffsetProvider),
        (v) => v == kPrintFontScaleMax);
    expect(loaded, kPrintFontScaleMax);
  });

  test('adjust() updates state and writes through to SharedPreferences',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    container.read(printFontScaleOffsetProvider.notifier).adjust(3);
    expect(container.read(printFontScaleOffsetProvider), 3);

    final prefs = await SharedPreferences.getInstance();
    final saved =
        await _waitFor(() => prefs.getDouble(_key), (v) => v == 3);
    expect(saved, 3);
  });

  test('adjust() clamps to kPrintFontScaleMin/Max', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    container.read(printFontScaleOffsetProvider.notifier).adjust(999);
    expect(container.read(printFontScaleOffsetProvider), kPrintFontScaleMax);

    container.read(printFontScaleOffsetProvider.notifier).adjust(-999);
    expect(container.read(printFontScaleOffsetProvider), kPrintFontScaleMin);
  });

  test('reset() sets 0 and writes it through to SharedPreferences',
      () async {
    SharedPreferences.setMockInitialValues({_key: 7.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await _waitFor(
        () => container.read(printFontScaleOffsetProvider), (v) => v == 7);

    container.read(printFontScaleOffsetProvider.notifier).reset();
    expect(container.read(printFontScaleOffsetProvider), 0);

    final prefs = await SharedPreferences.getInstance();
    final saved =
        await _waitFor(() => prefs.getDouble(_key), (v) => v == 0);
    expect(saved, 0);
  });
}
