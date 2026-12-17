import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/permitted_store.dart';
import '../providers/store_context_provider.dart';
import '../services/api_service.dart';
import '../utils/l10n_extensions.dart';

/// Shows a store-dependent screen's content only once the user's store is known.
///
/// Until then it shows the loading / retry / "ask an administrator" / "choose a store" state instead, so [builder] -
/// and with it every store-dependent request - is not reached. When a store becomes ready, or the user switches to
/// another one, [onStoreReady] runs once (after the frame) so the screen loads its data for exactly that store.
///
/// This is UI context, not a security boundary: the backend authorizes every request again.
class StoreGate extends ConsumerStatefulWidget {
  const StoreGate({super.key, required this.builder, this.onStoreReady});

  final Widget Function(BuildContext context, PermittedStore store) builder;
  final VoidCallback? onStoreReady;

  @override
  ConsumerState<StoreGate> createState() => _StoreGateState();
}

class _StoreGateState extends ConsumerState<StoreGate> {
  int? _notifiedFor;

  @override
  Widget build(BuildContext context) {
    final ctx = ref.watch(storeContextProvider);
    final store = ctx.selected;
    if (store != null) {
      if (_notifiedFor != store.id) {
        _notifiedFor = store.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _notifiedFor == store.id) widget.onStoreReady?.call();
        });
      }
      return Column(
        children: [
          StoreBanner(store: store, canChange: ctx.stores.length > 1),
          Expanded(child: widget.builder(context, store)),
        ],
      );
    }
    _notifiedFor = null; // when a store is selected again, load again
    return StoreContextMessage(state: ctx);
  }
}

/// "Store: X [Change store]" strip shown above a gated screen.
class StoreBanner extends ConsumerWidget {
  const StoreBanner({super.key, required this.store, required this.canChange});

  final PermittedStore store;
  final bool canChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.04),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.l10n.storeContextBanner(store.name),
              key: const ValueKey('store-banner'),
              style: const TextStyle(fontSize: 12, color: Colors.black54),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (canChange)
            TextButton(
              key: const ValueKey('store-change'),
              onPressed: () => showStorePicker(context, ref),
              child: Text(context.l10n.storeContextChange),
            ),
        ],
      ),
    );
  }
}

/// What a store-dependent screen shows instead of its content while there is no selected store.
class StoreContextMessage extends ConsumerWidget {
  const StoreContextMessage({super.key, required this.state});

  final StoreContextState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    switch (state.status) {
      case StoreContextStatus.signedOut:
      case StoreContextStatus.loading:
      case StoreContextStatus.ready:
        return const Center(child: CircularProgressIndicator());
      case StoreContextStatus.needsSelection:
        return _StoreChoices(state: state);
      case StoreContextStatus.noStores:
        return _Message(
          icon: Icons.store_mall_directory_outlined,
          title: l10n.storeContextNoStoresTitle,
          message: state.revokedStoreName != null
              ? '${l10n.storeContextRevoked(state.revokedStoreName!)}\n\n${l10n.storeContextNoStoresMessage}'
              : l10n.storeContextNoStoresMessage,
          actionLabel: l10n.commonRefresh,
          onAction: () => ref.read(storeContextProvider.notifier).load(),
        );
      case StoreContextStatus.accountProblem:
        return _Message(
          icon: Icons.block,
          title: l10n.storeContextAccountTitle,
          message: l10n.storeContextAccountMessage,
          actionLabel: l10n.commonRetry,
          onAction: () => ref.read(storeContextProvider.notifier).load(),
        );
      case StoreContextStatus.failed:
        return _Message(
          icon: Icons.error_outline,
          title: l10n.storeContextLoadFailedTitle,
          message: state.error ?? '',
          actionLabel: l10n.commonRetry,
          onAction: () => ref.read(storeContextProvider.notifier).load(),
        );
    }
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: Colors.black38),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.black54),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(
              key: const ValueKey('store-context-action'),
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

/// The explicit choice shown when the user has several stores and has not picked one.
class _StoreChoices extends ConsumerWidget {
  const _StoreChoices({required this.state});

  final StoreContextState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (state.revokedStoreName != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              l10n.storeContextRevoked(state.revokedStoreName!),
              key: const ValueKey('store-revoked-notice'),
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        Text(
          l10n.storeContextSelectTitle,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.storeContextSelectMessage,
          style: const TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 12),
        for (final store in state.stores)
          Card(
            child: ListTile(
              key: ValueKey('store-choice-${store.id}'),
              leading: const Icon(Icons.storefront),
              title: Text(store.name),
              subtitle: store.address == null ? null : Text(store.address!),
              onTap: () =>
                  ref.read(storeContextProvider.notifier).select(store.id),
            ),
          ),
      ],
    );
  }
}

