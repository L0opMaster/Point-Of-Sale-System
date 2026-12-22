// Operations endpoints ported for the web panel:
//   GET/POST/PUT /api/stores                 stores with storeType (RESTAURANT, CAFE, MINIMART)
//   GET/POST/PUT /api/registers              cash drawers (registers) per store
//   POST         /api/registers/{id}/unbind  force-unbind a device from a register
//   GET          /api/pos/sales              receipts list (POS_RECEIPTS_VIEW / _VIEW_ALL)
//   GET          /api/pos/sales/{id}/receipt receipt detail
//   POST         /api/pos/sales/{id}/email   email receipt PDF
//   POST         /api/pos/sales/{id}/refund  partial or full refund
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/period_picker.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
DateTime? _t(final Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
List<Map<String, dynamic>> _l(final Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

// ── Stores & Registers ─────────────────────────────────────────────────────────────────────────────────────────────────────────────

class AdminStore {
  const AdminStore({
    required this.id,
    required this.name,
    this.address,
    this.phone,
    this.storeType = 'RESTAURANT',
  });

  factory AdminStore.fromJson(final Map<String, dynamic> j) => AdminStore(
        id: _i(j['id']) ?? 0,
        name: '${j['name'] ?? ''}',
        address: j['address'] as String?,
        phone: j['phone'] as String?,
        storeType: '${j['storeType'] ?? 'RESTAURANT'}'.toUpperCase(),
      );

  final int id;
  final String name;
  final String? address;
  final String? phone;
  final String storeType;
}

class AdminRegister {
  const AdminRegister({
    required this.id,
    required this.storeId,
    this.storeName,
    required this.code,
    required this.name,
    this.active = true,
    this.inUse = false,
    this.boundDeviceId,
    this.boundDeviceName,
    this.boundTerminalId,
  });

  factory AdminRegister.fromJson(final Map<String, dynamic> j) => AdminRegister(
        id: _i(j['id']) ?? 0,
        storeId: _i(j['storeId']) ?? 0,
        storeName: j['storeName'] as String?,
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        active: j['active'] != false,
        inUse: j['inUse'] == true,
        boundDeviceId: _i(j['boundDeviceId']),
        boundDeviceName: j['boundDeviceName'] as String?,
        boundTerminalId: j['boundTerminalId'] as String?,
      );

  final int id;
  final int storeId;
  final String? storeName;
  final String code;
  final String name;
  final bool active;
  final bool inUse;
  final int? boundDeviceId;
  final String? boundDeviceName;
  final String? boundTerminalId;
}

final adminStoresProvider = FutureProvider.autoDispose<List<AdminStore>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/stores');
  return [for (final s in _l(response.data)) AdminStore.fromJson(s)];
});

final adminRegistersProvider = FutureProvider.autoDispose<List<AdminRegister>>((ref) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/registers', queryParameters: store);
  return [for (final r in _l(response.data)) AdminRegister.fromJson(r)];
});

Future<void> saveStore(
  final AuthService auth,
  final int? id, {
  required final String name,
  final String? address,
  final String? phone,
  required final String storeType,
}) {
  final body = <String, dynamic>{
    'name': name.trim(),
    'address': (address ?? '').trim().isEmpty ? null : address!.trim(),
    'phone': (phone ?? '').trim().isEmpty ? null : phone!.trim(),
    'storeType': storeType,
  };
  return id == null
      ? auth.client.post<Map<String, dynamic>>('/api/stores', data: body)
      : auth.client.put<Map<String, dynamic>>('/api/stores/$id', data: body);
}

Future<void> createRegister(
  final AuthService auth, {
  required final int storeId,
  required final String code,
  required final String name,
}) =>
    auth.client.post<Map<String, dynamic>>('/api/registers', data: {
      'storeId': storeId,
      'code': code.trim(),
      'name': name.trim(),
    });

Future<void> updateRegister(
  final AuthService auth,
  final int id, {
  final String? name,
  final bool? active,
}) =>
    auth.client.put<Map<String, dynamic>>('/api/registers/$id', data: {
      if (name != null) 'name': name.trim(),
      if (active != null) 'active': active,
    });

Future<void> deleteRegister(final AuthService auth, final int id) =>
    auth.client.delete<void>('/api/registers/$id');

Future<void> forceUnbindRegister(final AuthService auth, final int id) =>
    auth.client.post<Map<String, dynamic>>('/api/registers/$id/unbind');

