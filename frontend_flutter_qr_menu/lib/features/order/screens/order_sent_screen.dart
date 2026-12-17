import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models/order.dart';
import '../../../core/providers/table_session_provider.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../table/widgets/table_header.dart';

/// `/table/:token/order-sent/:saleId` — success state after Confirm.
/// "Add More Items" returns to the menu WITHOUT losing table/order context;
/// the cart was already cleared by [ConfirmScreen] on success, so this is a
/// pure navigation back into the same table session. A second Confirm tap
/// now always creates its own new backend order (its own ticket number),
/// same as the waiter-app flow — it no longer merges onto this one.
class OrderSentScreen extends ConsumerWidget {
  const OrderSentScreen({
    super.key,
    required this.token,
    required this.saleId,
    this.confirmation,
  });

  final String token;
  final int saleId;
  final OrderConfirmation? confirmation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final info = ref.watch(tableSessionProvider).info;

    if (info == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final confirmation = this.confirmation;
    final formatter = MoneyFormatter(
      currencyCode: confirmation?.currency ?? info.currencyCode,
      currencySymbol: info.currencySymbol,
    );
    final wasCreated = confirmation?.created ?? true;

    return Scaffold(
      appBar: TableHeader(info: info),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle,
                  size: 72,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 20),
                Text(
                  wasCreated
                      ? l10n.orderSentTitleNew
                      : l10n.orderSentTitleUpdated,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  wasCreated
                      ? l10n.orderSentSubtitleNew
                      : l10n.orderSentSubtitleUpdated,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      _InfoRow(
                        label: l10n.orderSentNumberLabel,
                        value: confirmation?.saleNumber ?? '#$saleId',
                      ),
                      const SizedBox(height: 8),
                      _InfoRow(
                        label: l10n.orderSentTableLabel,
                        value: info.label,
                      ),
                      if (confirmation != null) ...[
                        const SizedBox(height: 8),
                        _InfoRow(
                          label: l10n.orderSentTotalLabel,
                          value: formatter.format(confirmation.grandTotal),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: () => context.go('/table/$token/menu'),
                    child: Text(
                      l10n.orderSentAddMore,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton(
                    onPressed: () => context.go('/table/$token/order/$saleId'),
                    child: Text(l10n.orderSentViewStatus),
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
