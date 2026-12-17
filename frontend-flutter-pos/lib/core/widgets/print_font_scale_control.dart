// A small "A− / Reset / A+" stepper that reads/writes the global
// [printFontScaleOffsetProvider] — drop into any print-preview screen's app
// bar so the cashier can bump every printed font size up or down live
// before printing. The printing layer itself (PrintService,
// EscPosReceiptBuilder, A4ReportPdf) stays Riverpod-agnostic: screens read
// the provider and pass the resulting offset in explicitly. The offset is
// persisted to SharedPreferences by [PrintFontScaleNotifier] itself (see
// print_typography.dart), so it survives an app restart instead of
// resetting to 0 every session.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/printing/print_typography.dart';

class PrintFontScaleControl extends ConsumerWidget {
  const PrintFontScaleControl({super.key, this.step = 1});

  /// Amount each tap of A−/A+ adjusts the offset by.
  final double step;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offset = ref.watch(printFontScaleOffsetProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Decrease text size',
          icon: const Icon(Icons.text_decrease),
          onPressed: offset <= kPrintFontScaleMin
              ? null
              : () => adjustPrintFontScale(ref, -step),
        ),
        InkWell(
          onTap: () => ref.read(printFontScaleOffsetProvider.notifier).reset(),
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Text(
              offset == 0
                  ? 'A'
                  : '${offset > 0 ? '+' : ''}${offset.toStringAsFixed(0)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Increase text size',
          icon: const Icon(Icons.text_increase),
          onPressed: offset >= kPrintFontScaleMax
              ? null
              : () => adjustPrintFontScale(ref, step),
        ),
      ],
    );
  }
}