// ── Receipts ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class ReceiptSummaryRow {
  const ReceiptSummaryRow({
    required this.id,
    this.invoiceNumber,
    this.status = '',
    this.createdAt,
    this.customerName,
    this.cashierName,
    this.orderMode,
    this.currency,
    this.grandTotal = 0,
    this.paidAmount = 0,
    this.discountAmount = 0,
    this.taxAmount = 0,
  });

  factory ReceiptSummaryRow.fromJson(final Map<String, dynamic> j) => ReceiptSummaryRow(
        id: _i(j['id']) ?? 0,
        invoiceNumber: (j['invoiceNumber'] ?? j['billNumber']) as String?,
        status: '${j['status'] ?? ''}',
        createdAt: _t(j['createdAt']),
        customerName: j['customerName'] as String?,
        cashierName: j['cashierName'] as String?,
        orderMode: j['orderMode'] as String?,
        currency: j['currency'] as String?,
        grandTotal: _d(j['grandTotal']),
        paidAmount: _d(j['paidAmount']),
        discountAmount: _d(j['discountAmount']),
        taxAmount: _d(j['taxAmount']),
      );

  final int id;
  final String? invoiceNumber;
  final String status;
  final DateTime? createdAt;
  final String? customerName;
  final String? cashierName;
  final String? orderMode;
  final String? currency;
  final double grandTotal;
  final double paidAmount;
  final double discountAmount;
  final double taxAmount;
}

class ReceiptLineItem {
  const ReceiptLineItem({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
    this.modifierSummary,
  });

  factory ReceiptLineItem.fromJson(final Map<String, dynamic> j) => ReceiptLineItem(
        name: '${j['nameEn'] ?? j['nameKm'] ?? 'Item'}',
        qty: _d(j['qty']),
        unitPrice: _d(j['unitPrice']),
        lineTotal: _d(j['lineTotal']),
        modifierSummary: j['modifierSummary'] as String?,
      );

  final String name;
  final double qty;
  final double unitPrice;
  final double lineTotal;
  final String? modifierSummary;
}

class ReceiptPaymentItem {
  const ReceiptPaymentItem({required this.method, required this.amount});

  factory ReceiptPaymentItem.fromJson(final Map<String, dynamic> j) => ReceiptPaymentItem(
        method: '${j['method'] ?? ''}',
        amount: _d(j['amount']),
      );

  final String method;
  final double amount;
}

class ReceiptDetail {
  const ReceiptDetail({
    required this.saleId,
    this.saleNumber,
    this.storeName,
    this.businessName,
    this.cashierName,
    this.customerName,
    this.createdAt,
    this.currency,
    this.orderMode,
    this.subtotal = 0,
    this.discountAmount = 0,
    this.taxAmount = 0,
    this.grandTotal = 0,
    this.paidAmount = 0,
    this.refundedAmount = 0,
    this.lines = const [],
    this.payments = const [],
  });

  factory ReceiptDetail.fromJson(final Map<String, dynamic> j) => ReceiptDetail(
        saleId: _i(j['saleId'] ?? j['id']) ?? 0,
        saleNumber: (j['saleNumber'] ?? j['invoiceNumber']) as String?,
        storeName: j['storeName'] as String?,
        businessName: j['businessName'] as String?,
        cashierName: j['cashierName'] as String?,
        customerName: j['customerName'] as String?,
        createdAt: _t(j['createdAt']),
        currency: j['currency'] as String?,
        orderMode: j['orderMode'] as String?,
        subtotal: _d(j['subtotal']),
        discountAmount: _d(j['discountAmount']),
        taxAmount: _d(j['taxAmount']),
        grandTotal: _d(j['total'] ?? j['grandTotal']),
        paidAmount: _d(j['paidAmount']),
        refundedAmount: _d(j['refundedAmount']),
        lines: [for (final l in _l(j['lines'])) ReceiptLineItem.fromJson(l)],
        payments: [for (final p in _l(j['payments'])) ReceiptPaymentItem.fromJson(p)],
      );

  final int saleId;
  final String? saleNumber;
  final String? storeName;
  final String? businessName;
  final String? cashierName;
  final String? customerName;
  final DateTime? createdAt;
  final String? currency;
  final String? orderMode;
  final double subtotal;
  final double discountAmount;
  final double taxAmount;
  final double grandTotal;
  final double paidAmount;
  final double refundedAmount;
  final List<ReceiptLineItem> lines;
  final List<ReceiptPaymentItem> payments;

  double get remainingRefundable =>
      (grandTotal - refundedAmount).clamp(0.0, grandTotal < 0 ? 0.0 : grandTotal);
}

typedef ReceiptsQuery = ({DateSpan span, String? status, String query});

