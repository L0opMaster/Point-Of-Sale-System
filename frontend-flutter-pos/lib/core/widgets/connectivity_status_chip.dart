import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/connectivity_provider.dart';

/// Live online/offline/syncing badge shown in the POS top bar. Tapping opens
/// `/offline-sync` to inspect queued sales, conflicts, or offline PIN settings.
class ConnectivityStatusChip extends ConsumerWidget {
  const ConnectivityStatusChip({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final conn = ref.watch(connectivityStatusProvider);
    final Color bgColor;
    final IconData icon;
    final String label;
    if (conn.syncing) {
      bgColor = const Color(0xFFD97706);
      icon = Icons.sync;
      label = 'Syncing (${conn.pendingCount})';
    } else if (!conn.online) {
      bgColor = const Color(0xFFB91C1C);
      icon = Icons.cloud_off;
      label = conn.pendingCount > 0 ? 'Offline · ${conn.pendingCount}' : 'Offline';
    } else if (conn.reauthRequired && conn.pendingCount > 0) {
      bgColor = const Color(0xFFB91C1C);
      icon = Icons.lock_clock;
      label = 'Re-Login · ${conn.pendingCount}';
    } else if (conn.conflictCount > 0) {
      bgColor = const Color(0xFFB91C1C);
      icon = Icons.warning_amber_rounded;
      label = 'Conflict · ${conn.conflictCount}';
    } else if (conn.pendingCount > 0) {
      bgColor = const Color(0xFFD97706);
      icon = Icons.cloud_upload;
      label = 'Pending · ${conn.pendingCount}';
    } else {
      bgColor = Colors.white.withValues(alpha: 0.18);
      icon = Icons.cloud_done;
      label = 'Online';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          key: const ValueKey('offline-status-chip'),
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.of(context).pushNamed('/offline-sync'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: Colors.white),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
