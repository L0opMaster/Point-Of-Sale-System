import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../reports/models/report_models.dart' show PagedResult, PageMeta;

/// One row of the "who placed this order" audit log — see the backend's
/// `OrderAuditLog`/`OrderAuditLogService` doc comments for why this is a
/// separate, append-only record from `Sale.createdBy`.
class OrderAuditLogEntry {
  final int id;
  final int saleId;
  final String? saleNumber;
  final String? ticketNumber;
  final String? tableNumber;
  final String actorFullName;
  final String actorEmail;
  final String source;
  final DateTime? createdAt;

  const OrderAuditLogEntry({
    required this.id,
    required this.saleId,
    this.saleNumber,
    this.ticketNumber,
    this.tableNumber,
    required this.actorFullName,
    required this.actorEmail,
    required this.source,
    this.createdAt,
  });

  factory OrderAuditLogEntry.fromJson(Map<String, dynamic> json) {
    return OrderAuditLogEntry(
      id: json['id'] as int,
      saleId: json['saleId'] as int,
      saleNumber: json['saleNumber'] as String?,
      ticketNumber: json['ticketNumber'] as String?,
      tableNumber: json['tableNumber'] as String?,
      actorFullName: json['actorFullName'] as String? ?? '',
      actorEmail: json['actorEmail'] as String? ?? '',
      source: json['source'] as String? ?? '',
      createdAt: parseBackendTimestamp(json['createdAt'] as String?),
    );
  }
}

/// `GET /api/pos/order-audit-log` — owner/manager-only, see
/// `OrderAuditLogController` on the backend.
class OrderAuditLogService {
  final ApiService _api;

  OrderAuditLogService(this._api);

  Future<PagedResult<OrderAuditLogEntry>> search({
    int? actorId,
    DateTime? from,
    DateTime? to,
    String? q,
    int page = 0,
    int size = 20,
  }) async {
    final params = <String, dynamic>{
      if (actorId != null) 'actorId': actorId.toString(),
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      'page': page.toString(),
      'size': size.toString(),
    };
    final resp = await _api.get<Map<String, dynamic>>(
      '/api/pos/order-audit-log',
      queryParameters: params,
    );
    final entriesJson = resp['entries'] as Map<String, dynamic>;
    final content =
        (entriesJson['content'] as List<dynamic>?)
            ?.map((e) => OrderAuditLogEntry.fromJson(e as Map<String, dynamic>))
            .toList() ??
        <OrderAuditLogEntry>[];
    return PagedResult<OrderAuditLogEntry>(
      content: content,
      meta: PageMeta.fromJson(entriesJson),
    );
  }
}

final orderAuditLogServiceProvider = Provider<OrderAuditLogService>((ref) {
  final api = ref.read(apiServiceProvider);
  return OrderAuditLogService(api);
});
