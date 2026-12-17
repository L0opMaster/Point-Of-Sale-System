import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/inventory_models.dart';
import '../providers/inventory_store_filter_provider.dart';
import '../providers/inventory_store_provider.dart';
import '../services/inventory_all_stores_service.dart';

/// The stock rows the Stock Levels screen shows for top management: every store (one row per product and store) or the one store
/// picked in the filter bar. Read only.
final AutoDisposeFutureProvider<List<InventoryValuationItem>> stockRowsProvider =
    FutureProvider.autoDispose<List<InventoryValuationItem>>((final Ref ref) async {
  final all = ref.watch(inventoryAllStoresActiveProvider);
  final storeId = ref.watch(inventoryStoreIdProvider);
  final service = ref.watch(inventoryAllStoresServiceProvider);
  if (all) return service.stockRows(allStores: true);
  if (storeId == null) return const <InventoryValuationItem>[];
  return service.stockRows(storeId: storeId);
});

class StockLevelsByStore extends ConsumerWidget {
  const StockLevelsByStore({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final rows = ref.watch(stockRowsProvider);
    final all = ref.watch(inventoryAllStoresActiveProvider);
    return rows.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (final e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$e', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(stockRowsProvider),
                child: Text(context.l10n.commonRefresh),
              ),
            ],
          ),
        ),
      ),
      data: (final items) {
        final out = items.where((final r) => r.stock <= 0).length;
        final low = items.where((final r) => r.stock > 0 && r.lowStockThreshold != null && r.stock <= r.lowStockThreshold!).length;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  _Card(Icons.inventory_2, context.l10n.inventoryHubTotalLabel, '${items.length}', PosTheme.accentBlue),
                  const SizedBox(width: 8),
                  _Card(Icons.warning_amber_rounded, context.l10n.inventoryHubLowStockLabel, '$low', PosTheme.warningAmber),
                  const SizedBox(width: 8),
                  _Card(Icons.block, context.l10n.inventoryHubOutOfStockLabel, '$out', PosTheme.errorRed),
                ],
              ),
            ),
            const Divider(height: 1, color: PosTheme.dividerColor),
            Expanded(
              child: items.isEmpty
                  ? Center(child: Text(context.l10n.inventoryNoProductsFound))
                  : RefreshIndicator(
                      onRefresh: () async => ref.invalidate(stockRowsProvider),
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: items.length,
                        itemBuilder: (final ctx, final i) => _Row(item: items[i], showStore: all),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.icon, this.label, this.value, this.color);

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(final BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(height: 8),
              Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
              Text(label, style: TextStyle(fontSize: 11, color: color.withValues(alpha: 0.7))),
            ],
          ),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.showStore});

  final InventoryValuationItem item;
  final bool showStore;

  @override
  Widget build(final BuildContext context) {
    final out = item.stock <= 0;
    final low = !out && item.lowStockThreshold != null && item.stock <= item.lowStockThreshold!;
    final color = out ? PosTheme.errorRed : (low ? PosTheme.warningAmber : PosTheme.primaryGreen);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: PosTheme.dividerColor))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.productName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                if (item.sku.isNotEmpty)
                  Text('${context.l10n.formSku}: ${item.sku}', style: TextStyle(fontSize: 11, color: PosTheme.textHint)),
                if (showStore && (item.storeName ?? '').isNotEmpty)
                  Text(item.storeName!, key: ValueKey('stock-row-store-${item.productId}-${item.storeId}'),
                      style: const TextStyle(fontSize: 11, color: Colors.black54)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
            child: Text(item.stock % 1 == 0 ? '${item.stock.toInt()}' : '${item.stock}',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: color)),
          ),
        ],
      ),
    );
  }
}
