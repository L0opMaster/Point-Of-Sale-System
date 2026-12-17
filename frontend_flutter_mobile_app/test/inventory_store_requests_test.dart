// Every store-dependent inventory request carries the user's SELECTED store, and none is made without one.
// Runs the real services and providers against a scripted HTTP backend that records each call.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/production_models.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/providers/inventory_provider.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/providers/production_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

/// One row of GET /api/users/me/stores.
Map<String, Object?> _row(int id, String name) => {
  'id': id,
  'name': name,
  'address': null,
};

class _World {
  _World(this.permitted, {this.movementsStatus = 200}) {
    SharedPreferences.setMockInitialValues({});
    backend = ScriptedBackend(_respond)..install();
    userState = StateProvider<User?>((ref) => testUser);
    container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith((ref) => ref.watch(userState)),
      ],
    );
    container.listen(storeContextProvider, (_, _) {});
  }

  List<Map<String, Object?>> permitted;
  int movementsStatus;
  late final ScriptedBackend backend;
  late final StateProvider<User?> userState;
  late final ProviderContainer container;

  (int, Object?) _respond(Call c) {
    switch ('${c.method} ${c.path}') {
      case 'GET /api/users/me/stores':
        return (200, permitted);
      case 'GET /api/inventory/movements':
        return (
          movementsStatus,
          movementsStatus == 200
              ? [
                  {
                    'productId': 1,
                    'productNameEn': 'Cola',
                    'storeId': c.query['storeId'],
                    'movementType': 'IN',
                    'quantity': 3,
                    'createdAt': '2026-10-09T10:00:00Z',
                  },
                ]
              : {'message': 'Access Denied'},
        );
      case 'GET /api/inventory/valuation':
        return (200, {'items': [], 'totalValue': 0});
      case 'GET /api/inventory/counts':
        return (200, <Object>[]);
      case 'GET /api/suppliers':
        return (
          200,
          [
            {'id': 1, 'name': 'Supplier of the first user', 'active': true},
          ],
        );
      default:
        return (200, <String, Object>{});
    }
  }

  /// Lets in-flight (Dio) requests and the provider rebuilds they cause finish.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  StoreContextNotifier get stores =>
      container.read(storeContextProvider.notifier);

  Future<void> start() async {
    container.read(storeContextProvider);
    await settle();
  }

  Iterable<Call> inventoryCalls() =>
      backend.calls.where((c) => c.path != '/api/users/me/stores');
}

Future<_World> _world(
  List<Map<String, Object?>> permitted, {
  int movementsStatus = 200,
}) async {
  final w = _World(permitted, movementsStatus: movementsStatus);
  addTearDown(w.container.dispose);
  await w.start();
  return w;
}

