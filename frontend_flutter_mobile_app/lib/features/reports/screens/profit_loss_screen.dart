import 'package:flutter/material.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/report_models.dart';
import '../services/cost_report_pdfs.dart';
import '../services/report_excel_export_service.dart';
import '../widgets/cost_report_screen.dart';
import '../widgets/cost_report_widgets.dart';

/// Profit & Loss: sales revenue and other income, cost of goods sold, gross
/// profit, operating expenses and net profit, with margins.
///
/// Purchases are deliberately absent: buying stock is not a cost until it is
/// sold (see the Purchase cost report for what purchasing spent).
class ProfitLossScreen extends StatelessWidget {
  const ProfitLossScreen({super.key});

  static String _pct(double v) => '${v.toStringAsFixed(2)}%';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CostReportScreen<ProfitLossReport>(
      title: l10n.reportsProfitLossTitle,
      pdfName: 'profit_loss',
      showCostBasis: false,
      showDailyPurchasesToggle: true,
      showProfitModeToggle: true,
      modeLoader: (reports, from, to, basis, includeDaily, profitMode) =>
          reports.profitLoss(
            from: from,
            to: to,
            includeDailyPurchases: includeDaily,
            profitMode: profitMode,
          ),
      contentBuilder: _content,
      pdfBuilder: (l10n, currency, data, period, basisLabel, company, scale) =>
          buildProfitLossPdf(
            l10n: l10n,
            currency: currency,
            report: data,
            periodLabel: period,
            company: company,
            generatedAt: DateTime.now(),
            fontScaleOffset: scale,
          ),
      excelBuilder: (l10n, language, currency, data, period, basisLabel) =>
          MobileReportExcelBuilder.profitLoss(
            l10n: l10n,
            language: language,
            currency: currency,
            periodLabel: period,
            report: data,
          ),
    );
  }

  static Widget _content(BuildContext context, ProfitLossReport r, String cur) {
    final l10n = context.l10n;
    String money(double v) => formatAmount(v, cur);
    final days = r.daily
        .where((d) => d.hasActivity)
        .toList()
        .reversed
        .toList(); // newest first

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        if (r.storeName != null && r.storeName!.isNotEmpty)
          Text(
            l10n.reportStoreLine(r.storeName!),
            key: const ValueKey('profit-store-name'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
        Text(
          r.dailyPurchasesIncluded
              ? l10n.profitDailyPurchasesIncluded
              : l10n.profitDailyPurchasesExcluded,
          key: const ValueKey('daily-purchases-status'),
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (r.isPurchasesMode) ...[
          const SizedBox(height: 6),
          CostNotice(
            key: const ValueKey('profit-mode-purchases-hint'),
            text: l10n.profitModePurchasesHint,
          ),
        ],
        const SizedBox(height: 8),
        if (!r.costComplete)
          CostNotice(
            key: const ValueKey('cost-incomplete'),
            text: l10n.profitCostIncomplete(
              r.uncostedLines,
              money(r.uncostedRevenue),
            ),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final w = (box.maxWidth - 12) / 2; // two cards per row
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                CostStatCard(
                  width: w,
                  icon: Icons.trending_up,
                  color: PosTheme.accentBlue,
                  label: l10n.profitSalesRevenue,
                  value: money(r.salesRevenue),
                  sub:
                      '${l10n.profitOtherIncome} ${money(r.otherIncome)} · ${l10n.profitTotalIncome} ${money(r.totalIncome)}',
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.inventory_2_outlined,
                  color: PosTheme.warningAmber,
                  label: l10n.profitCogs,
                  value: money(r.cogs),
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.stacked_line_chart,
                  color: profitColor(r.grossProfit),
                  label: l10n.profitGrossProfit,
                  value: money(r.grossProfit),
                  sub:
                      '${l10n.profitGrossMargin} ${_pct(r.grossMarginPercent)}',
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.receipt_long_outlined,
                  color: PosTheme.textSecondary,
                  label: l10n.profitExpenses,
                  value: money(r.operatingExpenses),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        // The bottom line, on its own.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: profitColor(r.netProfit).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
            border: Border.all(color: profitColor(r.netProfit)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: profitColor(r.netProfit),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.profitNetProfit,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${l10n.profitNetMargin} ${_pct(r.netMarginPercent)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    money(r.netProfit),
                    key: const ValueKey('net-profit'),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: profitColor(r.netProfit),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        CostSectionTitle(l10n.profitExpenses),
        CostPanel(
          children: [
            CostLine(l10n.profitExpensesRecorded, money(r.expenses)),
            CostLine(l10n.profitPayroll, money(r.payroll)),
            CostLine(l10n.profitEmployeeExpenses, money(r.employeeExpenses)),
            CostLine(
              l10n.profitDailyPurchases,
              r.dailyPurchasesIncluded
                  ? money(r.dailyPurchases)
                  : '—', // switched off: not part of these expenses
            ),
            if (r.isPurchasesMode || r.supplierPurchases != 0)
              CostLine(
                l10n.profitSupplierPurchases,
                money(r.supplierPurchases),
              ),
            CostLine(
              l10n.profitExpenses,
              money(r.operatingExpenses),
              bold: true,
            ),
          ],
        ),
        if (r.expenseByCategory.isNotEmpty) ...[
          CostSectionTitle(l10n.profitExpensesByCategory),
          CostPanel(
            children: [
              for (final c in r.expenseByCategory)
                CostLine(
                  Localizations.localeOf(context).languageCode == 'km' &&
                          c.nameKm.isNotEmpty
                      ? c.nameKm
                      : c.nameEn,
                  money(c.amount),
                ),
            ],
          ),
        ],
        if (r.inventoryContext != null) ...[
          CostSectionTitle(l10n.profitInventoryContextTitle),
          CostPanel(
            key: const ValueKey('profit-inventory-context'),
            children: [
              CostLine(
                l10n.profitInventoryOrdered,
                money(r.inventoryContext!.orderedValue),
              ),
              CostLine(
                l10n.profitInventoryReceived,
                money(r.inventoryContext!.receivedValue),
              ),
              CostLine(
                l10n.profitInventoryBilled,
                money(r.inventoryContext!.billedValue),
              ),
              CostLine(
                l10n.profitInventoryPaid,
                money(r.inventoryContext!.paidValue),
              ),
              CostLine(
                l10n.profitInventoryOutstanding,
                money(r.inventoryContext!.outstandingValue),
              ),
              CostLine(
                l10n.profitInventoryStockValuation,
                money(r.inventoryContext!.stockValuation),
                bold: true,
              ),
            ],
          ),
        ],
        CostSectionTitle(l10n.profitSalesRevenue),
        CostPanel(
          children: [
            CostLine(l10n.profitRefunds, money(r.refundedRevenue)),
            CostLine(l10n.profitTaxMemo, money(r.taxCollected)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            l10n.profitCostNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (r.byStore.isNotEmpty) ...[
          CostSectionTitle(l10n.reportByStoreTitle),
          CostPanel(
            key: const ValueKey('profit-by-store'),
            children: [
              for (final s in r.byStore) ...[
                Padding(
                  key: ValueKey('profit-store-${s.storeId}'),
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(s.storeName, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                CostLine(l10n.profitSalesRevenue, money(s.salesRevenue)),
                CostLine(l10n.profitExpenses, money(s.operatingExpenses)),
                CostLine(l10n.profitNetProfit, money(s.netProfit), color: profitColor(s.netProfit), bold: true),
              ],
            ],
          ),
        ],
        if (r.companyWide != null) ...[
          CostSectionTitle(l10n.reportCompanyWideTitle),
          CostPanel(
            key: const ValueKey('profit-company-wide'),
            children: [
              if (r.companyWide!.otherIncome != 0) CostLine(l10n.profitOtherIncome, money(r.companyWide!.otherIncome)),
              CostLine(l10n.profitExpenses, money(r.companyWide!.operatingExpenses)),
            ],
          ),
        ],
        CostSectionTitle(l10n.profitByDay),
        if (days.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text(l10n.profitNoData)),
          )
        else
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
                CostLine(l10n.profitSalesRevenue, money(d.salesRevenue)),
                if (d.otherIncome != 0)
                  CostLine(l10n.profitOtherIncome, money(d.otherIncome)),
                CostLine(l10n.profitCogs, money(d.cogs)),
                if (d.supplierPurchases != 0)
                  CostLine(
                    l10n.profitSupplierPurchases,
                    money(d.supplierPurchases),
                  ),
                if (d.operatingExpenses != 0)
                  CostLine(l10n.profitExpenses, money(d.operatingExpenses)),
                CostLine(
                  l10n.profitNetProfit,
                  money(d.netProfit),
                  color: profitColor(d.netProfit),
                  bold: true,
                ),
              ],
            ],
          ),
      ],
    );
  }
}
