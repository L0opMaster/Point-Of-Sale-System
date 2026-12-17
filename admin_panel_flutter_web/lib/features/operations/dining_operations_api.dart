// Dining & Tickets operations endpoints ported for the web panel:
//   GET/POST/PUT/DELETE /api/tables                table list, create, update, delete
//   POST /api/tables/{id}/qr-token                 generate QR token
//   POST /api/tables/{id}/qr-token/regenerate      regenerate QR token
//   GET/POST /api/pos/reservations                 reservations list & create
//   POST /api/pos/reservations/{id}/{action}       arrive | seat | complete | cancel | no-show
//   GET  /api/pos/open-tickets                     held / open tickets
//   POST /api/pos/open-tickets/{id}/void           void held ticket with reason
//   POST /api/pos/open-tickets/{id}/release        release held ticket with reason
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
DateTime? _t(final Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
List<Map<String, dynamic>> _l(final Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

// ── Tables ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class DiningTable {
  const DiningTable({
    required this.id,
    required this.tableNumber,
    this.displayName,
    this.status = 'AVAILABLE',
    this.capacity = 4,
    this.section,
    this.notes,
    this.isActive = true,
    this.qrToken,
    this.storeId,
    this.storeName,
    this.createdAt,
    this.updatedAt,
  });

  factory DiningTable.fromJson(final Map<String, dynamic> j) => DiningTable(
        id: _i(j['id']) ?? 0,
        tableNumber: '${j['tableNumber'] ?? ''}',
        displayName: j['displayName'] as String?,
        status: '${j['status'] ?? 'AVAILABLE'}'.toUpperCase(),
        capacity: _i(j['capacity']) ?? 4,
        section: j['section'] as String?,
        notes: j['notes'] as String?,
        isActive: j['isActive'] != false,
        qrToken: j['qrToken'] as String?,
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        createdAt: _t(j['createdAt']),
        updatedAt: _t(j['updatedAt']),
      );

  final int id;
  final String tableNumber;
  final String? displayName;
  final String status;
  final int capacity;
  final String? section;
  final String? notes;
  final bool isActive;
  final String? qrToken;
  final int? storeId;
  final String? storeName;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}

class DiningTablePage {
  const DiningTablePage({
    this.rows = const [],
    this.page = 0,
    this.size = 20,
    this.totalElements = 0,
    this.totalPages = 0,
  });

  final List<DiningTable> rows;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;
}

typedef TablesQuery = ({String search, String? status, String? section, bool? isActive, int page});

final diningTablesProvider = FutureProvider.autoDispose.family<DiningTablePage, TablesQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/tables',
        queryParameters: {
          ...store,
          if (q.search.trim().isNotEmpty) 'search': q.search.trim(),
          if (q.status != null && q.status!.isNotEmpty) 'status': q.status,
          if (q.section != null && q.section!.trim().isNotEmpty) 'section': q.section!.trim(),
          if (q.isActive != null) 'isActive': q.isActive,
          'page': q.page,
          'size': 20,
        },
      );
  final Map<String, dynamic> j = response.data ?? const {};
  return DiningTablePage(
    rows: [for (final r in _l(j['content'])) DiningTable.fromJson(r)],
    page: _i(j['page']) ?? q.page,
    size: _i(j['size']) ?? 20,
    totalElements: _i(j['totalElements']) ?? 0,
    totalPages: _i(j['totalPages']) ?? 0,
  );
});

Future<void> saveDiningTable(
  final AuthService auth,
  final int? id, {
  required final String tableNumber,
  final String? displayName,
  required final int capacity,
  final String? section,
  final String? notes,
  final String? status,
  final bool? isActive,
  final int? storeId,
}) {
  final body = <String, dynamic>{
    'tableNumber': tableNumber.trim(),
    'displayName': (displayName ?? '').trim().isEmpty ? null : displayName!.trim(),
    'capacity': capacity,
    'section': (section ?? '').trim().isEmpty ? null : section!.trim(),
    'notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
    if (id == null && storeId != null) 'storeId': storeId,
    if (id != null && status != null) 'status': status,
    if (id != null && isActive != null) 'isActive': isActive,
  };
  return id == null
      ? auth.client.post<Map<String, dynamic>>('/api/tables', data: body)
      : auth.client.put<Map<String, dynamic>>('/api/tables/$id', data: body);
}

