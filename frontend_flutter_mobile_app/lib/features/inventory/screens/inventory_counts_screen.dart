import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/services/printing/a4_report_pdf.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/quantity_input.dart';
import '../../../core/widgets/store_gate.dart';
import '../../pos/services/settings_service.dart';
import '../../pos/providers/product_provider.dart';
import '../models/inventory_models.dart';
import '../providers/inventory_provider.dart';
import '../utils/inventory_count_format.dart';
import '../../../core/widgets/admin_list_skeleton.dart';

/// Inventory Counts — today's stock take: start a count (snapshots every
/// active product's expected quantity), enter what was actually counted
/// per product, then post to apply the variances to stock.
class InventoryCountsScreen extends ConsumerStatefulWidget {
  const InventoryCountsScreen({super.key});

  @override
  ConsumerState<InventoryCountsScreen> createState() =>
      _InventoryCountsScreenState();
}

class _InventoryCountsScreenState extends ConsumerState<InventoryCountsScreen> {
  bool _hasLoadedOnce = false;
  bool _starting = false;
  bool _posting = false;
  bool _generatingPdf = false;

  @override
  void initState() {
    super.initState();
    // The count is loaded by the StoreGate once a store is selected (see _onStoreReady).
  }

  Future<void> _onStoreReady() async {
    await ref.read(inventoryCountProvider.notifier).load();
    if (mounted) setState(() => _hasLoadedOnce = true);
  }

