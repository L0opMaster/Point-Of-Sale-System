// This screen's AppBar used to hardcode Colors.white/black87 instead of
// following the app's main-color setting — the elevation it also set on
// top of that fixed white background made Material 3 paint a washed-out
// tint of the main color over it, rather than the solid fill every other
// screen's AppBar shows.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/screens/modifier_product_assignment_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart'
    show productServiceProvider;
import 'package:frontend_flutter_pos/features/pos/services/modifier_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';

import 'test_l10n_helper.dart';

class _FakeModifierService extends ModifierService {
  @override
  Future<List<int>> getGroupProducts(int groupId) async => const [];

  @override
  Future<void> updateGroupProducts({
    required int groupId,
    required List<int> productIds,
  }) async {}

  @override
  Future<List<ModifierGroupResponse>> getGroups() async => const [];

  @override
  Future<ModifierGroupResponse> createGroup(ModifierGroupRequest r) =>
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
  Future<List<ProductModifiersResponse>> getProductModifiers(
          int productId) async =>
      const [];
}

class _FakeProductService extends ProductService {
  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async =>
      const [];

  @override
  Future<List<Category>> getCategories() async => const [];

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => const [];

  @override
  Future<List<Product>> getLowStockProducts() async => const [];

  @override
  Future<Product> createProduct(Product product) => throw UnimplementedError();

  @override
  Future<Product> updateProduct(Product product) => throw UnimplementedError();

  @override
  Future<void> deleteProduct(int id) => throw UnimplementedError();
}

void main() {
  testWidgets(
      "this screen's AppBar follows the app's main color (not a fixed "
      'white), same as every other screen', (tester) async {
    addTearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));
    // A non-default main color, so this can't pass by coincidentally
    // matching the app's default teal.
    PosTheme.applyMainColor(const Color(0xFFFF9800)); // orange

    await tester.pumpWidget(ProviderScope(
      overrides: [
        modifierServiceProvider.overrideWithValue(_FakeModifierService()),
        productServiceProvider.overrideWithValue(_FakeProductService()),
      ],
      child: MaterialApp(
        theme: PosTheme.lightTheme,
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: ModifierProductAssignmentScreen(
          group: const ModifierGroupResponse(
            id: 1,
            nameEn: 'Sugar Level',
            nameKm: 'កម្រិតស្ករ',
            isRequired: false,
            multiSelect: false,
            active: true,
            displayOrder: 0,
          ),
        ),
      ),
    ));
    await tester.pump();

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    // No explicit override, so it resolves through AppBarTheme —
    // confirmed via the rendered Material behind it, the same way the
    // theme actually paints it.
    final material = tester.widget<Material>(
      find
          .descendant(of: find.byType(AppBar), matching: find.byType(Material))
          .first,
    );
    expect(material.color, PosTheme.primaryGreen);
    expect(appBar.backgroundColor, isNull,
        reason: 'must inherit AppBarTheme, not hardcode a color itself');

    final saveText = tester.widget<Text>(find.text('SAVE'));
    expect(saveText.style!.color, Colors.white,
        reason: 'explicit, not just relying on AppBarTheme inheritance');
  });
}
