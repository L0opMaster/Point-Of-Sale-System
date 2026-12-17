import 'dart:async';

import '../models/auth_models.dart';
import '../providers/me_provider.dart';
import '../utils/permissions.dart';
import '../utils/pos_access.dart';
import '../utils/shift_access.dart';
import 'api_service.dart';

/// What a manager is asked to approve. [targetId] and [amount] are what the one-time token is bound to (the server refuses
/// the token for anything else); the server fills them in its 403 `APPROVAL_REQUIRED` answer, and the app computes them up
/// front when it asks before sending.
class ApprovalRequest {
  const ApprovalRequest({required this.actionType, this.targetId, this.amount, this.label});

  final String actionType;
  final int? targetId;
  final double? amount;

  /// Optional extra line for the dialog (for example the receipt number).
  final String? label;

  @override
  String toString() => 'ApprovalRequest($actionType, $targetId, $amount)';
}

/// The user closed the approval dialog: the action was not done.
class ApprovalCancelled implements Exception {
  const ApprovalCancelled();

  @override
  String toString() => 'Approval cancelled';
}

/// Turns the approver's typed credentials into a one-time token (`POST /api/approvals`). The server checks the credentials;
/// the app only forwards them. Throws [ApiException] with the server's reason when refused.
typedef ApprovalIssuer = Future<String> Function(
  ApprovalRequest request,
  String approverEmail,
  String approverPassword,
  String? reason,
);

/// Shared approval flow. Screens never decide whether an approval is valid: they ask, send the token, and react to the
/// server's answer.
class ApprovalCoordinator {
  const ApprovalCoordinator._();

  /// Action types the server can approve (the `actionType` of a 403 `APPROVAL_REQUIRED`).
  static const Set<String> approvable = <String>{
    'VOID_SALE',
    'RESTORE_SALE',
    'POS_REFUND',
    'DISCOUNT_OVER_LIMIT',
    'PRICE_OVERRIDE',
    'CASH_EVENT_OVERLIMIT',
  };

  /// Shows the approval dialog and returns the token, or null when cancelled. Set from main.dart (the dialog) and by tests.
  static Future<String?> Function(ApprovalRequest request)? prompt;

  /// Default [ApprovalIssuer]: the real backend.
  static Future<String> issue(
    final ApprovalRequest request,
    final String approverEmail,
    final String approverPassword,
    final String? reason,
  ) async {
    final Map<String, dynamic> out = await (apiOverride ?? apiService).post<Map<String, dynamic>>(
      '/api/approvals',
      data: <String, dynamic>{
        'actionType': request.actionType,
        if (request.targetId != null) 'targetId': request.targetId,
        // The server wants an amount for every action except a refund.
        if (request.amount != null) 'amount': request.amount,
        'approverEmail': approverEmail,
        'approverPassword': approverPassword,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return out['token'] as String;
  }

  static ApprovalIssuer issuer = issue;

  /// Tests point the default issuer at a scripted [ApiService].
  static ApiService? apiOverride;

  /// Asks for one approval. Null = the user cancelled (or nothing can show a dialog).
  static Future<String?> ask(final ApprovalRequest request) async =>
      prompt == null ? null : prompt!(request);

  /// Runs [call] with the approval tokens collected so far:
  /// 1. every request in [upfront] is asked for first (the app already knows this action needs a manager);
  /// 2. if the server still answers 403 `APPROVAL_REQUIRED` (it knows more, for example a loyalty reward or a price),
  ///    the dialog opens for exactly what it names and [call] is repeated with the new token added.
  /// A cancelled dialog throws [ApprovalCancelled]. Tokens that were not used (the server refused for another reason) are
  /// simply never reused: the caller starts a new run.
  static Future<T> run<T>(
    final Future<T> Function(List<String> tokens) call, {
    final List<ApprovalRequest> upfront = const <ApprovalRequest>[],
    final int maxRounds = 4,
  }) async {
    final List<String> tokens = <String>[];
    for (final ApprovalRequest r in upfront) {
      final String? t = await ask(r);
      if (t == null) throw const ApprovalCancelled();
      tokens.add(t);
    }
    for (int round = 0;; round++) {
      try {
        return await call(List<String>.unmodifiable(tokens));
      } on ApiException catch (e) {
        if (!e.isApprovalRequired ||
            e.actionType == null ||
            !approvable.contains(e.actionType) ||
            round >= maxRounds) {
          rethrow;
        }
        final String? t = await ask(ApprovalRequest(
          actionType: e.actionType!,
          targetId: e.targetId,
          amount: e.amount,
        ));
        if (t == null) throw const ApprovalCancelled();
        tokens.add(t);
      }
    }
  }
}

/// When does the app ask a manager BEFORE sending? Mirrors the server's rules (which stay the authority): in AUDIT mode the
/// server would let these through and only log them, but the app always asks.
class ApprovalRules {
  const ApprovalRules._();

  static double round2(final double v) => (v * 100).roundToDouble() / 100;

  /// A discount of [discount] on a bill of [gross]: allowed without a manager only with DISCOUNT_APPLY and within the store's
  /// limit, or with DISCOUNT_OVER_LIMIT (each: the POS_REGISTER_* permission or its legacy one, see PosAccess). An unknown limit (not loaded yet) counts as 0.
  static bool discountNeedsApproval(
    final User? user,
    final StorePolicy policy,
    final double discount,
    final double gross,
  ) {
    if (discount <= 0 || Permissions.hasAny(user, PosAccess.discountOverLimit)) return false;
    final double limit = policy.discountLimitPercent ?? 0;
    final bool within = Permissions.hasAny(user, PosAccess.discount) &&
        gross > 0 &&
        discount * 100 <= gross * limit + 1e-9;
    return !within;
  }

  /// Cash going out above the store's limit needs a manager unless the user holds SHIFTS_CASH_OUT_OVER_LIMIT.
  static bool cashOutNeedsApproval(
    final User? user,
    final StorePolicy policy,
    final double amount,
  ) {
    if (ShiftAccess.canCashOutOverLimit(user)) return false;
    final double? limit = policy.cashEventLimit;
    return limit == null ? true : amount.abs() > limit;
  }

  static bool voidNeedsApproval(final User? user) => !Permissions.hasAny(user, PosAccess.voidSale);

  /// A refund of [amount]: a user without POS_REFUND always needs a manager; a holder refunds alone up to the store's refund limit
  /// (the OWNER always); above it another user who may refund must approve. An unknown limit (not loaded yet) asks.
  static bool refundNeedsApproval(final User? user, [final StorePolicy? policy, final double? amount]) {
    if (!Permissions.hasAny(user, PosAccess.refund)) return true;
    if (policy == null || amount == null) return false;
    if (policy.refundApprovalExempt) return false;
    final double? limit = policy.refundApprovalLimit;
    return limit == null ? true : amount > limit + 1e-9;
  }

  /// A holder of POS_REFUND (the refund dialog then explains whether this refund is within their limit).
  static bool holdsRefundRight(final User? user) => Permissions.hasAny(user, PosAccess.refund);
}
