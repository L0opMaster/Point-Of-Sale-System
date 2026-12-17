// The Items screen's sort (three independent switches — price, stock, name —
// with fixed priority price → stock → name and fixed directions) and its
// Active / Inactive filter.
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/utils/item_list_options.dart';

Product _item(
  int id,
  String name, {
  required double price,
  double? stock, // null → the item doesn't use stock
  bool active = true,
  String? nameKm,
}) =>
    Product.sample().copyWith(
      id: id,
      nameEn: name,
      nameKm: nameKm ?? name,
      price: price,
      stock: stock ?? 0,
      trackInventory: stock != null,
      active: active,
    );

const _en = AppLanguage.en;

List<String> _names(List<Product> products) =>
    products.map((p) => p.nameEn).toList();

/// The five items from the design discussion, deliberately NOT in any sorted
/// order (this is "the current order").
final _cake = _item(1, 'Cake', price: 3000, stock: 5);
final _water = _item(2, 'Water', price: 2000, stock: 3);
final _service = _item(3, 'Service fee', price: 2000); // doesn't use stock
final _coffee = _item(4, 'Coffee', price: 2000, stock: 8);
final _tea = _item(5, 'Tea', price: 2000, stock: 3);
final _current = [_cake, _water, _service, _coffee, _tea];

ItemSort _bits(String s) => ItemSort(
      price: s[0] == '1',
      stock: s[1] == '1',
      name: s[2] == '1',
    );

void main() {
  group('ItemSort', () {
    test('All (111): price, then stock, then name', () {
      expect(_names(ItemSort.all.apply(_current, _en)),
          ['Tea', 'Water', 'Coffee', 'Service fee', 'Cake']);
      // Tea/Water tie on price AND stock, so name (A→Z) decides; the service
      // fee has no stock, so it's last among the 2000s; the 3000 item is last.
    });

    test('a 2000 item comes before a 3000 item, whatever else differs', () {
      final a = _item(1, 'Zed', price: 2000, stock: 99);
      final b = _item(2, 'Ant', price: 3000, stock: 1);
      expect(_names(ItemSort.all.apply([b, a], _en)), ['Zed', 'Ant']);
      expect(_names(_bits('100').apply([b, a], _en)), ['Zed', 'Ant']);
      expect(_names(_bits('101').apply([b, a], _en)), ['Zed', 'Ant']);
    });

    test('011: stock then name, price ignored', () {
      expect(_names(_bits('011').apply(_current, _en)),
          ['Tea', 'Water', 'Cake', 'Coffee', 'Service fee']);
    });

    test('101: price then name', () {
      expect(_names(_bits('101').apply(_current, _en)),
          ['Coffee', 'Service fee', 'Tea', 'Water', 'Cake']);
    });

    test('001: name only, A to Z', () {
      expect(_names(_bits('001').apply(_current, _en)),
          ['Cake', 'Coffee', 'Service fee', 'Tea', 'Water']);
    });

    test('100: price only — items at the same price keep their current order',
        () {
      expect(_names(_bits('100').apply(_current, _en)),
          ['Water', 'Service fee', 'Coffee', 'Tea', 'Cake']);
    });

    test(
        '010: stock only — lowest stock first, no-stock items last, ties in '
        'their current order', () {
      expect(_names(_bits('010').apply(_current, _en)),
          ['Water', 'Tea', 'Cake', 'Coffee', 'Service fee']);
    });

    test('110: price then stock; still-tied items keep their current order',
        () {
      expect(_names(_bits('110').apply(_current, _en)),
          ['Water', 'Tea', 'Coffee', 'Service fee', 'Cake']);
    });

    test('000: nothing on — the very same list, untouched', () {
      expect(identical(ItemSort.none.apply(_current, _en), _current), isTrue);
      expect(_names(ItemSort.none.apply(_current, _en)),
          ['Cake', 'Water', 'Service fee', 'Coffee', 'Tea']);
    });

    test('never mutates the list it was given', () {
      final before = _names(_current);
      ItemSort.all.apply(_current, _en);
      expect(_names(_current), before);
    });

    test(
        'an item that doesn\'t use stock is not treated as "0 in stock": it '
        'goes after every stocked item, even one that is out of stock', () {
      final outOfStock = _item(1, 'Sold out', price: 100, stock: 0);
      final noStock = _item(2, 'Service', price: 100);
      expect(_names(_bits('010').apply([noStock, outOfStock], _en)),
          ['Sold out', 'Service']);
    });

    test('name sorting ignores case and surrounding spaces', () {
      final items = [
        _item(1, 'banana', price: 1),
        _item(2, ' Apple', price: 1),
        _item(3, 'cherry', price: 1),
      ];
      expect(_names(_bits('001').apply(items, _en)),
          [' Apple', 'banana', 'cherry']);
    });

    test('name sorting follows the app language (Khmer uses the Khmer name)',
        () {
      // English order: Apple, Banana. Khmer order: ក (Banana) before ខ (Apple).
      final apple = _item(1, 'Apple', price: 1, nameKm: 'ខ');
      final banana = _item(2, 'Banana', price: 1, nameKm: 'ក');
      expect(_names(_bits('001').apply([banana, apple], AppLanguage.en)),
          ['Apple', 'Banana']);
      expect(_names(_bits('001').apply([apple, banana], AppLanguage.km)),
          ['Banana', 'Apple']);
    });

    test('items that tie on every switch that is on keep their current order',
        () {
      final items = [
        _item(1, 'Same', price: 5, stock: 2),
        _item(2, 'Same', price: 5, stock: 2),
        _item(3, 'Same', price: 5, stock: 2),
      ];
      expect(ItemSort.all.apply(items, _en).map((p) => p.id), [1, 2, 3]);
    });

    test('the All chip: turns everything on, or everything off if already on',
        () {
      expect(ItemSort.none.toggleAll(), ItemSort.all);
      expect(_bits('010').toggleAll(), ItemSort.all);
      expect(ItemSort.all.toggleAll(), ItemSort.none);
      expect(ItemSort.all.isAll, isTrue);
      expect(_bits('011').isAll, isFalse);
      expect(ItemSort.none.isNone, isTrue);
    });

    test('copyWith flips a single switch', () {
      expect(ItemSort.all.copyWith(price: false), _bits('011'));
      expect(ItemSort.none.copyWith(name: true), _bits('001'));
    });
  });

  group('ItemStatusFilter', () {
    final items = [
      _item(1, 'On A', price: 1),
      _item(2, 'Off B', price: 1, active: false),
      _item(3, 'On C', price: 1),
    ];

    test('all keeps everything', () {
      expect(_names(ItemStatusFilter.all.apply(items)),
          ['On A', 'Off B', 'On C']);
    });

    test('active keeps only active items', () {
      expect(_names(ItemStatusFilter.active.apply(items)), ['On A', 'On C']);
    });

    test('inactive keeps only inactive items', () {
      expect(_names(ItemStatusFilter.inactive.apply(items)), ['Off B']);
    });
  });
}
