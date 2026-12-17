import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models/order.dart';
import '../../../core/providers/services_providers.dart';
import '../../../core/providers/table_session_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../table/widgets/status_message_view.dart';
import '../../table/widgets/table_header.dart';

/// `/table/:token/order/:saleId` — optional simple status view. Only ever
/// shows the 4 honest customer-facing statuses the backend returns: SENT,
/// COMPLETED, CANCELLED, REJECTED — no invented "preparing"/"ready" states.
class OrderStatusScreen extends ConsumerStatefulWidget {
  const OrderStatusScreen({
    super.key,
    required this.token,
    required this.saleId,
  });

  final String token;
  final int saleId;

  @override
  ConsumerState<OrderStatusScreen> createState() => _OrderStatusScreenState();
}

class _OrderStatusScreenState extends ConsumerState<OrderStatusScreen> {
  /// How often to re-check the order status while it's still in flight.
  ///
  /// The backend exposes no push channel for the customer QR menu (the
  /// POS app's `qr_order_events` WebSocket is cashier-side), so this screen
  /// light-polls instead: it re-fetches once per tick until the order
  /// reaches a terminal state (COMPLETED/CANCELLED), then stops. 5s is a
  /// good balance for a dining/retail order — snappy enough to notice
  /// completion, light enough not to hammer the public API.
  static const _pollInterval = Duration(seconds: 5);

  OrderStatusInfo? _status;
  Object? _error;
  bool _initialLoading = true;
  bool _inFlight = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _startPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (_) => unawaited(_load(silent: true)));
  }

  Future<void> _load({bool silent = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    if (!silent && _status == null && mounted) {
      setState(() {
        _initialLoading = true;
        _error = null;
      });
    }
    try {
      final api = ref.read(qrMenuApiProvider);
      final info = await api.getOrderStatus(
        saleId: widget.saleId,
        token: widget.token,
      );
      if (!mounted) return;
      if (info.status != OrderStatus.sent) {
        _pollTimer?.cancel();
        _pollTimer = null;
      }
      setState(() {
        _status = info;
        _error = null;
        _initialLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      // On silent background poll, keep the last known status visible instead of flashing an error screen.
      if (!silent || _status == null) {
        setState(() {
          _error = e;
          _initialLoading = false;
        });
      }
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final info = ref.watch(tableSessionProvider).info;

    if (info == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: TableHeader(info: info, showBack: true),
      body: SafeArea(
        top: false,
        child: Builder(
          builder: (context) {
            if (_initialLoading && _status == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_error != null && _status == null) {
              final message = _error is ApiException
                  ? (_error! as ApiException).message
                  : l10n.errorGeneric;
              return StatusMessageView(
                icon: Icons.error_outline,
                title: l10n.errorGeneric,
                subtitle: message,
                onRetry: _load,
                retryLabel: l10n.commonRetry,
              );
            }
            final status = _status!;
            final formatter = MoneyFormatter(
              currencyCode: status.currency,
              currencySymbol: info.currencySymbol,
            );
            final (title, description, icon, color) = switch (status.status) {
              OrderStatus.sent => (
                l10n.orderStatusSent,
                l10n.orderStatusSentDesc,
                Icons.receipt_long,
                theme.colorScheme.primary,
              ),
              OrderStatus.completed => (
                l10n.orderStatusCompleted,
                l10n.orderStatusCompletedDesc,
                Icons.check_circle,
                theme.colorScheme.primary,
              ),
              OrderStatus.cancelled => (
                l10n.orderStatusCancelled,
                l10n.orderStatusCancelledDesc,
                Icons.cancel,
                theme.colorScheme.error,
              ),
              OrderStatus.rejected => (
                l10n.orderStatusRejected,
                l10n.orderStatusRejectedDesc,
                Icons.report_gmailerrorred,
                theme.colorScheme.error,
              ),
            };

            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 64, color: color),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '${status.saleNumber} · ${formatter.format(status.grandTotal)}',
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _load,
                        child: Text(l10n.orderStatusRefresh),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: () =>
                            context.go('/table/${widget.token}/menu'),
                        child: Text(l10n.orderStatusBackToMenu),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
