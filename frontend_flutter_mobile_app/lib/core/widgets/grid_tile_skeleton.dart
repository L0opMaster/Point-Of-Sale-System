import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Shimmering placeholder for a grid of small bordered tile cards (icon +
/// title + short subtitle) — the shape both the table-selection floor plan
/// and the reservation table picker render their tiles as. Self-contained
/// as a real [GridView], so it fits directly into a bounded region (e.g.
/// an `Expanded`) without overflowing, the way a bare [Column] of tiles
/// would.
class GridTileSkeleton extends StatelessWidget {
  const GridTileSkeleton({
    super.key,
    this.tileCount = 12,
    this.maxCrossAxisExtent = 160,
  });

  final int tileCount;
  final double maxCrossAxisExtent;

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      child: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: maxCrossAxisExtent,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1,
        ),
        itemCount: tileCount,
        itemBuilder: (context, index) => const _SkeletonTile(),
      ),
    );
  }
}

class _SkeletonTile extends StatelessWidget {
  const _SkeletonTile();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE0E0E0)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Bone.icon(size: 26),
          SizedBox(height: 8),
          Bone.text(width: 60, fontSize: 15),
          SizedBox(height: 4),
          Bone.text(width: 36, fontSize: 11),
        ],
      ),
    );
  }
}
