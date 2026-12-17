import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/category_tabs.dart';

import 'test_l10n_helper.dart';

/// The `InkWell` behind a pill's label — a plain `GestureDetector` (what
/// this used to be) has no hover/press feedback at all; this is what makes
/// a pill pick one up.
InkWell _pillInkWell(WidgetTester tester, String label) {
  return tester.widget<InkWell>(
    find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required List<Category> categories,
  int? selectedId,
}) async {
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      theme: PosTheme.lightTheme,
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(
        body: CategoryTabs(
          categories: categories,
          selectedId: selectedId,
          onSelected: (_) {},
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  group('hover/press feedback', () {
    final categories = [
      Category(id: 1, nameEn: 'Coffee', nameKm: 'កាហ្វេ', active: true),
    ];

    testWidgets(
        'an unselected pill sets NO explicit hover/splash color, so it '
        'inherits the app\'s main-color-tinted theme default', (tester) async {
      await _pump(tester, categories: categories, selectedId: null);

      final coffee = _pillInkWell(tester, 'Coffee');
      expect(coffee.hoverColor, isNull);
      expect(coffee.splashColor, isNull);
    });

    testWidgets(
        'the SELECTED pill (already a solid main-color fill) gets its own '
        'dark overlay instead — the theme\'s main-color hover would be '
        'invisible on a background that\'s already that color', (tester) async {
      await _pump(tester, categories: categories, selectedId: 1);

      final coffee = _pillInkWell(tester, 'Coffee');
      expect(coffee.hoverColor, isNot(isNull));
      expect(coffee.splashColor, isNot(isNull));
      // Dark (not another shade of the main color) so it reads regardless
      // of which main color is currently selected.
      expect(coffee.hoverColor, Colors.black.withValues(alpha: 0.08));
      expect(coffee.splashColor, Colors.black.withValues(alpha: 0.12));
    });

    testWidgets(
        'the whole pill is one Material ink surface — tapping '
        'anywhere on it (not just exactly on the text) still selects it',
        (tester) async {
      int? tapped;
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(
            body: CategoryTabs(
              categories: categories,
              selectedId: null,
              onSelected: (id) => tapped = id,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Tap the InkWell itself (its full padded area), not just its Text
      // descendant — confirms the tap target isn't shrunk to the label.
      await tester.tap(find.ancestor(
        of: find.text('Coffee'),
        matching: find.byType(InkWell),
      ));
      await tester.pumpAndSettle();

      expect(tapped, 1);
    });
  });
  testWidgets('CategoryTabs shows all categories and handles taps',
      (tester) async {
    final categories = [
      Category(id: 1, nameEn: 'Coffee', nameKm: 'កាហ្វេ', active: true),
      Category(id: 2, nameEn: 'Tea', nameKm: 'តែ', active: true),
    ];
    int? selected;

    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(
        body: CategoryTabs(
          categories: categories,
          selectedId: null,
          onSelected: (id) => selected = id,
        ),
      ),
    )));
    await tester.pumpAndSettle();

    // should render "All" plus each category name — plain text pills, no
    // per-category icon/emoji (see CategoryTabs's doc comment: clean,
    // Loyverse-inspired pill buttons).
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('Tea'), findsOneWidget);

    // tap the Tea tab
    await tester.tap(find.text('Tea'));
    await tester.pumpAndSettle();
    expect(selected, equals(2));

    // tap All
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(selected, isNull);
  });

  testWidgets('CategoryTabs can be vertical', (tester) async {
    final categories = [
      Category(id: 1, nameEn: 'Foo', nameKm: 'ហ្វូ', active: true),
      Category(id: 2, nameEn: 'Bar', nameKm: 'បារ', active: true),
    ];
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(
        body: SizedBox(
          height: 300,
          child: CategoryTabs(
            categories: categories,
            selectedId: 2,
            onSelected: (_) {},
            vertical: true,
          ),
        ),
      ),
    )));
    await tester.pumpAndSettle();

    // verify that the tabs scroll vertically by checking the
    // SingleChildScrollView direction.
    final scroll = find.byWidgetPredicate((widget) {
      return widget is SingleChildScrollView &&
          widget.scrollDirection == Axis.vertical;
    });
    expect(scroll, findsOneWidget);
  });
}
