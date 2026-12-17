// Stock, counts, suppliers, purchase orders and transfers: the endpoints the POS's Inventory screens use, ported for the web panel.
//
//   GET  /api/inventory/stocks?storeId=|allStores=      one row per product and store (INV_STOCK_LEVELS_VIEW)
//   GET  /api/inventory/counts?date=&storeId=           a store's count sheet for a day; POST /api/inventory/snapshots (start),
//                                                       POST /api/inventory/counts/entry (a counted line), POST /api/inventory/counts/post
//   GET  /api/suppliers                                 the shared read: INV_SUPPLIERS_VIEW, INV_PURCHASES_VIEW or a report view
//   GET  /api/purchase-orders?storeId=, POST, POST /api/purchase-orders/{id}/{submit|approve|cancel}; POST /api/goods-receipts (receive)
//   GET  /api/inventory/transfers?storeId=|allStores=, POST, POST /api/inventory/transfers/{id}/{complete|cancel}
//   GET  /api/stores/destinations                       the stores a transfer may go to (INV_TRANSFERS_CREATE; GET /api/stores needs more)
//
// Store scope: see inventory_scope.dart. The server checks every store and right again.
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import 'inventory_scope.dart';

export '../../core/widgets/period_picker.dart' show isoDate;

Dio _client(final Ref ref) => ref.watch(authServiceProvider).client;
double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _dn(final Object? v) => v == null ? null : _d(v);
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
DateTime? _t(final Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

/// The sensitive Inventory buttons (level 3, the POS's `InventoryAccess`): each action's own permission, and only that one.
class InventoryAccess {
  const InventoryAccess._();

  static bool can(final AdminUser? u, final String action) => u?.can(action) ?? false;
}


// ── Stock levels ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class StockRow {
  const StockRow({
    required this.productId,
    required this.productName,
    this.sku = '',
    this.quantity = 0,
    this.lowStockThreshold,
    this.unitCost,
    this.totalValue,
    this.storeId,
    this.storeName,
    this.unit,
  });

  factory StockRow.fromJson(final Map<String, dynamic> j) => StockRow(
        productId: _i(j['productId']) ?? 0,
        productName: '${j['productNameEn'] ?? ''}',
        sku: '${j['productCode'] ?? ''}',
        quantity: _d(j['quantity']),
        lowStockThreshold: _dn(j['lowStockThreshold']),
        unitCost: _dn(j['unitCost']),
        totalValue: _dn(j['totalValue']),
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        unit: j['stockUnitCode'] as String?,
      );

  final int productId;
  final String productName;
  final String sku;
  final double quantity;
  final double? lowStockThreshold;
  final double? unitCost;
  final double? totalValue;
  final int? storeId;
  final String? storeName;
  final String? unit;

  bool get isOut => quantity <= 0;
  bool get isLow => !isOut && lowStockThreshold != null && quantity <= lowStockThreshold!;
}

/// The stock rows of the panel's store (see inventory_scope.dart): one store, every store ("All stores"), or a branch manager's own.
final stockRowsProvider = FutureProvider.autoDispose<List<StockRow>>((ref) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final response = await _client(ref).get<List<dynamic>>('/api/inventory/stocks', queryParameters: scope.query());
  return [for (final r in response.data ?? const []) StockRow.fromJson(r as Map<String, dynamic>)];
});

// ── Stock counts ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class CountLine {
  const CountLine({
    required this.productId,
    required this.productName,
    this.snapshotId,
    this.expected = 0,
    this.counted,
    this.variance,
    this.countedBy,
    this.status,
  });

  factory CountLine.fromJson(final Map<String, dynamic> j) => CountLine(
        productId: _i(j['productId']) ?? 0,
        productName: '${j['productNameEn'] ?? ''}',
        snapshotId: _i(j['snapshotId']),
        expected: _d(j['expectedQuantity']),
        counted: _dn(j['countedQuantity']),
        variance: _dn(j['varianceQuantity']),
        countedBy: j['countedBy'] as String?,
        status: j['countStatus'] as String?,
      );

  final int productId;
  final String productName;
  final int? snapshotId;
  final double expected;
  final double? counted;
  final double? variance;
  final String? countedBy;

  /// COUNTED / POSTED, or null for a line not counted yet.
  final String? status;

  bool get isPosted => status == 'POSTED';
  bool get isCounted => counted != null;
}

/// A store's count sheet for a day: `(storeId, yyyy-MM-dd)`.
final countLinesProvider = FutureProvider.autoDispose.family<List<CountLine>, (int, String)>((ref, key) async {
  final response = await _client(ref).get<List<dynamic>>('/api/inventory/counts', queryParameters: {'date': key.$2, 'storeId': key.$1});
  return [for (final r in response.data ?? const []) CountLine.fromJson(r as Map<String, dynamic>)];
});

