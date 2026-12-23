import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/models/daily_report_model.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../pos/services/printing/daily_report_a4_renderer.dart';
import '../../pos/services/printing/daily_report_print_document.dart';
import 'daily_report_csv.dart';
import 'report_excel_export_service.dart';
import 'report_file_saver.dart';

/// Saves or shares a PDF. The default is the app's existing mechanism for report PDFs (`Printing.sharePdf`, as the cost
/// reports use); tests replace it.
typedef PdfShare = Future<bool> Function(Uint8List bytes, String filename);

Future<bool> _defaultSharePdf(Uint8List bytes, String filename) => Printing.sharePdf(bytes: bytes, filename: filename);

/// Exports the Daily Report the screen is showing as a CSV file or a PDF. Both take the loaded [DailyReport] only: no
/// request, no arithmetic. The PDF is the same document the A4 print uses ([DailyReportA4Renderer]) with the scope
/// spelled out ("All Registers" ...), delivered by save / share instead of the print dialog.
class DailyReportExportService {
  DailyReportExportService({ReportFileSaver? saver, PdfShare? sharePdf})
      : _saver = saver ?? DownloadsFileSaver(),
        _sharePdf = sharePdf ?? _defaultSharePdf;

  final ReportFileSaver _saver;
  final PdfShare _sharePdf;

  /// Writes the CSV and returns the path it was saved to.
  Future<String> exportCsv(
    DailyReport report,
    DailyReportPrintLabels labels, {
    required String currency,
    DateTime? generatedAt,
  }) {
    final csv = DailyReportCsv.build(report, labels, currency: currency, printedAt: generatedAt);
    return _saver.save(DailyReportCsv.fileName(report, 'csv'), DailyReportCsv.encode(csv));
  }

  /// Writes the Excel (.xlsx) workbook and returns the path it was saved to.
  Future<String> exportExcel(
    DailyReport report,
    AppLocalizations l10n, {
    required String currency,
  }) {
    final wb = PosReportExcelBuilder.dailyReport(
      report: report,
      currency: currency,
      l10n: l10n,
    );
    return _saver.save(
      PosReportExcelBuilder.dailyReportFileName(report),
      wb.encode(),
    );
  }

  /// Builds the PDF and hands it to save / share. Returns false if the user did not complete it.
  Future<bool> exportPdf(
    DailyReport report,
    DailyReportPrintLabels labels, {
    required String currency,
    String? businessName,
    DateTime? generatedAt,
  }) async {
    final bytes = await const DailyReportA4Renderer().build(report, labels,
        currency: currency, businessName: businessName, printedAt: generatedAt, explicitScope: true);
    return _sharePdf(bytes, DailyReportCsv.fileName(report, 'pdf'));
  }
}

final dailyReportExportServiceProvider = Provider<DailyReportExportService>(
  (ref) => DailyReportExportService(saver: ref.read(reportFileSaverProvider)),
);
