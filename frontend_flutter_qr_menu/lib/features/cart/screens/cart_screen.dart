import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/cart_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/table_session_provider.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../table/widgets/table_header.dart';
import '../widgets/cart_line_tile.dart';
import '../widgets/order_totals.dart';

/// `/table/:token/cart` — line items with modifiers, qty adjust, remove,
/// totals, and the path to Confirm.
class CartScreen extends ConsumerWidget {
  const CartScreen({super.key, required this.token});

  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        onBack: () => context.go('/table/$token/menu'),
      ),
      body: SafeArea(
        top: false,
        child: cart.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.shopping_cart_outlined,
                        size: 56,
                        color: theme.colorScheme.outline,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.cartEmptyTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.cartEmptySubtitle,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 48,
                        child: FilledButton(
                          onPressed: () => context.go('/table/$token/menu'),
                          child: Text(l10n.cartContinueOrdering),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      itemCount: cart.items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = cart.items[index];
                        final summary = item.modifiers.isEmpty
                            ? null
                            : item.modifiers
                                  .map(
                                    (m) => m.option.nameFor(isKhmer: isKhmer),
                                  )
                                  .join(', ');
                        return CartLineTile(
                          item: item,
                          name: item.product.nameFor(isKhmer: isKhmer),
                          modifierSummary: summary,
                          formatter: formatter,
                          onQuantityChanged: (q) {
                            final result = ref
                                .read(cartProvider.notifier)
                                .updateQuantity(item.lineId, q);
                            if (!result.ok) {
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      l10n.cartOnlyStockAvailable(
                                        result.stockCapAvailableQty ?? 0,
                                      ),
                                    ),
                                  ),
                                );
                            }
                          },
                          onRemove: () => ref
                              .read(cartProvider.notifier)
                              .removeItem(item.lineId),
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    top: false,
                    minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      children: [
                        OrderTotals(
                          subtotal: cart.subtotal,
                          tax: cart.taxAmount,
                          total: cart.total,
                          totalLabel: l10n.cartTotal,
                          formatter: formatter,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: OutlinedButton(
                                  onPressed: () =>
                                      context.go('/table/$token/menu'),
                                  child: Text(l10n.cartContinueOrdering),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: FilledButton(
                                  onPressed: info.canOrder
                                      ? () =>
                                            context.go('/table/$token/confirm')
                                      : null,
                                  child: Text(l10n.cartConfirmOrder),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