void main() {
  group('every applicable request sends the selected store', () {
    test('movements, counts, valuation and adjustments', () async {
      final w = await _world([_row(5, 'Store A')]);
      expect(w.container.read(selectedStoreIdProvider), 5);

      await w.container.read(movementsProvider.notifier).load();
      await w.container.read(inventoryValuationProvider.notifier).loadReport();
      final count = w.container.read(inventoryCountProvider.notifier);
      await count.load();
      await count.startCount();
      await count.recordEntry(snapshotId: 11, countedQuantity: 4);
      await count.post();
      await w.container
          .read(movementsProvider.notifier)
          .createAdjustment(productId: 1, quantity: 2, reason: 'Found');

      Call one(String m, String p) => w.backend.where(m, p).first;
      expect(one('GET', '/api/inventory/movements').query['storeId'], 5);
      expect(one('GET', '/api/inventory/valuation').query['storeId'], 5);
      expect(one('GET', '/api/inventory/counts').query['storeId'], 5);
      expect(one('POST', '/api/inventory/snapshots').query['storeId'], 5);
      expect(
        (one('POST', '/api/inventory/counts/entry').body as Map)['storeId'],
        5,
      );
      expect(
        (one('POST', '/api/inventory/counts/entry').body as Map)['snapshotId'],
        11,
        reason: 'unrelated ids stay',
      );
      expect(
        (one('POST', '/api/inventory/counts/post').body as Map)['storeId'],
        5,
      );
      expect((one('POST', '/api/inventory/adjust').body as Map)['storeId'], 5);
      expect(
        (one('POST', '/api/inventory/adjust').body as Map)['productId'],
        1,
      );
      // Every inventory call named a store, and it is the selected one - no store 1.
      for (final c in w.inventoryCalls().where(
        (c) => c.path.startsWith('/api/inventory'),
      )) {
        final store =
            c.query['storeId'] ??
            (c.body is Map ? (c.body as Map)['storeId'] : null);
        expect(store, 5, reason: '$c');
      }
    });

    test('production availability and creation', () async {
      final w = await _world([_row(5, 'Store A')]);
      final orders = w.container.read(productionOrdersProvider.notifier);
      try {
        await orders.checkAvailability(
          recipeId: 3,
          storeId: w.container.read(selectedStoreIdProvider)!,
          producedQuantity: 2,
        );
      } catch (_) {
        // the fake answers an empty object; only the request matters here
      }
      await orders.create(
        ProductionOrder(recipeId: 3, storeId: 5, plannedQuantity: 2),
      );
      expect(
        (w.backend
                .where('POST', '/api/production/orders/check-availability')
                .first
                .body
            as Map)['storeId'],
        5,
      );
      expect(
        (w.backend.where('POST', '/api/production/orders').first.body
            as Map)['storeId'],
        5,
      );
    });
  });

  group('nothing is requested without a selected store', () {
    test('several memberships and none chosen', () async {
      final w = await _world([_row(5, 'Store A'), _row(9, 'Store B')]);
      expect(w.container.read(selectedStoreIdProvider), isNull);

      await w.container.read(movementsProvider.notifier).load();
      await w.container.read(inventoryValuationProvider.notifier).loadReport();
      await w.container.read(inventoryCountProvider.notifier).load();
      await expectLater(
        w.container.read(inventoryCountProvider.notifier).startCount(),
        throwsA(isA<StoreNotSelectedException>()),
      );
      await expectLater(
        w.container.read(inventoryCountProvider.notifier).post(),
        throwsA(isA<StoreNotSelectedException>()),
      );
      await expectLater(
        w.container
            .read(inventoryCountProvider.notifier)
            .recordEntry(snapshotId: 1, countedQuantity: 1),
        throwsA(isA<StoreNotSelectedException>()),
      );
      await expectLater(
        w.container
            .read(movementsProvider.notifier)
            .createAdjustment(productId: 1, quantity: 1),
        throwsA(isA<StoreNotSelectedException>()),
      );
      await expectLater(
        w.container
            .read(productionOrdersProvider.notifier)
            .create(ProductionOrder(recipeId: 1, plannedQuantity: 1)),
        throwsA(isA<StoreNotSelectedException>()),
      );
      expect(w.inventoryCalls(), isEmpty, reason: 'no request left the app');
    });

    test('no memberships at all', () async {
      final w = await _world([]);
      await w.container.read(movementsProvider.notifier).load();
      await expectLater(
        w.container
            .read(movementsProvider.notifier)
            .createAdjustment(productId: 1, quantity: 1),
        throwsA(isA<StoreNotSelectedException>()),
      );
      expect(w.inventoryCalls(), isEmpty);
    });
  });

  group('switching stores and sessions', () {
    test(
      'switching stores drops the other store\'s data and reloads for the new one',
      () async {
        final w = await _world([_row(5, 'Store A'), _row(9, 'Store B')]);
        w.stores.select(5);
        await w.container.read(movementsProvider.notifier).load();
        expect(
          w.container.read(movementsProvider).valueOrNull?.single.storeId,
          5,
        );

        w.stores.select(9);
        // The provider was rebuilt for store B: store A's rows are gone before anything is loaded.
        expect(w.container.read(movementsProvider).valueOrNull, isNull);
        await w.container.read(movementsProvider.notifier).load();
        expect(
          w.container.read(movementsProvider).valueOrNull?.single.storeId,
          9,
        );
        expect(
          w.backend
              .where('GET', '/api/inventory/movements')
              .map((c) => c.query['storeId']),
          [5, 9],
        );
      },
    );

    test('logout clears store-dependent and other inventory data', () async {
      final w = await _world([_row(5, 'Store A')]);
      await w.container.read(movementsProvider.notifier).load();
      await w.container.read(suppliersProvider.notifier).loadSuppliers();
      expect(w.container.read(movementsProvider).valueOrNull, isNotNull);
      expect(w.container.read(suppliersProvider).valueOrNull, isNotEmpty);

      w.container.read(w.userState.notifier).state = null;
      await w.settle();
      expect(w.container.read(selectedStoreIdProvider), isNull);
      expect(w.container.read(movementsProvider).valueOrNull, isNull);
      expect(w.container.read(suppliersProvider).valueOrNull, isNull);
      await w.container.read(movementsProvider.notifier).load();
      expect(
        w.backend.where('GET', '/api/inventory/movements'),
        hasLength(1),
        reason: 'no request after logout',
      );
    });

    test(
      'a second account does not see the first account\'s data or store',
      () async {
        final w = await _world([_row(5, 'Store A')]);
        await w.container.read(movementsProvider.notifier).load();
        w.permitted = [_row(9, 'Store B')];
        w.container.read(w.userState.notifier).state = otherUser;
        await w.settle();
        expect(w.container.read(selectedStoreIdProvider), 9);
        expect(w.container.read(movementsProvider).valueOrNull, isNull);
      },
    );
  });

  group('403 from a store-dependent load', () {
    test(
      'revoked: the selection is cleared after ONE re-read and the load is not retried',
      () async {
        final w = await _world([
          _row(5, 'Store A'),
          _row(9, 'Store B'),
        ], movementsStatus: 403);
        w.stores.select(5);
        w.permitted = [_row(9, 'Store B')];

        await w.container.read(movementsProvider.notifier).load();
        await w.settle();

        expect(w.container.read(selectedStoreIdProvider), isNull);
        expect(
          w.container.read(storeContextProvider).revokedStoreName,
          'Store A',
        );
        expect(
          w.backend.where('GET', '/api/users/me/stores'),
          hasLength(2),
          reason: 'one initial read + one re-read',
        );
        expect(
          w.backend.where('GET', '/api/inventory/movements'),
          hasLength(1),
          reason: 'not retried',
        );
      },
    );

    test(
      'still permitted: selection kept, it is a permission error, no loop',
      () async {
        final w = await _world([_row(5, 'Store A')], movementsStatus: 403);
        await w.container.read(movementsProvider.notifier).load();
        await w.settle();

        expect(w.container.read(selectedStoreIdProvider), 5);
        final error = w.container.read(movementsProvider).error;
        expect(error, isA<ApiException>());
        expect((error as ApiException).statusCode, 403);
        expect(w.backend.where('GET', '/api/users/me/stores'), hasLength(2));
        expect(
          w.backend.where('GET', '/api/inventory/movements'),
          hasLength(1),
        );
      },
    );
  });
}
