import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/models/store_type.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_admin_service.dart';
import 'package:frontend_flutter_pos/features/home/widgets/route_guard.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

void main() {
  group('StoreType & StoreFeatures', () {
    test('parses all three store types and defaults unknown/null to restaurant', () {
      expect(StoreType.parse('RESTAURANT'), StoreType.restaurant);
      expect(StoreType.parse(' cafe '), StoreType.cafe);
      expect(StoreType.parse('minimart'), StoreType.minimart);
      expect(StoreType.parse(null), StoreType.restaurant);
      expect(StoreType.parse('UNKNOWN'), StoreType.restaurant);
    });

    test('PermittedStore.fromJson is backward-compatible when storeType/features omitted', () {
      final legacy = PermittedStore.fromJson(<String, dynamic>{'id': 1, 'name': 'Legacy Shop'});
      expect(legacy.storeType, StoreType.restaurant);
      expect(legacy.resolvedFeatures.diningTables, isTrue);

      final minimart = PermittedStore.fromJson(<String, dynamic>{
        'id': 2,
        'name': 'Quick Mart',
        'storeType': 'MINIMART',
        'features': <String, dynamic>{
          'diningTables': false,
          'kitchenDisplay': false,
          'waiterApp': false,
          'qrMenu': false,
          'modifiers': false,
          'waitingNumber': false,
          'openTickets': false,
          'barcodeFirst': true,
        },
      });
      expect(minimart.storeType, StoreType.minimart);
      expect(minimart.resolvedFeatures.barcodeFirst, isTrue);
      expect(minimart.resolvedFeatures.diningTables, isFalse);
    });

    test('StoreFeatures.allowsRoute hides dining/modifier routes for Minimart and tables for Cafe', () {
      final restaurant = StoreFeatures.forType(StoreType.restaurant);
      expect(restaurant.allowsRoute('tables'), isTrue);
      expect(restaurant.allowsRoute('open-tickets'), isTrue);
      expect(restaurant.allowsRoute('modifiers'), isTrue);

      final cafe = StoreFeatures.forType(StoreType.cafe);
      expect(cafe.allowsRoute('tables'), isFalse);
      expect(cafe.allowsRoute('add-table'), isFalse);
      expect(cafe.allowsRoute('reservations'), isFalse);
      expect(cafe.allowsRoute('open-tickets'), isTrue);
      expect(cafe.allowsRoute('modifiers'), isTrue);

      final minimart = StoreFeatures.forType(StoreType.minimart);
      expect(minimart.allowsRoute('tables'), isFalse);
      expect(minimart.allowsRoute('open-tickets'), isFalse);
      expect(minimart.allowsRoute('modifiers'), isFalse);
      expect(minimart.allowsRoute('report-sales-by-modifier'), isFalse);
      expect(minimart.allowsRoute('pos'), isTrue);
      expect(minimart.allowsRoute('inventory'), isTrue);
      expect(minimart.allowsRoute('items'), isTrue);
    });

    test('StoreRecord.fromJson parses storeType and defaults to restaurant', () {
      final cafe = StoreRecord.fromJson(<String, dynamic>{'id': 5, 'name': 'Bean Bar', 'storeType': 'CAFE'});
      expect(cafe.storeType, StoreType.cafe);

      final legacy = StoreRecord.fromJson(<String, dynamic>{'id': 6, 'name': 'Old Branch'});
      expect(legacy.storeType, StoreType.restaurant);
    });

    test('activeStoreFeaturesProvider tracks the active store type', () async {
      final container = ProviderContainer(
        overrides: [
          myStoresProvider.overrideWith((ref) async => const <PermittedStore>[
                PermittedStore(id: 1, name: 'Quick Mart', storeType: StoreType.minimart),
              ]),
          activeStoreIdProvider.overrideWithValue(1),
        ],
      );
      addTearDown(container.dispose);

      await container.read(myStoresProvider.future);
      final features = container.read(activeStoreFeaturesProvider);
      expect(features.barcodeFirst, isTrue);
      expect(features.diningTables, isFalse);
      expect(features.modifiers, isFalse);
    });

    testWidgets('RouteGuard blocks /tables on Minimart & Cafe, allows on Restaurant', (tester) async {
      final ownerWithTableRights = User(
        id: 1,
        email: 'owner@shop.local',
        fullName: 'Owner',
        roles: const <String>['OWNER'],
        permissions: const <String>['DINING_TABLES_VIEW', 'CATALOG_MODIFIERS_VIEW', 'POS_OPEN_TICKETS_VIEW'],
      );

      Future<void> pumpRoute(String route, StoreType type) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(ownerWithTableRights),
              activeStoreFeaturesProvider.overrideWithValue(StoreFeatures.forType(type)),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: RouteGuard(route: route, child: const Scaffold(body: Text('ALLOWED_PAGE'))),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpRoute('/tables', StoreType.minimart);
      expect(find.text('ALLOWED_PAGE'), findsNothing);
      expect(find.byKey(const ValueKey('no-access:/tables')), findsOneWidget);

      await pumpRoute('/tables', StoreType.cafe);
      expect(find.text('ALLOWED_PAGE'), findsNothing);
      expect(find.byKey(const ValueKey('no-access:/tables')), findsOneWidget);

      await pumpRoute('/modifiers', StoreType.cafe);
      expect(find.text('ALLOWED_PAGE'), findsOneWidget);

      await pumpRoute('/tables', StoreType.restaurant);
      expect(find.text('ALLOWED_PAGE'), findsOneWidget);
    });
  });
}
