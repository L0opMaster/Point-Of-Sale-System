import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';

/// One line of how a customer payment is applied: a credit sale (or an opening
/// balance) and how much of the payment settles it.
class CollectionAllocation {
  const CollectionAllocation({
    required this.targetType,
    this.invoiceNumber,
    this.outstandingBefore = 0,
    this.allocatedAmount = 0,
    this.outstandingAfter = 0,
  });

  /// `SALE` or `OPENING_BALANCE`.
  final String targetType;
  final String? invoiceNumber;
  final double outstandingBefore;
  final double allocatedAmount;
  final double outstandingAfter;

  factory CollectionAllocation.fromJson(Map<String, dynamic> json) =>
      CollectionAllocation(
        targetType: json['targetType'] as String? ?? 'SALE',
        invoiceNumber: json['invoiceNumber'] as String?,
        outstandingBefore: (json['outstandingBefore'] as num?)?.toDouble() ?? 0,
        allocatedAmount: (json['allocatedAmount'] as num?)?.toDouble() ?? 0,
        outstandingAfter: (json['outstandingAfter'] as num?)?.toDouble() ?? 0,
      );
}

/// What a payment of a given amount would do, worked out by the backend.
class CollectionPreview {
  const CollectionPreview({
    this.valid = false,
    this.message,
    this.outstandingBefore = 0,
    this.outstandingAfter = 0,
    this.amountUnallocated = 0,
    this.allocations = const [],
  });

  final bool valid;
  final String? message;
  final double outstandingBefore;
  final double outstandingAfter;

  /// Part of the amount that matches no debt; the backend refuses to take it.
  final double amountUnallocated;
  final List<CollectionAllocation> allocations;

  factory CollectionPreview.fromJson(Map<String, dynamic> json) =>
      CollectionPreview(
        valid: json['valid'] as bool? ?? false,
        message: json['message'] as String?,
        outstandingBefore: (json['outstandingBefore'] as num?)?.toDouble() ?? 0,
        outstandingAfter: (json['outstandingAfter'] as num?)?.toDouble() ?? 0,
        amountUnallocated: (json['amountUnallocated'] as num?)?.toDouble() ?? 0,
        allocations: (json['allocations'] as List<dynamic>? ?? const [])
            .map(
                (e) => CollectionAllocation.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class CollectionResult {
  const CollectionResult({
    this.paymentId,
    this.referenceNumber,
    this.amountCollected = 0,
    this.outstandingAfter = 0,
  });

  final int? paymentId;
  final String? referenceNumber;
  final double amountCollected;
  final double outstandingAfter;

  factory CollectionResult.fromJson(Map<String, dynamic> json) =>
      CollectionResult(
        paymentId: (json['paymentId'] as num?)?.toInt(),
        referenceNumber: json['referenceNumber'] as String?,
        amountCollected: (json['amountCollected'] as num?)?.toDouble() ?? 0,
        outstandingAfter: (json['outstandingAfter'] as num?)?.toDouble() ?? 0,
      );
}

/// Customer-level payments — `/api/customers/{id}/collections`. One payment is
/// spread by the backend over the customer's open credit sales, oldest due
/// first; the allocation rules and the balance are the backend's. This only
/// asks (preview) and submits (collect); it computes nothing.
class CreditCollectionService {
  CreditCollectionService(this._api);

  final ApiService _api;

  Future<CollectionPreview> preview(int customerId, double amount) async {
    final resp = await _api.post<Map<String, dynamic>>(
      '/api/customers/$customerId/collections/preview',
      data: {'amount': amount, 'strategy': 'FIFO'},
    );
    return CollectionPreview.fromJson(resp);
  }

  /// [idempotencyKey] makes a retried submit (double tap, bad network) one
  /// payment: the backend returns the first one instead of recording another.
  Future<CollectionResult> collect(
    int customerId, {
    required double amount,
    required String paymentMethod,
    required String idempotencyKey,
    String? notes,
  }) async {
    final resp = await _api.post<Map<String, dynamic>>(
      '/api/customers/$customerId/collections',
      data: {
        'amount': amount,
        'paymentMethod': paymentMethod,
        'strategy': 'FIFO',
        'idempotencyKey': idempotencyKey,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    return CollectionResult.fromJson(resp);
  }
}

final creditCollectionServiceProvider = Provider<CreditCollectionService>((
  ref,
) {
  return CreditCollectionService(ref.watch(apiServiceProvider));
});
