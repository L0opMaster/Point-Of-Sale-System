import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../core/config/pos_theme.dart';

/// Shimmering placeholder for a report's loading state — a summary-card
/// shape (title + several label/value rows) followed by a short list of
/// detail-row card shapes. Every report screen (`sales_report_screen.dart`,
/// `top_products_screen.dart`, etc.) renders its loaded content as roughly
/// this shape — a summary [Card] up top, then a list of [Card]/[ListTile]
/// breakdown rows — so one shared skeleton stands in for all of them
/// instead of a bespoke one per screen.
///
/// Drop directly into an existing `ListView`'s `children:` (most report
/// screens' loading branch already sits inline there, alongside a
/// `ReportFilterBar`); use [ReportSkeletonBody] instead when a screen's
/// `body:` is the loading indicator itself, with nothing else around it.
class ReportSkeleton extends StatelessWidget {
  const ReportSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: PosTheme.dividerColor),
            ),
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  Bone.text(width: 100, fontSize: 16),
                  SizedBox(height: 16),
                  _SummaryRow(),
                  _SummaryRow(),
                  _SummaryRow(),
                  _SummaryRow(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          ...List.generate(
            4,
            (_) => Card(
              margin: const EdgeInsets.only(bottom: 4),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: PosTheme.dividerColor),
              ),
              child: const ListTile(
                dense: true,
                title: Bone.text(width: 120),
                subtitle: Bone.text(width: 80, fontSize: 12),
                trailing: Bone.text(width: 60),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Bone.text(width: 90),
          Bone.text(width: 70),
        ],
      ),
    );
  }
}

/// [ReportSkeleton], wrapped in its own scrollable/padded `ListView` — for
/// the report screens whose loading state fills the whole `body:` rather
/// than sitting inline in an already-scrollable list.
class ReportSkeletonBody extends StatelessWidget {
  const ReportSkeletonBody({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: const [ReportSkeleton()],
    );
  }
}