/// Bottom sheet to switch between the user's permitted stores. Returns the chosen store, or null if dismissed.
Future<PermittedStore?> showStorePicker(
  BuildContext context,
  WidgetRef ref,
) async {
  final stores = ref.read(storeContextProvider).stores;
  final chosenId = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final current = ref.read(storeContextProvider).selectedId;
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                sheetContext.l10n.storeContextSelectTitle,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final store in stores)
              ListTile(
                key: ValueKey('store-pick-${store.id}'),
                leading: Icon(
                  store.id == current
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(store.name),
                subtitle: store.address == null ? null : Text(store.address!),
                onTap: () => Navigator.of(sheetContext).pop(store.id),
              ),
          ],
        ),
      );
    },
  );
  if (chosenId == null) return null;
  ref.read(storeContextProvider.notifier).select(chosenId);
  return ref.read(storeContextProvider).selected;
}

/// For an action that needs a store but is not a whole gated screen (opening a shift, creating a production order):
/// returns the selected store, asking the user to choose when they have several. Returns null - after telling the
/// user why - when no store can be used. Nothing is requested in that case.
Future<PermittedStore?> ensureStoreSelected(
  BuildContext context,
  WidgetRef ref,
) async {
  // A load that is still running is joined, not duplicated.
  if (ref.read(storeContextProvider).status == StoreContextStatus.loading) {
    await ref.read(storeContextProvider.notifier).load();
    if (!context.mounted) return null;
  }
  final state = ref.read(storeContextProvider);
  final selected = state.selected;
  if (selected != null) return selected;
  if (state.status == StoreContextStatus.needsSelection) {
    return showStorePicker(context, ref);
  }
  final l10n = context.l10n;
  final text = switch (state.status) {
    StoreContextStatus.noStores => l10n.storeContextNoStoresMessage,
    StoreContextStatus.accountProblem => l10n.storeContextAccountMessage,
    StoreContextStatus.failed =>
      '${l10n.storeContextLoadFailedTitle}: ${state.error ?? ''}',
    _ => l10n.storeContextLoading,
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  return null;
}

/// The message for a failed store-dependent ACTION (not a screen load).
///
/// A 403 triggers one re-read of the user's stores: if the selected store is no longer permitted the selection is
/// cleared (the gate then asks for a store again) and the message says access may have been revoked; if it is still
/// permitted the message is a plain permission error. The failed operation is never retried.
Future<String> describeStoreFailure(
  BuildContext context,
  WidgetRef ref,
  Object error, {
  required String Function(String raw) fallback,
}) async {
  final l10n = context.l10n;
  if (error is StoreNotSelectedException) return l10n.storeContextSelectFirst;
  if (error is ApiException && error.statusCode == 403) {
    final storeName = ref.read(selectedStoreProvider)?.name ?? '';
    final outcome = await ref
        .read(storeContextProvider.notifier)
        .revalidateAfterForbidden();
    if (!context.mounted) return fallback('$error');
    switch (outcome) {
      case StoreRevalidation.revoked:
        return l10n.storeContextRevoked(storeName);
      case StoreRevalidation.accountProblem:
        return l10n.storeContextAccountMessage;
      case StoreRevalidation.stillPermitted:
        return l10n.storeContextForbidden(storeName);
      case StoreRevalidation.unavailable:
        return fallback('$error');
    }
  }
  return fallback('$error');
}
