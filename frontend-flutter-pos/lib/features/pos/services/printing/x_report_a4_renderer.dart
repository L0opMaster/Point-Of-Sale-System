import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../../../../core/models/x_report_model.dart';
import '../../../../core/services/printing/a4_report_pdf.dart';
import 'x_report_print_document.dart';

/// The A4 X Report: a PDF built on the shared [A4ReportPdf] (business header, Khmer-safe text, A4 page, margins,
/// automatic extra pages, page-number footer) - one table per section.
///
/// Like the thermal renderer it prints the [XReport] it is given and nothing else: no request, no arithmetic.
class XReportA4Renderer {
  const XReportA4Renderer();

  Future<Uint8List> build(
    XReport report,
    XReportPrintLabels labels, {
    required String currency,
    String? businessName,
  }) =>
      buildFromDocument(
        XReportPrintDocument.fromReport(report, labels, currency: currency, businessName: businessName),
        labels,
      );

  /// The tables the PDF is made of - one per section - exactly as handed to [A4ReportPdf].
  static List<A4ReportSection> sections(XReportPrintDocument doc, XReportPrintLabels labels) => [
        for (final s in doc.sections)
          A4ReportSection(
            title: s.title,
            note: s.note,
            columns: [labels.item, labels.amount],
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

  Future<Uint8List> buildFromDocument(XReportPrintDocument doc, XReportPrintLabels labels) {
    // The shift line carries no value, so it joins the subtitle; the rest are label/value details.
    final shiftLine = doc.header.isNotEmpty && doc.header.first.value.isEmpty ? doc.header.first.label : null;
    return A4ReportPdf.build(
      title: doc.title,
      subtitle: [doc.readOnly, if (shiftLine != null) shiftLine].join('  -  '),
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
      // The X Report is ~40 short rows: 12pt body (the shared A4 size is 16pt) keeps a normal report to about two pages.
      fontScaleOffset: -4,
      // the default currency is the riel: its sign must be drawn by Flutter's text engine, not the PDF font
      rasterizeRiel: true,
    );
  }
}
