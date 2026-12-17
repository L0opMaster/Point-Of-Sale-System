// The "To store" picker of a new transfer is fed by GET /api/stores/destinations (id + name of every store a transfer
// can send to), NOT by the user's permitted stores - a warehouse sends to branches it has no membership in. The
// "From store" picker still lists only the permitted stores. Loading, empty, 403 and failure each have a visible state.
import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_transfer_order.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

final _l10n = AppLocalizationsEn();
const _destinationsPath = '/api/stores/destinations';

/// Answers the destinations call from [destinations] (status + body), optionally holding it until [gate] completes or
/// failing it like a dropped connection; everything else is answered like store_pickers_test.dart does.
class _Backend extends ScriptedBackend {
  _Backend({
    this.destinations = const (
      200,
      <Object>[
        {'id': 5, 'name': 'Store A'},
        {'id': 9, 'name': 'Store B'},
        {'id': 12, 'name': 'Warehouse Z'},
      ],
    ),
  }) : permitted = const [
         {'id': 5, 'name': 'Store A', 'address': null},
         {'id': 9, 'name': 'Store B', 'address': null},
       ],
       super((call) => (200, <Object>[]));

  (int, Object?) destinations;
  List<Map<String, Object?>> permitted;
  Completer<void>? gate;
  bool dropConnection = false;

  @override
  (int, Object?) Function(Call call) get respond => (call) {
    switch ('${call.method} ${call.path}') {
      case 'GET /api/users/me/stores':
        return (200, permitted);
      case 'GET $_destinationsPath':
        return destinations;
      case 'GET /api/products/pos-catalog':
        return (
          200,
          [
            {
              'id': 1,
              'nameEn': 'Cola',
              'nameKm': 'Cola',
              'sku': 'C1',
              'price': 1,
              'active': true,
            },
          ],
        );
      case 'POST /api/inventory/transfers':
        return (200, {'id': 3, 'status': 'DRAFT', 'lines': <Object>[]});
      default:
        return (200, <Object>[]);
    }
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == _destinationsPath) {
      if (gate != null) await gate!.future;
      if (dropConnection) {
        calls.add(Call(options.method, options.path, {}, null));
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }
    }
    return super.fetch(options, requestStream, cancelFuture);
  }
}

Future<void> _pump(WidgetTester tester, _Backend backend) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  backend.install();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [signedInAs(testUser)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const CreateTransferOrder(),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester, String label) async {
  await tester.tap(
    find.widgetWithText(DropdownButtonFormField<int>, label).first,
  );
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, String label) {
  final field = tester.widget<DropdownButtonFormField<int>>(
    find.widgetWithText(DropdownButtonFormField<int>, label),
  );
  return field.onChanged != null;
}

