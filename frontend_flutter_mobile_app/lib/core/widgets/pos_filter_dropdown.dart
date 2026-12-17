import 'package:flutter/material.dart';

import '../config/pos_theme.dart';

/// One entry of a [PosFilterDropdown]: the value it selects, its label, and an
/// optional dot color (e.g. matching a status badge's color).
class PosFilterOption<T> {
  const PosFilterOption({required this.value, required this.label, this.color});

  final T value;
  final String label;
  final Color? color;
}

/// The compact filter dropdown that sits on a list screen's toolbar row,
/// next to the search box (Tables' status filter, Items' Active / Inactive).
///
/// Its first entry, [allLabel], clears the filter: [value] is `null` while no
/// option is picked. While one is picked the box is outlined in the main
/// color, so an active filter is easy to spot. The same control also serves
/// as a "sort by" picker (pass a sort [allIcon]).
///
/// The box is only as wide as its widest label, but if the toolbar is
/// squeezed it shrinks and ellipsizes the labels instead of overflowing.
class PosFilterDropdown<T> extends StatelessWidget {
  const PosFilterDropdown({
    super.key,
    required this.value,
    required this.allLabel,
    required this.options,
    required this.onChanged,
    this.allIcon = Icons.filter_list,
  });

  /// The picked option, or `null` for "all".
  final T? value;

  /// Label of the entry that clears the filter.
  final String allLabel;

  final List<PosFilterOption<T>> options;

  /// Icon beside the [allLabel] entry.
  final IconData allIcon;

  /// Called with the picked option, or `null` for "all".
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = value != null;
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: PosTheme.backgroundPage,
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(
          color: active ? PosTheme.primaryGreen : Colors.transparent,
        ),
      ),
      // IntrinsicWidth + isExpanded: as wide as the widest label when there is
      // room, shrinking (with ellipsis) when there isn't.
      child: IntrinsicWidth(
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T?>(
            value: value,
            isExpanded: true,
            isDense: true,
            borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
            style: const TextStyle(fontSize: 14, color: Colors.black87),
            onChanged: onChanged,
            items: [
              DropdownMenuItem<T?>(
                value: null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(allIcon, size: 18, color: Colors.black54),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(allLabel, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
              for (final option in options)
                DropdownMenuItem<T?>(
                  value: option.value,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (option.color != null) ...[
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: option.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Flexible(
                        child: Text(
                          option.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
