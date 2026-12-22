import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/stores/store_scope.dart';

/// The App Bar's store control.
///
/// Top management gets a dropdown: "All stores" (the Global Dashboard) or one of the stores they may use (`GET /api/users/me/stores`).
/// Everyone else is locked to their own store and sees its name as a badge (when they have exactly one), never a choice.
class StoreSwitcher extends ConsumerWidget {
  const StoreSwitcher({super.key});

  static const String _all = 'all';

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<StoreRef>? stores = ref.watch(myStoresProvider).valueOrNull;
    final bool canSwitch = ref.watch(canSwitchStoreProvider);
    if (canSwitch && stores != null) {
      // a remembered store this user may no longer use falls back to "All stores" (after this frame: no state change while building)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ref.read(storeSelectionProvider.notifier).ensureValid(stores);
      });
    }
    // Single-store accounts (<= 1 store) and non-switching users hide store badges/switchers on the App Bar.
    if (!canSwitch || stores == null || stores.length <= 1) return const SizedBox.shrink();

    final StoreSelection selection = ref.watch(storeSelectionProvider);
    final String value = selection.allStores ? _all : '${selection.storeId}';
    final List<DropdownMenuItem<String>> items = [
      const DropdownMenuItem(
        value: _all,
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.public, size: 18), SizedBox(width: 8), Flexible(child: Text('All stores', overflow: TextOverflow.ellipsis))]),
      ),
      for (final StoreRef s in stores)
        DropdownMenuItem(
          value: '${s.id}',
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.store_outlined, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(s.name, overflow: TextOverflow.ellipsis)),
          ]),
        ),
    ];
    // filled, with its own icon colour (the App Bar's is for the App Bar's fill): the control reads the same on a bar of any store's colour
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 240),
      child: IconTheme.merge(
        data: IconThemeData(color: scheme.onSurface),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const ValueKey('store-switcher'),
                isExpanded: true,
                // until the stores arrive only "All stores" is known: show it rather than a value the list does not hold
                value: items.any((i) => i.value == value) ? value : _all,
                items: items,
                onChanged: (v) {
                  if (v == null) return;
                  final notifier = ref.read(storeSelectionProvider.notifier);
                  v == _all ? notifier.selectAllStores() : notifier.selectStore(int.parse(v));
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
