// The signed-in user's permitted stores and their selection (GET /api/users/me/stores). The selection is UI context
// only - the backend authorizes every request again - so what matters here is that it is never invented, never
// outlives the session it was made in, and is dropped (not silently replaced) when access is gone.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/models/permitted_store.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';

import 'support/store_context_support.dart';

/// A container whose signed-in user can be changed, like a login / logout / account switch.
class _Session {
  _Session(this.service, {User? user}) {
    userState = StateProvider<User?>((ref) => user);
    container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith((ref) => ref.watch(userState)),
        storesAre(service),
      ],
    );
  }

  final FakeStoreContextService service;
  late final StateProvider<User?> userState;
  late final ProviderContainer container;

  StoreContextState get state => container.read(storeContextProvider);
  StoreContextNotifier get notifier =>
      container.read(storeContextProvider.notifier);
  void signIn(User? user) => container.read(userState.notifier).state = user;

  Future<void> settle() => Future<void>.delayed(Duration.zero);
}

Future<_Session> _ready(
  List<PermittedStore> stores, {
  User? user = testUser,
}) async {
  final s = _Session(FakeStoreContextService(stores), user: user);
  addTearDown(s.container.dispose);
  s.container.listen(storeContextProvider, (_, _) {});
  await s.settle();
  return s;
}

