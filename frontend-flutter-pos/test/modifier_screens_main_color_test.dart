// The modifier screens' buttons and accents must follow the configurable main
// color (`PosTheme.primaryGreen`). Each of these screens used to define its
// own fixed green (`0xFF8BCB3F` / `0xFF73B52E`), so with a blue main color the
// "ADD MODIFIER" button, the icon circle, SAVE, "ADD OPTION" and the switches
// all stayed green.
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
import 'package:frontend_flutter_pos/features/pos/screens/create_modifier.dart';
import 'package:frontend_flutter_pos/features/pos/screens/modifier_management.dart';
import 'package:frontend_flutter_pos/features/pos/services/modifier_service.dart';

import 'test_l10n_helper.dart';

const _orange = Color(0xFFFF9800);

class _FakeModifierService extends ModifierService {
  _FakeModifierService(this.groups);

  final List<ModifierGroupResponse> groups;

  @override
  // A modifiable copy: the notifier sorts the list in place.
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

const _group = ModifierGroupResponse(
  id: 1,
  nameEn: 'Sugar level',
  nameKm: 'Sugar level',
  isRequired: false,
  multiSelect: false,
  active: true,
  displayOrder: 0,
);

Future<void> _pump(WidgetTester tester, Widget screen,
    {List<ModifierGroupResponse> groups = const [], User? user}) async {
  tester.view.physicalSize = const Size(1400, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => user ?? kManagerUser),
      modifierServiceProvider.overrideWithValue(_FakeModifierService(groups)),
    ],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}

/// The Material button (`.icon` constructors build private subclasses that
/// `find.byType` can't match, hence the predicate) that holds [label].
T _button<T extends ButtonStyleButton>(WidgetTester tester, String label) =>
    tester.widget<T>(find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is T),
    ));

Color? _bg(ButtonStyleButton b) => b.style!.backgroundColor!.resolve({});

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PosTheme.applyMainColor(_orange);
  });
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  group('Modifier list (ADD MODIFIER)', () {
    testWidgets('the toolbar ADD MODIFIER button follows the main color',
        (tester) async {
      await _pump(tester, const ModifierManagement(), groups: [_group]);

      expect(_bg(_button<ElevatedButton>(tester, 'ADD MODIFIER')), _orange);
    });

    testWidgets('the empty-state ADD MODIFIER button follows the main color',
        (tester) async {
      await _pump(tester, const ModifierManagement());

      expect(_bg(_button<ElevatedButton>(tester, 'ADD MODIFIER')), _orange);
    });
  });

  group('Create Modifier', () {
    testWidgets('the icon circle follows the main color', (tester) async {
      await _pump(tester, const CreateModifier());

      final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
      expect(avatar.backgroundColor, _orange);
    });

    testWidgets('the SAVE button follows the main color', (tester) async {
      await _pump(tester, const CreateModifier());

      expect(_bg(_button<ElevatedButton>(tester, 'SAVE')), _orange);
    });

    testWidgets(
        'the ADD OPTION text button follows the main color (its darker shade)',
        (tester) async {
      await _pump(tester, const CreateModifier());

      final add = _button<TextButton>(tester, 'ADD OPTION');
      final fg = add.style!.foregroundColor!.resolve({});
      expect(fg, PosTheme.primaryGreenDark);
      expect(fg, isNot(const Color(0xFF73B52E))); // the old fixed green
    });

    testWidgets('the Required / multiple-selection switches follow the main '
        'color', (tester) async {
      await _pump(tester, const CreateModifier());

      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches, hasLength(2));
      expect(switches.every((s) => s.activeThumbColor == _orange), isTrue);
    });

    testWidgets('changing the main color changes all of them', (tester) async {
      const blue = Color(0xFF007BFF);
      PosTheme.applyMainColor(blue);
      await _pump(tester, const CreateModifier());

      expect(tester.widget<CircleAvatar>(find.byType(CircleAvatar))
          .backgroundColor, blue);
      expect(_bg(_button<ElevatedButton>(tester, 'SAVE')), blue);
      expect(
          _button<TextButton>(tester, 'ADD OPTION')
              .style!
              .foregroundColor!
              .resolve({}),
          PosTheme.primaryGreenDark);
    });
  });

  group('level 3 permissions: the modifier editor', () {
    User who(List<String> p) => User(id: 3, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
    final l10n = AppLocalizationsEn();
    const twoOptions = ModifierGroupResponse(
      id: 1, nameEn: 'Sugar level', nameKm: 'Sugar level', isRequired: false, multiSelect: false, active: true, displayOrder: 0,
      options: [
        ModifierOptionResponse(id: 11, nameEn: 'Less', nameKm: 'Less', priceDelta: 0, active: true, displayOrder: 0),
        ModifierOptionResponse(id: 12, nameEn: 'More', nameKm: 'More', priceDelta: 0, active: true, displayOrder: 1),
      ],
    );

    testWidgets('editing with EDIT only: saved options cannot be removed and the group cannot be deleted', (tester) async {
      await _pump(tester, const CreateModifier(initialModifier: twoOptions), user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_EDIT']));
      expect(find.byTooltip(l10n.createModifierDeleteOptionTooltip), findsNothing);
      expect(find.text(l10n.commonDelete.toUpperCase()), findsNothing);
      expect(find.text(l10n.createModifierAddOptionButton), findsOneWidget, reason: 'adding an option is part of editing');
    });

    testWidgets('editing with DELETE as well: saved options can be removed and the group deleted', (tester) async {
      await _pump(tester, const CreateModifier(initialModifier: twoOptions),
          user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_EDIT', 'CATALOG_MODIFIERS_DELETE']));
      expect(find.byTooltip(l10n.createModifierDeleteOptionTooltip), findsNWidgets(2));
      expect(find.text(l10n.commonDelete.toUpperCase()), findsOneWidget);
    });

    testWidgets('creating with CREATE only: a NEW option can always be taken back out, there is no group to delete yet', (tester) async {
      await _pump(tester, const CreateModifier(), user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_CREATE']));
      expect(find.byTooltip(l10n.createModifierDeleteOptionTooltip), findsWidgets);
      expect(find.text(l10n.commonDelete.toUpperCase()), findsNothing);
    });

    testWidgets('the retired MODIFIER_MANAGE and PRODUCT_MANAGE give no delete', (tester) async {
      await _pump(tester, const CreateModifier(initialModifier: twoOptions),
          user: who(['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_EDIT', 'MODIFIER_MANAGE', 'PRODUCT_MANAGE']));
      expect(find.byTooltip(l10n.createModifierDeleteOptionTooltip), findsNothing);
      expect(find.text(l10n.commonDelete.toUpperCase()), findsNothing);
    });
  });
}
