// The Modifier list's two filter dropdowns (Required / Allow multiple) on the
// ADD MODIFIER row, and its delete button's main-color hover.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'fixtures/role_permissions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/modifier_management.dart';
import 'package:frontend_flutter_pos/features/pos/services/modifier_service.dart';

import 'test_l10n_helper.dart';

ModifierGroupResponse _group(
  int id,
  String name, {
  required bool required,
  required bool multi,
}) =>
    ModifierGroupResponse(
      id: id,
      nameEn: name,
      nameKm: name,
      isRequired: required,
      multiSelect: multi,
      active: true,
      displayOrder: id,
    );

class _FakeModifierService extends ModifierService {
  _FakeModifierService(this.groups);

  final List<ModifierGroupResponse> groups;

  @override
  Future<List<ModifierGroupResponse>> getGroups() async => [...groups];

  @override
  Future<ModifierGroupResponse> createGroup(ModifierGroupRequest request) =>
      throw UnimplementedError();

  @override
  Future<ModifierGroupResponse> updateGroup({
    required int groupId,
    required ModifierGroupRequest request,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> deleteGroup(int groupId) => throw UnimplementedError();

  @override
  Future<ModifierOptionResponse> addOption({
    required int groupId,
    required ModifierOptionRequest request,
  }) =>
      throw UnimplementedError();

  @override
  Future<ModifierOptionResponse> updateOption({
    required int optionId,
    required ModifierOptionRequest request,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> deleteOption(int optionId) => throw UnimplementedError();

  @override
  Future<List<int>> getGroupProducts(int groupId) async => const [];

  @override
  Future<void> updateGroupProducts({
    required int groupId,
    required List<int> productIds,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<ProductModifiersResponse>> getProductModifiers(int productId) =>
      throw UnimplementedError();
}

final _size = _group(1, 'Size', required: true, multi: false);
final _toppings = _group(2, 'Toppings', required: false, multi: true);
final _sugar = _group(3, 'Sugar', required: true, multi: true);
final _ice = _group(4, 'Ice', required: false, multi: false);
final _milk = _group(5, 'Milk', required: false, multi: false);
final _five = [_size, _toppings, _sugar, _ice, _milk];
const _fiveNames = ['Size', 'Toppings', 'Sugar', 'Ice', 'Milk'];

Future<void> _open(
  WidgetTester tester,
  List<ModifierGroupResponse> groups, {
  Size size = const Size(1400, 1200),
  User? user,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => user ?? kManagerUser),
      modifierServiceProvider.overrideWithValue(_FakeModifierService(groups)),
    ],
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: ModifierManagement(),
    ),
  ));
  await tester.pumpAndSettle();
}

// The two dropdowns, in toolbar order: Required, then Allow multiple.
Finder get _dropdowns => find.byType(DropdownButton<bool?>);
Finder get _requiredDropdown => _dropdowns.at(0);
Finder get _multiDropdown => _dropdowns.at(1);

Future<void> _pick(WidgetTester tester, Finder dropdown, String label) async {
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

List<String> _listed(Iterable<String> names) => [
      for (final n in names)
        if (find.text(n).evaluate().isNotEmpty) n,
    ];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  group('filters', () {
    testWidgets(
        'both start on "All" and sit on the ADD MODIFIER row, before the '
        'search box', (tester) async {
      await _open(tester, _five);

      expect(_dropdowns, findsNWidgets(2));
      expect(find.text('Required: All'), findsOneWidget);
      expect(find.text('Multiple: All'), findsOneWidget);
      expect(_listed(_fiveNames), _fiveNames);

      final addButton = find.byWidgetPredicate((w) => w is ElevatedButton);
      final rowY = tester.getCenter(addButton).dy;
      for (final box in [
        _requiredDropdown,
        _multiDropdown,
        find.byType(TextField),
      ]) {
        expect((tester.getCenter(box).dy - rowY).abs(), lessThan(4));
      }
      // Required, then Allow multiple, then the search box.
      expect(tester.getCenter(_requiredDropdown).dx,
          lessThan(tester.getCenter(_multiDropdown).dx));
      expect(tester.getCenter(_multiDropdown).dx,
          lessThan(tester.getCenter(find.byType(TextField)).dx));
    });

    testWidgets('Required keeps groups a customer must pick from; Optional '
        'keeps the rest', (tester) async {
      await _open(tester, _five);

      await _pick(tester, _requiredDropdown, 'Required');
      expect(_listed(_fiveNames), ['Size', 'Sugar']);

      await _pick(tester, _requiredDropdown, 'Optional');
      expect(_listed(_fiveNames), ['Toppings', 'Ice', 'Milk']);

      await _pick(tester, _requiredDropdown, 'Required: All');
      expect(_listed(_fiveNames), _fiveNames);
    });

    testWidgets(
        'Allow multiple keeps groups that allow several picks; Single choice '
        'keeps the rest', (tester) async {
      await _open(tester, _five);

      await _pick(tester, _multiDropdown, 'Allow multiple');
      expect(_listed(_fiveNames), ['Toppings', 'Sugar']);

      await _pick(tester, _multiDropdown, 'Single choice');
      expect(_listed(_fiveNames), ['Size', 'Ice', 'Milk']);

      await _pick(tester, _multiDropdown, 'Multiple: All');
      expect(_listed(_fiveNames), _fiveNames);
    });

    testWidgets('the two filters combine (both must match)', (tester) async {
      await _open(tester, _five);

      await _pick(tester, _requiredDropdown, 'Required');
      await _pick(tester, _multiDropdown, 'Allow multiple');
      expect(_listed(_fiveNames), ['Sugar']);
      expect(find.text('Showing 1 of 1'), findsOneWidget);

      await _pick(tester, _requiredDropdown, 'Optional');
      await _pick(tester, _multiDropdown, 'Single choice');
      expect(_listed(_fiveNames), ['Ice', 'Milk']);
    });

    testWidgets('a combination nobody matches says so, and clearing brings '
        'the list back', (tester) async {
      await _open(tester, [_size, _ice]);

      await _pick(tester, _requiredDropdown, 'Required');
      await _pick(tester, _multiDropdown, 'Allow multiple');
      expect(find.text('No modifiers found'), findsOneWidget);
      expect(_listed(_fiveNames), isEmpty);

      await _pick(tester, _multiDropdown, 'Multiple: All');
      expect(_listed(_fiveNames), ['Size']);
    });

    testWidgets('they work together with the search box', (tester) async {
      await _open(tester, _five);

      await tester.enterText(find.byType(TextField), 'i');
      await tester.pumpAndSettle();
      // Names with an "i": Size, Toppings, Ice, Milk.
      expect(_listed(_fiveNames), ['Size', 'Toppings', 'Ice', 'Milk']);

      await _pick(tester, _requiredDropdown, 'Required');
      expect(_listed(_fiveNames), ['Size']);

      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(_listed(_fiveNames), ['Size', 'Sugar']); // filter kept
    });

    testWidgets('changing a filter goes back to page 1', (tester) async {
      // 8 required groups → 2 pages of 6; one optional.
      await _open(tester, [
        for (var i = 1; i <= 8; i++)
          _group(i, 'Group $i', required: true, multi: false),
        _group(9, 'Extra', required: false, multi: false),
      ]);
      expect(find.text('Page 1 of 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('Page 2 of 2'), findsOneWidget);

      await _pick(tester, _requiredDropdown, 'Optional');
      expect(find.text('Page 1 of 1'), findsOneWidget);
      expect(find.text('Extra'), findsOneWidget);
    });

    testWidgets('a dropdown is outlined in the main color only while set',
        (tester) async {
      const orange = Color(0xFFFF9800);
      PosTheme.applyMainColor(orange);
      await _open(tester, _five);

      Color outline(Finder dropdown) {
        final box = tester.widget<Container>(
            find.ancestor(of: dropdown, matching: find.byType(Container)).first);
        return ((box.decoration! as BoxDecoration).border! as Border)
            .top
            .color;
      }

      expect(outline(_requiredDropdown), Colors.transparent);
      await _pick(tester, _requiredDropdown, 'Required');
      expect(outline(_requiredDropdown), orange);
      expect(outline(_multiDropdown), Colors.transparent); // independent
    });

    testWidgets(
        'the toolbar wraps instead of overflowing on a narrow window, even '
        'with a selection count showing', (tester) async {
      await _open(tester, _five, size: const Size(800, 1000));

      await tester.tap(find.byType(Checkbox).at(1));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(_dropdowns, findsNWidgets(2));
    });
  });

  group('delete button hover', () {
    const orange = Color(0xFFFF9800);
    Finder deleteButton() => find.ancestor(
          of: find.byIcon(Icons.delete_outline),
          matching: find.byType(IconButton),
        );

    Color drawnBorder(WidgetTester tester) {
      final material = tester.widget<Material>(
        find.descendant(of: deleteButton(), matching: find.byType(Material)).first,
      );
      return (material.shape! as OutlinedBorder).side.color;
    }

    Future<TestGesture> mouse(WidgetTester tester) async {
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      return gesture;
    }

    testWidgets(
        'hovering it gives a main-color border and tint; the icon stays red',
        (tester) async {
      PosTheme.applyMainColor(orange);
      await _open(tester, _five);
      await tester.tap(find.byType(Checkbox).at(1)); // select one → enabled
      await tester.pumpAndSettle();

      expect(drawnBorder(tester), Colors.red);

      final gesture = await mouse(tester);
      await gesture.moveTo(tester.getCenter(deleteButton()));
      await tester.pumpAndSettle();

      expect(drawnBorder(tester), orange);
      final style = tester.widget<IconButton>(deleteButton()).style!;
      expect(style.overlayColor!.resolve({WidgetState.hovered}),
          orange.withValues(alpha: 0.10));
      expect(style.foregroundColor!.resolve({}), Colors.red);

      await gesture.moveTo(const Offset(1, 1));
      await tester.pumpAndSettle();
      expect(drawnBorder(tester), Colors.red);
    });

    testWidgets('while nothing is selected it is disabled: no hover highlight',
        (tester) async {
      PosTheme.applyMainColor(orange);
      await _open(tester, _five);

      final gesture = await mouse(tester);
      await gesture.moveTo(tester.getCenter(deleteButton()));
      await tester.pumpAndSettle();

      expect(drawnBorder(tester), isNot(orange));
    });
  });

  group('level 3 permissions: the modifier buttons', () {
    User who(List<String> p) => User(id: 3, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
    final l10n = AppLocalizationsEn();

    testWidgets('_VIEW alone: groups are listed - no add, no delete, no assign', (tester) async {
      await _open(tester, _five, user: who(['CATALOG_MODIFIERS_VIEW']));
      expect(find.text('Size'), findsWidgets);
      expect(find.text(l10n.modifierManagementAddModifier), findsNothing);
      expect(find.byTooltip(l10n.modifierManagementDeleteSelectedTooltip), findsNothing);
      expect(find.byTooltip(l10n.modifierManagementApplyToProductsTooltip), findsNothing);
    });

    testWidgets('CREATE alone offers ADD MODIFIER only', (tester) async {
      await _open(tester, _five, user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_CREATE']));
      expect(find.text(l10n.modifierManagementAddModifier), findsOneWidget);
      expect(find.byTooltip(l10n.modifierManagementDeleteSelectedTooltip), findsNothing);
      expect(find.byTooltip(l10n.modifierManagementApplyToProductsTooltip), findsNothing);
    });

    testWidgets('DELETE alone offers the delete button only', (tester) async {
      await _open(tester, _five, user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_DELETE']));
      expect(find.byTooltip(l10n.modifierManagementDeleteSelectedTooltip), findsOneWidget);
      expect(find.text(l10n.modifierManagementAddModifier), findsNothing);
      expect(find.byTooltip(l10n.modifierManagementApplyToProductsTooltip), findsNothing);
    });

    testWidgets('ASSIGN offers the apply-to-products button on every group', (tester) async {
      await _open(tester, _five, user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_ASSIGN']));
      expect(find.byTooltip(l10n.modifierManagementApplyToProductsTooltip), findsNWidgets(5));
      expect(find.text(l10n.modifierManagementAddModifier), findsNothing);
    });

    testWidgets('whoever may edit items may assign modifier groups too (the item form does it on save)', (tester) async {
      await _open(tester, _five, user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_ITEMS_EDIT']));
      expect(find.byTooltip(l10n.modifierManagementApplyToProductsTooltip), findsNWidgets(5));
    });

    testWidgets('the retired MODIFIER_MANAGE and PRODUCT_MANAGE open no button', (tester) async {
      await _open(tester, _five, user: who(['CATALOG_MODIFIERS_VIEW', 'MODIFIER_MANAGE', 'PRODUCT_MANAGE']));
      expect(find.text(l10n.modifierManagementAddModifier), findsNothing);
      expect(find.byTooltip(l10n.modifierManagementDeleteSelectedTooltip), findsNothing);
      expect(find.byTooltip(l10n.modifierManagementApplyToProductsTooltip), findsNothing);
    });
  });
}
