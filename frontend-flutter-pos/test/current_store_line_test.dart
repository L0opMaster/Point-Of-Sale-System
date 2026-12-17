// Multi-store step 4: the held tickets, receipts and shift history screens show which store they are for - the device's store.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/widgets/current_store_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

void main() {
  testWidgets('the store line names the device store, and shows nothing without one', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Future<void> show(List<Override> overrides) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: overrides,
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: Consumer(builder: (context, ref, _) {
            ref.watch(deviceRegisterProvider);
            return const CurrentStoreLine();
          })),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await show(trustedStore(storeId: 7, storeName: 'Store Seven'));
    expect(find.text('Store: Store Seven'), findsOneWidget);
    await show([
      ...deviceOverrides(FakeDeviceService((_) => unboundDeviceJson)),
      myStoresProvider.overrideWith((ref) async => const <PermittedStore>[]),
    ]);
    expect(find.byKey(const ValueKey('current-store-line')), findsNothing);
  });
}
