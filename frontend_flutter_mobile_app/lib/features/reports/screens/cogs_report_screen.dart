import 'package:flutter/material.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/report_models.dart';
import '../services/cost_report_pdfs.dart';
import '../services/report_excel_export_service.dart';
import '../widgets/cost_report_screen.dart';
import '../widgets/cost_report_widgets.dart';
import 'income_report_screen.dart' show channelLabel;
import 'package:frontend_flutter_mobile_app/core/utils/quantity_format.dart';

/// Cost of goods sold: every sale line of the period with the cost it was
/// sold at. That cost was frozen when the sale was made, so a later change of
/// an item's cost never rewrites it. Lines sold before costs were recorded say
/// so instead of showing a made-up figure.
class CogsReportScreen extends StatelessWidget {
  const CogsReportScreen({super.key});

  static String _pct(double v) => '${v.toStringAsFixed(2)}%';

  /// A long range can have thousands of lines; the totals always cover all of them.
  static const _maxRows = 300;

  @override
  Widget build(BuildContext context) {
    return CostReportScreen<CogsReport>(
      title: context.l10n.reportsCogsTitle,
      pdfName: 'cogs',
      showCostBasis: false,
      loader: (reports, from, to, basis, includeDaily) => reports.cogs(from: from, to: to),
      contentBuilder: _content,
      pdfBuilder: (l10n, currency, data, period, basisLabel, company, scale) =>
          buildCogsPdf(
            l10n: l10n,
            currency: currency,
            report: data,
            periodLabel: period,
            company: company,
            khmer: Localizations.localeOf(context).languageCode == 'km',
            generatedAt: DateTime.now(),
            fontScaleOffset: scale,
          ),
      excelBuilder: (l10n, language, currency, data, period, basisLabel) =>
          MobileReportExcelBuilder.cogsReport(
            l10n: l10n,
            language: language,
            currency: currency,
            periodLabel: period,
            report: data,
          ),
    );
  }

  static Widget _content(BuildContext context, CogsReport r, String cur) {
    final l10n = context.l10n;
    String money(double v) => formatAmount(v, cur);
    final km = Localizations.localeOf(context).languageCode == 'km';
    final shown = r.rows.take(_maxRows).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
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
            final w = (box.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                CostStatCard(
                  width: w,
                  icon: Icons.trending_up,
                  color: PosTheme.accentBlue,
                  label: l10n.cogsRevenue,
                  value: money(r.revenue),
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
              ],
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            l10n.profitCostNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text(l10n.profitNoData)),
          )
        else
          CostPanel(
            children: [
              for (final row in shown) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    km && row.productNameKm.isNotEmpty
                        ? row.productNameKm
                        : row.productNameEn,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '${row.date} · ${row.saleNumber} · ${channelLabel(l10n, row.channel)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                CostLine(
                  '${_qty(row.quantitySold)} × ${l10n.cogsUnitCost}',
                  row.costKnown ? money(row.unitCost!) : l10n.cogsCostUnknown,
                  color: row.costKnown ? null : PosTheme.warningAmber,
                ),
                if (row.quantityReturned > 0)
                  CostLine(l10n.cogsReturned, _qty(row.quantityReturned)),
                CostLine(l10n.cogsRevenue, money(row.revenue)),
                CostLine(l10n.profitCogs, money(row.cogs)),
                if (row.grossProfit != null)
                  CostLine(
                    l10n.cogsProfit,
                    money(row.grossProfit!),
                    color: profitColor(row.grossProfit!),
                    bold: true,
                  ),
              ],
            ],
          ),
      ],
    );
  }

  static String _qty(double v) => formatQuantity(v);
}
