import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/me_provider.dart';
import '../providers/store_context_provider.dart';
import '../utils/l10n_extensions.dart';

/// The store switcher (multi-store decision 39): a user with MORE than one store picks the current store here; it changes the store for every
/// screen (the context is remembered per user). Nothing is shown for a single-store user. On report screens ([includeAllStores]) an
/// all-stores user also gets "All stores" - the combined view of the reports; a store chosen again leaves it.
class StoreSwitcher extends StatelessWidget {
  const StoreSwitcher({super.key, this.includeAllStores = false});

  final bool includeAllStores;

  @override
  Widget build(BuildContext context) {
    // used inside widgets that may be shown without the app's providers (plain widget tests): then there is nothing to switch
    if (context.getElementForInheritedWidgetOfExactType<UncontrolledProviderScope>() == null) return const SizedBox.shrink();
    return _Switcher(includeAllStores: includeAllStores);
  }
}

class _Switcher extends ConsumerWidget {
  const _Switcher({required this.includeAllStores});

  final bool includeAllStores;
  static const int _all = -1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctx = ref.watch(storeContextProvider);
    if (ctx.stores.length < 2) {
      if (ctx.isReady && ref.read(allStoresViewProvider)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            ref.read(allStoresViewProvider.notifier).state = false;
          }
        });
      }
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final all = includeAllStores && ref.watch(storePolicyProvider).allStoresAccess;
    final inAll = all && ref.watch(allStoresViewProvider);
    final current = inAll ? l10n.storeSwitcherAllStores : (ctx.selected?.name ?? l10n.storeContextSelectTitle);
    return PopupMenuButton<int>(
      key: const ValueKey('store-switcher'),
      tooltip: l10n.storeContextSelectTitle,
      onSelected: (id) {
        if (id == _all) {
          ref.read(allStoresViewProvider.notifier).state = true;
        } else {
          ref.read(allStoresViewProvider.notifier).state = false;
          ref.read(storeContextProvider.notifier).select(id);
        }
      },
      itemBuilder: (_) => [
        for (final s in ctx.stores)
          CheckedPopupMenuItem<int>(value: s.id, checked: !inAll && s.id == ctx.selectedId, child: Text(s.name)),
        if (all)
          CheckedPopupMenuItem<int>(
              key: const ValueKey('store-switcher-all'), value: _all, checked: inAll, child: Text(l10n.storeSwitcherAllStores)),
      ],
      child: Chip(
        avatar: const Icon(Icons.store, size: 18),
        label: Text(current, overflow: TextOverflow.ellipsis),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
