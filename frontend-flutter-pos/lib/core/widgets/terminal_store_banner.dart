import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/store_context_provider.dart';
import '../providers/terminal_store_guard_provider.dart';
import '../utils/l10n_extensions.dart';

/// "Terminal is bound to [Store A]. Cannot process checkout for [Store B]." - shown while the selected store differs from the
/// store of the register this terminal is bound to (see [terminalStoreMismatchProvider]). Draws nothing otherwise.
///
/// With [showSwitchBack] it also offers "Switch back to [the terminal's store]": one tap for the owner who switched the store on a paired
/// terminal and now has a customer waiting. Only to someone who can switch stores (the only way to cause the mismatch; the switch is
/// ignored for anyone else), and only where switching is harmless - the register. A page with a payment in progress leaves it off,
/// because a store change empties the cart.
class TerminalStoreBanner extends ConsumerWidget {
  const TerminalStoreBanner({super.key, this.showSwitchBack = false});

  final bool showSwitchBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mismatch = ref.watch(terminalStoreMismatchProvider);
    if (mismatch == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.link_off, size: 20, color: scheme.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.l10n.terminalStoreMismatch(mismatch.terminalStoreName, mismatch.activeStoreName),
                key: const ValueKey('terminal-store-banner'),
                style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600),
              ),
            ),
            if (showSwitchBack && ref.watch(canSwitchStoreProvider)) ...[
              const SizedBox(width: 8),
              Flexible(
                child: TextButton.icon(
                  key: const ValueKey('terminal-store-switch-back'),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onErrorContainer,
                    backgroundColor: scheme.onErrorContainer.withValues(alpha: 0.12),
                  ),
                  // The same call as picking the store in the top bar: the register's active-store listener then reloads the catalog,
                  // empties the cart and reloads tickets / sessions / tables for it, and this banner goes away.
                  onPressed: () => ref.read(storeContextProvider.notifier).select(mismatch.terminalStoreId),
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: Text(
                    context.l10n.terminalStoreSwitchBack(mismatch.terminalStoreName),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
