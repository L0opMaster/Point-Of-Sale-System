// Productions: recipes (a product made from components) and production orders, the endpoints the POS's `ProductionsScreen` uses.
//
//   GET  /api/production/recipes                                  INV_PRODUCTION_VIEW
//   GET  /api/production/orders?storeId=|allStores=                INV_PRODUCTION_VIEW, scoped like every inventory read
//   POST /api/production/orders                                    INV_PRODUCTION_CREATE (a DRAFT order for one store)
//   POST /api/production/orders/check-availability                 INV_PRODUCTION_CREATE: are the components in stock for that many?
//   POST /api/production/orders/{id}/start | complete | cancel     INV_PRODUCTION_START / _COMPLETE / _CANCEL
//
// The stock moves on the server: start takes the components out (PRODUCTION_OUT), complete puts the output in (PRODUCTION_IN), cancel
// returns what was taken (PRODUCTION_CANCEL).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import 'inventory_scope.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _dn(final Object? v) => v == null ? null : _d(v);
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

class RecipeLine {
  const RecipeLine({required this.productId, this.productName = '', this.quantity = 0, this.unit});

  factory RecipeLine.fromJson(final Map<String, dynamic> j) => RecipeLine(
        productId: _i(j['componentProductId']) ?? 0,
        productName: '${j['componentProductNameEn'] ?? ''}',
        quantity: _d(j['componentQuantity']),
        unit: j['componentStockUnitCode'] as String?,
      );

  final int productId;
  final String productName;
  final double quantity;
  final String? unit;
}

class Recipe {
  const Recipe({required this.id, this.name = '', this.outputProductName = '', this.outputQuantity = 1, this.active = true, this.lines = const []});

  factory Recipe.fromJson(final Map<String, dynamic> j) => Recipe(
        id: _i(j['id']) ?? 0,
        name: '${j['name'] ?? ''}',
        outputProductName: '${j['outputProductNameEn'] ?? ''}',
        outputQuantity: _d(j['outputQuantity']),
        active: j['active'] != false,
        lines: [for (final l in (j['lines'] as List<dynamic>?) ?? const []) RecipeLine.fromJson(l as Map<String, dynamic>)],
      );

  final int id;
  final String name;
  final String outputProductName;

  /// How much one batch makes.
  final double outputQuantity;
  final bool active;
  final List<RecipeLine> lines;
}

class ProductionOrder {
  const ProductionOrder({
    required this.id,
    this.number,
    this.recipeName = '',
    this.storeId,
    this.storeName,
    this.status = 'DRAFT',
    this.planned = 0,
    this.produced,
    this.waste,
    this.yieldPercent,
    this.createdBy,
    this.notes,
  });

  factory ProductionOrder.fromJson(final Map<String, dynamic> j) => ProductionOrder(
        id: _i(j['id']) ?? 0,
        number: j['orderNumber'] as String?,
        recipeName: '${j['recipeName'] ?? ''}',
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        status: '${j['status'] ?? 'DRAFT'}',
        planned: _d(j['plannedQuantity']),
        produced: _dn(j['producedQuantity']),
        waste: _dn(j['wasteQuantity']),
        yieldPercent: _dn(j['yieldPercent']),
        createdBy: j['createdBy'] as String?,
        notes: j['notes'] as String?,
      );

  final int id;
  final String? number;
  final String recipeName;
  final int? storeId;
  final String? storeName;

  /// DRAFT -> IN_PROGRESS -> COMPLETED; DRAFT or IN_PROGRESS -> CANCELLED.
  final String status;
  final double planned;
  final double? produced;
  final double? waste;
  final double? yieldPercent;
  final String? createdBy;
  final String? notes;
}

/// The actions each status offers, and the right each needs (the server's guards).
const Map<String, List<String>> productionActions = {
  'DRAFT': ['start', 'cancel'],
  'IN_PROGRESS': ['complete', 'cancel'],
};
const Map<String, String> productionActionRight = {
  'start': 'INV_PRODUCTION_START',
  'complete': 'INV_PRODUCTION_COMPLETE',
  'cancel': 'INV_PRODUCTION_CANCEL',
};

final recipesProvider = FutureProvider.autoDispose<List<Recipe>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/production/recipes');
  return [for (final r in response.data ?? const []) Recipe.fromJson(r as Map<String, dynamic>)];
});

final productionOrdersProvider = FutureProvider.autoDispose<List<ProductionOrder>>((ref) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/production/orders', queryParameters: scope.query());
  return [for (final o in response.data ?? const []) ProductionOrder.fromJson(o as Map<String, dynamic>)];
});

class ComponentAvailability {
  const ComponentAvailability({required this.productName, this.unit, this.required = 0, this.onHand = 0, this.sufficient = true});

  factory ComponentAvailability.fromJson(final Map<String, dynamic> j) => ComponentAvailability(
        productName: '${j['productNameEn'] ?? ''}',
        unit: j['stockUnitCode'] as String?,
        required: _d(j['required']),
        onHand: _d(j['onHand']),
        sufficient: j['sufficient'] != false,
      );

  final String productName;
  final String? unit;
  final double required;
  final double onHand;
  final bool sufficient;
}

/// Are the components of [recipeId] in [storeId]'s stock for [quantity]? Answers (all there, one line per component).
Future<(bool, List<ComponentAvailability>)> checkAvailability(final AuthService auth,
    {required int recipeId, required int storeId, required double quantity}) async {
  final response = await auth.client.post<Map<String, dynamic>>('/api/production/orders/check-availability',
      data: {'recipeId': recipeId, 'storeId': storeId, 'producedQuantity': quantity});
  final Map<String, dynamic> j = response.data ?? const {};
  return (
    j['available'] == true,
    [for (final c in (j['components'] as List<dynamic>?) ?? const []) ComponentAvailability.fromJson(c as Map<String, dynamic>)],
  );
}

Future<void> createProductionOrder(final AuthService auth, {required int recipeId, required int storeId, required double planned, String? notes}) =>
    auth.client.post<Map<String, dynamic>>('/api/production/orders', data: {
      'recipeId': recipeId,
      'storeId': storeId,
      'plannedQuantity': planned,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });

Future<void> startProduction(final AuthService auth, final int id) => auth.client.post<Map<String, dynamic>>('/api/production/orders/$id/start');

Future<void> completeProduction(final AuthService auth, final int id, {required double produced, double waste = 0, String? notes}) =>
    auth.client.post<Map<String, dynamic>>('/api/production/orders/$id/complete', data: {
      'producedQuantity': produced,
      'wasteQuantity': waste,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });

Future<void> cancelProduction(final AuthService auth, final int id, {String? reason}) =>
    auth.client.post<Map<String, dynamic>>('/api/production/orders/$id/cancel', data: {if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim()});

bool canRunProduction(final AdminUser? u, final String action) => u?.can(productionActionRight[action]!) ?? false;