Future<void> deleteDiningTable(final AuthService auth, final int id) =>
    auth.client.delete<void>('/api/tables/$id');

Future<String> generateTableQrToken(final AuthService auth, final int id, {final bool regenerate = false}) async {
  final path = regenerate ? '/api/tables/$id/qr-token/regenerate' : '/api/tables/$id/qr-token';
  final response = await auth.client.post<Map<String, dynamic>>(path);
  return '${response.data?['qrToken'] ?? ''}';
}

// ── Reservations ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class DiningReservation {
  const DiningReservation({
    required this.id,
    this.tableId,
    this.tableNumber,
    this.tableDisplayName,
    this.storeId,
    this.storeName,
    required this.customerName,
    required this.customerPhone,
    this.reservationDate = '',
    this.reservationTime = '',
    this.guestCount = 2,
    this.status = 'CONFIRMED',
    this.notes,
    this.createdByName,
    this.late = false,
  });

  factory DiningReservation.fromJson(final Map<String, dynamic> j) => DiningReservation(
        id: _i(j['id']) ?? 0,
        tableId: _i(j['tableId']),
        tableNumber: j['tableNumber'] as String?,
        tableDisplayName: j['tableDisplayName'] as String?,
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        customerName: '${j['customerName'] ?? ''}',
        customerPhone: '${j['customerPhone'] ?? ''}',
        reservationDate: '${j['reservationDate'] ?? ''}',
        reservationTime: '${j['reservationTime'] ?? ''}',
        guestCount: _i(j['guestCount']) ?? 2,
        status: '${j['status'] ?? 'CONFIRMED'}'.toUpperCase(),
        notes: j['notes'] as String?,
        createdByName: j['createdByName'] as String?,
        late: j['late'] == true,
      );

  final int id;
  final int? tableId;
  final String? tableNumber;
  final String? tableDisplayName;
  final int? storeId;
  final String? storeName;
  final String customerName;
  final String customerPhone;
  final String reservationDate;
  final String reservationTime;
  final int guestCount;
  final String status;
  final String? notes;
  final String? createdByName;
  final bool late;
}

typedef ReservationsQuery = ({String? status, String? scope, String search});

final reservationsProvider = FutureProvider.autoDispose.family<List<DiningReservation>, ReservationsQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>(
        '/api/pos/reservations',
        queryParameters: {
          ...store,
          if (q.status != null && q.status!.isNotEmpty) 'status': q.status,
          if (q.scope != null && q.scope!.isNotEmpty) 'scope': q.scope,
          if (q.search.trim().isNotEmpty) 'search': q.search.trim(),
        },
      );
  return [for (final r in _l(response.data)) DiningReservation.fromJson(r)];
});

Future<void> createReservation(
  final AuthService auth, {
  required final int tableId,
  required final String customerName,
  required final String customerPhone,
  required final String reservationDate,
  required final String reservationTime,
  required final int guestCount,
  final String? notes,
  final int? storeId,
}) =>
    auth.client.post<Map<String, dynamic>>('/api/pos/reservations', data: {
      'tableId': tableId,
      'customerName': customerName.trim(),
      'customerPhone': customerPhone.trim(),
      'reservationDate': reservationDate.trim(),
      'reservationTime': reservationTime.trim(),
      'guestCount': guestCount,
      if ((notes ?? '').trim().isNotEmpty) 'notes': notes!.trim(),
      'storeId': ?storeId,
    });

Future<void> reservationAction(final AuthService auth, final int id, final String action) =>
    auth.client.post<Map<String, dynamic>>('/api/pos/reservations/$id/$action');

