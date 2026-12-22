// Shared A4 report/document PDF builder for the Reports and Inventory
// modules. Every screen just supplies a title, optional subtitle (date
// range/filters), column headers, row data and optional summary lines —
// this handles the business header, Khmer+English font embedding (via
// [KhmerPdfFont], the same one the receipt PDFs use) and page layout, so
// every printed report looks consistent instead of each screen rolling
// its own pw.Document.
//
// Khmer text (title, table headers/rows, summary labels, footer labels) is
// routed through [KhmerTextRasterizer] instead of drawn as `pw.Text` —
// package:pdf's own font-fallback rendering doesn't shape Khmer correctly
// (see khmer_pdf_font.dart's doc comment). English/numeric text is
// unaffected — it stays plain vector `pw.Text`, exactly as before.
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../features/pos/services/printing/khmer_pdf_font.dart';
import '../../utils/print_perf.dart';
import 'brand_print_logo.dart';
import 'khmer_text_rasterizer.dart';
import 'print_typography.dart';

/// An extra titled table beneath the main one - for documents (like the X Report) made of several small tables
/// rather than one long list. Purely additive: existing reports never pass any.
class A4ReportSection {
  const A4ReportSection({
    required this.title,
    required this.columns,
    required this.rows,
    this.columnAlignments = const {},
    this.columnWidths = const {},
    this.boldRows = const {},
    this.note,
  });

  final String title;
  final List<String> columns;
  final List<List<String>> rows;
  final Map<int, pw.Alignment> columnAlignments;
  final Map<int, pw.TableColumnWidth> columnWidths;

  /// Indexes into [rows] drawn bold (a total line).
  final Set<int> boldRows;

  /// A short explanatory line under the title.
  final String? note;
}

class A4ReportPdf {
  A4ReportPdf._();

