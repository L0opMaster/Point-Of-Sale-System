import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/store_context_provider.dart';
import '../utils/l10n_extensions.dart';

/// A store picker for a screen that needs a store, shown ONLY when the user may use more than one store (the chosen one is the
/// default: this session's, else the last used). Nothing is shown for a user with a single store.
class StorePickerField extends ConsumerWidget {
  const StorePickerField({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctx = ref.watch(storeContextProvider);
    if (ctx.stores.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DropdownButtonFormField<int>(
        key: ValueKey('store-picker-field-${ctx.selectedId}'),
        initialValue: ctx.stores.any((s) => s.id == ctx.selectedId) ? ctx.selectedId : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.l10n.storeContextSelectTitle,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final s in ctx.stores) DropdownMenuItem(value: s.id, child: Text(s.name)),
        ],
        onChanged: (id) {
          if (id != null) ref.read(storeContextProvider.notifier).select(id);
        },
      ),
    );
  }
}
