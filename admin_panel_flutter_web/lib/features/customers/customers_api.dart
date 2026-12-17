// Customers and their rewards: the endpoints the POS's `CustomerManagementScreen` and `RewardsManagementScreen` use, ported for the web panel.
//
//   GET    /api/customers?q=&type=&status=          CUSTOMERS_LIST_VIEW (customers are company-wide: no store)
//   POST   /api/customers, PUT /api/customers/{id}  CUSTOMERS_LIST_CREATE / _EDIT; a CHANGED credit limit also needs CUSTOMERS_CREDIT_LIMIT_MANAGE
//                                                   and a changed credit hold CUSTOMERS_CREDIT_HOLD_MANAGE (a field not sent is left alone)
//   DELETE /api/customers/{id}                      CUSTOMERS_LIST_DELETE
//   GET    /api/loyalty/customers/{id}/points       the balance and its history (CUSTOMERS_LOYALTY_VIEW)
//   POST   /api/loyalty/customers/{id}/points/adjust   {points (signed), reason} (CUSTOMERS_LOYALTY_ADJUST_POINTS)
//   GET    /api/loyalty/rewards, POST, PUT /{id}    the rewards catalogue (CUSTOMERS_REWARDS_VIEW / CUSTOMERS_REWARDS_MANAGE)
//
// There is no rewards TIER anywhere in the system (no field on the server, no rule on the POS): a customer has a points balance only.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// The Customers buttons, each with its V195 permission.
class CustomersAccess {
  const CustomersAccess._();

  static const String listView = 'CUSTOMERS_LIST_VIEW';
  static const String create = 'CUSTOMERS_LIST_CREATE';
  static const String edit = 'CUSTOMERS_LIST_EDIT';
  static const String delete = 'CUSTOMERS_LIST_DELETE';
  static const String creditView = 'CUSTOMERS_CREDIT_VIEW';
  static const String creditLimit = 'CUSTOMERS_CREDIT_LIMIT_MANAGE';
  static const String creditHold = 'CUSTOMERS_CREDIT_HOLD_MANAGE';
  static const String loyaltyView = 'CUSTOMERS_LOYALTY_VIEW';
  static const String adjustPoints = 'CUSTOMERS_LOYALTY_ADJUST_POINTS';
  static const String rewardsView = 'CUSTOMERS_REWARDS_VIEW';
  static const String rewardsManage = 'CUSTOMERS_REWARDS_MANAGE';

  static bool can(final AdminUser? u, final String p) => u?.can(p) ?? false;
}

/// The types the system itself uses (the database default and the POS's walk-in); the form also offers any other type already on record.
const List<String> knownCustomerTypes = ['RETAIL', 'WALK_IN'];

class Customer {
  const Customer({
    required this.id,
    this.code,
    this.type = 'RETAIL',
    this.status = 'ACTIVE',
    this.nameEn = '',
    this.nameKm,
    this.displayName,
    this.phone,
    this.email,
    this.address,
    this.notes,
    this.contactPerson,
    this.paymentTerms,
    this.taxNumber,
    this.creditBalance = 0,
    this.creditLimit = 0,
    this.creditHold = false,
    this.points = 0,
    this.totalSales = 0,
    this.lastPurchase,
    this.overdue = false,
  });

  factory Customer.fromJson(final Map<String, dynamic> j) => Customer(
        id: _i(j['id']) ?? 0,
        code: j['code'] as String?,
        type: '${j['type'] ?? 'RETAIL'}',
        status: '${j['status'] ?? 'ACTIVE'}',
        nameEn: '${j['nameEn'] ?? ''}',
        nameKm: j['nameKm'] as String?,
        displayName: j['displayName'] as String?,
        phone: j['phone'] as String?,
        email: j['email'] as String?,
        address: j['address'] as String?,
        notes: j['notes'] as String?,
        contactPerson: j['contactPerson'] as String?,
        paymentTerms: j['paymentTerms'] as String?,
        taxNumber: j['taxNumber'] as String?,
        creditBalance: _d(j['creditBalance']),
        creditLimit: _d(j['creditLimit']),
        creditHold: j['creditHold'] == true,
        points: _i(j['loyaltyPoints']) ?? 0,
        totalSales: _d(j['totalSales']),
        lastPurchase: j['lastPurchaseDate'] as String?,
        overdue: j['overdue'] == true,
      );