Future<void> startCount(final AuthService auth, final int storeId, final String date) =>
    auth.client.post<dynamic>('/api/inventory/snapshots', queryParameters: {'date': date, 'storeId': storeId});

Future<void> recordCount(final AuthService auth, {required int storeId, required String date, required int snapshotId, required double counted}) =>
    auth.client.post<dynamic>('/api/inventory/counts/entry',
        data: {'snapshotDate': date, 'storeId': storeId, 'snapshotId': snapshotId, 'countedQuantity': counted});

Future<void> postCount(final AuthService auth, final int storeId, final String date) =>
    auth.client.post<dynamic>('/api/inventory/counts/post', data: {'snapshotDate': date, 'storeId': storeId});

// ── Suppliers ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class Supplier {
  const Supplier({
    required this.id,
    required this.name,
    this.contactPerson,
    this.phone,
    this.email,
    this.paymentTerms,
    this.leadTimeDays,
    this.active = true,
    this.openPayable,
    this.lastPurchaseDate,
  });

  factory Supplier.fromJson(final Map<String, dynamic> j) => Supplier(
        id: _i(j['id']) ?? 0,
        name: '${j['name'] ?? ''}',
        contactPerson: j['contactPerson'] as String?,
        phone: j['phone'] as String?,
        email: j['email'] as String?,
        paymentTerms: j['paymentTerms'] as String?,
        leadTimeDays: _i(j['leadTimeDays']),
        active: j['active'] != false,
        openPayable: _dn(j['openPayable']),
        lastPurchaseDate: j['lastPurchaseDate'] as String?,
      );

  final int id;
  final String name;
  final String? contactPerson;
  final String? phone;
  final String? email;
  final String? paymentTerms;
  final int? leadTimeDays;
  final bool active;
  final double? openPayable;
  final String? lastPurchaseDate;
}

/// The suppliers: the SHARED read (`GET /api/suppliers` opens with INV_SUPPLIERS_VIEW, INV_PURCHASES_VIEW or a report view),
/// so whoever may see purchase orders may also pick a supplier for one.
final suppliersProvider = FutureProvider.autoDispose<List<Supplier>>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/suppliers');
  return [for (final s in response.data ?? const []) Supplier.fromJson(s as Map<String, dynamic>)];
});

Future<void> saveSupplier(final AuthService auth, final int? id, final Map<String, dynamic> body) => id == null
    ? auth.client.post<Map<String, dynamic>>('/api/suppliers', data: body)
    : auth.client.put<Map<String, dynamic>>('/api/suppliers/$id', data: body);

// ── Purchase orders ────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class PurchaseOrderLine {
  const PurchaseOrderLine({this.id, required this.productId, this.productName, this.quantity = 0, this.received, this.unitCost = 0, this.lineTotal});

  factory PurchaseOrderLine.fromJson(final Map<String, dynamic> j) => PurchaseOrderLine(
        id: _i(j['id']),
        productId: _i(j['productId']) ?? 0,
        productName: j['productNameEn'] as String?,
        quantity: _d(j['quantity']),
        received: _dn(j['receivedQuantity']),
        unitCost: _d(j['unitCost']),
        lineTotal: _dn(j['lineTotal']),
      );

  /// The order line's id: a goods receipt names the line it receives against.
  final int? id;
  final int productId;
  final String? productName;
  final double quantity;
  final double? received;
  final double unitCost;
  final double? lineTotal;

  /// What is still to arrive.
  double get open => (quantity - (received ?? 0)).clamp(0, double.infinity).toDouble();
}

class PurchaseOrder {
  const PurchaseOrder({
    required this.id,
    this.reference,
    this.supplierName,
    this.storeId,
    this.storeName,
    this.status = 'DRAFT',
    this.expectedArrival,
    this.total,
    this.notes,
    this.lines = const [],
  });

  factory PurchaseOrder.fromJson(final Map<String, dynamic> j) => PurchaseOrder(
        id: _i(j['id']) ?? 0,
        reference: j['referenceNumber'] as String?,
        supplierName: j['supplierName'] as String?,
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        status: '${j['status'] ?? 'DRAFT'}',
        expectedArrival: _t(j['expectedArrival']),
        total: _dn(j['totalAmount']),
        notes: j['notes'] as String?,
        lines: [for (final l in (j['lines'] as List<dynamic>?) ?? const []) PurchaseOrderLine.fromJson(l as Map<String, dynamic>)],
      );

  final int id;
  final String? reference;
  final String? supplierName;
  final int? storeId;
  final String? storeName;
  final String status;
  final DateTime? expectedArrival;
  final double? total;
  final String? notes;
  final List<PurchaseOrderLine> lines;
}

/// The purchase orders of the panel's store: the store picked in the App Bar, every store (no store - the endpoint has no all-stores flag),
/// or a branch manager's own.
final purchaseOrdersProvider = FutureProvider.autoDispose<List<PurchaseOrder>>((ref) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final response = await _client(ref).get<List<dynamic>>('/api/purchase-orders', queryParameters: scope.query(allStoresFlag: false));
  return [for (final p in response.data ?? const []) PurchaseOrder.fromJson(p as Map<String, dynamic>)];
});

