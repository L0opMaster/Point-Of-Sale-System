import 'package:flutter/material.dart';

/// The frame of a desktop data page (the pattern every ported list follows): a toolbar row - search and filters on the left, the page's
/// actions on the right, wrapping on a narrow window - above the content, which takes the full width of the 1080p screen.
class DataView extends StatelessWidget {
  const DataView({super.key, required this.filters, this.actions = const [], this.refreshing = false, required this.child});

  final List<Widget> filters;
  final List<Widget> actions;
  final bool refreshing;
  final Widget child;

  @override
  Widget build(final BuildContext context) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: filters),
              if (actions.isNotEmpty) Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
            ],
          ),
          const SizedBox(height: 12),
          if (refreshing) const Padding(padding: EdgeInsets.only(bottom: 4), child: LinearProgressIndicator(minHeight: 2)) else const SizedBox(height: 4),
          child,
        ],
      );
}

/// A message in place of a table: nothing to show, or the read failed (with a retry).
class DataViewMessage extends StatelessWidget {
  const DataViewMessage({super.key, required this.icon, required this.title, this.body, this.onRetry});

  final IconData icon;
  final String title;
  final String? body;
  final VoidCallback? onRetry;

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          children: [
            Icon(icon, size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (body != null) ...[
              const SizedBox(height: 4),
              Text(body!, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}
