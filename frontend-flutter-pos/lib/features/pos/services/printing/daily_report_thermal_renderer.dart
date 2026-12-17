import 'package:flutter/widgets.dart';

import '../../../../core/models/daily_report_model.dart';
import 'daily_report_print_document.dart';
import 'printer_profile.dart';
import 'x_report_print_document.dart';
import 'x_report_thermal_renderer.dart';

/// The 80mm thermal Daily Report: ESC/POS bytes for one [DailyReport].
///
/// No second printer architecture: the report becomes rows and sections ([DailyReportPrintDocument]) and goes through
/// the renderer the X and Z Reports use ([XReportThermalRenderer]) - plain ASCII is native ESC/POS text, anything the
/// code page cannot encode (Khmer, the riel sign) goes through the existing widget -> bitmap -> `GS v 0` pipeline, black
/// on white, wrapped to the paper width. The bytes go out through `ThermalPrinterService.printRaw`, the same serialized
/// queue and transports as every other job. It prints exactly the [DailyReport] it is given.
class DailyReportThermalRenderer {
  DailyReportThermalRenderer({XReportThermalRenderer? renderer}) : _renderer = renderer ?? XReportThermalRenderer();

  final XReportThermalRenderer _renderer;

  Future<List<int>> build(
    BuildContext context,
    DailyReport report,
    DailyReportPrintLabels labels,
    PrinterPaperSize paperSize, {
    required String currency,
    String? businessName,
  }) =>
      _renderer.buildFromDocument(
        context,
        DailyReportPrintDocument.fromReport(report, labels, currency: currency, businessName: businessName),
        paperSize,
      );

  static List<ThermalLine> textLines(XReportPrintDocument doc, int chars) => XReportThermalRenderer.textLines(doc, chars);
}
