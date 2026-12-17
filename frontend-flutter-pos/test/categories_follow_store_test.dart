// The shared category list (the register's filter tabs) is read again when the store the app works in changes - the owner's switcher
// or a device moved to another register - so it never needs an app restart.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/category_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingProducts implements ProductService {
  int categoryReads = 0;

  @override
  Future<List<Category>> getCategories() async {
    categoryReads++;
    return const <Category>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _FakeDevice extends DeviceRegisterService {
  _FakeDevice() : super(ApiService());
  DeviceRegisterContext next = const DeviceRegisterContext(deviceKnown: true, deviceBound: true, registerId: 1, storeId: 1);

  @override
  Future<DeviceRegisterContext> fetchCurrent() async => next;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StoreScopedReads.reset();
  });
  tearDown(StoreScopedReads.reset);

  ProviderContainer container(_CountingProducts products, _FakeDevice device) {
    final c = ProviderContainer(overrides: [
      productServiceProvider.overrideWithValue(products),
      storeContextProvider.overrideWith((ref) => StoreContextNotifier(userId: 7, canSwitch: true)),
      deviceRegisterProvider.overrideWith((ref) => DeviceRegisterNotifier(device)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('the owner picks another store: the categories are read again', () async {
    final products = _CountingProducts();
    final c = container(products, _FakeDevice());
    await c.read(deviceRegisterProvider.notifier).load();
    c.read(categoriesProvider); // created: first read
    c.read(storeContextProvider.notifier).select(1);
    await Future<void>.delayed(Duration.zero);
    final before = products.categoryReads;

    c.read(storeContextProvider.notifier).select(2);
    await Future<void>.delayed(Duration.zero);

    expect(products.categoryReads, before + 1);
  });

  test('the device is moved to another store: the categories are read again', () async {
    final products = _CountingProducts();
    final device = _FakeDevice();
    final c = container(products, device);
    await c.read(deviceRegisterProvider.notifier).load();
    c.read(categoriesProvider);
    c.listen(activeStoreIdProvider, (_, __) {}); // the active store is alive, as it is in the app
    await Future<void>.delayed(Duration.zero);
    final before = products.categoryReads;

    device.next = const DeviceRegisterContext(deviceKnown: true, deviceBound: true, registerId: 9, storeId: 3);
    await c.read(deviceRegisterProvider.notifier).refresh();
    await Future<void>.delayed(Duration.zero);

    expect(c.read(activeStoreIdProvider), 3);
    expect(products.categoryReads, before + 1);
  });

  test('no store change, no extra read', () async {
    final products = _CountingProducts();
    final c = container(products, _FakeDevice());
    await c.read(deviceRegisterProvider.notifier).load();
    c.read(categoriesProvider);
    c.listen(activeStoreIdProvider, (_, __) {});
    await Future<void>.delayed(Duration.zero);
    final before = products.categoryReads;

    await c.read(deviceRegisterProvider.notifier).refresh(); // same store again
    await Future<void>.delayed(Duration.zero);

    expect(products.categoryReads, before);
  });
}
