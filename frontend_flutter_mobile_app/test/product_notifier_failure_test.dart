// ProductNotifier paging after a failure: a failed first page has nothing further to page (hasMore false), a failed later
// page keeps what was loaded and is reported (loadMoreError) without being retried by itself, loadMore tells its caller
// whether to keep looping, and a successful reload clears both errors.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/product_service.dart';

class _Service extends ProductService {
  bool failFirst = false;
  bool failSecond = false;
  final List<int> pages = [];

  @override
  Future<List<Product>> getProducts({String? query, int? categoryId, int page = 0, int size = 20}) async {
    pages.add(page);
    if (page == 0 && failFirst) throw Exception('first page down');
    if (page == 1 && failSecond) throw Exception('second page down');
    if (page == 0) return [for (var i = 0; i < size; i++) Product.sample().copyWith(id: i + 1)];
    return [Product.sample().copyWith(id: 9000)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Service service;
  late ProviderContainer container;
  ProductNotifier notifier() => container.read(productsProvider.notifier);
  ProductState state() => container.read(productsProvider);

  setUp(() {
    service = _Service();
    container = ProviderContainer(overrides: [productServiceProvider.overrideWithValue(service)]);
    addTearDown(container.dispose);
  });

  test('a failed first page: error set, hasMore false (nothing to page), loadMore is a no-op that says "keep going is pointless"', () async {
    service.failFirst = true;
    await notifier().loadProducts(query: 'x');
    expect(state().error, contains('first page down'));
    expect(state().hasMore, isFalse, reason: 'a caller that pages until hasMore is false must stop');
    expect(await notifier().loadMore(), isTrue);
    expect(service.pages, [0], reason: 'loadMore did not call the server');
  });

  test('a failed later page: products stay, loadMoreError set, hasMore stays true, loadMore returns false and is not repeated', () async {
    await notifier().loadProducts(query: 'x');
    final loaded = state().products.length;
    expect(state().hasMore, isTrue, reason: 'a full page means there may be more');
    service.failSecond = true;
    expect(await notifier().loadMore(), isFalse);
    expect(state().loadMoreError, contains('second page down'));
    expect(state().products, hasLength(loaded));
    expect(state().hasMore, isTrue);
    expect(state().isLoadingMore, isFalse);
    expect(service.pages.where((p) => p == 1), hasLength(1));
  });

  test('retrying after a failed later page loads it, clears loadMoreError and ends paging', () async {
    await notifier().loadProducts(query: 'x');
    service.failSecond = true;
    await notifier().loadMore();
    service.failSecond = false;
    expect(await notifier().loadMore(), isTrue);
    expect(state().loadMoreError, isNull);
    expect(state().products.last.id, 9000);
    expect(state().hasMore, isFalse);
  });

  test('a successful reload clears a previous error and a previous loadMoreError', () async {
    service.failFirst = true;
    await notifier().loadProducts(query: 'x');
    expect(state().error, isNotNull);
    service.failFirst = false;
    await notifier().loadProducts(query: 'x');
    expect(state().error, isNull, reason: 'the old error must not outlive a successful load');
    service.failSecond = true;
    await notifier().loadMore();
    expect(state().loadMoreError, isNotNull);
    await notifier().loadProducts(query: 'x');
    expect(state().loadMoreError, isNull);
  });
}
