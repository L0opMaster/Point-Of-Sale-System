import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/dining_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/table_models.dart';
import '../services/printing/table_qr_pdf.dart';
import '../services/table_service.dart';
import '../../../core/widgets/dialog_header.dart';

/// "Generate QR" screen for a single table — reached from
/// `table_management_screen.dart`'s per-row QR action. Lazily creates (or
/// fetches) the table's QR self-order token, shows a print-preview card
/// (business name, table name/section, QR code, bilingual "Scan to Order"),
/// and offers Print / Share PDF / Regenerate.
///
/// The QR encodes `{menuBaseUrl}/table/{qrToken}` — a real URL any phone
/// camera opens directly on the (separate) customer ordering web app, no
/// in-app scanning needed.
class TableQrScreen extends ConsumerStatefulWidget {
  const TableQrScreen({super.key, required this.table});

  final RestaurantTable table;

  @override
  ConsumerState<TableQrScreen> createState() => _TableQrScreenState();
}

class _TableQrScreenState extends ConsumerState<TableQrScreen> {
  bool _loading = true;
  bool _regenerating = false;
  String? _error;
  String? _qrToken;

  @override
  void initState() {
    super.initState();
    // The admin may have just set/changed menuBaseUrl in Settings — refetch
    // instead of trusting whatever company profile was cached earlier this
    // app session (see core/providers/company_provider.dart). Deferred to a
    // microtask because ref.invalidate() can't run until initState() returns.
    Future.microtask(() {
      ref.invalidate(companyProfileProvider);
      _loadToken();
    });
  }

