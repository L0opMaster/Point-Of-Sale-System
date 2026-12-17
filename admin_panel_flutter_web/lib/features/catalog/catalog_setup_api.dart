// Units and discounts: the catalogue's setup lists, the endpoints the POS's `UnitManagementScreen` and `DiscountManagementScreen` use.
//
//   GET  /api/units?q=&page=&size=          a PAGE of every unit, active or not (CATALOG_UNITS_VIEW, ...): read page by page
//   POST /api/units, PUT /api/units/{id}    CATALOG_UNITS_CREATE / CATALOG_UNITS_EDIT (no broader permission opens them)
//   PATCH /api/units/{id}/status            CATALOG_UNITS_EDIT
//   GET  /api/discounts                     CATALOG_DISCOUNTS_VIEW, ...
//   POST, PUT, DELETE /api/discounts/{id}   CATALOG_DISCOUNTS_CREATE / _EDIT / _DELETE
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// The Units / Discounts buttons: each action's own permission, and only that one.
class CatalogSetupAccess {
  const CatalogSetupAccess._();

  static bool can(final AdminUser? u, final String action) => u?.can(action) ?? false;
}

// ── Units ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class UnitDef {
  const UnitDef({
    required this.id,
    required this.code,
    this.nameEn = '',
    this.nameKm = '',
    this.symbol = '',
    this.group = '',
    this.baseUnit = true,
    this.baseUnitId,
    this.baseUnitCode,
    this.conversionFactor = 1,
    this.allowsFraction = true,
    this.active = true,
    this.usageCount = 0,
  });

  factory UnitDef.fromJson(final Map<String, dynamic> j) => UnitDef(
        id: _i(j['id']) ?? 0,
        code: '${j['code'] ?? ''}',
        nameEn: '${j['nameEn'] ?? j['name'] ?? ''}',
        nameKm: '${j['nameKm'] ?? ''}',
        symbol: '${j['symbol'] ?? ''}',
        group: '${j['baseUnitGroup'] ?? ''}',
        baseUnit: j['baseUnit'] != false,
        baseUnitId: _i(j['baseUnitId']),
        baseUnitCode: j['baseUnitCode'] as String?,
        conversionFactor: j['conversionFactor'] == null ? 1 : _d(j['conversionFactor']),
        allowsFraction: j['allowsFraction'] != false,
        active: j['active'] != false,
        usageCount: _i(j['usageCount']) ?? 0,
      );

  final int id;
  final String code;
  final String nameEn;
  final String nameKm;
  final String symbol;

  /// WEIGHT, VOLUME, COUNT, ...: a unit converts only within its group.
  final String group;

  /// A base unit converts to nothing; another unit is [conversionFactor] of its [baseUnitId].
  final bool baseUnit;
  final int? baseUnitId;
  final String? baseUnitCode;
  final double conversionFactor;
  final bool allowsFraction;
  final bool active;

  /// Products and supplier catalogue lines using it.
  final int usageCount;
}

/// Every unit, active or not: the endpoint answers a page, so it is read page by page until the last one.
final unitDefsProvider = FutureProvider.autoDispose<List<UnitDef>>((ref) async {
  final client = ref.watch(authServiceProvider).client;
  final List<UnitDef> all = [];
  for (int page = 0; page < 50; page++) {
    final response = await client.get<Map<String, dynamic>>('/api/units', queryParameters: {'page': page, 'size': 100});
    final Map<String, dynamic> body = response.data ?? const {};
    final List<dynamic> content = (body['content'] as List<dynamic>?) ?? const [];
    all.addAll([for (final u in content) UnitDef.fromJson(u as Map<String, dynamic>)]);
    if (body['last'] != false || content.isEmpty) break;
  }
  return all;
});

Future<void> saveUnit(final AuthService auth, final int? id, final Map<String, dynamic> body) =>
    id == null ? auth.client.post<Map<String, dynamic>>('/api/units', data: body) : auth.client.put<Map<String, dynamic>>('/api/units/$id', data: body);

Future<void> setUnitActive(final AuthService auth, final int id, final bool active) =>
    auth.client.patch<Map<String, dynamic>>('/api/units/$id/status', data: {'active': active});

// ── Discounts ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class Discount {
  const Discount({required this.id, this.nameEn = '', this.nameKm = '', this.type = 'FIXED', this.value = 0, this.active = true});

  factory Discount.fromJson(final Map<String, dynamic> j) => Discount(
        id: _i(j['id']) ?? 0,
        nameEn: '${j['nameEn'] ?? ''}',
        nameKm: '${j['nameKm'] ?? ''}',
        type: '${j['discountType'] ?? 'FIXED'}',
        value: _d(j['discountValue']),
        active: j['active'] != false,
      );

  final int id;
  final String nameEn;
  final String nameKm;

  /// FIXED (an amount off) or PERCENT.
  final String type;
  final double value;
  final bool active;

  bool get isPercent => type == 'PERCENT';
}

final discountsProvider = FutureProvider.autoDispose<List<Discount>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/discounts');
  return [for (final d in response.data ?? const []) Discount.fromJson(d as Map<String, dynamic>)];
});

Future<void> saveDiscount(final AuthService auth, final int? id, final Map<String, dynamic> body) => id == null
    ? auth.client.post<Map<String, dynamic>>('/api/discounts', data: body)
    : auth.client.put<Map<String, dynamic>>('/api/discounts/$id', data: body);

Future<void> deleteDiscount(final AuthService auth, final int id) => auth.client.delete<void>('/api/discounts/$id');
