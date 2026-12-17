import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/printing/a4_report_pdf.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/widgets/print_font_scale_control.dart';
import '../../pos/models/product_models.dart';
import '../../pos/providers/product_provider.dart';
import '../../pos/services/demo_product_service.dart';
import '../../pos/services/settings_service.dart';
import '../widgets/stock_levels_by_store.dart';
import '../widgets/store_filter_bar.dart';

class InventoryHubScreen extends ConsumerStatefulWidget {
  const InventoryHubScreen({super.key});

  @override
  ConsumerState<InventoryHubScreen> createState() =>
      _InventoryHubScreenState();
}

class _InventoryHubScreenState extends ConsumerState<InventoryHubScreen> {
  bool _generatingPdf = false;

  @override
  void initState() {
    super.initState();
    // The summary cards count whatever `productsProvider` holds, so it must
    // hold the whole catalog. It used to get that for free from the sale
    // screen's grid; the grid now keeps only the pages it has scrolled
    // through, so load it here — as the sibling inventory screens already do.
    Future.microtask(() => ref.read(productsProvider.notifier).loadProducts());
  }

  /// The on-screen list watches `productsProvider`, which may hold only a
  /// partial/filtered/paged set depending on what other screen (typically
  /// the POS grid) last touched it — see ProductService.getProducts: it
  /// only returns the full catalog in one call when both `query` and
  /// `categoryId` are null. So printing fetches its own full, unfiltered
  /// catalog directly rather than trusting whatever's currently in the
  /// shared provider.
  Future<Uint8List?> _buildPdfBytes() async {
    final l10n = context.l10n;
    final lang = ref.read(appLanguageProvider);
    final company = await ref.read(settingsServiceProvider).getCompanyProfile();
    final products = await ref.read(productServiceProvider).getProducts();

    String statusLabel(Product p) {
      if (p.isOutOfStockNow) return l10n.inventoryHubOutOfStockLabel;
      if (p.isLowOnStock) return l10n.inventoryHubLowStockLabel;
      return l10n.inventoryHubInStockLabel;
    }

    final rows = products
        .map((p) => [
              p.localizedName(lang),
              p.sku,
              p.categoryNameEn ?? '',
              '${p.stock}',
              statusLabel(p),
            ])
        .toList();

    return A4ReportPdf.build(
      title: l10n.inventoryHubTitle,
      businessName: '${company['businessName'] ?? ''}',
      businessAddress: '${company['address'] ?? ''}',
      businessPhone: '${company['phone'] ?? ''}',
      columns: [
        l10n.inventoryValuationColProduct,
        l10n.formSku,
        l10n.formCategory,
        l10n.inventoryValuationColStock,
        l10n.commonStatus,
      ],
      rows: rows,
      columnAlignments: const {3: pw.Alignment.centerRight},
      summary: [
        MapEntry(l10n.inventoryValuationProductsLabel, '${products.length}'),
      ],
      generatedAt: DateTime.now(),
      generatedLabel: l10n.reportPdfGeneratedLabel,
      pageLabel: l10n.reportPdfPageLabel,
      fontScaleOffset: ref.read(printFontScaleOffsetProvider),
    );
  }

  Future<void> _printReport() async {
    if (_generatingPdf) return;
    setState(() => _generatingPdf = true);
    try {
      final bytes = await _buildPdfBytes();
      if (bytes == null) return;
      await Printing.layoutPdf(onLayout: (_) => bytes, name: 'stock_lookup');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${context.l10n.printerPrintFailed}: $e')));
      }
    } finally {
      if (mounted) setState(() => _generatingPdf = false);
    }
  }

  Future<void> _savePdf() async {
    if (_generatingPdf) return;
    setState(() => _generatingPdf = true);
    try {
      final bytes = await _buildPdfBytes();
      if (bytes == null) return;
      await Printing.sharePdf(bytes: bytes, filename: 'stock_lookup.pdf');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${context.l10n.printerPrintFailed}: $e')));
      }
    } finally {
      if (mounted) setState(() => _generatingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsProvider).products;
    final language = ref.watch(appLanguageProvider);
    final totalProducts = products.length;
    final lowStockCount =
        products.where((p) => p.isLowOnStock).length;
    final outOfStockCount = products.where((p) => p.isOutOfStockNow).length;
    // Top management reads stock by store (every store, or the one picked in the filter bar); everyone else keeps the catalog view.
    final byStore = ref.watch(canSwitchStoreProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.inventoryHubTitle),
        actions: [
          // The print / PDF report is the catalog of the caller's own store, which would not match the store rows on screen.
          if (!byStore) const PrintFontScaleControl(),
          if (byStore)
            const SizedBox.shrink()
          else if (_generatingPdf)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else ...[
            IconButton(
              icon: const Icon(Icons.print_outlined),
              tooltip: context.l10n.commonPrint,
              onPressed: _printReport,
            ),
            IconButton(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              tooltip: context.l10n.commonSavePdf,
              onPressed: _savePdf,
            ),
          ],
        ],
      ),
      body: byStore
          ? const Column(
              children: [
                StoreFilterBar(),
                Expanded(child: StockLevelsByStore()),
              ],
            )
          : Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _SummaryCard(
                    icon: Icons.inventory_2,
                    label: context.l10n.inventoryHubTotalLabel,
                    value: '$totalProducts',
                    color: PosTheme.accentBlue),
                const SizedBox(width: 8),
                _SummaryCard(
                    icon: Icons.warning_amber_rounded,
                    label: context.l10n.inventoryHubLowStockLabel,
                    value: '$lowStockCount',
                    color: PosTheme.warningAmber),
                const SizedBox(width: 8),
                _SummaryCard(
                    icon: Icons.block,
                    label: context.l10n.inventoryHubOutOfStockLabel,
                    value: '$outOfStockCount',
                    color: PosTheme.errorRed),
              ],
            ),
          ),
          const Divider(height: 1, color: PosTheme.dividerColor),
          Expanded(
            child: products.isEmpty
                ? Center(child: Text(context.l10n.inventoryNoProductsFound))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: products.length,
                    itemBuilder: (ctx, i) =>
                        _StockRow(product: products[i], language: language),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard(
      {required this.icon,
      required this.label,
      required this.value,
      required this.color});
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: color.withOpacity(0.08),
            borderRadius: BorderRadius.circular(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 8),
            Text(value,
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w800, color: color)),
            Text(label,
                style: TextStyle(fontSize: 11, color: color.withOpacity(0.7))),
          ],
        ),
      ),
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow({required this.product, required this.language});
  final Product product;
  final AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final isLow = product.isLowOnStock;
    final isOut = product.isOutOfStockNow;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: PosTheme.dividerColor))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.localizedName(language),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 14)),
                if (product.sku.isNotEmpty)
                  Text('${context.l10n.formSku}: ${product.sku}',
                      style: TextStyle(fontSize: 11, color: PosTheme.textHint)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isOut
                  ? PosTheme.errorRed.withOpacity(0.1)
                  : isLow
                      ? PosTheme.warningAmber.withOpacity(0.15)
                      : PosTheme.primaryGreenLight,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('${product.stock}',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: isOut
                        ? PosTheme.errorRed
                        : isLow
                            ? PosTheme.warningAmber
                            : PosTheme.primaryGreen)),
          ),
        ],
      ),
    );
  }
}
