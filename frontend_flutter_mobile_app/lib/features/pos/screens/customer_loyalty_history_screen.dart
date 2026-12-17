import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/scroll_to_top_button.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/loyalty_models.dart';
import '../services/loyalty_service.dart';
import '../widgets/loyalty_reward_banner.dart';

/// A customer's points ledger, with their progress toward every reward on
/// top — opened from the customer detail screen's loyalty card, which only
/// has room for the single nearest reward.
///
/// The ledger pages like the POS catalog. [history] is the first page (the
/// detail screen already fetched it, so opening this costs no extra request)
/// and, when a [customerId] is given, the next pages load as the list is
/// scrolled. Without a [customerId] there is nowhere to fetch more from, so
/// [history] is shown as given. The rewards collapse to the first few with a
/// See all / Hide toggle.
class CustomerLoyaltyHistoryScreen extends ConsumerStatefulWidget {
  final String customerName;
  final int points;

  /// Newest first, as the backend returns it.
  final List<PointsTransaction> history;

  /// Lets this screen page through the rest of the ledger.
  final int? customerId;

  const CustomerLoyaltyHistoryScreen({
    super.key,
    required this.customerName,
    required this.points,
    required this.history,
    this.customerId,
  });

  @override
  ConsumerState<CustomerLoyaltyHistoryScreen> createState() =>
      _CustomerLoyaltyHistoryScreenState();
}

