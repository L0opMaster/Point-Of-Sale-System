import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import 'credit_status.dart';

/// Status badge text, colour and icon shared by the receipts list and detail.
String receiptStatusLabel(
  BuildContext context,
  String status, {
  String? creditStatus,
}) {
  final l10n = context.l10n;
  if (status == 'CREDIT' && creditStatus != null) {
    return creditStatusLabel(l10n, creditStatus);
  }
  switch (status) {
    case 'PAID':
      return l10n.receiptPaid;
    case 'VOID':
      return l10n.receiptsScreenStatusVoid;
    case 'REFUNDED':
      return l10n.receiptsScreenStatusRefunded;
    case 'PARTIALLY_REFUNDED':
      return l10n.receiptsScreenStatusPartiallyRefunded;
    case 'CREDIT':
      return l10n.receiptsScreenStatusCredit;
    case 'DRAFT':
      return l10n.receiptsScreenStatusDraft;
    case 'HOLD':
      return l10n.receiptsScreenStatusHold;
    default:
      return status;
  }
}

Color receiptStatusColor(String status, {String? creditStatus}) {
  if (status == 'CREDIT') return creditStatusColor(creditStatus);
  switch (status) {
    case 'PAID':
      return PosTheme.successBannerFill;
    case 'VOID':
      return PosTheme.errorBannerFill;
    case 'REFUNDED':
    case 'PARTIALLY_REFUNDED':
      return PosTheme.warningBannerFill;
    default:
      return const Color(0xFF4B5563);
  }
}

IconData receiptStatusIcon(String status) {
  switch (status) {
    case 'PAID':
      return Icons.check_circle_rounded;
    case 'CREDIT':
      return Icons.schedule_rounded;
    case 'VOID':
      return Icons.block_rounded;
    case 'REFUNDED':
    case 'PARTIALLY_REFUNDED':
      return Icons.replay_rounded;
    default:
      return Icons.access_time_rounded;
  }
}

/// "just now", "5m ago", "3h ago", "2d ago", else month/day.
String receiptRelativeDate(BuildContext context, String iso) {
  final l10n = context.l10n;
  try {
    // Convert from UTC before reading calendar fields, or a receipt from just
    // after local midnight shows the previous UTC day.
    final dt = DateTime.parse(iso).toLocal();
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return l10n.receiptsScreenJustNow;
    if (diff.inHours < 1) {
      return l10n.receiptsScreenMinutesAgo(diff.inMinutes.toString());
    }
    if (diff.inHours < 24) {
      return l10n.receiptsScreenHoursAgo(diff.inHours.toString());
    }
    if (diff.inDays < 7) {
      return l10n.receiptsScreenDaysAgo(diff.inDays.toString());
    }
    return '${dt.month}/${dt.day}';
  } catch (_) {
    return iso;
  }
}
