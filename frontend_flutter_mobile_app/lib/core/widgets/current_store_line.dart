import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/store_context_provider.dart';
import '../utils/l10n_extensions.dart';

/// "Store: <name>" - which store a report / receipt list / purchasing list is for. Nothing while no store is selected.
class CurrentStoreLine extends ConsumerWidget {
  const CurrentStoreLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(selectedStoreProvider);
    if (store == null) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('current-store-line'),
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.04),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Text(
        context.l10n.storeContextBanner(store.name),
        style: const TextStyle(fontSize: 12, color: Colors.black54),
      ),
    );
  }
}
