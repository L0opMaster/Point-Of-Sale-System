// An unbound Mobile user opens a shift in their SELECTED store: the request names the store and nothing else about
// where (no register, no terminal) - the backend decides whether the user may use it, and whether a register must be
// chosen. A refusal is explained and never retried with another store or register.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/shift_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

final _l10n = AppLocalizationsEn();

const _openedShift = {
  'id': 41,
  'status': 'OPEN',
  'openedAt': '2026-10-09T10:00:00Z',
  'openingCash': 0,
  'storeName': 'Store A',
};

/// [openStatus]/[openBody] answer POST /api/shifts/open; [stores] answers GET /api/users/me/stores.
class _Env {
  _Env({
    this.stores = const [],
    this.openStatus = 200,
    this.openBody = _openedShift,
  });

  List<Map<String, Object?>> stores;
  int openStatus;
  Object? openBody;

  late final ScriptedBackend backend = ScriptedBackend((call) {
    switch ('${call.method} ${call.path}') {
      case 'GET /api/users/me/stores':
        return (200, stores);
      case 'GET /api/shifts/current':
        return (200, null);
      case 'POST /api/shifts/open':
        return (openStatus, openBody);
      default:
        return (200, <Object>[]);
    }
  });

  Iterable<Call> get opens => backend.where('POST', '/api/shifts/open');
}

Map<String, Object?> _row(int id, String name) => {
  'id': id,
  'name': name,
  'address': null,
};

Future<void> _pump(WidgetTester tester, _Env env) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  env.backend.install();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [signedInAs(testUser)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const ShiftScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapOpenShift(WidgetTester tester) async {
  await tester.tap(find.text(_l10n.shiftScreenOpenShift));
  await tester.pumpAndSettle();
}

Future<void> _confirmOpen(WidgetTester tester) async {
  await tester.tap(find.text(_l10n.shiftScreenOpen));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'one membership: the shift is opened in that store, and only the store is named',
    (tester) async {
      final env = _Env(stores: [_row(5, 'Store A')]);
      await _pump(tester, env);
      await _tapOpenShift(tester);
      expect(find.byKey(const ValueKey('shift-store')), findsOneWidget);
      expect(find.text('Store: Store A'), findsOneWidget);

      await _confirmOpen(tester);
      expect(env.opens, hasLength(1));
      final body = env.opens.single.body as Map;
      expect(body['storeId'], 5);
      expect(body['openingCash'], 0);
      expect(body.keys.toSet(), {
        'openingCash',
        'storeId',
      }, reason: 'no register id, no other identity');
    },
  );

  testWidgets(
    'several memberships: the user chooses, and the chosen store is sent',
    (tester) async {
      final env = _Env(stores: [_row(5, 'Store A'), _row(9, 'Store B')]);
      await _pump(tester, env);
      await _tapOpenShift(tester);
      expect(
        find.text(_l10n.storeContextSelectTitle),
        findsOneWidget,
        reason: 'asked, not defaulted',
      );
      expect(env.opens, isEmpty);

      await tester.tap(find.byKey(const ValueKey('store-pick-9')));
      await tester.pumpAndSettle();
      expect(find.text('Store: Store B'), findsOneWidget);
      await _confirmOpen(tester);
      expect((env.opens.single.body as Map)['storeId'], 9);
    },
  );

  testWidgets('no memberships: nothing is requested and the user is told why', (
    tester,
  ) async {
    final env = _Env(stores: []);
    await _pump(tester, env);
    await _tapOpenShift(tester);
    expect(find.text(_l10n.storeContextNoStoresMessage), findsOneWidget);
    expect(env.opens, isEmpty);
  });

  testWidgets(
    'the store has several registers: an actionable message, one request, no retry',
    (tester) async {
      final env = _Env(
        stores: [_row(5, 'Store A')],
        openStatus: 400,
        openBody: {
          'message':
              'This store has several registers - choose one to open the shift on',
        },
      );
      await _pump(tester, env);
      await _tapOpenShift(tester);
      await _confirmOpen(tester);

      expect(find.text(_l10n.shiftOpenNeedsRegister), findsOneWidget);
      expect(
        env.opens,
        hasLength(1),
        reason: 'not retried with an arbitrary register or store',
      );
      expect((env.opens.single.body as Map).containsKey('registerId'), isFalse);
    },
  );

  testWidgets(
    '403, store still permitted: a permission message, stores re-read once, not retried',
    (tester) async {
      final env = _Env(
        stores: [_row(5, 'Store A')],
        openStatus: 403,
        openBody: {'message': 'Access Denied'},
      );
      await _pump(tester, env);
      await _tapOpenShift(tester);
      await _confirmOpen(tester);

      expect(find.text(_l10n.storeContextForbidden('Store A')), findsOneWidget);
      expect(env.opens, hasLength(1));
      expect(env.backend.where('GET', '/api/users/me/stores'), hasLength(2));
    },
  );

  testWidgets(
    '403, store revoked: says access may have been revoked and asks for a store again',
    (tester) async {
      final env = _Env(
        stores: [_row(5, 'Store A'), _row(9, 'Store B')],
        openStatus: 403,
        openBody: {'message': 'Access Denied'},
      );
      await _pump(tester, env);
      await _tapOpenShift(tester);
      await tester.tap(find.byKey(const ValueKey('store-pick-5')));
      await tester.pumpAndSettle();
      env.stores = [
        _row(9, 'Store B'),
      ]; // Store A is revoked before the request is answered
      await _confirmOpen(tester);

      expect(find.text(_l10n.storeContextRevoked('Store A')), findsOneWidget);
      expect(env.opens, hasLength(1));
      // The selection is gone: opening again asks which store to use. (The dialog stays up so the message can be read.)
      await tester.tap(find.text(_l10n.commonCancel));
      await tester.pumpAndSettle();
      await _tapOpenShift(tester);
      expect(find.text(_l10n.storeContextSelectTitle), findsOneWidget);
    },
  );
}
