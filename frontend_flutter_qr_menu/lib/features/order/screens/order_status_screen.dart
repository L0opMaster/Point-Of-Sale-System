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

class _OrderStatusScreenState extends ConsumerState<OrderStatusScreen>
    with WidgetsBindingObserver {
  /// Backoff schedule for status polling while in-flight: starts at 5s and
  /// backs off up to 60s on network errors or HTTP 429 rate-limit responses.
  static const List<Duration> _pollBackoff = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  OrderStatusInfo? _status;
  Object? _error;
  bool _initialLoading = true;
  bool _inFlight = false;
  bool _paused = false;
  int _consecutiveErrors = 0;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      if (_status == null || _status!.status == OrderStatus.sent) {
        unawaited(_load(silent: true));
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _paused = true;
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  void _scheduleNextPoll([Duration? overrideDelay]) {
    _pollTimer?.cancel();
    if (!mounted || _paused) return;
    if (_status != null && _status!.status != OrderStatus.sent) return;
    final idx = _consecutiveErrors.clamp(0, _pollBackoff.length - 1);
    final delay = overrideDelay ?? _pollBackoff[idx];
    _pollTimer = Timer(delay, () {
      _pollTimer = null;
      if (!mounted || _paused) return;
      unawaited(_load(silent: true));
    });
  }

  Future<void> _load({bool silent = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!silent && _status == null && mounted) {
      setState(() {
        _initialLoading = true;
        _error = null;
      });
    }
    Duration? nextDelayOverride;
    try {
      final api = ref.read(qrMenuApiProvider);
      final info = await api.getOrderStatus(
        saleId: widget.saleId,
        token: widget.token,
      );
      if (!mounted) return;
      _consecutiveErrors = 0;
      setState(() {
        _status = info;
        _error = null;
        _initialLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      _consecutiveErrors++;
      if (e is ApiException && e.statusCode == 429) {
        nextDelayOverride = _pollBackoff[_consecutiveErrors.clamp(1, _pollBackoff.length - 1)];
      }
      // On silent background poll, keep the last known status visible instead of flashing an error screen.
      if (!silent || _status == null) {
        setState(() {
          _error = e;
          _initialLoading = false;
        });
      }
    } finally {
      _inFlight = false;
      if (mounted && !_paused && (_status == null || _status!.status == OrderStatus.sent)) {
        _scheduleNextPoll(nextDelayOverride);
      }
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
      appBar: TableHeader(
        info: info,
        showBack: true,
        onBack: () => context.go('/table/${widget.token}/menu'),
      ),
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
