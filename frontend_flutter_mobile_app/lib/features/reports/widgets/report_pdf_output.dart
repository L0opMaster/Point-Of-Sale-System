import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/utils/l10n_extensions.dart';

/// What to do with a finished A4 report PDF: save or share it as a file, or
/// send it to a normal printer. (Android's print dialog can also "Save as
/// PDF", but an explicit save/share button is easier to find.)
///
/// This is only for A4 documents. Thermal receipts never come through here.
Future<void> outputReportPdf(
  BuildContext context,
  Uint8List bytes,
  String name,
) async {
  final l10n = context.l10n;
  final choice = await showModalBottomSheet<_PdfAction>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: Text(l10n.receiptsScreenSavePdf),
            subtitle: Text(l10n.mobileReportSaveShareHint),
            onTap: () => Navigator.of(ctx).pop(_PdfAction.share),
          ),
          ListTile(
            leading: const Icon(Icons.print_outlined),
            title: Text(l10n.mobileReportPrintA4),
            onTap: () => Navigator.of(ctx).pop(_PdfAction.print),
          ),
        ],
      ),
    ),
  );
  if (choice == null) return;
  switch (choice) {
    case _PdfAction.share:
      await Printing.sharePdf(bytes: bytes, filename: '$name.pdf');
    case _PdfAction.print:
      await Printing.layoutPdf(onLayout: (_) => bytes, name: name);
  }
}

enum _PdfAction { share, print }