// ── Held / Open Tickets ────────────────────────────────────────────────────────────────────────────────────────────────────────────

class HeldTicketLine {
  const HeldTicketLine({
    required this.name,
    this.quantity = 1,
    this.unitPrice = 0,
    this.lineTotal = 0,
    this.notes,
  });

  factory HeldTicketLine.fromJson(final Map<String, dynamic> j) {
    final Map<String, dynamic>? product = j['product'] is Map<String, dynamic> ? j['product'] as Map<String, dynamic> : null;
    final double qty = _d(j['qty'] ?? j['quantity'] ?? 1);
    final double price = _d(j['unitPrice'] ?? j['price'] ?? product?['price']);
    final double discount = _d(j['discount']);
    final double computedTotal = (price * qty) - discount;
    final Object? rawTotal = j['lineTotal'] ?? j['total'];
    return HeldTicketLine(
      name: '${product?['nameEn'] ?? product?['nameKm'] ?? j['productName'] ?? j['name'] ?? j['productNameEn'] ?? 'Item'}',
      quantity: qty,
      unitPrice: price,
      lineTotal: rawTotal != null ? _d(rawTotal) : (computedTotal < 0 ? 0 : computedTotal),
      notes: (j['note'] ?? j['notes']) as String?,
    );
  }

  final String name;
  final double quantity;
  final double unitPrice;
  final double lineTotal;
  final String? notes;
}

class HeldTicket {
  const HeldTicket({
    required this.id,
    required this.code,
    this.status = 'OPEN',
    this.total = 0,
    this.subtotal = 0,
    this.taxAmount = 0,
    this.invoiceDiscount = 0,
    this.discountReason,
    this.createdAt,
    this.tableName,
    this.storeId,
    this.displayName,
    this.comment,
    this.orderMode,
    this.orderSource,
    this.acceptanceStatus,
    this.items = const [],
  });

  factory HeldTicket.fromJson(final Map<String, dynamic> j) => HeldTicket(
        id: _i(j['id']) ?? 0,
        code: '${j['code'] ?? ''}',
        status: '${j['status'] ?? 'OPEN'}'.toUpperCase(),
        total: _d(j['total']),
        subtotal: _d(j['subtotal']),
        taxAmount: _d(j['taxAmount']),
        invoiceDiscount: _d(j['invoiceDiscount']),
        discountReason: j['discountReason'] as String?,
        createdAt: _t(j['createdAt']),
        tableName: j['tableName'] as String?,
        storeId: _i(j['storeId']),
        displayName: j['displayName'] as String?,
        comment: j['comment'] as String?,
        orderMode: j['orderMode'] as String?,
        orderSource: j['orderSource'] as String?,
        acceptanceStatus: j['acceptanceStatus'] as String?,
        items: [for (final i in _l(j['items'])) HeldTicketLine.fromJson(i)],
      );

  final int id;
  final String code;
  final String status;
  final double total;
  final double subtotal;
  final double taxAmount;
  final double invoiceDiscount;
  final String? discountReason;
  final DateTime? createdAt;
  final String? tableName;
  final int? storeId;
  final String? displayName;
  final String? comment;
  final String? orderMode;
  final String? orderSource;
  final String? acceptanceStatus;
  final List<HeldTicketLine> items;
}

final openTicketsProvider = FutureProvider.autoDispose<List<HeldTicket>>((ref) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>(
        '/api/pos/open-tickets',
        queryParameters: store,
      );
  return [for (final r in _l(response.data)) HeldTicket.fromJson(r)];
});

Future<void> voidHeldTicket(final AuthService auth, final int id, final String reason) =>
    auth.client.post<void>('/api/pos/open-tickets/$id/void', data: {'reason': reason.trim()});

Future<void> releaseHeldTicket(final AuthService auth, final int id, final String reason) =>
    auth.client.post<Map<String, dynamic>>('/api/pos/open-tickets/$id/release', data: {'reason': reason.trim()});
