import 'package:flutter/material.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/report_models.dart';
import '../services/cost_report_pdfs.dart';
import '../services/report_excel_export_service.dart';
import '../widgets/cost_report_screen.dart';
import '../widgets/cost_report_widgets.dart';

/// Where an order came from, as a label.
String channelLabel(AppLocalizations l10n, String channel) =>
    switch (channel.toUpperCase()) {
      'POS' => l10n.incomeChannelPOS,
      'QR' => l10n.incomeChannelQR,
      'WAITER' => l10n.incomeChannelWaiter,
      'OTHER' => l10n.incomeChannelOther,
      '' => '',
      final other => other,
    };

/// Income: sales revenue and other income, kept apart. Revenue is counted when
/// the sale is made; the cash actually received and what customers still owe
/// are shown next to it, because for credit sales they are not the same thing.
class IncomeReportScreen extends StatelessWidget {
  const IncomeReportScreen({super.key});

  static const _maxRows = 300;

  @override
  Widget build(BuildContext context) {
    return CostReportScreen<IncomeReport>(
      title: context.l10n.reportsIncomeTitle,
      pdfName: 'income',
      showCostBasis: false,
      loader: (reports, from, to, basis, includeDaily) => reports.income(from: from, to: to),
      contentBuilder: _content,
      pdfBuilder: (l10n, currency, data, period, basisLabel, company, scale) =>
          buildIncomePdf(
            l10n: l10n,
            currency: currency,
            report: data,
            periodLabel: period,
            company: company,
            generatedAt: DateTime.now(),
            fontScaleOffset: scale,
          ),
      excelBuilder: (l10n, language, currency, data, period, basisLabel) =>
          MobileReportExcelBuilder.incomeReport(
            l10n: l10n,
            currency: currency,
            periodLabel: period,
            report: data,
          ),
    );
  }

  static Widget _content(BuildContext context, IncomeReport r, String cur) {
    final l10n = context.l10n;
    String money(double v) => formatAmount(v, cur);
    final rows = r.rows.take(_maxRows).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        if (r.storeName != null && r.storeName!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              l10n.reportStoreLine(r.storeName!),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
        if (r.companyWide != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '${l10n.reportCompanyWideTitle}: ${l10n.profitOtherIncome} ${money(r.companyWide!.otherIncome)}',
              key: const ValueKey('income-company-wide'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final w = (box.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                CostStatCard(
                  width: w,
                  icon: Icons.point_of_sale,
                  color: PosTheme.accentBlue,
                  label: l10n.profitSalesRevenue,
                  value: money(r.salesRevenue),
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.savings_outlined,
                  color: PosTheme.successGreen,
                  label: l10n.profitOtherIncome,
                  value: money(r.otherIncome),
                ),
                CostStatCard(
                  width: w,
                  icon: Icons.account_balance_wallet_outlined,
                  color: PosTheme.accentBlue,
                  label: l10n.profitTotalIncome,
                  value: money(r.totalIncome),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        CostPanel(
          children: [
            CostLine(l10n.incomeCashReceived, money(r.cashReceivedOnSales)),
            CostLine(
              l10n.incomeOwed,
              money(r.receivableOutstanding),
              color: r.receivableOutstanding > 0 ? PosTheme.warningAmber : null,
            ),
            CostLine(l10n.profitTaxMemo, money(r.taxCollected)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            l10n.incomeNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        CostSectionTitle(l10n.incomeCollectionsTitle),
        CostPanel(
          key: const ValueKey('income-collections'),
          children: [
            CostLine(l10n.incomeImmediatePayments, money(r.immediatePayments)),
            CostLine(l10n.incomeCreditRepayments, money(r.creditRepayments)),
            CostLine(l10n.incomeRefundsPaid, money(r.refundsPaid)),
            CostLine(
              l10n.incomeNetCash,
              money(r.netCashFromCustomers),
              bold: true,
            ),
            if (r.collectionByMethod.isNotEmpty ||
                r.cashPayments > 0 ||
                r.nonCashPayments > 0) ...[
              const Divider(),
              CostLine(l10n.cartCash, money(r.netPhysicalCash)),
              CostLine(l10n.financeNonCash, money(r.netNonCash)),
              for (final m in r.collectionByMethod)
                CostLine(
                  '  · ${Localizations.localeOf(context).languageCode == 'km' && m.nameKm.isNotEmpty ? m.nameKm : (m.nameEn.isNotEmpty ? m.nameEn : m.key)}',
                  money(m.amount),
                ),
            ],
            CostLine(l10n.incomeCreditSales, money(r.creditSalesRevenue)),
            CostLine(
              l10n.incomeReceivableNow,
              money(r.receivableOutstandingNow),
              color: r.receivableOutstandingNow > 0
                  ? PosTheme.warningAmber
                  : null,
            ),
          ],
        ),
        if (r.byChannel.isNotEmpty) ...[
          CostSectionTitle(l10n.incomeByChannel),
          CostPanel(
            children: [
              for (final c in r.byChannel)
                CostLine(channelLabel(l10n, c.key), money(c.amount)),
            ],
          ),
        ],
        CostSectionTitle(l10n.incomeEntries),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text(l10n.profitNoData)),
          )
        else
          CostPanel(
            children: [
              for (final row in rows) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${row.documentNumber}  ·  ${row.date}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  [
                    row.isSale
                        ? channelLabel(l10n, row.channel)
                        : l10n.incomeChannelOther,
                    if (row.counterparty.isNotEmpty) row.counterparty,
                    if (row.category.isNotEmpty) row.category,
                    if (row.paymentMethod.isNotEmpty)
                      row.paymentMethod.replaceAll('_', ' '),
                    row.status,
                  ].where((e) => e.isNotEmpty).join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                CostLine(
                  row.isSale ? l10n.profitSalesRevenue : l10n.profitOtherIncome,
                  money(row.amount),
                  bold: true,
                ),
                if (row.isSale && row.outstanding > 0)
                  CostLine(
                    l10n.incomeOwed,
                    money(row.outstanding),
                    color: PosTheme.warningAmber,
                  ),
              ],
            ],
          ),
      ],
    );
  }
}