  Future<void> _startCount() async {
    setState(() => _starting = true);
    try {
      await ref.read(inventoryCountProvider.notifier).startCount();
    } catch (e) {
      if (!mounted) return;
      final message = await describeStoreFailure(
        context,
        ref,
        e,
        fallback: context.l10n.inventoryCountsFailedToStart,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: PosTheme.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _editCount(InventoryCountItem item) async {
    if (!item.canEdit) return; // a POSTED line is final
    final countedBefore = item.countedStock;
    // The counted product's stock-unit rule (whole numbers only for e.g. a box); unknown product: no client-side rule.
    final allowsFraction = ref
            .read(productsProvider)
            .products
            .where((p) => p.id == item.productId)
            .firstOrNull
            ?.stockUnitAllowsFraction ??
        true;
    final ctl = TextEditingController(
      // Nothing is pre-filled for a line that has not been counted: the user
      // enters what is physically there (0 is a valid count).
      text: countedBefore == null ? '' : _fmt(countedBefore),
    );
    final notesCtl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        bool saving = false;
        String? error;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> save() async {
              final counted = double.tryParse(ctl.text.trim());
              final quantityIssue = checkQuantityText(ctl.text, allowsFraction: allowsFraction);
              if (quantityIssue != null && quantityIssue != QuantityIssue.empty && quantityIssue != QuantityIssue.invalid) {
                setDialogState(() => error = quantityIssueMessage(context, quantityIssue));
                return;
              }
              if (counted == null || counted < 0) {
                setDialogState(
                  () => error = context.l10n.inventoryCountsEnterValidQuantity,
                );
                return;
              }
              setDialogState(() {
                saving = true;
                error = null;
              });
              try {
                await ref
                    .read(inventoryCountProvider.notifier)
                    .recordEntry(
                      snapshotId: item.snapshotId!,
                      countedQuantity: counted,
                      notes: notesCtl.text.trim().isEmpty
                          ? null
                          : notesCtl.text.trim(),
                    );
                if (context.mounted) Navigator.of(dialogContext).pop();
              } catch (e) {
                if (!context.mounted) return;
                final message = await describeStoreFailure(
                  context,
                  ref,
                  e,
                  fallback: context.l10n.inventoryFailedToSave,
                );
                if (!context.mounted) return;
                setDialogState(() {
                  saving = false;
                  error = message;
                });
              }
            }

            return AlertDialog(
              title: Text(item.productName),
              content: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${context.l10n.inventoryCountSystemAtStart}: ${_fmt(item.snapshotStock)}',
                          style: const TextStyle(color: Colors.black54),
                        ),
                        const SizedBox(height: 4),
                        // The backend captures the system stock at the moment the count is saved; Flutter never sends it.
                        Text(
                          '${context.l10n.inventoryCountExpectedAtCount}: '
                          '${item.isCounted ? context.l10n.inventoryCountExpectedRecapturedOnSave : context.l10n.inventoryCountExpectedCapturedOnSave}',
                          style: const TextStyle(color: Colors.black54),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: ctl,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: context.l10n.inventoryCountsCountedQtyLabel,
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: quantityInputFormatters(allowsFraction: allowsFraction),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtl,
                      decoration: InputDecoration(
                        labelText: context.l10n.inventoryNotesLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        error!,
                        style: const TextStyle(color: PosTheme.errorRed),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(context.l10n.commonCancel.toUpperCase()),
                ),
                ElevatedButton(
                  onPressed: saving ? null : save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PosTheme.primaryGreen,
                    foregroundColor: Colors.white,
                  ),
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(context.l10n.commonSave.toUpperCase()),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _postCount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.inventoryCountsPostDialogTitle),
        content: Text(context.l10n.inventoryCountsPostDialogMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.commonCancel.toUpperCase()),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              context.l10n.inventoryCountsPostAction.toUpperCase(),
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _posting = true);
    try {
      await ref.read(inventoryCountProvider.notifier).post();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.inventoryCountsPostedSuccess),
            backgroundColor: PosTheme.successGreen,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      final message = await describeStoreFailure(
        context,
        ref,
        e,
        fallback: context.l10n.inventoryCountsFailedToPost,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: PosTheme.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  /// The physical walk-around count sheet: the system quantity at the start of the count is
  /// shown as reference (the on-screen count-entry dialog already shows it
  /// too — see _editCount above — so the sheet isn't hiding anything the
  /// app itself doesn't already reveal), with a blank "Counted" column to
  /// fill in by hand and a blank Notes column.
  Future<Uint8List?> _buildSheetPdf(
    InventoryCount? count,
    String snapshotDate,
  ) async {
    if (count == null) return null;
    final l10n = context.l10n;
    final company = await ref.read(settingsServiceProvider).getCompanyProfile();
    final rows = countSheetRows(count);

    return A4ReportPdf.build(
      title: l10n.inventoryCountPdfSheetTitle,
      subtitle: l10n.inventoryCountsForDate(snapshotDate),
      businessName: '${company['businessName'] ?? ''}',
      businessAddress: '${company['address'] ?? ''}',
      businessPhone: '${company['phone'] ?? ''}',
      columns: countSheetColumns(l10n),
      rows: rows,
      columnAlignments: const {1: pw.Alignment.centerRight},
      generatedAt: DateTime.now(),
      generatedLabel: l10n.reportPdfGeneratedLabel,
      pageLabel: l10n.reportPdfPageLabel,
    );
  }

  /// Reconciliation report. One row per line: the system quantity when the count
  /// started, the system quantity when it was physically counted, the count, the
  /// variance (counted - expected at count) and the variance actually applied to
  /// stock when posted - all straight from the backend, nothing recalculated here.
  /// A missing value is printed as "-", never as 0. Who counted / posted and when
  /// goes in the last column.
  Future<Uint8List?> _buildReportPdf(
    InventoryCount? count,
    String snapshotDate,
  ) async {
    if (count == null) return null;
    final l10n = context.l10n;
    final company = await ref.read(settingsServiceProvider).getCompanyProfile();

    return A4ReportPdf.build(
      title: l10n.inventoryCountPdfReportTitle,
      subtitle: l10n.inventoryCountsForDate(snapshotDate),
      businessName: '${company['businessName'] ?? ''}',
      businessAddress: '${company['address'] ?? ''}',
      businessPhone: '${company['phone'] ?? ''}',
      columns: countReportColumns(l10n),
      rows: countReportRows(count, l10n),
      columnAlignments: const {
        1: pw.Alignment.centerRight,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.centerRight,
        5: pw.Alignment.centerRight,
      },
      summary: countReportSummary(count, l10n),
      landscape: true,
      generatedAt: DateTime.now(),
      generatedLabel: l10n.reportPdfGeneratedLabel,
      pageLabel: l10n.reportPdfPageLabel,
    );
  }

  Future<void> _runPdfAction(
    Future<Uint8List?> Function() build,
    Future<void> Function(Uint8List bytes) action,
  ) async {
    if (_generatingPdf) return;
    setState(() => _generatingPdf = true);
    try {
      final bytes = await build();
      if (bytes == null) return;
      await action(bytes);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.l10n.printerPrintFailed}: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _generatingPdf = false);
    }
  }

  Future<void> _printSheet(InventoryCount? count, String snapshotDate) =>
      _runPdfAction(
        () => _buildSheetPdf(count, snapshotDate),
        (bytes) =>
            Printing.layoutPdf(onLayout: (_) => bytes, name: 'count_sheet'),
      );

  Future<void> _saveSheet(InventoryCount? count, String snapshotDate) =>
      _runPdfAction(
        () => _buildSheetPdf(count, snapshotDate),
        (bytes) => Printing.sharePdf(bytes: bytes, filename: 'count_sheet.pdf'),
      );

  Future<void> _printCountReport(InventoryCount? count, String snapshotDate) =>
      _runPdfAction(
        () => _buildReportPdf(count, snapshotDate),
        (bytes) =>
            Printing.layoutPdf(onLayout: (_) => bytes, name: 'count_report'),
      );

  Future<void> _saveCountReport(InventoryCount? count, String snapshotDate) =>
      _runPdfAction(
        () => _buildReportPdf(count, snapshotDate),
        (bytes) =>
            Printing.sharePdf(bytes: bytes, filename: 'count_report.pdf'),
      );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inventoryCountProvider);
    final notifier = ref.read(inventoryCountProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.inventoryCountsTitle),
        elevation: 0.5,
        actions: [
          if (_generatingPdf)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            PopupMenuButton<String>(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              tooltip: context.l10n.inventoryDocumentActionsTooltip,
              enabled: state.value != null,
              onSelected: (action) {
                final count = state.value;
                switch (action) {
                  case 'printSheet':
                    _printSheet(count, notifier.snapshotDate);
                    break;
                  case 'saveSheet':
                    _saveSheet(count, notifier.snapshotDate);
                    break;
                  case 'printReport':
                    _printCountReport(count, notifier.snapshotDate);
                    break;
                  case 'saveReport':
                    _saveCountReport(count, notifier.snapshotDate);
                    break;
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'printSheet',
                  child: Text(context.l10n.inventoryCountPdfPrintSheet),
                ),
                PopupMenuItem(
                  value: 'saveSheet',
                  child: Text(context.l10n.inventoryCountPdfSaveSheet),
                ),
                PopupMenuItem(
                  value: 'printReport',
                  child: Text(context.l10n.inventoryCountPdfPrintReport),
                ),
                PopupMenuItem(
                  value: 'saveReport',
                  child: Text(context.l10n.inventoryCountPdfSaveReport),
                ),
              ],
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.l10n.commonRefresh,
            onPressed: () => notifier.load(),
          ),
        ],
      ),
      body: StoreGate(
        onStoreReady: _onStoreReady,
        builder: (context, store) => SafeArea(
          child: state.when(
            data: (count) => _buildContent(count, notifier.snapshotDate),
            loading: () => _hasLoadedOnce
                ? _buildContent(null, notifier.snapshotDate)
                : const AdminListSkeletonBody(),
            error: (e, _) => _buildErrorState('$e'),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(InventoryCount? count, String snapshotDate) {
    final items = count?.items ?? const <InventoryCountItem>[];
    final status = count?.status ?? CountStatus.draft;

    return RefreshIndicator(
      onRefresh: () => ref.read(inventoryCountProvider.notifier).load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            color: Colors.white,
            elevation: 3,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 28, 14, 22),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.l10n.inventoryCountsForDate(snapshotDate),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _statusColor(
                                status,
                              ).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              status.label.toUpperCase(),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _statusColor(status),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (items.isEmpty)
                        ElevatedButton.icon(
                          onPressed: _starting ? null : _startCount,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: PosTheme.primaryGreen,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          icon: _starting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.playlist_add_check),
                          label: Text(
                            context.l10n.inventoryCountsStartCount
                                .toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        )
                      else if (count?.hasUnpostedCountedLines ?? false)
                        ElevatedButton.icon(
                          onPressed: _posting ? null : _postCount,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: PosTheme.warningAmber,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(140, 50),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          icon: _posting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_circle_outline),
                          label: Text(
                            context.l10n.inventoryCountsPostCountButton
                                .toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.playlist_add_check,
                            size: 44,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.l10n.inventoryCountsEmptyTitle,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: Colors.black54,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.l10n.inventoryCountsEmptySubtitle,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.black45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.l10n.navItems,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                        // Flexible: on a 360 dp phone this line is wider than what the
                        // "Items" label leaves free and used to overflow the row.
                        Flexible(
                          // Flexible + wrapping text: both lines stay inside a 360 dp phone.
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                countSummaryCountsLine(count!, context.l10n),
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Colors.black54,
                                ),
                              ),
                              Text(
                                countSummaryVarianceLine(count, context.l10n),
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  ...items.map(_buildRow),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _statusColor(CountStatus status) {
    switch (status) {
      case CountStatus.draft:
        return Colors.grey;
      case CountStatus.inProgress:
        return PosTheme.warningAmber;
      case CountStatus.completed:
        return PosTheme.successGreen;
      case CountStatus.cancelled:
        return PosTheme.errorRed;
    }
  }

  Widget _buildRow(InventoryCountItem item) {
    final l = context.l10n;
    final discrepancy =
        item.discrepancy; // null = not counted; 0 = counted and matching
    final expectedAtCount =
        item.expectedAtCount; // null = not counted yet (or a legacy line)
    final counted = item.countedStock;
    final stateLabel = item.isPosted
        ? 'POSTED'
        : item.isCounted
        ? 'COUNTED'
        : 'NOT COUNTED';
    final stateColor = item.isPosted
        ? PosTheme.successGreen
        : item.isCounted
        ? PosTheme.warningAmber
        : Colors.black45;
    final varianceColor = discrepancy == null
        ? Colors.black45
        : discrepancy == 0
        ? PosTheme.successGreen
        : PosTheme.errorRed;
    const small = TextStyle(fontSize: 12, color: Colors.black54);
    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 6,
          ),
          title: Text(
            item.productName,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Two different system quantities: the snapshot, and what the system held
              // when the physical count was submitted.
              Text(
                '${l.inventoryCountSystemAtStart}: ${_fmt(item.snapshotStock)} • '
                '${l.inventoryCountExpectedAtCount}: ${expectedAtCount == null ? '—' : _fmt(expectedAtCount)}',
                style: small,
              ),
              Text(
                '${l.inventoryCountPdfCountedLabel}: ${counted == null ? '—' : _fmt(counted)} • '
                '${l.inventoryCountPdfVarianceLabel}: ${_signed(discrepancy)} • '
                '${l.inventoryCountAppliedVariance}: ${_signed(item.appliedVariance)}',
                style: small,
              ),
              Text(
                '${l.inventoryCountCountedBy}: ${_text(item.countedBy)} • '
                '${l.inventoryCountCountedAt}: ${_when(item.countedAt)}',
                style: small,
              ),
              Text(
                '${l.inventoryCountPostedBy}: ${_text(item.postedBy)} • '
                '${l.inventoryCountPostedAt}: ${_when(item.postedAt)}',
                style: small,
              ),
              Text(
                stateLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: stateColor,
                ),
              ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: varianceColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _signed(discrepancy),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: varianceColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                // A posted line is final: shown, never editable.
                icon: Icon(
                  item.isPosted ? Icons.lock_outline : Icons.edit_outlined,
                  size: 20,
                ),
                tooltip: context.l10n.inventoryCountsEnterCountTooltip,
                onPressed: item.canEdit ? () => _editCount(item) : null,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  String _fmt(double v) => countFmt(v);
  String _text(String? v) => countText(v);
  String _when(DateTime? t) => countWhen(t);

  /// "—" for no value (not counted), "0" for zero, "+3" / "-2" otherwise.
  String _signed(double? v) => countSigned(v);

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.red),
            const SizedBox(height: 16),
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => ref.read(inventoryCountProvider.notifier).load(),
              child: Text(context.l10n.commonRetry.toUpperCase()),
            ),
          ],
        ),
      ),
    );
  }
}