  final int id;
  final String? code;
  final String type;
  final String status;
  final String nameEn;
  final String? nameKm;
  final String? displayName;
  final String? phone;
  final String? email;
  final String? address;
  final String? notes;
  final String? contactPerson;
  final String? paymentTerms;
  final String? taxNumber;

  /// What the customer owes on credit.
  final double creditBalance;

  /// 0 = unlimited.
  final double creditLimit;
  final bool creditHold;
  final int points;
  final double totalSales;
  final String? lastPurchase;
  final bool overdue;

  String get name => (displayName?.isNotEmpty ?? false) ? displayName! : nameEn;
}

final customersProvider = FutureProvider.autoDispose<List<Customer>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/customers');
  return [for (final c in response.data ?? const []) if (c is Map<String, dynamic>) Customer.fromJson(c)];
});

Future<Customer> saveCustomer(final AuthService auth, final int? id, final Map<String, dynamic> body) async {
  final response = id == null
      ? await auth.client.post<Map<String, dynamic>>('/api/customers', data: body)
      : await auth.client.put<Map<String, dynamic>>('/api/customers/$id', data: body);
  return Customer.fromJson(response.data ?? const {});
}

Future<void> deleteCustomer(final AuthService auth, final int id) => auth.client.delete<void>('/api/customers/$id');

// ── Points ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class PointsEntry {
  const PointsEntry({required this.type, this.points = 0, this.balanceAfter = 0, this.note, this.createdAt, this.createdBy});

  factory PointsEntry.fromJson(final Map<String, dynamic> j) => PointsEntry(
        type: '${j['type'] ?? ''}',
        points: _i(j['points']) ?? 0,
        balanceAfter: _i(j['balanceAfter']) ?? 0,
        note: j['note'] as String?,
        createdAt: j['createdAt'] as String?,
        createdBy: j['createdBy'] as String?,
      );

  /// EARN, REDEEM, ADJUST, ...
  final String type;

  /// Signed.
  final int points;
  final int balanceAfter;
  final String? note;
  final String? createdAt;
  final String? createdBy;
}

class PointsBalance {
  const PointsBalance(this.points, this.history);

  final int points;
  final List<PointsEntry> history;
}

final pointsProvider = FutureProvider.autoDispose.family<PointsBalance, int>((ref, customerId) async {
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/loyalty/customers/$customerId/points');
  final Map<String, dynamic> j = response.data ?? const {};
  return PointsBalance(_i(j['loyaltyPoints']) ?? 0, [
    for (final h in (j['history'] as List<dynamic>?) ?? const []) if (h is Map<String, dynamic>) PointsEntry.fromJson(h),
  ]);
});

Future<void> adjustPoints(final AuthService auth, final int customerId, {required int points, required String reason}) =>
    auth.client.post<Map<String, dynamic>>('/api/loyalty/customers/$customerId/points/adjust', data: {'points': points, 'reason': reason});

// ── Rewards catalogue ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

class Reward {
  const Reward({
    required this.id,
    this.nameEn = '',
    this.nameKm,
    this.pointsCost = 0,
    this.discountType = 'FIXED',
    this.discountValue = 0,
    this.minOrderAmount = 0,
    this.minOrderRequired = false,
    this.active = true,
  });

  factory Reward.fromJson(final Map<String, dynamic> j) => Reward(
        id: _i(j['id']) ?? 0,
        nameEn: '${j['nameEn'] ?? ''}',
        nameKm: j['nameKm'] as String?,
        pointsCost: _i(j['pointsCost']) ?? 0,
        discountType: '${j['discountType'] ?? 'FIXED'}',
        discountValue: _d(j['discountValue']),
        minOrderAmount: _d(j['minOrderAmount']),
        minOrderRequired: j['minOrderRequired'] == true,
        active: j['active'] != false,
      );

  final int id;
  final String nameEn;
  final String? nameKm;
  final int pointsCost;

  /// FIXED or PERCENT.
  final String discountType;
  final double discountValue;
  final double minOrderAmount;
  final bool minOrderRequired;
  final bool active;
}

final rewardsProvider = FutureProvider.autoDispose<List<Reward>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/loyalty/rewards');
  return [for (final r in response.data ?? const []) if (r is Map<String, dynamic>) Reward.fromJson(r)];
});

Future<void> saveReward(final AuthService auth, final int? id, final Map<String, dynamic> body) => id == null
    ? auth.client.post<Map<String, dynamic>>('/api/loyalty/rewards', data: body)
    : auth.client.put<Map<String, dynamic>>('/api/loyalty/rewards/$id', data: body);
