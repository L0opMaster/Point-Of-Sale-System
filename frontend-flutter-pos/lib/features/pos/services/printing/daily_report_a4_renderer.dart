import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../../../../core/models/daily_report_model.dart';
import '../../../../core/services/printing/a4_report_pdf.dart';
import 'daily_report_print_document.dart';
import 'x_report_print_document.dart';

/// The A4 Daily Report: a PDF built on the shared [A4ReportPdf] (business header, Khmer-safe text, A4 page, margins,
/// automatic extra pages, page-number footer) - one table per section, like the X and Z Reports. It prints the
/// [DailyReport] it is given and nothing else: no request, no arithmetic.
class DailyReportA4Renderer {
  const DailyReportA4Renderer();

  Future<Uint8List> build(
    DailyReport report,
    DailyReportPrintLabels labels, {
    required String currency,
    String? businessName,
    DateTime? printedAt,
    bool explicitScope = false,
  }) =>
      buildFromDocument(
        DailyReportPrintDocument.fromReport(report, labels,
            currency: currency, businessName: businessName, printedAt: printedAt, explicitScope: explicitScope),
        labels,
      );

  /// The tables the PDF is made of - one per section. A row with no amount is a note and rides under the table as text
  /// in the Item column (blank amount), so it is kept on paper.
  static List<A4ReportSection> sections(XReportPrintDocument doc, DailyReportPrintLabels labels) => [
        for (final s in doc.sections)
          A4ReportSection(
            title: s.title,
            note: s.note,
            columns: [labels.itemColumn, labels.amountColumn],
            rows: [
              for (final r in s.rows) [r.label, r.value],
            ],
            boldRows: {
              for (var i = 0; i < s.rows.length; i++)
                if (s.rows[i].bold) i,
            },
            columnAlignments: const {1: pw.Alignment.centerRight},
            columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(1.5)},
          ),
      ];

  Future<Uint8List> buildFromDocument(XReportPrintDocument doc, DailyReportPrintLabels labels) {
    final shiftLine = doc.header.where((r) => r.value.isEmpty && !r.note).map((r) => r.label).toList();
    return A4ReportPdf.build(
      title: doc.title,
      subtitle: [doc.readOnly, ...shiftLine].join('  -  '),
      businessName: doc.businessName,
      details: [
        for (final r in doc.header)
          if (r.value.isNotEmpty) MapEntry(r.label, r.value),
      ],
      columns: const [],
      rows: const [],
      sections: sections(doc, labels),
      generatedAt: doc.generatedAt,
      generatedLabel: doc.generatedLabel,
      pageLabel: doc.pageLabel,
      closingNote: doc.footer,
      fontScaleOffset: -4,
      // the default currency is the riel: its sign must be drawn by Flutter's text engine, not the PDF font
      rasterizeRiel: true,
    );
  }
}
