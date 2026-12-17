import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/generated/app_localizations.dart';
import '../providers/connectivity_provider.dart';

/// Live online/offline/syncing badge shown in the POS header. Tapping opens
/// `/offline-sync` to inspect queued sales, conflicts, or offline PIN settings.
class ConnectivityStatusChip extends ConsumerWidget {
  const ConnectivityStatusChip({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final conn = ref.watch(connectivityStatusProvider);
    final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);

    final Color bgColor;
    final IconData icon;
    final String label;
    if (conn.syncing) {
      bgColor = const Color(0xFFB45309); // 5.02:1 contrast with white
      icon = Icons.sync;
      label = l10n?.offlineStatusSyncing(conn.pendingCount) ??
          'Syncing (${conn.pendingCount})';
    } else if (!conn.online) {
      bgColor = const Color(0xFFB91C1C); // 6.48:1 contrast with white
      icon = Icons.cloud_off;
      label = conn.pendingCount > 0
          ? (l10n?.offlineStatusOfflinePending(conn.pendingCount) ??
              'Offline · ${conn.pendingCount}')
          : (l10n?.offlineStatusOffline ?? 'Offline');
    } else if (conn.reauthRequired) {
      bgColor = const Color(0xFFB91C1C);
      icon = Icons.lock_clock;
      label = conn.pendingCount > 0
          ? (l10n?.offlineStatusReLogin(conn.pendingCount) ??
              'Re-Login · ${conn.pendingCount}')
          : (l10n?.offlineStatusReLoginNoCount ?? 'Re-Login');
    } else if (conn.conflictCount > 0) {
      bgColor = const Color(0xFFB91C1C);
      icon = Icons.warning_amber_rounded;
      label = l10n?.offlineStatusConflict(conn.conflictCount) ??
          'Conflict · ${conn.conflictCount}';
    } else if (conn.pendingCount > 0) {
      bgColor = const Color(0xFFB45309);
      icon = Icons.cloud_upload;
      label = l10n?.offlineStatusPending(conn.pendingCount) ??
          'Pending · ${conn.pendingCount}';
    } else {
      bgColor = const Color(0xFF15803D); // 5.01:1 contrast with white
      icon = Icons.cloud_done;
      label = l10n?.offlineStatusOnline ?? 'Online';
    }

    final tooltipMsg = l10n?.offlineStatusChipTooltip(label) ??
        'Offline sync & cache status: $label';

    return Semantics(
      button: true,
      liveRegion: true,
      label: tooltipMsg,
      child: Tooltip(
        message: tooltipMsg,
        child: Material(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            key: const ValueKey('offline-status-chip'),
            borderRadius: BorderRadius.circular(20),
            onTap: () => Navigator.of(context).pushNamed('/offline-sync'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36, minWidth: 48, maxWidth: 160),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(icon, size: 15, color: Colors.white),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
