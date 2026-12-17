import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Shimmering placeholder for the "Card of avatar + title/subtitle +
/// trailing value/status-pill" row shape shared by every admin CRUD list
/// screen in the app — Items, Customers, Tables, Employees, and every
/// Inventory list (Purchase Orders, Suppliers, Stock Adjustments, etc.) all
/// render their loaded rows this same way, so one shared skeleton stands in
/// for all of them instead of a bespoke one per screen.
///
/// Drop directly where a screen's own `_buildNoResults(loading: true)` (or
/// equivalent) currently returns a bare spinner — this is meant to sit
/// inside that screen's own `Card`, alongside its own toolbar/header, same
/// as [AdminListSkeletonBody] does for the whole-page case.
class AdminListSkeleton extends StatelessWidget {
  const AdminListSkeleton({super.key, this.rowCount = 6});

  final int rowCount;

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      child: Column(
        children: List.generate(rowCount, (_) => const _SkeletonListRow()),
      ),
    );
  }
}

class _SkeletonListRow extends StatelessWidget {
  const _SkeletonListRow();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          child: Row(
            children: [
              Bone.circle(size: 44),
              SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Bone.text(width: 140, fontSize: 15),
                    SizedBox(height: 6),
                    Bone.text(width: 100, fontSize: 13),
                  ],
                ),
              ),
              Bone.text(width: 60, fontSize: 14),
              SizedBox(width: 12),
              Bone(
                width: 70,
                height: 24,
                borderRadius: BorderRadius.all(Radius.circular(20)),
              ),
            ],
          ),
        ),
        Divider(height: 1),
      ],
    );
  }
}

/// [AdminListSkeleton], wrapped in its own scrollable `ListView` with
/// standard admin-list padding and Card chrome — for a screen's very first
/// load, where the loading branch fills the whole `body:`/`state.when(
/// loading:)` with nothing else (toolbar, filters) mounted around it yet.
class AdminListSkeletonBody extends StatelessWidget {
  const AdminListSkeletonBody({super.key, this.rowCount = 6});

  final int rowCount;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(28),
      children: [
        Card(
          color: Colors.white,
          elevation: 3,
          child: AdminListSkeleton(rowCount: rowCount),
        ),
      ],
    );
  }
}
