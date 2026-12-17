import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/stores/store_scope.dart';

/// Which stores a report shows, in words: every store (top management on "All stores"), the store picked in the App Bar, or the caller's own.
String reportScopeLabel(final WidgetRef ref) {
  if (!ref.watch(canSwitchStoreProvider)) return 'Your store';
  final StoreSelection s = ref.watch(storeSelectionProvider);
  if (s.allStores || s.storeId == null) return 'Every store';
  final String? name = (ref.watch(myStoresProvider).valueOrNull ?? const []).where((r) => r.id == s.storeId).map((r) => r.name).firstOrNull;
  return name ?? 'The selected store';
}

/// One headline figure of a report.
class ReportFigure extends StatelessWidget {
  const ReportFigure(this.id, this.label, this.value, this.icon, {super.key, this.color});

  final String id;
  final String label;
  final String value;
  final IconData icon;
  final Color? color;

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 230,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, color: color ?? scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      key: ValueKey(id),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color),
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

/// A titled card around a table - horizontally scrollable, so a wide table never clips - or, with [scrollable] false, around content that
/// takes the card's width (a statement of label / amount lines).
class ReportCard extends StatelessWidget {
  const ReportCard({super.key, required this.title, required this.child, this.scrollable = true});

  final String title;
  final Widget child;
  final bool scrollable;

  @override
  Widget build(final BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (!scrollable)
          child
        else
          LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: c.maxWidth),
                child: child,
              ),
            ),
          ),
      ],
    ),
  );
}

/// "Nothing in this period" inside a card.
class ReportEmpty extends StatelessWidget {
  const ReportEmpty(this.text, {super.key});

  final String text;

  @override
  Widget build(final BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  );
}