Future<PurchaseOrder> createPurchaseOrder(final AuthService auth, final Map<String, dynamic> body) async {
  final response = await auth.client.post<Map<String, dynamic>>('/api/purchase-orders', data: body);
  return PurchaseOrder.fromJson(response.data ?? const {});
}

/// Receives goods against [po] (`POST /api/goods-receipts`, INV_PURCHASES_RECEIVE): [received] maps an order line id to what arrived now,
/// at the line's ordered unit cost. No store is sent - the receipt goes to the order's store, which the server authorizes. Answers the
/// receipt's reference.
Future<String?> receiveGoods(final AuthService auth, final PurchaseOrder po, final Map<int, double> received, {String? notes}) async {
  final response = await auth.client.post<Map<String, dynamic>>('/api/goods-receipts', data: {
    'purchaseOrderId': po.id,
    if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    'lines': [
      for (final l in po.lines)
        if (l.id != null && (received[l.id] ?? 0) > 0)
          {'purchaseOrderLineId': l.id, 'productId': l.productId, 'quantity': received[l.id], 'unitCost': l.unitCost},
    ],
  });
  return response.data?['referenceNumber'] as String?;
}

/// `submit`, `approve` or `cancel` (the POS's transitions; each its own right on the server).
Future<void> transitionPurchaseOrder(final AuthService auth, final int id, final String action) =>
    auth.client.post<Map<String, dynamic>>('/api/purchase-orders/$id/$action');

// ── Transfers ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class TransferLine {
  const TransferLine({required this.productId, this.productName, this.quantity = 0, this.unit});

  factory TransferLine.fromJson(final Map<String, dynamic> j) => TransferLine(
        productId: _i(j['productId']) ?? 0,
        productName: j['productNameEn'] as String?,
        quantity: _d(j['quantity']),
        unit: j['stockUnitCode'] as String?,
      );

  final int productId;
  final String? productName;
  final double quantity;
  final String? unit;
}

class TransferOrder {
  const TransferOrder({
    required this.id,
    this.number,
    this.fromStoreId = 0,
    this.fromStoreName,
    this.toStoreId = 0,
    this.toStoreName,
    this.status = 'DRAFT',
    this.notes,
    this.createdAt,
    this.completedAt,
    this.lines = const [],
  });

  factory TransferOrder.fromJson(final Map<String, dynamic> j) => TransferOrder(
        id: _i(j['id']) ?? 0,
        number: j['transferNumber'] as String?,
        fromStoreId: _i(j['fromStoreId']) ?? 0,
        fromStoreName: j['fromStoreName'] as String?,
        toStoreId: _i(j['toStoreId']) ?? 0,
        toStoreName: j['toStoreName'] as String?,
        status: '${j['status'] ?? 'DRAFT'}',
        notes: j['notes'] as String?,
        createdAt: _t(j['createdAt']),
        completedAt: _t(j['completedAt']),
        lines: [for (final l in (j['lines'] as List<dynamic>?) ?? const []) TransferLine.fromJson(l as Map<String, dynamic>)],
      );

  final int id;
  final String? number;
  final int fromStoreId;
  final String? fromStoreName;
  final int toStoreId;
  final String? toStoreName;
  final String status;
  final String? notes;
  final DateTime? createdAt;
  final DateTime? completedAt;
  final List<TransferLine> lines;

  bool get isOpen => status != 'COMPLETED' && status != 'CANCELLED';
}

/// The transfers that touch the panel's store (as sender or receiver), every transfer on "All stores", or a branch manager's own.
final transfersProvider = FutureProvider.autoDispose<List<TransferOrder>>((ref) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final response = await _client(ref).get<List<dynamic>>('/api/inventory/transfers', queryParameters: scope.query());
  return [for (final t in response.data ?? const []) TransferOrder.fromJson(t as Map<String, dynamic>)];
});

/// Where a transfer may go (`GET /api/stores/destinations`): open to whoever may create a transfer, unlike the full store list.
final transferDestinationsProvider = FutureProvider.autoDispose<List<StoreRef>>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/stores/destinations');
  return [
    for (final s in response.data ?? const [])
      if (s is Map && s['id'] is num) StoreRef((s['id'] as num).toInt(), '${s['name'] ?? '#${s['id']}'}'),
  ];
});

Future<void> createTransfer(final AuthService auth, final Map<String, dynamic> body) =>
    auth.client.post<Map<String, dynamic>>('/api/inventory/transfers', data: body);

/// `complete` (the stock moves) or `cancel`.
Future<void> transitionTransfer(final AuthService auth, final int id, final String action) =>
    auth.client.post<Map<String, dynamic>>('/api/inventory/transfers/$id/$action');
