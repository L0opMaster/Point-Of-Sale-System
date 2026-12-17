import 'package:flutter/material.dart';

import '../../../core/services/store_admin_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../services/user_store_service.dart';

/// "Store Assignment": pick the store a user account belongs to ([stores]), plus "All stores" when [allowAll] (Owner / Admin).
/// [value] is a store id, [kAllStores], or null for nothing chosen yet.
class StoreAssignmentField extends StatelessWidget {
  const StoreAssignmentField({
    super.key,
    required this.stores,
    required this.value,
    required this.onChanged,
    this.allowAll = false,
    this.loading = false,
    this.errorText,
  });

  final List<StoreRecord> stores;
  final int? value;
  final ValueChanged<int> onChanged;
  final bool allowAll;
  final bool loading;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final showAll = allowAll && stores.length > 1;
    final selectable = {for (final s in stores) s.id, if (showAll) kAllStores};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<int>(
          key: ValueKey('store-assignment-${value}_${stores.length}_$showAll'),
          initialValue: selectable.contains(value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: l10n.storeAssignmentLabel,
            hintText: l10n.storeAssignmentChoose,
            border: const OutlineInputBorder(),
            errorText: errorText,
          ),
          items: [
            for (final s in stores) DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis)),
            if (showAll) DropdownMenuItem(value: kAllStores, child: Text(l10n.storeSwitcherAllStores)),
          ],
          onChanged: loading ? null : (id) => id == null ? null : onChanged(id),
        ),
        if (loading) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
      ],
    );
  }
}

/// A small pill naming where someone works: "[Store 1]", "[All stores]" or "[No store]".
class StoreBadge extends StatelessWidget {
  const StoreBadge({super.key, required this.label, this.muted = false});

  final String label;

  /// Grey instead of the accent colour (used for "no store").
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final color = muted ? Colors.grey : Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.store_outlined, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text('[$label]',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
          ),
        ],
      ),
    );
  }
}
