// Expenses and other income: the endpoints the POS's Finance screens use, ported for the web panel. One model for both - they differ only in
// their paths, a few field names and their permissions (V197).
//
//   GET    /api/expenses?from=&to=&categoryId=&status=&storeId=      FINANCE_EXPENSES_VIEW (other income: /api/other-incomes, FINANCE_INCOME_VIEW)
//   POST   /api/expenses, PUT /api/expenses/{id}                      FINANCE_EXPENSES_CREATE / _EDIT (saved APPROVED: drafts are disabled)
//   DELETE /api/expenses/{id}                                         FINANCE_EXPENSES_DELETE
//   GET    /api/expense-categories                                    the list's filter and the form (VIEW, CREATE or EDIT read it)
//                                                                     (other income: /api/other-income-categories)
//
// Store: a row belongs to one store or to the whole company (companyWide, Top Management only). The list follows the App Bar
// (storeQueryProvider: the picked store, or every store; a branch manager's own - nothing sent). The server checks every store again.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/period_picker.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// The payment methods a finance row offers (the POS's list).
const List<String> financePaymentMethods = ['CASH', 'BANK_TRANSFER', 'CARD', 'OTHER'];

/// Expenses or other income: what differs between the two.
enum FinanceKind {
  expense('/api/expenses', '/api/expense-categories', 'expenseDate', 'expenseNumber', 'FINANCE_EXPENSES', 'Expense', 'Expenses', 'expenses', 'expense-form'),
  income('/api/other-incomes', '/api/other-income-categories', 'incomeDate', 'incomeNumber', 'FINANCE_INCOME', 'Income', 'Other income', 'other-income',
      'income-form');

  const FinanceKind(this.path, this.categoriesPath, this.dateField, this.numberField, this.permissionPrefix, this.noun, this.title, this.route,
      this.formRoute);

  final String path;
  final String categoriesPath;
  final String dateField;
  final String numberField;
  final String permissionPrefix;

  /// "Expense" / "Income".
  final String noun;

  /// The list's title.
  final String title;

  /// The list's menu route, and the form's route (NavRegistry.formPages).
  final String route;
  final String formRoute;

  bool can(final AdminUser? u, final String action) => u?.can('${permissionPrefix}_$action') ?? false;
}

class FinanceCategory {
  const FinanceCategory(this.id, this.nameEn, this.color, this.active);

  final int id;
  final String nameEn;

  /// `#rrggbb`, or null.
  final String? color;
  final bool active;
}

class FinanceEntry {
  const FinanceEntry({
    required this.id,
    required this.kind,
    this.number,
    this.date = '',
    this.categoryId,
    this.categoryName,
    this.categoryColor,
    this.description = '',
    this.payerName,
    this.amount = 0,
    this.paymentMethod = 'CASH',
    this.reference,
    this.note,
    this.status = 'APPROVED',
    this.storeId,
    this.storeName,
    this.companyWide = false,
    this.createdBy,
  });

  factory FinanceEntry.fromJson(final FinanceKind kind, final Map<String, dynamic> j) => FinanceEntry(
        id: _i(j['id']) ?? 0,
        kind: kind,
        number: j[kind.numberField] as String?,
        date: '${j[kind.dateField] ?? ''}',
        categoryId: _i(j['categoryId']),
        categoryName: j['categoryNameEn'] as String?,
        categoryColor: j['categoryColor'] as String?,
        description: '${j['description'] ?? ''}',
        payerName: j['payerName'] as String?,
        amount: _d(j['amount']),
        paymentMethod: '${j['paymentMethod'] ?? 'CASH'}',
        reference: j['reference'] as String?,
        note: j['note'] as String?,
        status: '${j['status'] ?? 'APPROVED'}',
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        companyWide: j['companyWide'] == true,
        createdBy: j['createdByName'] as String?,
      );

  final int id;
  final FinanceKind kind;
  final String? number;

  /// `yyyy-MM-dd`.
  final String date;
  final int? categoryId;
  final String? categoryName;
  final String? categoryColor;
  final String description;

  /// Other income only: who paid.
  final String? payerName;
  final double amount;
  final String paymentMethod;
  final String? reference;
  final String? note;
  final String status;
  final int? storeId;
  final String? storeName;

  /// For the whole company, not one store.
  final bool companyWide;
  final String? createdBy;
}

/// The rows of a period: `(kind, period)`, scoped to the App Bar's store.
final financeEntriesProvider = FutureProvider.autoDispose.family<List<FinanceEntry>, (FinanceKind, DateSpan)>((ref, key) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>(key.$1.path, queryParameters: {...key.$2.query, ...store});
  final rows = [for (final r in response.data ?? const []) FinanceEntry.fromJson(key.$1, r as Map<String, dynamic>)];
  rows.sort((a, b) => b.date.compareTo(a.date));
  return rows;
});

final financeCategoriesProvider = FutureProvider.autoDispose.family<List<FinanceCategory>, FinanceKind>((ref, kind) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>(kind.categoriesPath);
  return [
    for (final c in response.data ?? const [])
      if (c is Map) FinanceCategory(_i(c['id']) ?? 0, '${c['nameEn'] ?? ''}', c['color'] as String?, c['active'] != false),
  ];
});

Future<void> saveFinanceEntry(final AuthService auth, final FinanceKind kind, final int? id, final Map<String, dynamic> body) => id == null
    ? auth.client.post<Map<String, dynamic>>(kind.path, data: body)
    : auth.client.put<Map<String, dynamic>>('${kind.path}/$id', data: body);

Future<void> deleteFinanceEntry(final AuthService auth, final FinanceKind kind, final int id) => auth.client.delete<void>('${kind.path}/$id');

/// What the form edits: a row of [kind], or a new one ([entry] null).
class FinanceFormTarget {
  const FinanceFormTarget(this.kind, [this.entry]);

  final FinanceKind kind;
  final FinanceEntry? entry;
}
