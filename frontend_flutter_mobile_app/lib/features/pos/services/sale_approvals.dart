import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/approval_coordinator.dart';
import 'sale_service.dart';

/// Manager approvals for creating or editing a sale. The app asks BEFORE sending when it already knows a manager is needed
/// (a discount above the store's limit, or a discount without the right to give one) - in AUDIT mode the server would let it
/// through and only log it, but the till always asks. Whatever else the server demands (a loyalty reward, a typed price) comes back
/// as 403 APPROVAL_REQUIRED and is asked for then. The server decides; this only collects tokens.
class SaleApprovals {
  const SaleApprovals._();

  /// Total discount of a sale request (line discounts + invoice discount) and the gross it is a share of.
  static ({double discount, double gross}) totals(final Map<String, dynamic> request) {
    double gross = 0;
    double discount = 0;
    final Object? lines = request['lines'];
    if (lines is List) {
      for (final Object? l in lines) {
        if (l is! Map) continue;
        final double price = (l['unitPrice'] as num?)?.toDouble() ?? 0;
        final double qty = (l['quantity'] as num?)?.toDouble() ?? 0;
        gross += price * qty;
        discount += (l['lineDiscount'] as num?)?.toDouble() ?? 0;
      }
    }
    discount += (request['invoiceDiscount'] as num?)?.toDouble() ?? 0;
    return (discount: ApprovalRules.round2(discount), gross: ApprovalRules.round2(gross));
  }

  /// The approvals to collect before sending [request].
  static List<ApprovalRequest> upfront(final Map<String, dynamic> request, final WidgetRef ref) {
    final t = totals(request);
    if (ApprovalRules.discountNeedsApproval(
        ref.read(currentUserProvider), ref.read(storePolicyProvider), t.discount, t.gross)) {
      return <ApprovalRequest>[
        ApprovalRequest(actionType: 'DISCOUNT_OVER_LIMIT', amount: t.discount),
      ];
    }
    return const <ApprovalRequest>[];
  }

  static Map<String, dynamic> withTokens(final Map<String, dynamic> request, final List<String> tokens) =>
      tokens.isEmpty
          ? request
          : <String, dynamic>{
              ...request,
              'approvalTokens': <String>[
                ...((request['approvalTokens'] as List?)?.cast<String>() ?? const <String>[]),
                ...tokens,
              ],
            };
}

/// Creates a sale, asking a manager first where needed. Throws [ApprovalCancelled] when the dialog is closed.
Future<SaleResponse> createSaleApproved(final WidgetRef ref, final Map<String, dynamic> request) =>
    ApprovalCoordinator.run<SaleResponse>(
      (final List<String> tokens) =>
          ref.read(saleServiceProvider).createSale(SaleApprovals.withTokens(request, tokens)),
      upfront: SaleApprovals.upfront(request, ref),
    );

/// Updates (and later pays) a held ticket's sale, with the same approvals.
Future<SaleResponse> updateSaleApproved(final WidgetRef ref, final int saleId, final Map<String, dynamic> request) =>
    ApprovalCoordinator.run<SaleResponse>(
      (final List<String> tokens) =>
          ref.read(saleServiceProvider).updateSale(saleId, SaleApprovals.withTokens(request, tokens)),
      upfront: SaleApprovals.upfront(request, ref),
    );
