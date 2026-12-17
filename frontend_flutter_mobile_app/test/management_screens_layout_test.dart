import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/category_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/create_modifier.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/modifier_product_assignment_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/item_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/modifier_management.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/unit_management_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

final _product = {
  'id': 1,
  'sku': 'SKU-000123',
  'nameEn': 'Iced Coffee With A Rather Long Product Name',
  'nameKm': 'កាហ្វេទឹកកកដែលមានឈ្មោះវែងបន្តិច',
  'price': 2.5,
  'active': true,
  'sellable': true,
  'categoryNameEn': 'Drinks',
};

FakeBackend _backend() => FakeBackend({
  '/api/products/pos-catalog': [
    _product,
    {..._product, 'id': 2, 'nameEn': 'Second', 'active': false},
  ],
  '/api/products': {
    'content': [
      _product,
      {..._product, 'id': 2, 'active': false},
    ],
    'totalElements': 2,
    'number': 0,
    'size': 20,
  },
  '/api/categories': [
    {'id': 1, 'nameEn': 'Drinks', 'nameKm': 'ភេសជ្ជៈ', 'active': true},
    {
      'id': 2,
      'nameEn': 'Food and a very long category name',
      'nameKm': 'អាហារ',
      'active': false,
    },
  ],
  '/api/units': {
    'content': [
      {
        'id': 1,
        'code': 'KG',
        'nameEn': 'Kilogram',
        'nameKm': 'គីឡូក្រាម',
        'symbol': 'kg',
        'active': true,
      },
    ],
  },
  '/api/modifiers/groups': [
    {
      'id': 1,
      'nameEn': 'Sugar level',
      'nameKm': 'កម្រិតស្ករ',
      'isRequired': true,
      'multiSelect': false,
      'active': true,
      'displayOrder': 1,
      'options': [
        {
          'id': 1,
          'nameEn': 'No sugar',
          'nameKm': 'គ្មានស្ករ',
          'priceDelta': 0,
          'active': true,
          'displayOrder': 1,
        },
      ],
    },
  ],
});

Widget _app(Widget home) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [currencyCodeProvider.overrideWith((ref) async => 'USD')],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('items list at 360 dp', (tester) async {
    phone(tester);
    _backend().install();
    await tester.pumpWidget(_app(const ItemManagementScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('SKU-000123'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('item form (new) at 360 dp', (tester) async {
    phone(tester);
    _backend().install();
    await tester.pumpWidget(_app(const ProductFormScreen(isEdit: false)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('categories at 360 dp', (tester) async {
    phone(tester);
    _backend().install();
    await tester.pumpWidget(_app(const CategoryManagementScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Drinks'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('units at 360 dp', (tester) async {
    phone(tester);
    _backend().install();
    await tester.pumpWidget(_app(const UnitManagementScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kilogram'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('modifier groups at 360 dp', (tester) async {
    phone(tester);
    _backend().install();
    await tester.pumpWidget(_app(const ModifierManagement()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('modifier form at 360 dp', (tester) async {
    phone(tester);
    _backend().install();
    await tester.pumpWidget(_app(const CreateModifier()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('assign products to a modifier group at 360 dp', (tester) async {
    phone(tester);
    _backend().install();
    final group = ModifierGroupResponse.fromJson({
      'id': 1,
      'nameEn': 'Sugar level',
      'nameKm': 'កម្រិតស្ករ',
      'isRequired': true,
      'multiSelect': false,
      'active': true,
      'displayOrder': 1,
      'options': [],
    });
    await tester.pumpWidget(
      _app(ModifierProductAssignmentScreen(group: group)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
