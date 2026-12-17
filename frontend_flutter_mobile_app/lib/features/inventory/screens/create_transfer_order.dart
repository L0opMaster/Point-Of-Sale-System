import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/quantity_input.dart';
import '../../pos/models/product_models.dart';
import '../../pos/providers/product_provider.dart';
import '../models/inventory_models.dart';
import '../models/transfer_destination.dart';
import '../providers/inventory_provider.dart';

class _DraftLine {
  Product? product;
  final TextEditingController qtyCtl = TextEditingController(text: '1');
}

class CreateTransferOrder extends ConsumerStatefulWidget {
  const CreateTransferOrder({super.key});

  @override
  ConsumerState<CreateTransferOrder> createState() =>
      _CreateTransferOrderState();
}

class _CreateTransferOrderState extends ConsumerState<CreateTransferOrder> {
  final _notesCtl = TextEditingController();
  int? _fromStoreId;
  int? _toStoreId;
  final List<_DraftLine> _lines = [_DraftLine()];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // The SOURCE picker lists only the user's permitted stores and defaults to the selected one; the backend
    // authorizes the source store again. The DESTINATION picker lists every store a transfer can send to
    // (GET /api/stores/destinations: id + name) - it need not be one of the user's stores.
    _fromStoreId = ref.read(selectedStoreIdProvider);
    Future.microtask(() async {
      await ref.read(productsProvider.notifier).loadProducts();
    });
  }

  bool _isPermitted(int? id) =>
      id != null &&
      ref.read(storeContextProvider).stores.any((s) => s.id == id);

  bool _isDestination(int? id) =>
      id != null &&
      (ref.read(transferDestinationsProvider).valueOrNull ?? const []).any(
        (d) => d.id == id,
      );

  @override
  void dispose() {
    _notesCtl.dispose();
    for (final line in _lines) {
      line.qtyCtl.dispose();
    }
    super.dispose();
  }

  void _addLine() => setState(() => _lines.add(_DraftLine()));

  void _removeLine(int index) {
    setState(() {
      _lines[index].qtyCtl.dispose();
      _lines.removeAt(index);
    });
  }

  Future<void> _save() async {
    if (!_isPermitted(_fromStoreId) || !_isDestination(_toStoreId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.createTransferOrderSelectBothStores),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }
    if (_fromStoreId == _toStoreId) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.createTransferOrderStoresMustDiffer),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }

    final validLines = <TransferOrderLine>[];
    for (final line in _lines) {
      final product = line.product;
      if (product == null) continue;
      final issue = checkQuantityText(
        line.qtyCtl.text,
        allowsFraction: product.stockUnitAllowsFraction,
        requirePositive: true,
      );
      if (issue != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${product.localizedName(ref.read(appLanguageProvider))}: ${quantityIssueMessage(context, issue)}',
            ),
            backgroundColor: PosTheme.errorRed,
          ),
        );
        return;
      }
      validLines.add(
        TransferOrderLine(
          productId: product.id,
          quantity: double.parse(line.qtyCtl.text.trim()),
        ),
      );
    }
    if (validLines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.inventoryLinesAddAtLeastOne),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await ref
          .read(transferOrdersProvider.notifier)
          .createOrder(
            TransferOrder(
              fromStoreId: _fromStoreId!,
              toStoreId: _toStoreId!,
              notes: _notesCtl.text.trim().isEmpty
                  ? null
                  : _notesCtl.text.trim(),
              lines: validLines,
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.createTransferOrderCreated),
          backgroundColor: PosTheme.successGreen,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.inventoryFailedToSave('$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The stores may finish loading after this form opened: default the source to the selected one then.
    ref.listen<int?>(selectedStoreIdProvider, (_, next) {
      if (_fromStoreId == null && next != null) {
        setState(() => _fromStoreId = next);
      }
    });
    final stores = ref.watch(storeContextProvider).stores;
    final products = ref.watch(productsProvider).products;
    final lang = ref.watch(appLanguageProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.createTransferOrderTitle),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(context.l10n.commonSave),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: ValueKey(
                    'from-store-${stores.any((s) => s.id == _fromStoreId) ? _fromStoreId : null}',
                  ),
                  isExpanded: true,
                  initialValue: stores.any((s) => s.id == _fromStoreId)
                      ? _fromStoreId
                      : null,
                  decoration: InputDecoration(
                    labelText: context.l10n.createTransferOrderFromStore,
                    border: const OutlineInputBorder(),
                  ),
                  items: stores
                      .map(
                        (s) =>
                            DropdownMenuItem(value: s.id, child: Text(s.name)),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _fromStoreId = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: _buildDestinationPicker()),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _notesCtl,
            decoration: InputDecoration(
              labelText: context.l10n.inventoryNotesLabel,
              border: const OutlineInputBorder(),
            ),
            maxLines: 2,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                context.l10n.inventoryLinesLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _addLine,
                icon: const Icon(Icons.add, size: 18),
                label: Text(context.l10n.inventoryAddLine),
              ),
            ],
          ),
          const Divider(),
          for (int i = 0; i < _lines.length; i++)
            _buildLineRow(i, products, lang),
        ],
      ),
    );
  }

  /// The "To store" picker: its own list (see [transferDestinationsProvider]), with a visible state for loading, an
  /// empty list, a refusal (403) and any other failure (with a retry).
  Widget _buildDestinationPicker() {
    final l10n = context.l10n;
    final destinations = ref.watch(transferDestinationsProvider);
    InputDecoration decoration({
      String? helper,
      String? error,
      Widget? suffix,
    }) => InputDecoration(
      labelText: l10n.createTransferOrderToStore,
      border: const OutlineInputBorder(),
      helperText: helper,
      helperMaxLines: 3,
      errorText: error,
      errorMaxLines: 3,
      suffixIcon: suffix,
    );

    return destinations.when(
      loading: () => DropdownButtonFormField<int>(
        key: const ValueKey('to-store-loading'),
        isExpanded: true,
        items: const [],
        onChanged: null,
        decoration: decoration(
          helper: l10n.createTransferOrderDestinationsLoading,
          suffix: const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ),
      error: (error, _) {
        final forbidden = error is ApiException && error.statusCode == 403;
        return DropdownButtonFormField<int>(
          key: ValueKey(forbidden ? 'to-store-forbidden' : 'to-store-error'),
          isExpanded: true,
          items: const [],
          onChanged: null,
          decoration: decoration(
            error: forbidden
                ? l10n.createTransferOrderDestinationsForbidden
                : l10n.createTransferOrderDestinationsError,
            // A refusal is not fixed by asking again; a network / server failure might be.
            suffix: forbidden
                ? null
                : IconButton(
                    tooltip: l10n.commonRetry,
                    icon: const Icon(Icons.refresh),
                    onPressed: () =>
                        ref.invalidate(transferDestinationsProvider),
                  ),
          ),
        );
      },
      data: (list) {
        if (list.isEmpty) {
          return DropdownButtonFormField<int>(
            key: const ValueKey('to-store-empty'),
            isExpanded: true,
            items: const [],
            onChanged: null,
            decoration: decoration(
              helper: l10n.createTransferOrderDestinationsEmpty,
            ),
          );
        }
        final selected = list.any((d) => d.id == _toStoreId)
            ? _toStoreId
            : null;
        return DropdownButtonFormField<int>(
          key: ValueKey('to-store-$selected'),
          isExpanded: true,
          initialValue: selected,
          decoration: decoration(),
          items: [
            for (final TransferDestination d in list)
              DropdownMenuItem(value: d.id, child: Text(d.name)),
          ],
          onChanged: (v) => setState(() => _toStoreId = v),
        );
      },
    );
  }

  Widget _buildLineRow(int index, List<Product> products, AppLanguage lang) {
    final line = _lines[index];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<Product>(
              initialValue: line.product,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.l10n.inventoryProductLabel,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              items: products
                  .map(
                    (p) => DropdownMenuItem(
                      value: p,
                      child: Text(
                        p.localizedName(lang),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => line.product = value),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: line.qtyCtl,
              decoration: InputDecoration(
                labelText: context.l10n.cartQty,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: quantityInputFormatters(
                allowsFraction: line.product?.stockUnitAllowsFraction ?? true,
              ),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) => validateQuantityField(
                context,
                v,
                allowsFraction: line.product?.stockUnitAllowsFraction ?? true,
                requirePositive: true,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: PosTheme.errorRed),
            onPressed: _lines.length > 1 ? () => _removeLine(index) : null,
          ),
        ],
      ),
    );
  }
}