final receiptsListProvider = FutureProvider.autoDispose.family<List<ReceiptSummaryRow>, ReceiptsQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final DateTime startUtc = DateTime(q.span.from.year, q.span.from.month, q.span.from.day).toUtc();
  final DateTime endUtc = DateTime(q.span.to.year, q.span.to.month, q.span.to.day, 23, 59, 59).toUtc();
  final params = <String, dynamic>{
    ...store,
    'dateFrom': startUtc.toIso8601String(),
    'dateTo': endUtc.toIso8601String(),
    if (q.status != null && q.status!.isNotEmpty) 'status': q.status,
    if (q.query.trim().isNotEmpty) 'query': q.query.trim(),
  };
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/pos/sales', queryParameters: params);
  final rows = [for (final r in _l(response.data)) ReceiptSummaryRow.fromJson(r)];
  rows.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
  return rows;
});

final receiptDetailProvider = FutureProvider.autoDispose.family<ReceiptDetail, int>((ref, saleId) async {
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/pos/sales/$saleId/receipt');
  return ReceiptDetail.fromJson(response.data ?? const {});
});

Future<void> emailReceipt(final AuthService auth, final int saleId, final String email) =>
    auth.client.post<Map<String, dynamic>>('/api/pos/sales/$saleId/email', data: {'email': email.trim()});

Future<void> refundReceipt(
  final AuthService auth,
  final int saleId, {
  required final double amount,
  required final String method,
  required final String reason,
  final String? managerEmail,
  final String? managerPassword,
  final String? idempotencyKey,
}) {
  final String key = (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
      ? idempotencyKey.trim()
      : TerminalIdStore.uuidV4();
  return auth.client.post<Map<String, dynamic>>(
    '/api/pos/sales/$saleId/refund',
    options: Options(headers: {'Idempotency-Key': key}),
    data: {
      'amount': amount,
      'method': method,
      'reason': reason.trim(),
      'clientRef': key,
      if (managerEmail != null && managerEmail.trim().isNotEmpty) 'managerEmail': managerEmail.trim(),
      if (managerPassword != null && managerPassword.isNotEmpty) 'managerPassword': managerPassword,
    },
  );
}


// ── Devices ────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class DeviceRegisterSummary {
  const DeviceRegisterSummary({
    required this.id,
    required this.code,
    required this.name,
    this.storeId,
    this.storeName,
    this.active = true,
  });

  factory DeviceRegisterSummary.fromJson(final Map<String, dynamic> j) => DeviceRegisterSummary(
        id: _i(j['id']) ?? 0,
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        active: j['active'] != false,
      );

  final int id;
  final String code;
  final String name;
  final int? storeId;
  final String? storeName;
  final bool active;
}

class AdminDevice {
  const AdminDevice({
    required this.deviceId,
    required this.terminalId,
    required this.name,
    this.active = true,
    this.status = 'ACTIVE',
    this.inUse = false,
    this.lastUserName,
    this.lastSeenAt,
    this.storeId,
    this.storeName,
    this.register,
    this.enrolled = false,
  });

  factory AdminDevice.fromJson(final Map<String, dynamic> j) => AdminDevice(
        deviceId: _i(j['deviceId'] ?? j['id']) ?? 0,
        terminalId: '${j['terminalId'] ?? ''}',
        name: '${j['name'] ?? ''}',
        active: j['active'] != false,
        status: '${j['status'] ?? 'ACTIVE'}'.toUpperCase(),
        inUse: j['inUse'] == true,
        lastUserName: j['lastUserName'] as String?,
        lastSeenAt: _t(j['lastSeenAt']),
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        register: j['register'] is Map<String, dynamic>
            ? DeviceRegisterSummary.fromJson(j['register'] as Map<String, dynamic>)
            : null,
        enrolled: j['enrolled'] == true,
      );

  final int deviceId;
  final String terminalId;
  final String name;
  final bool active;
  final String status;
  final bool inUse;
  final String? lastUserName;
  final DateTime? lastSeenAt;
  final int? storeId;
  final String? storeName;
  final DeviceRegisterSummary? register;
  final bool enrolled;

  bool get isTerminated => status == 'TERMINATED';
}

class EnrollmentCodeResult {
  const EnrollmentCodeResult({required this.code, this.expiresAt, this.expiresInSeconds = 0});

  factory EnrollmentCodeResult.fromJson(final Map<String, dynamic> j) => EnrollmentCodeResult(
        code: '${j['code'] ?? ''}',
        expiresAt: _t(j['expiresAt']),
        expiresInSeconds: _i(j['expiresInSeconds']) ?? 0,
      );

  final String code;
  final DateTime? expiresAt;
  final int expiresInSeconds;
}

final adminDevicesProvider = FutureProvider.autoDispose<List<AdminDevice>>((ref) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/devices', queryParameters: store);
  return [for (final d in _l(response.data)) AdminDevice.fromJson(d)];
});

Future<EnrollmentCodeResult> generateEnrollmentCode(final AuthService auth) async {
  final response = await auth.client.post<Map<String, dynamic>>('/api/devices/enrollment-codes');
  return EnrollmentCodeResult.fromJson(response.data ?? const {});
}

