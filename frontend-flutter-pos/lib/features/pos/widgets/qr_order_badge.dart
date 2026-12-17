import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';

/// Small "QR ORDER" pill shown on a held-ticket row/card whenever
/// `HeldOrder.isQrSelfOrder` is true (i.e. `orderSource == "CUSTOMER"`)
/// — used by both `open_ticket_page.dart`'s ticket cards and
/// `held_tickets_dialog.dart`'s status-chip row, so the two ticket lists
/// stay visually consistent instead of each rolling its own badge.
class QrOrderBadge extends StatelessWidget {
  const QrOrderBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: PosTheme.accentBlue.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(PosTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.qr_code_2, size: 11, color: PosTheme.accentBlue),
          const SizedBox(width: 4),
          Text(
            context.l10n.heldTicketsQrOrderBadge,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: PosTheme.accentBlue,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}
