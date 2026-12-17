import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Shimmering placeholder for a settings-style screen — a scrollable list
/// of bordered "section card" blocks, each with an icon+title header and a
/// few icon-leading rows, matching the `_SectionCard`/grouped-`ListTile`
/// shape settings screens (`pos_settings_screen.dart`,
/// `settings_modules_screen.dart`) render their loaded content as.
class FormSectionSkeleton extends StatelessWidget {
  const FormSectionSkeleton({
    super.key,
    this.sectionCount = 3,
    this.rowsPerSection = 3,
  });

  final int sectionCount;
  final int rowsPerSection;

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: List.generate(
          sectionCount,
          (_) => _SkeletonSection(rowCount: rowsPerSection),
        ),
      ),
    );
  }
}

class _SkeletonSection extends StatelessWidget {
  const _SkeletonSection({required this.rowCount});

  final int rowCount;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE0E0E0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Bone.icon(size: 20),
                SizedBox(width: 10),
                Bone.text(width: 130, fontSize: 15),
              ],
            ),
            const SizedBox(height: 16),
            ...List.generate(
              rowCount,
              (_) => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Bone.icon(size: 18),
                    SizedBox(width: 14),
                    Expanded(child: Bone.text(width: 160)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