void main() {
  testWidgets(
    'the To picker offers every destination - including a store the user is not a member of - and the From picker does not',
    (tester) async {
      final backend = _Backend();
      await _pump(tester, backend);
      await tester.pumpAndSettle();

      expect(backend.where('GET', _destinationsPath), hasLength(1));
      expect(backend.calls.where((c) => c.path == '/api/stores'), isEmpty);

      await _open(tester, _l10n.createTransferOrderToStore);
      expect(find.text('Store A'), findsWidgets);
      expect(find.text('Store B'), findsWidgets);
      expect(find.text('Warehouse Z'), findsOneWidget);
      await tester.tap(find.text('Warehouse Z'));
      await tester.pumpAndSettle();

      await _open(tester, _l10n.createTransferOrderFromStore);
      expect(
        find.text('Warehouse Z'),
        findsOneWidget,
        reason: 'only the selected To value, not a From option',
      );
      await tester.tap(find.text('Store B').last);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('the To picker shows a loading state until the list arrives', (
    tester,
  ) async {
    final backend = _Backend()..gate = Completer<void>();
    await _pump(tester, backend);
    await tester.pump();
    await tester.pump();

    expect(
      find.text(_l10n.createTransferOrderDestinationsLoading),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(_enabled(tester, _l10n.createTransferOrderToStore), isFalse);

    backend.gate!.complete();
    await tester.pumpAndSettle();
    expect(
      find.text(_l10n.createTransferOrderDestinationsLoading),
      findsNothing,
    );
    expect(_enabled(tester, _l10n.createTransferOrderToStore), isTrue);
  });

  testWidgets(
    'an empty list says so, the picker is disabled and saving is refused',
    (tester) async {
      final backend = _Backend(destinations: (200, <Object>[]));
      await _pump(tester, backend);
      await tester.pumpAndSettle();

      expect(
        find.text(_l10n.createTransferOrderDestinationsEmpty),
        findsOneWidget,
      );
      expect(_enabled(tester, _l10n.createTransferOrderToStore), isFalse);

      await tester.tap(find.text(_l10n.commonSave));
      await tester.pumpAndSettle();
      expect(
        find.text(_l10n.createTransferOrderSelectBothStores),
        findsOneWidget,
      );
      expect(backend.where('POST', '/api/inventory/transfers'), isEmpty);
    },
  );

  testWidgets('a permission refusal (403) is shown as such, without a retry', (
    tester,
  ) async {
    final backend = _Backend(destinations: (403, {'message': 'Forbidden'}));
    await _pump(tester, backend);
    await tester.pumpAndSettle();

    expect(
      find.text(_l10n.createTransferOrderDestinationsForbidden),
      findsOneWidget,
    );
    expect(find.text(_l10n.createTransferOrderDestinationsError), findsNothing);
    expect(
      find.byIcon(Icons.refresh),
      findsNothing,
      reason: 'asking again would not help',
    );
    expect(_enabled(tester, _l10n.createTransferOrderToStore), isFalse);
    expect(
      backend.where('GET', _destinationsPath),
      hasLength(1),
      reason: 'no silent retry',
    );
  });

  testWidgets('a server error offers a retry that recovers', (tester) async {
    final backend = _Backend(destinations: (500, {'message': 'boom'}));
    await _pump(tester, backend);
    await tester.pumpAndSettle();

    expect(
      find.text(_l10n.createTransferOrderDestinationsError),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.refresh), findsOneWidget);

    backend.destinations = (
      200,
      <Object>[
        {'id': 12, 'name': 'Warehouse Z'},
      ],
    );
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(backend.where('GET', _destinationsPath), hasLength(2));
    expect(find.text(_l10n.createTransferOrderDestinationsError), findsNothing);
    expect(_enabled(tester, _l10n.createTransferOrderToStore), isTrue);
    await _open(tester, _l10n.createTransferOrderToStore);
    expect(find.text('Warehouse Z'), findsOneWidget);
  });

  testWidgets(
    'a dropped connection is a network error with a retry, not a crash or an empty list',
    (tester) async {
      final backend = _Backend()..dropConnection = true;
      await _pump(tester, backend);
      await tester.pumpAndSettle();

      expect(
        find.text(_l10n.createTransferOrderDestinationsError),
        findsOneWidget,
      );
      expect(
        find.text(_l10n.createTransferOrderDestinationsEmpty),
        findsNothing,
      );
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a transfer to a non-member destination is created with that destination id',
    (tester) async {
      final backend = _Backend();
      await _pump(tester, backend);
      await tester.pumpAndSettle();

      await _open(tester, _l10n.createTransferOrderFromStore);
      await tester.tap(find.text('Store A').last);
      await tester.pumpAndSettle();
      await _open(tester, _l10n.createTransferOrderToStore);
      await tester.tap(find.text('Warehouse Z'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.inventoryProductLabel).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cola').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.commonSave));
      await tester.pumpAndSettle();

      final post =
          backend.where('POST', '/api/inventory/transfers').single.body as Map;
      expect(post['fromStoreId'], 5);
      expect(post['toStoreId'], 12);
    },
  );

  testWidgets(
    'the destination must be one of the offered stores: nothing is sent when it is not chosen',
    (tester) async {
      final backend = _Backend();
      await _pump(tester, backend);
      await tester.pumpAndSettle();
      await _open(tester, _l10n.createTransferOrderFromStore);
      await tester.tap(find.text('Store A').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text(_l10n.commonSave));
      await tester.pumpAndSettle();
      expect(
        find.text(_l10n.createTransferOrderSelectBothStores),
        findsOneWidget,
      );
      expect(backend.where('POST', '/api/inventory/transfers'), isEmpty);
    },
  );
}
