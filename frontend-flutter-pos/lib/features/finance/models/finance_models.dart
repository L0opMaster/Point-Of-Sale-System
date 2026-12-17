/// Expenses (`/api/expenses`) and other income (`/api/other-incomes`) have the
/// same shape, so one model and one screen serve both. [FinanceKind] says which.
enum FinanceKind {
  expense(
    entriesPath: '/api/expenses',
    categoriesPath: '/api/expense-categories',
    hasPayer: false,
  ),
  income(
    entriesPath: '/api/other-incomes',
    categoriesPath: '/api/other-income-categories',
    hasPayer: true,
  );

  const FinanceKind({
    required this.entriesPath,
    required this.categoriesPath,
    required this.hasPayer,
  });

  final String entriesPath;
  final String categoriesPath;

  /// Other income records who the money came from.
  final bool hasPayer;
}

/// How the money was paid. The backend stores free text up to 30 characters.
const financePaymentMethods = [
  'CASH',
  'KHQR',
  'ABA',
  'BANK_TRANSFER',
  'CARD',
  'WING',
  'ACLEDA',
  'OTHER',
];

class FinanceCategory {
  final int id;
  final String nameEn;
  final String nameKm;

  const FinanceCategory({
    required this.id,
    required this.nameEn,
    this.nameKm = '',
  });

  String name({required bool khmer}) =>
      khmer && nameKm.trim().isNotEmpty ? nameKm : nameEn;

  factory FinanceCategory.fromJson(Map<String, dynamic> json) =>
      FinanceCategory(
        id: (json['id'] as num).toInt(),
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String? ?? '',
      );
}

class FinanceEntry {
  final int? id;
  final String number;
  final String date;
  final int categoryId;
  final String categoryNameEn;
  final String categoryNameKm;
  final String description;
  final double amount;
  final String paymentMethod;
  final String reference;
  final String note;
  final String payerName;

  /// The store the entry belongs to; null with [companyWide] = a company-wide entry (never allocated). null and not company-wide = not chosen
  /// (a new entry: the server uses the caller's own store).
  final int? storeId;
  final String storeName;
  final bool companyWide;

  /// `APPROVED` (counts in the reports) or `DRAFT`. The backend creates every
  /// entry approved; drafts only exist from before that rule.
  final String status;

  const FinanceEntry({
    this.id,
    this.number = '',
    required this.date,
    required this.categoryId,
    this.categoryNameEn = '',
    this.categoryNameKm = '',
    required this.description,
    required this.amount,
    this.paymentMethod = 'CASH',
    this.reference = '',
    this.note = '',
    this.payerName = '',
    this.status = 'APPROVED',
    this.storeId,
    this.storeName = '',
    this.companyWide = false,
  });

  bool get isApproved => status.toUpperCase() == 'APPROVED';

  String categoryName({required bool khmer}) =>
      khmer && categoryNameKm.trim().isNotEmpty
          ? categoryNameKm
          : categoryNameEn;

  factory FinanceEntry.fromJson(
    Map<String, dynamic> json, {
    required FinanceKind kind,
  }) =>
      FinanceEntry(
        id: (json['id'] as num?)?.toInt(),
        number: (json[kind == FinanceKind.expense
                ? 'expenseNumber'
                : 'incomeNumber'] as String?) ??
            '',
        date: (json[kind == FinanceKind.expense ? 'expenseDate' : 'incomeDate']
                as String?) ??
            '',
        categoryId: (json['categoryId'] as num?)?.toInt() ?? 0,
        categoryNameEn: json['categoryNameEn'] as String? ?? '',
        categoryNameKm: json['categoryNameKm'] as String? ?? '',
        description: json['description'] as String? ?? '',
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        paymentMethod: json['paymentMethod'] as String? ?? 'CASH',
        reference: json['reference'] as String? ?? '',
        note: json['note'] as String? ?? '',
        payerName: json['payerName'] as String? ?? '',
        status: json['status'] as String? ?? 'APPROVED',
        storeId: (json['storeId'] as num?)?.toInt(),
        storeName: json['storeName'] as String? ?? '',
        companyWide: json['companyWide'] == true,
      );

  /// The request body the backend expects.
  Map<String, dynamic> toJson(FinanceKind kind) => {
        kind == FinanceKind.expense ? 'expenseDate' : 'incomeDate': date,
        'categoryId': categoryId,
        'description': description,
        'amount': amount,
        'paymentMethod': paymentMethod,
        if (reference.trim().isNotEmpty) 'reference': reference.trim(),
        if (note.trim().isNotEmpty) 'note': note.trim(),
        if (kind.hasPayer && payerName.trim().isNotEmpty)
          'payerName': payerName.trim(),
        if (companyWide)
          'companyWide': true
        else if (storeId != null)
          'storeId': storeId,
      };
}