void main() {
  // the last store the user chose is remembered between runs; every test starts with none remembered
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('loading the permitted stores', () {
    test('nobody is signed in: nothing is requested', () async {
      final s = await _ready([storeA], user: null);
      expect(s.state.status, StoreContextStatus.signedOut);
      expect(s.service.calls, 0);
    });

    test('no memberships: no selection and no invented store', () async {
      final s = await _ready([]);
      expect(s.state.status, StoreContextStatus.noStores);
      expect(s.state.selected, isNull);
      expect(s.container.read(selectedStoreIdProvider), isNull);
    });

    test('exactly one membership is selected automatically', () async {
      final s = await _ready([storeA]);
      expect(s.state.status, StoreContextStatus.ready);
      expect(s.state.selected, storeA);
      expect(s.container.read(selectedStoreIdProvider), storeA.id);
    });

    test(
      'several memberships need an explicit choice - never the first one',
      () async {
        final s = await _ready([storeA, storeB]);
        expect(s.state.status, StoreContextStatus.needsSelection);
        expect(s.state.selected, isNull);
        expect(s.container.read(selectedStoreIdProvider), isNull);
      },
    );

    test(
      'choosing, switching, and ignoring a store that is not in the list',
      () async {
        final s = await _ready([storeA, storeB]);
        s.notifier.select(storeB.id);
        expect(s.state.selected, storeB);
        s.notifier.select(storeA.id);
        expect(s.state.selected, storeA);
        s.notifier.select(12345); // not permitted: ignored
        expect(s.state.selected, storeA);
        expect(s.state.stores, [storeA, storeB]);
      },
    );

    test('the address is optional', () {
      final withNull = PermittedStore.fromJson({
        'id': 3,
        'name': 'X',
        'address': null,
      });
      expect(withNull.address, isNull);
      expect(PermittedStore.fromJson({'id': 3, 'name': 'X'}).address, isNull);
      expect(
        PermittedStore.fromJson({
          'id': 3,
          'name': 'X',
          'address': 'Road 1',
        }).address,
        'Road 1',
      );
    });

    test('loading is visible while the request is in flight', () async {
      final service = FakeStoreContextService([storeA])
        ..gate = Completer<void>();
      final s = _Session(service, user: testUser);
      addTearDown(s.container.dispose);
      s.container.listen(storeContextProvider, (_, _) {});
      await s.settle();
      expect(s.state.status, StoreContextStatus.loading);
      service.gate!.complete();
      await s.settle();
      expect(s.state.status, StoreContextStatus.ready);
    });
  });

  group('failures', () {
    test('a network failure can be retried', () async {
      final service = FakeStoreContextService([storeA, storeB])
        ..error = ApiException('Connection timeout');
      final s = _Session(service, user: testUser);
      addTearDown(s.container.dispose);
      s.container.listen(storeContextProvider, (_, _) {});
      await s.settle();
      expect(s.state.status, StoreContextStatus.failed);
      expect(s.state.error, 'Connection timeout');

      service.error = null;
      await s.notifier.load();
      expect(s.state.status, StoreContextStatus.needsSelection);
    });

    test(
      '403 means the account cannot use stores - not a fallback to all stores',
      () async {
        final service = FakeStoreContextService([storeA])
          ..error = ApiException('Access forbidden', statusCode: 403);
        final s = _Session(service, user: testUser);
        addTearDown(s.container.dispose);
        s.container.listen(storeContextProvider, (_, _) {});
        await s.settle();
        expect(s.state.status, StoreContextStatus.accountProblem);
        expect(s.state.stores, isEmpty);
        expect(s.state.selected, isNull);
      },
    );

    test(
      '401 is a failure with no stores kept (the app also signs the user out)',
      () async {
        final service = FakeStoreContextService([storeA])
          ..error = ApiException('Unauthorized access', statusCode: 401);
        final s = _Session(service, user: testUser);
        addTearDown(s.container.dispose);
        s.container.listen(storeContextProvider, (_, _) {});
        await s.settle();
        expect(s.state.status, StoreContextStatus.failed);
        expect(s.state.statusCode, 401);
        expect(s.state.selected, isNull);
      },
    );

    test(
      'a malformed answer is a failure, not a silently shortened list',
      () async {
        final service = FakeStoreContextService([storeA])
          ..error = const FormatException('bad row');
        final s = _Session(service, user: testUser);
        addTearDown(s.container.dispose);
        s.container.listen(storeContextProvider, (_, _) {});
        await s.settle();
        expect(s.state.status, StoreContextStatus.failed);
        expect(
          () => PermittedStore.fromJson({'id': 'x', 'name': 'bad'}),
          throwsFormatException,
        );
        expect(() => PermittedStore.fromJson('nope'), throwsFormatException);
      },
    );

    test(
      'a reload keeps a ready context ready (screens keep their data)',
      () async {
        final s = await _ready([storeA]);
        final reload = s.notifier.load();
        expect(s.state.status, StoreContextStatus.ready);
        await reload;
        expect(s.state.selected, storeA);
      },
    );
  });

  group('session isolation', () {
    test('logout clears the stores and the selection', () async {
      final s = await _ready([storeA]);
      expect(s.state.selected, storeA);
      s.signIn(null);
      await s.settle();
      expect(s.state.status, StoreContextStatus.signedOut);
      expect(s.state.stores, isEmpty);
      expect(s.container.read(selectedStoreIdProvider), isNull);
    });

    test(
      'another account never inherits the previous selection or stores',
      () async {
        final s = await _ready([storeA, storeB]);
        s.notifier.select(storeB.id);
        expect(s.container.read(selectedStoreIdProvider), storeB.id);

        s.service.stores = [storeA];
        s.signIn(otherUser);
        await s.settle();
        // The new user's single store is chosen automatically; nothing of the first user's choice (store B) is left.
        expect(s.state.selected, storeA);
        expect(s.state.stores, [storeA]);

        // another account with several stores does not inherit it: nothing of the first user's choice leaks across accounts
        s.signIn(null);
        await s.settle();
        s.service.stores = [storeA, storeB];
        s.signIn(otherUser);
        await s.settle();
        expect(
          s.state.status,
          StoreContextStatus.needsSelection,
          reason: "the other account has not chosen: the first user's choice is not theirs",
        );
        expect(s.container.read(selectedStoreIdProvider), isNull);

        // the same user signing back in gets THEIR last used store as the default (multi-store step 3)
        s.signIn(testUser);
        await s.settle();
        expect(s.state.status, StoreContextStatus.ready);
        expect(s.container.read(selectedStoreIdProvider), storeB.id, reason: 'their own last used store');
      },
    );

    test('signing in again re-reads the stores from the server', () async {
      final s = await _ready([storeA]);
      expect(s.service.calls, 1);
      s.signIn(null);
      await s.settle();
      s.signIn(testUser);
      await s.settle();
      expect(s.service.calls, 2);
    });
  });

  group('403 from a store-dependent request', () {
    test(
      'selected store still permitted: a permission problem, selection kept, one request',
      () async {
        final s = await _ready([storeA, storeB]);
        s.notifier.select(storeA.id);
        final callsBefore = s.service.calls;
        final outcome = await s.notifier.revalidateAfterForbidden();
        expect(outcome, StoreRevalidation.stillPermitted);
        expect(s.state.selected, storeA);
        expect(s.service.calls, callsBefore + 1);
      },
    );

    test(
      'selected store revoked: selection cleared, user told, not silently replaced',
      () async {
        final s = await _ready([storeA, storeB]);
        s.notifier.select(storeA.id);
        s.service.stores = [storeB];
        final outcome = await s.notifier.revalidateAfterForbidden();
        expect(outcome, StoreRevalidation.revoked);
        expect(s.state.selected, isNull);
        expect(s.container.read(selectedStoreIdProvider), isNull);
        // Even with exactly one store left it is not chosen for the user.
        expect(s.state.status, StoreContextStatus.needsSelection);
        expect(s.state.revokedStoreName, storeA.name);
        s.notifier.select(storeB.id);
        expect(s.state.selected, storeB);
        expect(s.state.revokedStoreName, isNull);
      },
    );

    test(
      'every membership revoked: no stores, and the revoked store is named',
      () async {
        final s = await _ready([storeA]);
        s.service.stores = [];
        expect(
          await s.notifier.revalidateAfterForbidden(),
          StoreRevalidation.revoked,
        );
        expect(s.state.status, StoreContextStatus.noStores);
        expect(s.state.revokedStoreName, storeA.name);
      },
    );

    test(
      'the account itself is refused: account problem, nothing kept',
      () async {
        final s = await _ready([storeA]);
        s.service.error = ApiException('Access forbidden', statusCode: 403);
        expect(
          await s.notifier.revalidateAfterForbidden(),
          StoreRevalidation.accountProblem,
        );
        expect(s.state.status, StoreContextStatus.accountProblem);
        expect(s.state.selected, isNull);
      },
    );

    test('the list cannot be re-read: nothing is changed', () async {
      final s = await _ready([storeA]);
      s.service.error = ApiException('Connection timeout');
      expect(
        await s.notifier.revalidateAfterForbidden(),
        StoreRevalidation.unavailable,
      );
      expect(s.state.selected, storeA, reason: 'unknown is not revoked');
    });

    test(
      'concurrent 403s share ONE re-read - no request storm, no loop',
      () async {
        final s = await _ready([storeA]);
        final before = s.service.calls;
        s.service.gate = Completer<void>();
        final futures = [
          for (var i = 0; i < 5; i++) s.notifier.revalidateAfterForbidden(),
        ];
        s.service.gate!.complete();
        await Future.wait(futures);
        expect(s.service.calls, before + 1);
      },
    );
  });
}