  /// Builds an A4 PDF: business header, report title/subtitle, an optional
  /// left-aligned block of label/value [details] lines (e.g. a purchase
  /// order's supplier/status/dates — the fields a business document needs
  /// that a plain report never has) above the table of [columns]/[rows],
  /// and an optional right-aligned block of label/value [summary] lines
  /// (e.g. grand totals) beneath it.
  ///
  /// This builder never hardcodes report wording itself — [title],
  /// [columns] and [summary] are supplied by the caller (typically via
  /// `context.l10n`, so English app language produces an English report and
  /// Khmer app language produces a Khmer one). [generatedLabel]/[pageLabel]
  /// are the one exception: they're intrinsic to every A4 report's footer
  /// regardless of content, so they're required params here rather than
  /// being repeated at every call site — callers still supply the localized
  /// text (e.g. `l10n.reportPdfGeneratedLabel`), this class just owns where
  /// in the footer they're placed.
  static Future<Uint8List> build({
    required String title,
    String? subtitle,
    String? businessName,
    String? businessAddress,
    String? businessPhone,
    required List<String> columns,
    required List<List<String>> rows,
    Map<int, pw.Alignment> columnAlignments = const {},
    List<MapEntry<String, String>> summary = const [],
    List<MapEntry<String, String>> details = const [],
    required DateTime generatedAt,
    required String generatedLabel,
    required String pageLabel,
    bool landscape = false,
    double fontScaleOffset = 0,
    List<A4ReportSection> sections = const [],
    String? closingNote,
    bool rasterizeRiel = false,
  }) async {
    // Every text goes through here so [rasterizeRiel] (X Report: draw the riel sign as an image) applies uniformly.
    Future<pw.Widget> textOrImage(String t, {required double fontSize, bool bold = false}) =>
        KhmerTextRasterizer.textOrImage(t, fontSize: fontSize, bold: bold, alsoRiel: rasterizeRiel);
    final theme =
        await timePrintStage('a4FontLoad', () => KhmerPdfFont.loadTheme());
    final logoImage = await BrandPrintLogo.loadColorPdfImage();
    final doc = pw.Document(theme: theme);
    final f = ReceiptFontSizes.a4.scaled(fontScaleOffset);

    // Every piece of text that might be Khmer is rasterized up front —
    // pw.MultiPage's header/footer/build callbacks are synchronous (called
    // during layout/pagination), so this can't happen inside them.
    final rasterized = await timePrintStage('a4RasterizationTotal', () async {
      // businessName is the brand name (bold, Sub-header size — the report
      // Title below is the document's actual Header). businessAddress/Phone
      // and the report subtitle are plain Body-role text (Normal weight).
      final businessNameWidget =
          (businessName != null && businessName.isNotEmpty)
              ? await textOrImage(businessName,
                  fontSize: f.subHeader, bold: PrintTextRole.brand.isBold)
              : null;
      final businessAddressWidget = (businessAddress != null &&
              businessAddress.isNotEmpty)
          ? await textOrImage(businessAddress,
              fontSize: f.body, bold: PrintTextRole.address.isBold)
          : null;
      final businessPhoneWidget =
          (businessPhone != null && businessPhone.isNotEmpty)
              ? await textOrImage('Tel: $businessPhone',
                  fontSize: f.body, bold: PrintTextRole.address.isBold)
              : null;
      // The report's own title — the document's Header (Bold, brand role).
      final titleWidget = await textOrImage(title,
          fontSize: f.header, bold: PrintTextRole.brand.isBold);
      final subtitleWidget = (subtitle != null && subtitle.isNotEmpty)
          ? await textOrImage(subtitle,
              fontSize: f.body, bold: PrintTextRole.body.isBold)
          : null;
      final generatedWidget = await textOrImage(
          '$generatedLabel ${_fmtDateTime(generatedAt)}',
          fontSize: f.footer,
          bold: PrintTextRole.footer.isBold);
      // pageLabel itself is static (same on every page), but the trailing
      // "N / M" is only known once pw.MultiPage paginates — so only the
      // label word is pre-rasterized; the page-number suffix stays a fresh
      // native pw.Text built inside the footer callback below (always
      // numeric/Latin, never Khmer, so it never needs rasterizing).
      final pageLabelWidget = await textOrImage(pageLabel,
          fontSize: f.footer, bold: PrintTextRole.footer.isBold);

      // Printer output must be black-only (no colored/tinted header fill,
      // no white-on-color text) — see headerDecoration below, which now
      // separates the header with a plain black rule instead of a filled
      // background, so the header text stays the same black as every other
      // cell instead of needing white-on-color contrast.
      final headerCells = await Future.wait(columns.map((c) =>
          textOrImage(c,
              fontSize: f.tableColumn,
              bold: PrintTextRole.tableColumnHeader.isBold)));
      final rowCells = await Future.wait(rows.map((row) => Future.wait(row
          .map((c) => textOrImage(c,
              fontSize: f.body, bold: PrintTextRole.body.isBold)))));
      // Summary rows (e.g. grand totals) — Bold, per the spec's "Summary
      // Labels/Values" rule.
      final summaryWidgets = await Future.wait(summary.map((e) async {
        final key = await textOrImage('${e.key}: ',
            fontSize: f.totals, bold: PrintTextRole.summaryLabelValue.isBold);
        final value = await textOrImage(e.value,
            fontSize: f.totals, bold: PrintTextRole.summaryLabelValue.isBold);
        return MapEntry(key, value);
      }));
      // Detail rows (e.g. a purchase order's supplier/status/dates) — plain
      // Body-role metadata, Normal weight.
      final detailWidgets = await Future.wait(details.map((e) async {
        final key = await textOrImage('${e.key}: ',
            fontSize: f.body, bold: PrintTextRole.body.isBold);
        final value = await textOrImage(e.value,
            fontSize: f.body, bold: PrintTextRole.body.isBold);
        return MapEntry(key, value);
      }));

      // Extra sections (optional): every string goes through the same rasterizer, so Khmer is shaped exactly like
      // the main table's.
      final sectionBlocks = await Future.wait(sections.map((sec) async {
        final titleW = await textOrImage(sec.title,
            fontSize: f.subHeader, bold: true);
        final noteW = (sec.note != null && sec.note!.isNotEmpty)
            ? await textOrImage(sec.note!,
                fontSize: f.footer, bold: false)
            : null;
        final headW = await Future.wait(sec.columns.map((c) =>
            textOrImage(c,
                fontSize: f.tableColumn,
                bold: PrintTextRole.tableColumnHeader.isBold)));
        final bodyW = await Future.wait(sec.rows.asMap().entries.map((e) =>
            Future.wait(e.value.map((c) => textOrImage(c,
                fontSize: f.body,
                bold: sec.boldRows.contains(e.key) || PrintTextRole.body.isBold)))));
        return (sec: sec, title: titleW, note: noteW, head: headW, body: bodyW);
      }));
      final closingNoteWidget = (closingNote != null && closingNote.isNotEmpty)
          ? await textOrImage(closingNote,
              fontSize: f.totals, bold: true)
          : null;

      return (
        sectionBlocks: sectionBlocks,
        closingNoteWidget: closingNoteWidget,
        businessNameWidget: businessNameWidget,
        businessAddressWidget: businessAddressWidget,
        businessPhoneWidget: businessPhoneWidget,
        titleWidget: titleWidget,
        subtitleWidget: subtitleWidget,
        generatedWidget: generatedWidget,
        pageLabelWidget: pageLabelWidget,
        headerCells: headerCells,
        rowCells: rowCells,
        summaryWidgets: summaryWidgets,
        detailWidgets: detailWidgets,
      );
    });
    final sectionBlocks = rasterized.sectionBlocks;
    final closingNoteWidget = rasterized.closingNoteWidget;
    final businessNameWidget = rasterized.businessNameWidget;
    final businessAddressWidget = rasterized.businessAddressWidget;
    final businessPhoneWidget = rasterized.businessPhoneWidget;
    final titleWidget = rasterized.titleWidget;
    final subtitleWidget = rasterized.subtitleWidget;
    final generatedWidget = rasterized.generatedWidget;
    final pageLabelWidget = rasterized.pageLabelWidget;
    final headerCells = rasterized.headerCells;
    final rowCells = rasterized.rowCells;
    final summaryWidgets = rasterized.summaryWidgets;
    final detailWidgets = rasterized.detailWidgets;

    doc.addPage(
      pw.MultiPage(
        pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logoImage != null) ...[
                  pw.Image(logoImage, width: 88, height: 88),
                  pw.SizedBox(width: 12),
                ],
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (businessNameWidget != null) businessNameWidget,
                      if (businessAddressWidget != null) businessAddressWidget,
                      if (businessPhoneWidget != null) businessPhoneWidget,
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 14),
            titleWidget,
            if (subtitleWidget != null)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 2),
                child: subtitleWidget,
              ),
            pw.SizedBox(height: 10),
            pw.Divider(thickness: 0.75),
          ],
        ),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            generatedWidget,
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pageLabelWidget,
                pw.Text(
                  ' ${context.pageNumber} / ${context.pagesCount}',
                  style: pw.TextStyle(fontSize: f.footer, color: PdfColors.black),
                ),
              ],
            ),
          ],
        ),
        build: (context) => [
          if (detailWidgets.isNotEmpty) ...[
            pw.Wrap(
              spacing: 28,
              runSpacing: 6,
              children: detailWidgets
                  .map((e) => pw.Row(
                        mainAxisSize: pw.MainAxisSize.min,
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [e.key, e.value],
                      ))
                  .toList(),
            ),
            pw.SizedBox(height: 14),
          ],
          if (columns.isNotEmpty || sections.isEmpty)
          pw.TableHelper.fromTextArray(
            headers: headerCells,
            data: rowCells,
            // Printer output must be black-only: no colored/tinted header
            // fill (was a green background needing white text for
            // contrast — see headerCells above), no grey zebra-striping
            // (was oddRowDecoration), no grey borders. A plain black rule
            // under the header row is enough to separate it from data
            // without any color or fill at all.
            headerDecoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: PdfColors.black, width: 1),
              ),
            ),
            cellAlignments: columnAlignments,
            headerAlignments: columnAlignments,
            border: pw.TableBorder.all(color: PdfColors.black, width: 0.4),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          ),
          for (final block in sectionBlocks) ...[
            pw.SizedBox(height: 16),
            block.title,
            if (block.note != null)
              pw.Padding(padding: const pw.EdgeInsets.only(top: 2), child: block.note!),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: block.head,
              data: block.body,
              headerDecoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: PdfColors.black, width: 1),
                ),
              ),
              cellAlignments: block.sec.columnAlignments,
              headerAlignments: block.sec.columnAlignments,
              columnWidths: block.sec.columnWidths.isEmpty ? null : block.sec.columnWidths,
              border: pw.TableBorder.all(color: PdfColors.black, width: 0.4),
              // tighter than the main table: a section is a short two-column list, and a typical X Report has ~40 rows
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            ),
          ],
          if (summaryWidgets.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: summaryWidgets
                    .map((e) => pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 2),
                          child: pw.Row(
                            mainAxisSize: pw.MainAxisSize.min,
                            crossAxisAlignment: pw.CrossAxisAlignment.end,
                            children: [e.key, e.value],
                          ),
                        ))
                    .toList(),
              ),
            ),
          ],
          if (closingNoteWidget != null) ...[
            pw.SizedBox(height: 20),
            pw.Divider(thickness: 0.75),
            // A Row (not Center): Center would stretch to the page height inside a MultiPage and force blank pages.
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, children: [closingNoteWidget]),
          ],
        ],
      ),
    );

    return timePrintStage('a4DocSave', () => doc.save());
  }

  static String _fmtDateTime(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
