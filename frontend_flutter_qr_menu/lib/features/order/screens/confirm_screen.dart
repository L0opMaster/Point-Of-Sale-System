import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers/cart_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/services_providers.dart';
import '../../../core/providers/table_session_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../cart/widgets/order_totals.dart';
import '../../table/widgets/table_header.dart';

/// `/table/:token/confirm` — review + submit. Uses one `roundId` (uuid) per
/// Confirm-tap: retrying the SAME failed submit reuses the same id (so a
/// network timeout can't double-submit); leaving and re-entering this
/// screen generates a fresh one, matching a genuinely new attempt.
class ConfirmScreen extends ConsumerStatefulWidget {
  const ConfirmScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<ConfirmScreen> createState() => _ConfirmScreenState();
}

class _ConfirmScreenState extends ConsumerState<ConfirmScreen> {
  final String _roundId = const Uuid().v4();
  bool _submitting = false;
  String? _errorMessage;

  Future<void> _submit() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty || _submitting) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      final api = ref.read(qrMenuApiProvider);
      final confirmation = await api.submitOrder(
        tableToken: widget.token,
        roundId: _roundId,
        items: cart.items.map((i) => i.toOrderItemJson()).toList(),
      );
      if (!mounted) return;
      // The order is now the backend's responsibility — clear the local
      // draft cart but keep the table session intact.
      ref.read(cartProvider.notifier).clear();
      context.go(
        '/table/${widget.token}/order-sent/${confirmation.saleId}',
        extra: confirmation,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _submitting = false;
        _errorMessage = e.isNetworkError ? l10n.confirmSubmitError : e.message;
      });
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _submitting = false;
        _errorMessage = l10n.confirmSubmitError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final info = ref.watch(tableSessionProvider).info;
    final cart = ref.watch(cartProvider);
    final isKhmer = ref.watch(appLanguageProvider).isKhmer;

    if (info == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final formatter = MoneyFormatter(
      currencyCode: info.currencyCode,
      currencySymbol: info.currencySymbol,
    );

    return Scaffold(
      appBar: TableHeader(
        info: info,
        showBack: true,
        onBack: () => context.go('/table/${widget.token}/cart'),
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.confirmTitle,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              _ReviewRow(label: l10n.confirmTableLabel, value: info.label),
              _ReviewRow(
                label: l10n.menuTitle,
                value: l10n.confirmItemCount(cart.itemCount),
              ),
              const Divider(height: 32),
              Expanded(
                child: ListView.separated(
                  itemCount: cart.items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = cart.items[index];
                    final summary = item.modifiers.isEmpty
                        ? null
                        : item.modifiers
                              .map((m) => m.option.nameFor(isKhmer: isKhmer))
                              .join(', ');
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${item.quantity}×',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.product.nameFor(isKhmer: isKhmer),
                                style: theme.textTheme.bodyMedium,
                              ),
                              if (summary != null)
                                Text(
                                  summary,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          formatter.format(item.lineTotal),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    );
                  },
                ),
              ),
              const Divider(height: 24),
              OrderTotals(
                subtotal: cart.subtotal,
                tax: cart.taxAmount,
                total: cart.total,
                totalLabel: l10n.confirmTotalLabel,
                formatter: formatter,
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: (_submitting || cart.isEmpty || !info.canOrder) ? null : _submit,
                  child: _submitting
                      ? SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: theme.colorScheme.onPrimary,
                          ),
                        )
                      : Text(
                          l10n.confirmButton,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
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
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
