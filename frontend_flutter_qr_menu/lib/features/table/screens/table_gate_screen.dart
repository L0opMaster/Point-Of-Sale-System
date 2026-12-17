import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/table_session_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../widgets/status_message_view.dart';

/// `/table/:token` — validates the scanned token against the backend and
/// either moves on into the app (`/table/:token/menu`) or renders a
/// friendly, distinct error state. This screen is the single place table
/// resolution happens; every other `/table/:token/*` route redirects back
/// here (see `router/app_router.dart`) whenever the session isn't already
/// resolved for that token, e.g. on a cold page refresh.
class TableGateScreen extends ConsumerStatefulWidget {
  const TableGateScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<TableGateScreen> createState() => _TableGateScreenState();
}

class _TableGateScreenState extends ConsumerState<TableGateScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resolve());
  }

  @override
  void didUpdateWidget(covariant TableGateScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token) {
      _resolve();
    }
  }

  Future<void> _resolve() async {
    await ref.read(tableSessionProvider.notifier).resolve(widget.token);
    if (!mounted) return;
    final status = ref.read(tableSessionProvider).status;
    if (status == TableSessionStatus.ready) {
      context.go('/table/${widget.token}/menu');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(tableSessionProvider);
    final theme = Theme.of(context);

    Widget body;
    switch (session.status) {
      case TableSessionStatus.invalidToken:
        // Use the friendly l10n subtitle rather than the raw backend error
        // (e.g. "Table not found"), which is terse and confusing for a
        // customer. A token not resolving almost always means the printed
        // QR is stale — the table was re-registered or the QR regenerated
        // since it was printed — so guide the customer to get a fresh one.
        body = StatusMessageView(
          icon: Icons.qr_code_2,
          title: l10n.tableInvalidTitle,
          subtitle: l10n.tableInvalidSubtitle,
          onRetry: _resolve,
          retryLabel: l10n.commonRetry,
        );
      case TableSessionStatus.inactiveTable:
        body = StatusMessageView(
          icon: Icons.event_busy,
          title: l10n.tableInactiveTitle,
          subtitle: session.errorMessage ?? l10n.tableInactiveSubtitle,
          onRetry: _resolve,
          retryLabel: l10n.commonRetry,
        );
      case TableSessionStatus.moduleDisabled:
        body = StatusMessageView(
          icon: Icons.extension_off_outlined,
          title: 'QR Ordering Is Currently Disabled',
          subtitle: session.errorMessage ??
              'Self-service QR ordering is currently unavailable at this store. Please ask staff for assistance.',
          onRetry: _resolve,
          retryLabel: l10n.commonRetry,
        );
      case TableSessionStatus.networkError:
        body = StatusMessageView(
          icon: Icons.wifi_off,
          title: l10n.tableNetworkErrorTitle,
          subtitle: l10n.tableNetworkErrorSubtitle,
          onRetry: _resolve,
          retryLabel: l10n.commonRetry,
        );
      case TableSessionStatus.loading:
      case TableSessionStatus.idle:
      case TableSessionStatus.ready:
        body = Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 20),
              Text(l10n.tableLoadingTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                l10n.tableLoadingSubtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
    }

    return Scaffold(body: SafeArea(child: body));
  }
}
