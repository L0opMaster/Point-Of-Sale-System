import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../../../../core/models/z_report_model.dart';
import '../../../../core/services/printing/a4_report_pdf.dart';
import 'x_report_print_document.dart';
import 'z_report_print_document.dart';

/// The A4 Z Report: a PDF built on the shared [A4ReportPdf] (business header, Khmer-safe text, A4 page, margins,
/// automatic extra pages, page-number footer) - one table per section, like the X Report.
///
/// It prints the [ZReport] it is given and nothing else: no request, no arithmetic.
class ZReportA4Renderer {
  const ZReportA4Renderer();

  Future<Uint8List> build(
    ZReport report,
    ZReportPrintLabels labels, {
    required String currency,
    String? businessName,
    DateTime? printedAt,
  }) =>
      buildFromDocument(
        ZReportPrintDocument.fromReport(report, labels,
            currency: currency, businessName: businessName, printedAt: printedAt),
        labels,
      );

  /// The tables the PDF is made of - one per section - exactly as handed to [A4ReportPdf].
  static List<A4ReportSection> sections(XReportPrintDocument doc, ZReportPrintLabels labels) => [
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

  Future<Uint8List> buildFromDocument(XReportPrintDocument doc, ZReportPrintLabels labels) {
    // Rows without a value (the figures-basis meaning, a shift line) ride in the subtitle; the rest are details.
    final notes = [for (final r in doc.header) if (r.value.isEmpty && r.note) r.label];
    final shiftLine = doc.header.where((r) => r.value.isEmpty && !r.note).map((r) => r.label).toList();
    return A4ReportPdf.build(
      title: doc.title,
      subtitle: [doc.readOnly, ...shiftLine, ...notes].join('  -  '),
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
