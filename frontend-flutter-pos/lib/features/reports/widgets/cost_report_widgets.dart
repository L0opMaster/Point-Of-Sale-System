import 'package:flutter/material.dart';

import '../../../core/config/pos_theme.dart';

/// Small building blocks the cost reports share.

class CostSectionTitle extends StatelessWidget {
  const CostSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(
          text,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      );
}

class CostPanel extends StatelessWidget {
  const CostPanel({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: PosTheme.backgroundCardOf(context),
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          border: Border.all(color: PosTheme.borderColorOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
}

/// A label on the left and a value on the right.
class CostLine extends StatelessWidget {
  const CostLine(
    this.label,
    this.value, {
    super.key,
    this.color,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      );
}

/// A summary card; two fit side by side on a phone.
class CostStatCard extends StatelessWidget {
  const CostStatCard({
    super.key,
    required this.width,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.sub,
  });

  final double width;
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String? sub;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
            Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w600, color: color),
            ),
            if (sub != null) ...[
              const SizedBox(height: 4),
              Text(sub!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      );
}

/// Green for a profit, red for a loss.
Color profitColor(double v) =>
    v >= 0 ? PosTheme.successGreen : PosTheme.errorRed;

/// A warning that the figures below are incomplete (for example cost of goods
/// sold when some sales were made before costs were recorded).
class CostNotice extends StatelessWidget {
  const CostNotice({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: PosTheme.warningAmber.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          border: Border.all(color: PosTheme.warningAmber),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.warning_amber_rounded,
                color: PosTheme.warningAmber),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      );
}