class _CustomerLoyaltyHistoryScreenState
    extends ConsumerState<CustomerLoyaltyHistoryScreen> {
  /// Rewards shown while the section is collapsed ("See all" shows the rest).
  static const int _rewardsCollapsedCount = 3;

  final ScrollController _scrollController = ScrollController();
  bool _showAllRewards = false;

  late List<PointsTransaction> _history = widget.history;
  int _page = 0;
  // A full first page means there may be more; a short one is the whole
  // ledger. Nothing to fetch from without a customer id.
  late bool _hasMore =
      widget.customerId != null &&
      widget.history.length == kPointsHistoryPageSize;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadMoreIfShort();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Loads the next page when scrolled within 200px of the bottom — same
  /// trigger the POS product grid uses.
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) _loadMore();
  }

  /// A page that doesn't overflow the viewport leaves nothing to scroll, so
  /// no scroll event would ever ask for the next one. Check once layout is
  /// done and keep going until the list overflows or runs out.
  void _loadMoreIfShort() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScroll();
    });
  }

  Future<void> _loadMore() async {
    final customerId = widget.customerId;
    if (customerId == null || _loadingMore || !_hasMore) return;
    final nextPage = _page + 1;
    setState(() => _loadingMore = true);
    try {
      final rows = await ref
          .read(loyaltyServiceProvider)
          .getPointsHistoryPage(
            customerId,
            page: nextPage,
            size: kPointsHistoryPageSize,
          );
      if (!mounted) return;
      // A row landing while the list is scrolled shifts every later page by
      // one, so a page can repeat the previous page's last row.
      final known = _history.map((tx) => tx.id).toSet();
      setState(() {
        _history = [..._history, ...rows.where((tx) => !known.contains(tx.id))];
        _page = nextPage;
        _loadingMore = false;
        _hasMore = rows.length == kPointsHistoryPageSize;
      });
      _loadMoreIfShort();
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final rewards =
        ref
            .watch(rewardsProvider)
            .maybeWhen(data: (r) => r, orElse: () => const <Reward>[])
            .where((r) => r.active)
            .toList()
          ..sort((a, b) => a.pointsCost.compareTo(b.pointsCost));
    // Collapsed by default to the first few; "See all" / "Hide" toggles the
    // rest. No button when there's nothing more to show.
    final canCollapse = rewards.length > _rewardsCollapsedCount;
    final shownRewards = canCollapse && !_showAllRewards
        ? rewards.take(_rewardsCollapsedCount).toList()
        : rewards;
    final points = widget.points;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${l10n.customerManagementLoyaltyHistoryTitle} · ${widget.customerName}',
          overflow: TextOverflow.ellipsis,
        ),
      ),
      floatingActionButton: ScrollToTopButton(controller: _scrollController),
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _BalanceCard(points: points),
                if (rewards.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _SectionTitle(
                          l10n.customerManagementLoyaltyRewardsSection,
                        ),
                      ),
                      if (canCollapse)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => setState(
                            () => _showAllRewards = !_showAllRewards,
                          ),
                          child: Text(
                            _showAllRewards
                                ? l10n.commonHide
                                : l10n.commonSeeAll,
                          ),
                        ),
                    ],
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    alignment: Alignment.topCenter,
                    child: Column(
                      children: [
                        for (final reward in shownRewards) ...[
                          const SizedBox(height: 10),
                          LoyaltyRewardBanner(
                            progress: RewardProgress(
                              reward: reward,
                              points: points,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                _SectionTitle(l10n.customerManagementLoyaltyHistorySection),
                const SizedBox(height: 10),
                if (_history.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        l10n.customerManagementLoyaltyNoActivity,
                        style: TextStyle(color: PosTheme.textHintOf(context)),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          // Lazy: a long-standing regular can have hundreds of ledger rows.
          // While more pages exist the last item is a spinner — built (and
          // animating) only once you scroll near the end, unlike a
          // SliverToBoxAdapter child, which is always built.
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.separated(
              itemCount: _history.length + (_hasMore ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) => i < _history.length
                  ? _HistoryRow(tx: _history[i])
                  : const _LoadMoreSpinner(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Spinner at the bottom of a paged list while more rows remain.
class _LoadMoreSpinner extends StatelessWidget {
  const _LoadMoreSpinner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: PosTheme.primaryGreen,
          ),
        ),
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  final int points;

  const _BalanceCard({required this.points});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        side: BorderSide(color: PosTheme.borderColorOf(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.stars_rounded, size: 22, color: PosTheme.primaryGreen),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.l10n.customerManagementLoyaltyBalanceLabel,
                style: TextStyle(
                  fontSize: 14,
                  color: PosTheme.textSecondaryOf(context),
                ),
              ),
            ),
            Text(
              '$points',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 22,
                color: PosTheme.primaryGreenDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
  );
}

class _HistoryRow extends StatelessWidget {
  final PointsTransaction tx;

  const _HistoryRow({required this.tx});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final positive = tx.points >= 0;
    final accent = positive ? PosTheme.successGreen : PosTheme.errorRed;
    final created = tx.createdAt;
    final note = tx.note?.trim();
    final secondary = TextStyle(
      fontSize: 12,
      color: PosTheme.textSecondaryOf(context),
    );

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        side: BorderSide(color: PosTheme.borderColorOf(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                positive ? Icons.add : Icons.remove,
                size: 18,
                color: accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pointsTransactionLabel(l10n, tx.type),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (created != null)
                    Text(_formatDateTime(created), style: secondary),
                  if (note != null && note.isNotEmpty)
                    Text(note, style: secondary),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${positive ? '+' : ''}${tx.points}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                Text(
                  l10n.customerManagementLoyaltyBalanceAfter(
                    '${tx.balanceAfter}',
                  ),
                  style: secondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ledger row title for a backend transaction type — EARN / REDEEM / ADJUST
/// plus their *_REVERSE counterparts written when a sale is refunded.
/// Unknown types (a newer backend) show as their raw code.
String pointsTransactionLabel(AppLocalizations l10n, String type) =>
    switch (type) {
      'EARN' => l10n.customerManagementLoyaltyTxEarned,
      'REDEEM' => l10n.customerManagementLoyaltyTxRedeemed,
      'ADJUST' => l10n.customerManagementLoyaltyTxAdjusted,
      'EARN_REVERSE' => l10n.customerManagementLoyaltyTxEarnReverse,
      'REDEEM_REVERSE' => l10n.customerManagementLoyaltyTxRedeemReverse,
      _ => type,
    };

String _formatDateTime(DateTime dt) {
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '${formatReceiptDate(dt)} · $hh:$mm';
}
