import 'package:flutter/material.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/report_models.dart';
import '../services/cost_report_pdfs.dart';
import '../services/report_excel_export_service.dart';
import '../widgets/cost_report_screen.dart';
import '../widgets/cost_report_widgets.dart';

/// Purchase Cost: what purchasing cost over a period — per supplier (ordered,
/// received, billed, paid, outstanding and the part counted as cost), the
/// day-to-day purchases made with no supplier, per day, and the total.
class PurchaseCostScreen extends StatelessWidget {
  const PurchaseCostScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CostReportScreen<PurchaseCostReport>(
      title: l10n.reportsPurchaseCostTitle,
      pdfName: 'purchase_cost',
      loader: (reports, from, to, basis, includeDaily) =>
          reports.purchaseCost(from: from, to: to, costBasis: basis),
      contentBuilder: _content,
      pdfBuilder: (l10n, currency, data, period, basisLabel, company, scale) =>
          buildPurchaseCostPdf(
            l10n: l10n,
            currency: currency,
            report: data,
            periodLabel: period,
            basisLabel: basisLabel,
            company: company,
            generatedAt: DateTime.now(),
            fontScaleOffset: scale,
          ),
      excelBuilder: (l10n, language, currency, data, period, basisLabel) =>
          MobileReportExcelBuilder.purchaseCost(
            l10n: l10n,
            currency: currency,
            periodLabel: period,
            basisLabel: basisLabel,
            report: data,
          ),
    );
  }

  static Widget _content(
    BuildContext context,
    PurchaseCostReport r,
    String cur,
  ) {
    final l10n = context.l10n;
    String money(double v) => formatAmount(v, cur);
    final days = r.daily.reversed.toList(); // newest first

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) {
            final w = (box.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                CostStatCard(
                  width: w,
                  icon: Icons.account_balance_wallet_outlined,
                  color: PosTheme.primaryGreenDark,
                  label: l10n.purchaseCostTotal,
                  value: money(r.totalCost),
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.local_shipping_outlined,
                  color: PosTheme.accentBlue,
                  label: l10n.profitSupplierCost,
                  value: money(r.supplierCost),
                  sub: '${r.suppliers.length} ${l10n.purchaseCostSupplier}',
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.shopping_basket_outlined,
                  color: PosTheme.warningAmber,
                  label: l10n.profitDailyPurchases,
                  value: money(r.dailyPurchases),
                  sub: '${r.dailyCount}',
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.pending_actions_outlined,
                  color: PosTheme.errorRed,
                  label: l10n.purchaseCostOutstanding,
                  value: money(r.outstanding),
                  sub: '${l10n.purchaseCostPaid} ${money(r.paid)}',
                ),
              ],
            );
          },
        ),
        CostSectionTitle(l10n.purchaseCostBySupplier),
        if (r.suppliers.isEmpty && r.dailyCount == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text(l10n.profitNoData)),
          )
        else
          CostPanel(
            children: [
              for (final s in r.suppliers) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    s.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                CostLine(
                  '${l10n.inventorySummaryOrders} ${s.purchaseOrders}',
                  money(s.ordered),
                ),
                CostLine(
                  '${l10n.inventorySummaryReceipts} ${s.goodsReceipts}',
                  money(s.received),
                ),
                CostLine(
                  '${l10n.purchaseCostBilled} ${s.bills}',
                  money(s.billed),
                ),
                CostLine(l10n.purchaseCostPaid, money(s.paid)),
                CostLine(l10n.purchaseCostOutstanding, money(s.outstanding)),
                CostLine(l10n.purchaseCostCounted, money(s.cost), bold: true),
              ],
              if (r.dailyCount > 0) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${l10n.profitDailyPurchases} (${r.dailyCount})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                CostLine(
                  l10n.purchaseCostCounted,
                  money(r.dailyPurchases),
                  bold: true,
                ),
              ],
            ],
          ),
        if (days.isNotEmpty) ...[
          CostSectionTitle(l10n.purchaseCostByDay),
          CostPanel(
            children: [
              for (final d in days) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    d.date,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                CostLine(l10n.profitSupplierCost, money(d.supplierCost)),
                if (d.dailyCount > 0)
                  CostLine(
                    '${l10n.profitDailyPurchases} ${d.dailyCount}',
                    money(d.dailyPurchases),
                  ),
                CostLine(
                  l10n.purchaseCostTotal,
                  money(d.totalCost),
                  bold: true,
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
