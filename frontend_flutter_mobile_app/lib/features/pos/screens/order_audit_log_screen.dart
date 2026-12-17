import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../reports/models/report_models.dart' show PageMeta;
import '../../reports/widgets/report_pagination_bar.dart';
import '../services/order_audit_log_service.dart';

/// Owner/manager-only "who placed this order" screen — see
/// OrderAuditLogService (backend) for why this exists separately from the
/// Receipts screen's Cashier field. Reached via Receipts → Order Audit
/// Log in the drawer (see _pos_drawer.dart's _receiptsExpansionMenu, which
/// hides that sub-item for non owner/manager roles).
class OrderAuditLogScreen extends ConsumerStatefulWidget {
  const OrderAuditLogScreen({super.key});

  @override
  ConsumerState<OrderAuditLogScreen> createState() =>
      _OrderAuditLogScreenState();
}

class _OrderAuditLogScreenState extends ConsumerState<OrderAuditLogScreen> {
  static const _pageSize = 20;

  final _searchCtl = TextEditingController();
  Timer? _debounce;

  int _page = 0;
  String _query = '';
  List<OrderAuditLogEntry> _rows = [];
  PageMeta _meta = PageMeta.empty;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final svc = ref.read(orderAuditLogServiceProvider);
      final data = await svc.search(q: _query, page: _page, size: _pageSize);
      setState(() {
        _rows = data.content;
        _meta = data.meta;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _changePage(int page) {
    setState(() => _page = page);
    _load();
  }

  /// Debounced so typing doesn't fire a request per keystroke — this hits
  /// the server (unlike Receipts' client-side search), since the list is
  /// paginated server-side and a query must apply across every page, not
  /// just whatever's currently loaded.
  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      setState(() {
        _query = value.trim();
        _page = 0;
      });
      _load();
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchCtl.clear();
    setState(() {
      _query = '';
      _page = 0;
    });
    _load();
  }

  String _sourceLabel(String source) {
    switch (source) {
      case 'WAITER_APP':
        return context.l10n.orderAuditLogSourceWaiterApp;
      case 'POS_APP':
        return context.l10n.orderAuditLogSourcePosApp;
      default:
        return source;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.orderAuditLogScreenTitle),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _load,
            tooltip: context.l10n.commonRefresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildSearchBar(),
            const SizedBox(height: 12),
            if (_loading)
              const _AuditLogSkeleton()
            else if (_error != null)
              _errorView()
            else
              _buildContent(),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return TextField(
      controller: _searchCtl,
      onChanged: _onSearchChanged,
      decoration: InputDecoration(
        hintText: context.l10n.orderAuditLogSearchHint,
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _searchCtl.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: _clearSearch,
              )
            : null,
        filled: true,
        fillColor: PosTheme.backgroundPage,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          borderSide: BorderSide.none,
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
      ),
    );
  }

  Widget _errorView() => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.error_outline, size: 48, color: PosTheme.errorRed),
        const SizedBox(height: 12),
        Text(
          _error!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: PosTheme.errorRed),
        ),
        const SizedBox(height: 16),
        ElevatedButton(onPressed: _load, child: Text(context.l10n.commonRetry)),
      ],
    ),
  );

  Widget _buildContent() {
    if (_rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            context.l10n.orderAuditLogEmpty,
            style: const TextStyle(color: PosTheme.textHint),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ..._rows.map(_entryCard),
        ReportPaginationBar(meta: _meta, onPageChange: _changePage),
      ],
    );
  }

  Widget _entryCard(OrderAuditLogEntry entry) {
    final createdAt = entry.createdAt;
    final dateTimeLabel = createdAt == null
        ? ''
        : '${formatReceiptDate(createdAt)} ${formatReceiptTime(createdAt)}';

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: PosTheme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    // Invoice No. (Sale.saleNumber, "TKT-2026-XXXXX") is the
                    // number staff already know from receipts/bills — prefer
                    // it over ticketNumber, which is the dining session's
                    // own table-level code ("TK-2026-XXXXX", shared by every
                    // order on that table) and only set for table orders in
                    // the first place.
                    entry.saleNumber ??
                        entry.ticketNumber ??
                        '#${entry.saleId}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: PosTheme.textPrimary,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: PosTheme.primaryGreen.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _sourceLabel(entry.source),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: PosTheme.primaryGreen,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              entry.actorFullName,
              style: const TextStyle(
                fontWeight: FontWeight.w500,
                color: PosTheme.textPrimary,
              ),
            ),
            Text(
              entry.actorEmail,
              style: const TextStyle(fontSize: 12, color: PosTheme.textHint),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                if (entry.tableNumber != null) ...[
                  Text(
                    entry.tableNumber!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: PosTheme.textHint,
                    ),
                  ),
                  const Spacer(),
                ] else
                  const Spacer(),
                Text(
                  dateTimeLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    color: PosTheme.textHint,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bone-shaped stand-in for [_OrderAuditLogScreenState._entryCard] — no
/// leading avatar (unlike the CircleAvatar-fronted admin list rows
/// elsewhere), just a title+source-badge row, actor name/email, and a
/// table/date footer row — shown while the log is loading.
class _AuditLogSkeleton extends StatelessWidget {
  const _AuditLogSkeleton();

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      child: Column(
        children: List.generate(6, (_) => const _SkeletonAuditLogCard()),
      ),
    );
  }
}

class _SkeletonAuditLogCard extends StatelessWidget {
  const _SkeletonAuditLogCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: PosTheme.dividerColor),
      ),
      child: const Padding(
        padding: EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Bone.text(width: 120, fontSize: 15)),
                SizedBox(width: 8),
                Bone(
                  width: 70,
                  height: 22,
                  borderRadius: BorderRadius.all(Radius.circular(6)),
                ),
              ],
            ),
            SizedBox(height: 8),
            Bone.text(width: 140),
            SizedBox(height: 4),
            Bone.text(width: 160, fontSize: 12),
            SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Bone.text(width: 40, fontSize: 12),
                Bone.text(width: 90, fontSize: 12),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