  /// POST /api/tables/{id}/qr-token — lazily creates a token if the table
  /// doesn't have one yet, otherwise returns the existing one. Safe to call
  /// every time this screen opens.
  Future<void> _loadToken() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(tableServiceProvider)
          .getOrCreateQrToken(widget.table.id);
      if (!mounted) return;
      setState(() {
        _qrToken = response['qrToken'] as String?;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// POST /api/tables/{id}/qr-token/regenerate — always issues a brand-new
  /// token, permanently invalidating whatever QR was printed before. Only
  /// runs after the user confirms the warning dialog.
  Future<void> _regenerate() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        title: Text(dialogContext.l10n.tableQrRegenerateConfirmTitle),
        content: Text(dialogContext.l10n.tableQrRegenerateConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.commonCancel.toUpperCase()),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              dialogContext.l10n.tableQrRegenerateConfirmButton.toUpperCase(),
              style: const TextStyle(color: PosTheme.errorRed),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _regenerating = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final response = await ref
          .read(tableServiceProvider)
          .regenerateQrToken(widget.table.id);
      if (!mounted) return;
      setState(() {
        _qrToken = response['qrToken'] as String?;
        _regenerating = false;
      });
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.tableQrRegenerateSuccess)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _regenerating = false);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.tableQrRegenerateFailed('$e'))),
      );
    }
  }

  /// `{menuBaseUrl}/table/{qrToken}`, guarding against a double slash when
  /// [menuBaseUrl] already ends with one. Returns null while either half is
  /// missing (token not loaded yet, or menuBaseUrl unset).
  String? _buildQrUrl(String? menuBaseUrl) {
    final token = _qrToken;
    if (token == null || token.isEmpty) return null;
    final base = menuBaseUrl?.trim();
    if (base == null || base.isEmpty) return null;
    final normalizedBase =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return '$normalizedBase/table/$token';
  }

  Future<Uint8List> _buildPdfBytes({
    required String qrData,
    required String? businessName,
  }) {
    return TableQrPdf.build(
      qrData: qrData,
      businessName: businessName,
      tableDisplayName: widget.table.displayName,
      section: widget.table.section,
      scanToOrderLabelEn: context.l10n.tableQrScanToOrderEn,
      scanToOrderLabelKm: context.l10n.tableQrScanToOrderKm,
    );
  }

  Future<void> _print(String qrData, String? businessName) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      final bytes =
          await _buildPdfBytes(qrData: qrData, businessName: businessName);
      await Printing.layoutPdf(
        onLayout: (_) => bytes,
        name: 'table_qr_${widget.table.tableNumber}',
      );
    } catch (e) {
      if (!mounted) return;
      messenger
          .showSnackBar(SnackBar(content: Text(l10n.tableQrPrintFailed('$e'))));
    }
  }

  Future<void> _sharePdf(String qrData, String? businessName) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      final bytes =
          await _buildPdfBytes(qrData: qrData, businessName: businessName);
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'table_qr_${widget.table.tableNumber}.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      messenger
          .showSnackBar(SnackBar(content: Text(l10n.tableQrPrintFailed('$e'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final companyAsync = ref.watch(companyProfileProvider);

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.tableQrScreenTitle)),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _buildErrorState(_error!)
                : companyAsync.when(
                    data: _buildContent,
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => _buildErrorState('$e'),
                  ),
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 56, color: PosTheme.errorRed),
            const SizedBox(height: 16),
            Text(context.l10n.tableQrLoadFailed(error),
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _loadToken,
              child: Text(context.l10n.commonRetry.toUpperCase()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(Map<String, dynamic> company) {
    final businessName = (company['businessName'] as String?)?.trim();
    final menuBaseUrl = (company['menuBaseUrl'] as String?)?.trim();
    final qrUrl = _buildQrUrl(menuBaseUrl);

    if (qrUrl == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.link_off, size: 56, color: Colors.grey.shade400),
              const SizedBox(height: 16),
              Text(
                context.l10n.tableQrMenuUrlNotConfigured,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Colors.black54),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            children: [
              _TableQrCard(
                businessName: businessName,
                table: widget.table,
                qrData: qrUrl,
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _print(qrUrl, businessName),
                      icon: const Icon(Icons.print_outlined),
                      label:
                          Text(context.l10n.tableQrPrintButton.toUpperCase()),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: PosTheme.primaryGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 48),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _sharePdf(qrUrl, businessName),
                      icon: const Icon(Icons.share_outlined),
                      label: Text(
                          context.l10n.tableQrSharePdfButton.toUpperCase()),
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48)),
                    ),
                  ),
                ],
              ),
              // regenerating invalidates the printed code: its own permission (DINING_TABLES_QR_REGENERATE, or the legacy table permissions)
              if (DiningAccess.canRegenerateTableQr(ref.watch(currentUserProvider))) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('table-qr-regenerate'),
                  onPressed: _regenerating ? null : _regenerate,
                  icon: _regenerating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                  label:
                      Text(context.l10n.tableQrRegenerateButton.toUpperCase()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PosTheme.errorRed,
                    side: const BorderSide(color: PosTheme.errorRed),
                    minimumSize: const Size(0, 48),
                  ),
                ),
              ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// On-screen preview of the printable QR card. Styled the same way
/// `pairing_qr_section.dart`'s dialogs render their QR (white background,
/// bordered container, `QrErrorCorrectLevel.M`) so QR presentation stays
/// visually consistent across the app.
class _TableQrCard extends StatelessWidget {
  const _TableQrCard({
    required this.businessName,
    required this.table,
    required this.qrData,
  });

  final String? businessName;
  final RestaurantTable table;
  final String qrData;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 3,
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: Column(
          children: [
            if (businessName != null && businessName!.isNotEmpty) ...[
              Text(
                businessName!,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              table.displayName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            if (table.section != null && table.section!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                table.section!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
            ],
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(8),
              ),
              child: QrImageView(
                data: qrData,
                size: 200,
                // Level Q (25%) so printed table cards still scan when
                // scratched/wiped/partially covered in real use. Level M
                // (15%) is fine for on-screen scans but risks failure on
                // worn printed cards.
                errorCorrectionLevel: QrErrorCorrectLevel.Q,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              context.l10n.tableQrScanToOrderEn,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              context.l10n.tableQrScanToOrderKm,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
