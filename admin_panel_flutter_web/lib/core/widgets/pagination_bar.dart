import 'package:flutter/material.dart';

/// Standardized pagination footer shared across Admin Web list screens:
/// shows `Showing X–Y of Z`, rows-per-page selector (`25 / 50 / 100`),
/// and First / Previous / Page indicator / Next / Last buttons.
class PaginationBar extends StatelessWidget {
  const PaginationBar({
    super.key,
    required this.page,
    required this.pageSize,
    required this.totalElements,
    required this.onPageChanged,
    required this.onPageSizeChanged,
    this.pageSizes = const [25, 50, 100],
  });

  final int page;
  final int pageSize;
  final int totalElements;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int> onPageSizeChanged;
  final List<int> pageSizes;

  int get totalPages => totalElements == 0 ? 1 : (totalElements / pageSize).ceil();

  @override
  Widget build(final BuildContext context) {
    final int safePage = page.clamp(0, totalPages - 1);
    final int start = totalElements == 0 ? 0 : (safePage * pageSize) + 1;
    final int end = totalElements == 0 ? 0 : ((safePage + 1) * pageSize).clamp(0, totalElements);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            totalElements == 0 ? 'Showing 0 items' : 'Showing $start–$end of $totalElements',
            key: const ValueKey('pagination-summary'),
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Rows:', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
              const SizedBox(width: 8),
              DropdownButton<int>(
                key: const ValueKey('pagination-size'),
                isDense: true,
                underline: const SizedBox.shrink(),
                value: pageSizes.contains(pageSize) ? pageSize : pageSizes.first,
                items: [
                  for (final s in pageSizes) DropdownMenuItem<int>(value: s, child: Text('$s')),
                ],
                onChanged: (v) {
                  if (v != null && v != pageSize) onPageSizeChanged(v);
                },
              ),
              const SizedBox(width: 16),
              IconButton(
                key: const ValueKey('pagination-first'),
                tooltip: 'First page',
                visualDensity: VisualDensity.compact,
                onPressed: safePage > 0 ? () => onPageChanged(0) : null,
                icon: const Icon(Icons.first_page),
              ),
              IconButton(
                key: const ValueKey('pagination-prev'),
                tooltip: 'Previous page',
                visualDensity: VisualDensity.compact,
                onPressed: safePage > 0 ? () => onPageChanged(safePage - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'Page ${safePage + 1} of $totalPages',
                  key: const ValueKey('pagination-page'),
                  style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                ),
              ),
              IconButton(
                key: const ValueKey('pagination-next'),
                tooltip: 'Next page',
                visualDensity: VisualDensity.compact,
                onPressed: safePage + 1 < totalPages ? () => onPageChanged(safePage + 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
              IconButton(
                key: const ValueKey('pagination-last'),
                tooltip: 'Last page',
                visualDensity: VisualDensity.compact,
                onPressed: safePage + 1 < totalPages ? () => onPageChanged(totalPages - 1) : null,
                icon: const Icon(Icons.last_page),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
