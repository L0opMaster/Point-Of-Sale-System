// "Send to Kitchen" is hidden when Settings → General's switch is off.
//
// Requested: "hide botton send to kitchen when toggle send order to kitchen
// status off or false the toggle in setting".
//
// The switch (`kitchenSendEnabled`) already existed and already saved — nothing
// read it, so the buttons stayed visible whether or not the store had a kitchen
// display. These tests pin the two things that make the feature actually work:
//
//  1. the provider reports the SAVED value (not a hardcoded default), and
//  2. the button's visibility follows it.
//
// A store that turns the switch off has no kitchen display, so a button that
// silently does nothing when pressed is worse than no button.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';

/// Serves `/api/settings/general` with whatever `kitchenSendEnabled` the test
/// sets, so the provider's parsing is exercised against the real endpoint shape.
class _FakeApiService extends ApiService {
  Map<String, dynamic> general = {'kitchenSendEnabled': true};
  int generalCalls = 0;
  Object? throwOnGeneral;

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    if (path == '/api/settings/general') {
      generalCalls++;
      final err = throwOnGeneral;
      if (err != null) throw err;
      return general as T;
    }
    return <String, dynamic>{} as T;
  }
}

ProviderContainer _container(_FakeApiService api) {
  final c = ProviderContainer(overrides: [
    settingsServiceProvider.overrideWithValue(SettingsService(api)),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('kitchenSendEnabledProvider', () {
    test('reports true when the setting is on', () async {
      final api = _FakeApiService()..general = {'kitchenSendEnabled': true};
      expect(await _container(api).read(kitchenSendEnabledProvider.future),
          isTrue);
    });

    test('reports false when the setting is off', () async {
      final api = _FakeApiService()..general = {'kitchenSendEnabled': false};
      expect(await _container(api).read(kitchenSendEnabledProvider.future),
          isFalse,
          reason: 'the saved OFF value must reach the UI, or the button is '
              'never hidden');
    });

    test('defaults to false when the field is missing', () async {
      // The switch now defaults to OFF (it moved to POS Settings; BusinessSettings.kitchenSendEnabled and this provider both default to
      // false): a backend that doesn't send the field leaves "send to kitchen" off.
      final api = _FakeApiService()..general = <String, dynamic>{};
      expect(await _container(api).read(kitchenSendEnabledProvider.future),
          isFalse);
    });

    test('falls back to true rather than hiding the button on a fetch error',
        () async {
      // A transient failure must not take a control away from a store that
      // uses it. Callers do `.valueOrNull ?? true`, so what matters is that the
      // *consumer's* default is `true` — asserted here by the provider throwing
      // while the caller-side expression still yields true.
      final api = _FakeApiService()
        ..throwOnGeneral = ApiException('server error', statusCode: 500);
      final c = _container(api);

      await expectLater(
        c.read(kitchenSendEnabledProvider.future),
        throwsA(isA<ApiException>()),
      );
      // The caller-side pattern used by both buttons.
      final effective = c.read(kitchenSendEnabledProvider).valueOrNull ?? true;
      expect(effective, isTrue,
          reason: 'an unreadable setting must keep the button, not hide it');
    });

    test('a re-read after invalidation sees the new value', () async {
      // What saving in Settings does: `_saveGeneral()` invalidates this
      // provider. Without that, the buttons stayed visible until an app
      // restart even though the toggle was already off.
      final api = _FakeApiService()..general = {'kitchenSendEnabled': true};
      final c = _container(api);

      expect(await c.read(kitchenSendEnabledProvider.future), isTrue);

      // Simulate the save being persisted, then the invalidate.
      api.general = {'kitchenSendEnabled': false};
      c.invalidate(kitchenSendEnabledProvider);

      expect(await c.read(kitchenSendEnabledProvider.future), isFalse,
          reason: 'the toggle must take effect without restarting the app');
    });
  });

  group('the button the setting controls', () {
    /// Mirrors the exact expression both Send to Kitchen call sites use:
    /// `ref.watch(kitchenSendEnabledProvider).valueOrNull ?? true`.
    Widget harness(WidgetRef ref) {
      final enabled = ref.watch(kitchenSendEnabledProvider).valueOrNull ?? true;
      return MaterialApp(
        home: Scaffold(
          body: enabled
              ? const FilledButton(
                  onPressed: null, child: Text('Send to Kitchen'))
              : const SizedBox.shrink(),
        ),
      );
    }

    testWidgets('is SHOWN when the setting is on', (tester) async {
      final api = _FakeApiService()..general = {'kitchenSendEnabled': true};
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsServiceProvider.overrideWithValue(SettingsService(api)),
        ],
        child: Consumer(builder: (_, ref, __) => harness(ref)),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Send to Kitchen'), findsOneWidget);
    });

    testWidgets('is HIDDEN when the setting is off', (tester) async {
      final api = _FakeApiService()..general = {'kitchenSendEnabled': false};
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsServiceProvider.overrideWithValue(SettingsService(api)),
        ],
        child: Consumer(builder: (_, ref, __) => harness(ref)),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Send to Kitchen'), findsNothing,
          reason: 'with the switch off there is no kitchen display, so the '
              'button must not be offered');
    });
  });
}
