# Stage 12: Reports and A4 PDF

Follow `00_README_RULES.md`. Goal: all reports on phone, each saved/shared as A4 PDF.

## Read first
- `../BUILD_PROMPT.md` item 8 (A4 PDF). `features/reports/screens/*`, `core/services/printing/a4_report_pdf.dart` (read the public API only).

## Do
1. Copy report models/services. Port the hub and each report screen: charts with `fl_chart` fit the phone width; tables become horizontally scrollable or card lists.
2. On every report add a "Save PDF" action using `a4_report_pdf.dart` and `Printing.sharePdf`, and a "Print A4" action using `Printing.layoutPdf`.
3. Verify Khmer text in the PDF by building one in a test and checking the fonts are embedded.
4. Do about 4 reports per session; mark PARTIAL and list the rest if not finished.

## Done when
- Every report opens and has working Save PDF.
- A PDF with Khmer text is generated in a test without errors.
- analyze has no errors.

