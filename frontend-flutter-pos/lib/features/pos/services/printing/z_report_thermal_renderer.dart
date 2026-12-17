import 'package:flutter/widgets.dart';

import '../../../../core/models/z_report_model.dart';
import 'printer_profile.dart';
import 'x_report_print_document.dart';
import 'x_report_thermal_renderer.dart';
import 'z_report_print_document.dart';

/// The 80mm thermal Z Report: ESC/POS bytes for one finalized [ZReport].
///
/// It does not add a second printer architecture. The [ZReport] becomes rows and sections ([ZReportPrintDocument]) and
/// those go through the very renderer the X Report uses ([XReportThermalRenderer]): plain ASCII is native ESC/POS text,
/// anything the code page cannot encode (Khmer, the riel sign) goes through the existing widget -> bitmap -> `GS v 0`
/// raster pipeline, black on white, wrapped to the paper width. The bytes then go to the printer through
/// `ThermalPrinterService.printRaw`, the same serialized queue and transports as every other job.
///
/// It prints exactly what the [ZReport] says - it never fetches, adds or recomputes a number.
class ZReportThermalRenderer {
  ZReportThermalRenderer({XReportThermalRenderer? renderer}) : _renderer = renderer ?? XReportThermalRenderer();

  final XReportThermalRenderer _renderer;

  Future<List<int>> build(
    BuildContext context,
    ZReport report,
    ZReportPrintLabels labels,
    PrinterPaperSize paperSize, {
    required String currency,
    String? businessName,
  }) =>
      _renderer.buildFromDocument(
        context,
        ZReportPrintDocument.fromReport(report, labels, currency: currency, businessName: businessName),
        paperSize,
      );

  /// The native-text lines of [doc] at [chars] columns (see [XReportThermalRenderer.textLines]).
  static List<ThermalLine> textLines(XReportPrintDocument doc, int chars) => XReportThermalRenderer.textLines(doc, chars);
}
