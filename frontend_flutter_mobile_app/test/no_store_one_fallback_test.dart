// A guard against the old behaviour coming back: inventory and shift requests must take the user's selected store,
// never "store 1", a first store, or GET /api/stores (which lists every store and says nothing about access).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _dartFiles(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where(
      (f) => f.path.endsWith('.dart') && !f.path.contains('/l10n/generated/'),
    );

void main() {
  final files = _dartFiles('lib').toList();

  test('lib is being scanned', () {
    expect(files.length, greaterThan(50));
  });

  test('no default / hard-coded store id', () {
    final bad = <String>[];
    final patterns = <RegExp>[
      RegExp(r'defaultInventoryStoreId'),
      RegExp(r'defaultStoreId'),
      RegExp(r'storeId\s*=\s*1\b'),
      RegExp(r'[sS]toreId\s*:\s*1\b'),
      RegExp(r'storeId\s*\?\?\s*1\b'),
    ];
    for (final f in files) {
      final text = f.readAsStringSync();
      for (final p in patterns) {
        if (p.hasMatch(text)) bad.add('${f.path}: ${p.pattern}');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('GET /api/stores is not used as a source of stores', () {
    final bad = [
      for (final f in files)
        if (f.readAsStringSync().contains("'/api/stores'")) f.path,
    ];
    expect(bad, isEmpty, reason: 'use GET /api/users/me/stores: $bad');
  });

  test(
    'store-dependent inventory service methods take a required store id',
    () {
      final text = File(
        'lib/features/inventory/services/inventory_service.dart',
      ).readAsStringSync();
      final contract = text.substring(
        0,
        text.indexOf('class ApiInventoryService'),
      );
      for (final name in [
        'getMovements',
        'getCount',
        'startCount',
        'recordCountEntry',
        'postCount',
        'getValuationReport',
      ]) {
        final start = contract.indexOf(name);
        expect(start, greaterThan(-1), reason: name);
        final declaration = contract.substring(
          start,
          contract.indexOf(';', start),
        );
        expect(
          declaration,
          contains('required int storeId'),
          reason: '$name must require the store',
        );
        expect(
          declaration,
          isNot(contains('int? storeId')),
          reason: '$name must not make the store optional',
        );
        expect(
          declaration,
          isNot(contains('storeId =')),
          reason: '$name must not default the store',
        );
      }
      final model = File(
        'lib/features/inventory/models/inventory_models.dart',
      ).readAsStringSync();
      expect(
        model,
        contains('required this.storeId'),
        reason: 'StockAdjustmentRequest requires the store',
      );
    },
  );
}
