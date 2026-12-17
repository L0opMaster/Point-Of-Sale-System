// The panel's colour: the system colour, or the store it is looking at (`GET /api/settings/stores/{id}/theme`).
import 'package:admin_panel_flutter_web/core/stores/store_theme.dart';
import 'package:admin_panel_flutter_web/core/theme/app_theme.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixtures.dart';
import 'support/fake_backend.dart';

const Color _red = Color(0xFFE53935);

Color _seedOnScreen(WidgetTester tester) => Theme.of(tester.element(find.byKey(const ValueKey('page-title')))).colorScheme.primary;

Color _primaryOf(Color seed) => appTheme(seed).colorScheme.primary;

Color _appBarColor(WidgetTester tester) {
  final BuildContext bar = tester.element(find.byType(AppBar));
  return tester.widget<AppBar>(find.byType(AppBar)).backgroundColor ?? Theme.of(bar).appBarTheme.backgroundColor!;
}

Future<void> _pick(WidgetTester tester, String option) async {
  await tester.tap(find.byKey(const ValueKey('store-switcher')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

double _contrast(Color a, Color b) {
  final double x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

Map<String, Object> _themes({Object one = const {'storeId': 1, 'primaryColor': '#E53935'}, Object two = const {'storeId': 2, 'primaryColor': null}}) =>
    {'/api/settings/stores/1/theme': one, '/api/settings/stores/2/theme': two};

void main() {
  test('the seed is kept recognisable and readable, whatever colour a store chooses', () {
    for (final Color seed in const [kSystemColor, Color(0xFF4CAF50), Color(0xFF2196F3), Color(0xFF9C27B0), Color(0xFFFF9800), _red, Color(0xFFFFEB3B), Colors.white, Colors.black]) {
      final ColorScheme s = appTheme(seed).colorScheme;
      expect(_contrast(s.primaryContainer, s.onPrimaryContainer), greaterThanOrEqualTo(4.4), reason: 'text on the App Bar and primary buttons: $seed');
      expect(_contrast(s.primary, s.surface), greaterThanOrEqualTo(4.5), reason: 'a selected entry on the page: $seed');
    }
    // a colour with room to spare is the App Bar's colour exactly
    expect(appTheme(const Color(0xFFFF9800)).colorScheme.primaryContainer, const Color(0xFFFF9800));
  });

  test('parseHexColor reads #RRGGBB, with or without the #, and nothing else', () {
    expect(parseHexColor('#E53935'), _red);
    expect(parseHexColor('e53935'), _red);
    for (final String? bad in [null, '', '#FFF', 'red', '#GGGGGG']) {
      expect(parseHexColor(bad), isNull, reason: bad);
    }
  });

  group('the App Bar, the primary buttons and the selected menu entry inherit the colour', () {
    testWidgets('the system colour on "All stores": no store has been asked for one', (tester) async {
      final FakeBackend b = await pumpAdmin(tester, extra: _themes());
      expect(_seedOnScreen(tester), _primaryOf(kSystemColor));
      expect(_appBarColor(tester), appTheme(kSystemColor).colorScheme.primaryContainer);
      expect(b.requests.where((r) => r.path.endsWith('/theme')), isEmpty);
    });

    testWidgets('the App Bar\'s controls stay on their own surface, so they read on any colour', (tester) async {
      await pumpAdmin(tester, extra: _themes());
      final BuildContext switcher = tester.element(find.byKey(const ValueKey('store-switcher')));
      final Finder box = find.ancestor(of: find.byKey(const ValueKey('store-switcher')), matching: find.byType(DecoratedBox)).first;
      expect((tester.widget<DecoratedBox>(box).decoration as BoxDecoration).color, Theme.of(switcher).colorScheme.surface);
      // the App Bar's near-white icon colour would vanish on that surface
      final BuildContext icon = tester.element(find.descendant(of: find.byKey(const ValueKey('store-switcher')), matching: find.byIcon(Icons.public)).first);
      expect(IconTheme.of(icon).color, Theme.of(switcher).colorScheme.onSurface);
    });

    testWidgets('a single-store locked user hides the store badge on the App Bar', (tester) async {
      await pumpAdmin(tester, allStoresAccess: false, myStores: [{'id': 1, 'name': 'Branch'}], extra: _themes());
      expect(find.byKey(const ValueKey('store-locked-badge')), findsNothing);
      expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    });

    testWidgets('a single-store OWNER hides StoreSwitcher AND still paints their store colour', (tester) async {
      await pumpAdmin(tester, allStoresAccess: true, myStores: [{'id': 1, 'name': 'Central'}], extra: _themes());
      expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
      expect(_seedOnScreen(tester), _primaryOf(_red));
    });

    testWidgets('a primary button is filled with it', (tester) async {
      await pumpAdmin(tester, extra: _themes());
      final ThemeData theme = Theme.of(tester.element(find.byKey(const ValueKey('page-title'))));
      expect(theme.filledButtonTheme.style!.backgroundColor!.resolve({}), theme.colorScheme.primaryContainer);
      expect(theme.filledButtonTheme.style!.foregroundColor!.resolve({}), theme.colorScheme.onPrimaryContainer);
    });
  });

  group('following the store filter', () {
    testWidgets('picking a store paints its colour, "All stores" brings the system colour back', (tester) async {
      final FakeBackend b = await pumpAdmin(tester, extra: _themes());
      await _pick(tester, 'Central');
      expect(b.to('/api/settings/stores/1/theme'), hasLength(1));
      expect(_seedOnScreen(tester), _primaryOf(_red));
      expect(_appBarColor(tester), appTheme(_red).colorScheme.primaryContainer);

      await _pick(tester, 'All stores');
      expect(_seedOnScreen(tester), _primaryOf(kSystemColor));
    });

    testWidgets('a store with no colour of its own, or still on the default, shows the system colour', (tester) async {
      await pumpAdmin(tester, extra: _themes(one: const {'storeId': 1, 'primaryColor': kDefaultStoreColorHex}));
      await _pick(tester, 'Central');
      expect(_seedOnScreen(tester), _primaryOf(kSystemColor));
      await _pick(tester, 'Riverside');
      expect(_seedOnScreen(tester), _primaryOf(kSystemColor));
    });

    testWidgets('a store the user may not read has no colour; a failed read keeps the one showing', (tester) async {
      await pumpAdmin(tester, extra: _themes(two: const FakeReply(500, {'message': 'down'})));
      await _pick(tester, 'Central');
      await _pick(tester, 'Riverside');
      expect(_seedOnScreen(tester), _primaryOf(_red), reason: 'a 500 is not "no colour"');
    });

    testWidgets('a 403 is simply no colour', (tester) async {
      await pumpAdmin(tester, extra: _themes(two: const FakeReply(403, {'message': 'no'})));
      await _pick(tester, 'Central');
      await _pick(tester, 'Riverside');
      expect(_seedOnScreen(tester), _primaryOf(kSystemColor));
    });
  });

  testWidgets('saving a new colour in Store Settings paints it at once', (tester) async {
    final FakeBackend b = await pumpAdmin(tester, permissions: [...adminPermissions, 'SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE'], extra: {
      '/api/settings/stores/1/theme': {'storeId': 1, 'primaryColor': null},
      'GET /api/settings/stores/1': {
        'storeId': 1,
        'storeName': 'Central',
        'fields': {'primaryColor': {'value': '#00897B', 'inherited': false, 'effective': '#00897B'}},
      },
      'PUT /api/settings/stores/1': <String, Object>{},
    });
    await _pick(tester, 'Central');
    expect(_seedOnScreen(tester), _primaryOf(kSystemColor));

    ProviderScope.containerOf(tester.element(find.byKey(const ValueKey('page-title')))).read(currentRouteProvider.notifier).state = 'store-settings';
    await tester.pumpAndSettle();
    final Finder field = find.byKey(const ValueKey('store-setting-primaryColor'));
    await tester.ensureVisible(field);
    await tester.enterText(field, '#E53935');
    b.routes['/api/settings/stores/1/theme'] = {'storeId': 1, 'primaryColor': '#E53935'};
    await tester.tap(find.byKey(const ValueKey('form-save')));
    await tester.pumpAndSettle();
    expect(_seedOnScreen(tester), _primaryOf(_red));
  });

  group('a user locked to their store', () {
    testWidgets('one store: its colour, without any choice to make or store badge on app bar', (tester) async {
      await pumpAdmin(tester, allStoresAccess: false, myStores: [{'id': 1, 'name': 'Branch'}], extra: _themes());
      expect(_seedOnScreen(tester), _primaryOf(_red));
      expect(find.byKey(const ValueKey('store-locked-badge')), findsNothing);
    });

    testWidgets('several stores: no single store to take a colour from', (tester) async {
      final FakeBackend b = await pumpAdmin(tester, allStoresAccess: false, myStores: [{'id': 1, 'name': 'A'}, {'id': 2, 'name': 'B'}], extra: _themes());
      expect(_seedOnScreen(tester), _primaryOf(kSystemColor));
      expect(b.requests.where((r) => r.path.endsWith('/theme')), isEmpty);
    });
  });
}
