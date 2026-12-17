import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/permitted_store.dart';
import '../providers/my_stores_provider.dart';
import '../providers/store_context_provider.dart';
import '../utils/l10n_extensions.dart';
import '../../features/pos/providers/cart_provider.dart';
import 'dialog_header.dart';

/// The store shown at the top of the app. Top management (whoever holds `allStoresAccess`) gets a switcher - every store
/// from `GET /api/users/me/stores`, plus "All stores" where [allowAllStores] (report screens only, never the Register);
/// anyone else gets a fixed, non-interactive badge with the store they are locked to. Draws nothing until the stores are known,
/// and nothing at all when there is no provider scope (plain widget tests).
class StoreContextBadge extends StatelessWidget {
  const StoreContextBadge({super.key, this.foreground, this.allowAllStores = true, this.showFixedBadge = true});

  /// False hides the fixed, non-interactive badge a locked user sees (a branch manager, a cashier); the switcher is unaffected.
  final bool showFixedBadge;

  /// Offer "All stores" (combined reports). False on screens that sell or edit, which need one specific store.
  final bool allowAllStores;

  /// Text/icon colour; defaults to the surrounding [IconTheme] (white on the POS app bar).
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    if (context.getElementForInheritedWidgetOfExactType<UncontrolledProviderScope>() == null) {
      return const SizedBox.shrink();
    }
    return _Badge(foreground: foreground, allowAllStores: allowAllStores, showFixedBadge: showFixedBadge);
  }
}

class _Badge extends ConsumerWidget {
  const _Badge({this.foreground, required this.allowAllStores, required this.showFixedBadge});

  final bool showFixedBadge;

  final Color? foreground;
  final bool allowAllStores;
  static const int _all = -1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stores = ref.watch(myStoresProvider).valueOrNull;
    if (stores == null || stores.isEmpty) return const SizedBox.shrink();
    final canSwitch = ref.watch(canSwitchStoreProvider);
    final ctx = ref.watch(storeContextProvider);
    // Applies the default (first store) once, after the frame, so no state is changed during build.
    if (canSwitch && ctx.selectedId == null && !ctx.allStores) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.read(storeContextProvider.notifier).ensureDefault(stores);
      });
    }
    // Single-store users (<= 1 store) never show a store chip/switcher on app bars.
    if (stores.length <= 1) return const SizedBox.shrink();
    final l10n = context.l10n;
    final color = foreground ?? IconTheme.of(context).color ?? Colors.white;

    Widget chip(final String label, {required final IconData icon, final bool dropdown = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              if (dropdown) Icon(Icons.arrow_drop_down, size: 18, color: color),
            ],
          ),
        );

    if (!canSwitch) {
      if (!showFixedBadge) return const SizedBox.shrink();
      // Locked: the register's store, else the picked one.
      final name = ref.watch(lockedStoreNameProvider);
      if (name == null) return const SizedBox.shrink();
      return Tooltip(
        key: const ValueKey('store-badge-fixed'),
        message: l10n.storeBadgeFixedTooltip,
        child: chip(name, icon: Icons.store_outlined),
      );
    }
    final label = ctx.allStores
        ? l10n.storeSwitcherAllStores
        : (_nameOf(stores, ctx.selectedId) ?? l10n.storeContextSelectTitle);
    return PopupMenuButton<int>(
      key: const ValueKey('store-switcher'),
      tooltip: l10n.storeContextSelectTitle,
      onSelected: (id) async {
        final notifier = ref.read(storeContextProvider.notifier);
        if (id == _all) {
          notifier.selectAllStores();
          return;
        }
        // A different store with items in the cart: the cart would be cleared, so ask first.
        if (id != ctx.selectedId && ref.read(cartProvider).items.isNotEmpty) {
          final discard = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => HeaderedAlertDialog(
              title: Text(l10n.storeSwitchDiscardTitle),
              content: Text(l10n.storeSwitchDiscardMessage),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(l10n.commonCancel)),
                FilledButton(
                  key: const ValueKey('store-switch-discard'),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(l10n.storeSwitchDiscardConfirm),
                ),
              ],
            ),
          );
          if (discard != true) return;
          await ref.read(cartProvider.notifier).clear();
        }
        notifier.select(id);
      },
      itemBuilder: (_) => [
        for (final s in stores)
          CheckedPopupMenuItem<int>(value: s.id, checked: !ctx.allStores && s.id == ctx.selectedId, child: Text(s.name)),
        if (allowAllStores)
          CheckedPopupMenuItem<int>(
            key: const ValueKey('store-switcher-all'),
            value: _all,
            checked: ctx.allStores,
            child: Text(l10n.storeSwitcherAllStores),
          ),
      ],
      child: chip(label, icon: Icons.store, dropdown: true),
    );
  }

  static String? _nameOf(final List<PermittedStore> stores, final int? id) {
    for (final s in stores) {
      if (s.id == id) return s.name;
    }
    return null;
  }
}