Future<AdminDevice> createDevice(
  final AuthService auth, {
  required final String name,
  final String? terminalId,
  final int? storeId,
  final int? registerId,
}) async {
  final response = await auth.client.post<Map<String, dynamic>>('/api/devices', data: {
    'name': name.trim(),
    if (terminalId != null && terminalId.trim().isNotEmpty) 'terminalId': terminalId.trim(),
    if (storeId != null) 'storeId': storeId,
    if (registerId != null) 'registerId': registerId,
  });
  return AdminDevice.fromJson(response.data ?? const {});
}

Future<void> deleteDevice(final AuthService auth, final int deviceId) =>
    auth.client.delete<void>('/api/devices/$deviceId');

Future<void> renameDevice(final AuthService auth, final int deviceId, final String name) =>
    auth.client.put<Map<String, dynamic>>('/api/devices/$deviceId/name', data: {'name': name.trim()});

Future<void> assignDeviceStore(final AuthService auth, final int deviceId, final int storeId) =>
    auth.client.put<Map<String, dynamic>>('/api/devices/$deviceId/store', data: {'storeId': storeId});

Future<void> bindDeviceRegister(final AuthService auth, final int deviceId, final int registerId, {final bool allowStoreChange = false}) =>
    auth.client.put<Map<String, dynamic>>('/api/devices/$deviceId/register', data: {
      'registerId': registerId,
      if (allowStoreChange) 'allowStoreChange': true,
    });

Future<void> unbindDeviceRegister(final AuthService auth, final int deviceId) =>
    auth.client.delete<Map<String, dynamic>>('/api/devices/$deviceId/register');

Future<void> terminateDevice(final AuthService auth, final int deviceId) =>
    auth.client.post<Map<String, dynamic>>('/api/devices/$deviceId/terminate');

Future<void> reinstateDevice(final AuthService auth, final int deviceId) =>
    auth.client.post<Map<String, dynamic>>('/api/devices/$deviceId/reinstate');

// ── Order Audit Log ────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class OrderAuditRow {
  const OrderAuditRow({
    required this.id,
    required this.saleId,
    required this.saleNumber,
    this.ticketNumber,
    this.tableNumber,
    this.actorFullName,
    this.actorEmail,
    this.source = '',
    this.createdAt,
  });

  factory OrderAuditRow.fromJson(final Map<String, dynamic> j) => OrderAuditRow(
        id: _i(j['id']) ?? 0,
        saleId: _i(j['saleId']) ?? 0,
        saleNumber: '${j['saleNumber'] ?? ''}',
        ticketNumber: j['ticketNumber'] as String?,
        tableNumber: j['tableNumber'] as String?,
        actorFullName: j['actorFullName'] as String?,
        actorEmail: j['actorEmail'] as String?,
        source: '${j['source'] ?? ''}',
        createdAt: _t(j['createdAt']),
      );

  final int id;
  final int saleId;
  final String saleNumber;
  final String? ticketNumber;
  final String? tableNumber;
  final String? actorFullName;
  final String? actorEmail;
  final String source;
  final DateTime? createdAt;
}

class OrderAuditPage {
  const OrderAuditPage({
    this.rows = const [],
    this.page = 0,
    this.size = 20,
    this.totalElements = 0,
    this.totalPages = 0,
  });

  final List<OrderAuditRow> rows;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;
}

typedef OrderAuditQuery = ({DateSpan span, String query, int page});

final orderAuditLogProvider = FutureProvider.autoDispose.family<OrderAuditPage, OrderAuditQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final DateTime startUtc = DateTime(q.span.from.year, q.span.from.month, q.span.from.day).toUtc();
  final DateTime endUtc = DateTime(q.span.to.year, q.span.to.month, q.span.to.day, 23, 59, 59).toUtc();
  final params = <String, dynamic>{
    ...store,
    'from': startUtc.toIso8601String(),
    'to': endUtc.toIso8601String(),
    'page': q.page,
    'size': 20,
    if (q.query.trim().isNotEmpty) 'q': q.query.trim(),
  };
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/pos/order-audit-log', queryParameters: params);
  final Map<String, dynamic> entries = response.data?['entries'] is Map<String, dynamic>
      ? response.data!['entries'] as Map<String, dynamic>
      : (response.data ?? const {});
  return OrderAuditPage(
    rows: [for (final r in _l(entries['content'])) OrderAuditRow.fromJson(r)],
    page: _i(entries['number']) ?? q.page,
    size: _i(entries['size']) ?? 20,
    totalElements: _i(entries['totalElements']) ?? 0,
    totalPages: _i(entries['totalPages']) ?? 0,
  );
});
