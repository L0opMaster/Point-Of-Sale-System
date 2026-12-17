// What the user sees while their store is not (yet) usable, and that a gated screen's content - and with it every
// store-dependent request - is only reached once a permitted store is selected.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_mobile_app/core/models/permitted_store.dart';
import 'package:frontend_flutter_mobile_app/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/store_gate.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';

import 'support/store_context_support.dart';

final _l10n = AppLocalizationsEn();

class _Probe {
  final List<PermittedStore> built = [];
  int ready = 0;
}

Future<void> _pump(
  WidgetTester tester,
  FakeStoreContextService service,
  _Probe probe, {
  Widget Function(Widget gate)? wrap,
}) async {
  tester.view.physicalSize = const Size(412, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final gate = StoreGate(
    onStoreReady: () => probe.ready++,
    builder: (context, store) {
      probe.built.add(store);
      return Center(child: Text('content for ${store.name}'));
    },
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [signedInAs(testUser), storesAre(service)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: wrap == null ? gate : wrap(gate)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  // the last store the user chose is remembered between runs; every test starts with none remembered
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('loading: a spinner, and the content is not built', (
    tester,
  ) async {
    final service = FakeStoreContextService([storeA])..gate = Completer<void>();
    final probe = _Probe();
    await _pump(tester, service, probe);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(probe.built, isEmpty);
    expect(probe.ready, 0);
    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(probe.built, isNotEmpty);
  });

  testWidgets(
    'no memberships: asks for administrator access, builds nothing, can refresh',
    (tester) async {
      final service = FakeStoreContextService([]);
      final probe = _Probe();
      await _pump(tester, service, probe);
      await tester.pumpAndSettle();

      expect(find.text(_l10n.storeContextNoStoresTitle), findsOneWidget);
      expect(find.textContaining('administrator'), findsOneWidget);
      expect(probe.built, isEmpty);
      expect(probe.ready, 0);

      service.stores = [storeA];
      await tester.tap(find.text(_l10n.commonRefresh));
      await tester.pumpAndSettle();
      expect(service.calls, 2);
      expect(find.text('content for Store A'), findsOneWidget);
      expect(probe.ready, 1);
    },
  );

  testWidgets(
    'one membership: used automatically, store shown, nothing to switch',
    (tester) async {
      final probe = _Probe();
      await _pump(tester, FakeStoreContextService([storeA]), probe);
      await tester.pumpAndSettle();
      expect(find.text('content for Store A'), findsOneWidget);
      expect(find.text('Store: Store A'), findsOneWidget);
      expect(find.byKey(const ValueKey('store-change')), findsNothing);
      expect(probe.ready, 1);
    },
  );

  testWidgets(
    'several memberships: nothing is built until one is chosen; switching reloads',
    (tester) async {
      final probe = _Probe();
      await _pump(tester, FakeStoreContextService([storeA, storeB]), probe);
      await tester.pumpAndSettle();

      expect(find.text(_l10n.storeContextSelectTitle), findsOneWidget);
      expect(find.text('Store A'), findsOneWidget);
      expect(find.text('Store B'), findsOneWidget);
      expect(probe.built, isEmpty, reason: 'no default and no first store');
      expect(probe.ready, 0);

      await tester.tap(find.byKey(ValueKey('store-choice-${storeB.id}')));
      await tester.pumpAndSettle();
      expect(find.text('content for Store B'), findsOneWidget);
      expect(find.text('Store: Store B'), findsOneWidget);
      expect(probe.ready, 1);

      // Switch to Store A from the banner: the screen is told to load for the new store, once.
      await tester.tap(find.byKey(const ValueKey('store-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('store-pick-${storeA.id}')));
      await tester.pumpAndSettle();
      expect(find.text('content for Store A'), findsOneWidget);
      expect(find.text('content for Store B'), findsNothing);
      expect(probe.ready, 2);
      expect(probe.built.last, storeA);
    },
  );

  testWidgets('load failure: message, then Retry loads', (tester) async {
    final service = FakeStoreContextService([storeA])
      ..error = ApiException('Connection timeout');
    final probe = _Probe();
    await _pump(tester, service, probe);
    await tester.pumpAndSettle();
    expect(find.text(_l10n.storeContextLoadFailedTitle), findsOneWidget);
    expect(find.text('Connection timeout'), findsOneWidget);
    expect(probe.built, isEmpty);

    service.error = null;
    await tester.tap(find.text(_l10n.commonRetry));
    await tester.pumpAndSettle();
    expect(find.text('content for Store A'), findsOneWidget);
  });

  testWidgets(
    '403: the account cannot use stores - and nothing else is tried',
    (tester) async {
      final service = FakeStoreContextService([storeA])
        ..error = ApiException('Access forbidden', statusCode: 403);
      final probe = _Probe();
      await _pump(tester, service, probe);
      await tester.pumpAndSettle();
      expect(find.text(_l10n.storeContextAccountTitle), findsOneWidget);
      expect(find.text(_l10n.storeContextAccountMessage), findsOneWidget);
      expect(probe.built, isEmpty);
      expect(service.calls, 1);
    },
  );

  testWidgets(
    'revoked while selected: asks again with a notice, never swaps in another store',
    (tester) async {
      final service = FakeStoreContextService([storeA, storeB]);
      final probe = _Probe();
      late WidgetRef capturedRef;
      await _pump(
        tester,
        service,
        probe,
        wrap: (gate) => Consumer(
          builder: (context, ref, _) {
            capturedRef = ref;
            return gate;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('store-choice-${storeA.id}')));
      await tester.pumpAndSettle();
      expect(find.text('content for Store A'), findsOneWidget);

      service.stores = [storeB];
      await capturedRef
          .read(storeContextProvider.notifier)
          .revalidateAfterForbidden();
      await tester.pumpAndSettle();

      expect(find.text('content for Store A'), findsNothing);
      expect(
        find.byKey(const ValueKey('store-revoked-notice')),
        findsOneWidget,
      );
      expect(find.text(_l10n.storeContextRevoked(storeA.name)), findsOneWidget);
      expect(
        find.text('content for Store B'),
        findsNothing,
        reason: 'the user chooses again',
      );
      await tester.tap(find.byKey(ValueKey('store-choice-${storeB.id}')));
      await tester.pumpAndSettle();
      expect(find.text('content for Store B'), findsOneWidget);
    },
  );

  group('describeStoreFailure', () {
    Future<String> run(
      WidgetTester tester,
      FakeStoreContextService service,
      Object error, {
      void Function()? beforeFail,
    }) async {
      String? message;
      await _pump(
        tester,
        service,
        _Probe(),
        wrap: (gate) => Consumer(
          builder: (context, ref, _) => Column(
            children: [
              Expanded(child: gate),
              TextButton(
                key: const ValueKey('fail'),
                onPressed: () async {
                  message = await describeStoreFailure(
                    context,
                    ref,
                    error,
                    fallback: (raw) => 'fallback: $raw',
                  );
                },
                child: const Text('fail'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (find
          .byKey(ValueKey('store-choice-${storeA.id}'))
          .evaluate()
          .isNotEmpty) {
        await tester.tap(find.byKey(ValueKey('store-choice-${storeA.id}')));
        await tester.pumpAndSettle();
      }
      beforeFail?.call();
      await tester.tap(find.byKey(const ValueKey('fail')));
      await tester.pumpAndSettle();
      return message!;
    }

    testWidgets('no store selected', (tester) async {
      expect(
        await run(
          tester,
          FakeStoreContextService([storeA]),
          const StoreNotSelectedException(),
        ),
        _l10n.storeContextSelectFirst,
      );
    });

    testWidgets('403 and the store is still permitted: a permission error', (
      tester,
    ) async {
      final service = FakeStoreContextService([storeA, storeB]);
      expect(
        await run(
          tester,
          service,
          ApiException('Access forbidden', statusCode: 403),
        ),
        _l10n.storeContextForbidden(storeA.name),
      );
      expect(service.calls, 2, reason: 'initial read + one re-read');
    });

    testWidgets(
      '403 and the store is no longer permitted: access may have been revoked',
      (tester) async {
        final service = FakeStoreContextService([storeA, storeB]);
        expect(
          await run(
            tester,
            service,
            ApiException('Access forbidden', statusCode: 403),
            // Revoked after the user selected Store A, before the failing request is explained.
            beforeFail: () => service.stores = [storeB],
          ),
          _l10n.storeContextRevoked(storeA.name),
        );
      },
    );

    testWidgets('other failures keep their own message and cause no re-read', (
      tester,
    ) async {
      final service = FakeStoreContextService([storeA]);
      expect(
        await run(
          tester,
          service,
          ApiException('Not enough stock', statusCode: 400),
        ),
        'fallback: Not enough stock',
      );
      expect(service.calls, 1);
    });
  });
}
