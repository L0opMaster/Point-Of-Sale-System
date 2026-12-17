import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/l10n_extensions.dart';
import '../services/sale_service.dart';
import 'receipts_page.dart' show SaleCard;

/// Opened from Sales Summary → Daily Breakdown: every sale created on [day].
///
/// Deliberately separate from the Receipts tab ([ReceiptsPage]) and its
/// `receiptProvider` — this screen keeps its own list in local state, so
/// opening a day can never change what the Receipts tab shows.
class DayReceiptsPage extends ConsumerStatefulWidget {
  const DayReceiptsPage({super.key, required this.day});

  final DateTime day;

  @override
  ConsumerState<DayReceiptsPage> createState() => _DayReceiptsPageState();
}

class _DayReceiptsPageState extends ConsumerState<DayReceiptsPage> {
  List<SaleResponse> _sales = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    // The day's local midnight to the next local midnight (exclusive), same
    // range ReceiptNotifier.loadSalesForDate uses.
    final from = DateTime(widget.day.year, widget.day.month, widget.day.day);
    final to = from.add(const Duration(days: 1));
    try {
      final sales = await ref
          .read(saleServiceProvider)
          .listSales(dateFrom: from, dateTo: to);
      if (!mounted) return;
      setState(() {
        _sales = sales;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final d = widget.day;
    final title =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _sales.isEmpty
                  ? ListView(
                      children: [
                        const SizedBox(height: 120),
                        Center(
                          child: Text(_error ?? l10n.receiptsScreenEmptyTitle),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _sales.length,
                      itemBuilder: (_, i) => SaleCard(sale: _sales[i]),
                    ),
            ),
    );
  }
}
