import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/catalog_access.dart';
import '../../../core/models/auth_models.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../models/discount_models.dart';
import '../services/discount_service.dart';
import '../../../core/widgets/dialog_header.dart';

/// OWNER/MANAGER-facing CRUD screen for the named discount catalog — see
/// `_pos_drawer.dart`'s `_itemsExpansionMenu` doc comment for the role gate
/// that keeps this tile (and the backend endpoints behind it) hidden from
/// everyone else. Modeled on `rewards_management_screen.dart`: a plain list
/// with a quick-toggle Switch plus a full add/edit dialog, no pagination —
/// a discount catalog is expected to stay small. Unlike rewards, a discount
/// can also be deleted outright (no other row references one yet).
class DiscountManagementScreen extends ConsumerStatefulWidget {
  const DiscountManagementScreen({super.key});

  @override
  ConsumerState<DiscountManagementScreen> createState() =>
      _DiscountManagementScreenState();
}

class _DiscountManagementScreenState
    extends ConsumerState<DiscountManagementScreen> {
  Future<void> _refresh() async {
    ref.invalidate(discountsProvider);
    // discountsProvider is a plain FutureProvider — invalidating starts the
    // refetch, but RefreshIndicator needs something to await so it doesn't
    // just spin forever.
    await ref.read(discountsProvider.future);
  }

  Future<void> _openCreateDiscount() async {
    final saved = await _showDiscountDialog(context);
    if (saved == true && mounted) await _refresh();
  }

  Future<void> _openEditDiscount(Discount discount) async {
    final saved = await _showDiscountDialog(context, discount: discount);
    if (saved == true && mounted) await _refresh();
  }

  /// Quick active/inactive flip straight from the list row, without opening
  /// the full dialog — sends every other field back unchanged.
  Future<void> _toggleActive(Discount discount, bool active) async {
    final l10n = context.l10n;
    try {
      await ref.read(discountServiceProvider).updateDiscount(discount.id, {
        'nameEn': discount.nameEn,
        'nameKm': discount.nameKm,
        'discountType': discount.discountType,
        'discountValue': discount.discountValue,
        'active': active,
      });
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.discountManagementSaveFailed(
              e is ApiException ? e.message : '$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  Future<void> _confirmAndDelete(Discount discount) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        title: Text(l10n.discountManagementDeleteTitle),
        content: Text(l10n.discountManagementDeleteMessage(discount.nameEn)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.commonDelete,
                style: const TextStyle(color: PosTheme.errorRed)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(discountServiceProvider).deleteDiscount(discount.id);
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.discountManagementDeleteFailed(
              e is ApiException ? e.message : '$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  /// Add/edit dialog — returns true once a save actually succeeded, so the
  /// caller knows to refresh the list; null/false means cancelled.
  Future<bool?> _showDiscountDialog(BuildContext context,
      {Discount? discount}) {
    return showDialog<bool>(
      context: context,
      builder: (_) => _DiscountFormDialog(discount: discount),
    );
  }

  User? _user;

  /// May the signed-in user press this action's button? (see CatalogAccess)
  bool _can(String action) => CatalogAccess.can(_user, action);

  @override
  Widget build(BuildContext context) {
    _user = ref.watch(currentUserProvider);
    final l10n = context.l10n;
    final discountsAsync = ref.watch(discountsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.discountManagementTitle),
        actions: [
          Visibility(visible: _can(CatalogAccess.discountsCreate), child: IconButton(
            onPressed: _openCreateDiscount,
            icon: const Icon(Icons.add),
            tooltip: l10n.discountManagementAddTooltip,
          )),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: discountsAsync.when(
          loading: () => const SingleChildScrollView(
              child: AdminListSkeleton(rowCount: 5)),
          error: (error, _) => _ErrorView(
            message: l10n.discountManagementLoadFailed('$error'),
            onRetry: _refresh,
          ),
          data: (discounts) {
            if (discounts.isEmpty) {
              return LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight),
                    child: Center(child: Text(l10n.discountManagementEmpty)),
                  ),
                ),
              );
            }
            return ListView.separated(
              // Extra bottom padding so the last row's Switch/delete button
              // isn't sitting under the floating add button, which would
              // otherwise intercept the tap.
              padding: const EdgeInsets.fromLTRB(
                PosTheme.spacingMd,
                PosTheme.spacingMd,
                PosTheme.spacingMd,
                96,
              ),
              itemCount: discounts.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: PosTheme.spacingSm),
              itemBuilder: (context, index) {
                final discount = discounts[index];
                return _DiscountTile(
                  discount: discount,
                  onTap: _can(CatalogAccess.discountsEdit) ? () => _openEditDiscount(discount) : null,
                  onToggleActive: _can(CatalogAccess.discountsEdit) ? (value) => _toggleActive(discount, value) : null,
                  onDelete: _can(CatalogAccess.discountsDelete) ? () => _confirmAndDelete(discount) : null,
                );
              },
            );
          },
        ),
      ),
      floatingActionButton: Visibility(visible: _can(CatalogAccess.discountsCreate), child: FloatingActionButton(
        onPressed: _openCreateDiscount,
        tooltip: l10n.discountManagementAddTooltip,
        child: const Icon(Icons.add),
      )),
    );
  }
}

class _DiscountTile extends StatelessWidget {
  const _DiscountTile({
    required this.discount,
    required this.onTap,
    required this.onToggleActive,
    required this.onDelete,
  });

  final Discount discount;
  /// A null callback is an action the user may not run: no tap-to-edit, a switch that cannot be moved, no delete button.
  final VoidCallback? onTap;
  final ValueChanged<bool>? onToggleActive;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final discountLabel = discount.discountType == 'PERCENT'
        ? '${discount.discountValue.toStringAsFixed(0)}%'
        : discount.discountValue.toStringAsFixed(2);
    final typeLabel = discount.discountType == 'PERCENT'
        ? l10n.discountManagementDiscountTypePercent
        : l10n.discountManagementDiscountTypeFixed;
    return Container(
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: ListTile(
        onTap: onTap,
        title: Text(
          discount.nameEn,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: discount.active
                ? PosTheme.textPrimaryOf(context)
                : PosTheme.textHintOf(context),
          ),
        ),
        subtitle: Text('$typeLabel · $discountLabel'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: discount.active,
              activeColor: PosTheme.primaryGreen,
              onChanged: onToggleActive,
            ),
            if (onDelete != null)
              IconButton(
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline, color: PosTheme.errorRed),
                tooltip: l10n.commonDelete,
              ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(PosTheme.spacingXl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline,
                      color: PosTheme.errorRed, size: 40),
                  const SizedBox(height: PosTheme.spacingMd),
                  Text(message,
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(color: PosTheme.textSecondaryOf(context))),
                  const SizedBox(height: PosTheme.spacingLg),
                  OutlinedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: Text(context.l10n.commonRetry),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The add/edit form — a dialog rather than a separate screen (matching
/// `rewards_management_screen.dart`'s `_RewardFormDialog` convention) since
/// a discount is only four fields.
class _DiscountFormDialog extends ConsumerStatefulWidget {
  const _DiscountFormDialog({this.discount});

  /// Null means "create a new discount"; non-null means "editing this one".
  final Discount? discount;

  @override
  ConsumerState<_DiscountFormDialog> createState() =>
      _DiscountFormDialogState();
}

class _DiscountFormDialogState extends ConsumerState<_DiscountFormDialog> {
  late final TextEditingController _nameEnCtl;
  late final TextEditingController _nameKmCtl;
  late final TextEditingController _discountValueCtl;
  late String _discountType;
  late bool _active;
  bool _saving = false;

  bool get _isEditing => widget.discount != null;

  @override
  void initState() {
    super.initState();
    final discount = widget.discount;
    _nameEnCtl = TextEditingController(text: discount?.nameEn ?? '');
    _nameKmCtl = TextEditingController(text: discount?.nameKm ?? '');
    _discountValueCtl = TextEditingController(
        text: discount != null ? _trimZeros(discount.discountValue) : '');
    _discountType = discount?.discountType ?? 'FIXED';
    _active = discount?.active ?? true;
  }

  static String _trimZeros(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    _nameEnCtl.dispose();
    _nameKmCtl.dispose();
    _discountValueCtl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final nameEn = _nameEnCtl.text.trim();
    final discountValue = double.tryParse(_discountValueCtl.text.trim());
    if (nameEn.isEmpty || discountValue == null || discountValue <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(l10n.errorValidation),
            backgroundColor: PosTheme.errorRed),
      );
      return;
    }

    final request = <String, dynamic>{
      'nameEn': nameEn,
      'nameKm': _nameKmCtl.text.trim().isEmpty ? null : _nameKmCtl.text.trim(),
      'discountType': _discountType,
      'discountValue': discountValue,
      'active': _active,
    };

    setState(() => _saving = true);
    try {
      final service = ref.read(discountServiceProvider);
      if (_isEditing) {
        await service.updateDiscount(widget.discount!.id, request);
      } else {
        await service.createDiscount(request);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.discountManagementSaveFailed(
              e is ApiException ? e.message : '$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      closeEnabled: !_saving,
      title: Text(_isEditing
          ? l10n.discountManagementEditTitle
          : l10n.discountManagementAddTitle),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _textField(_nameEnCtl, l10n.formNameEn),
              _textField(_nameKmCtl, l10n.formNameKm),
              Padding(
                padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
                child: DropdownButtonFormField<String>(
                  initialValue: _discountType,
                  decoration: InputDecoration(
                      labelText: l10n.discountManagementDiscountTypeLabel),
                  items: [
                    DropdownMenuItem(
                      value: 'FIXED',
                      child: Text(l10n.discountManagementDiscountTypeFixed),
                    ),
                    DropdownMenuItem(
                      value: 'PERCENT',
                      child: Text(l10n.discountManagementDiscountTypePercent),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _discountType = value ?? _discountType),
                ),
              ),
              _textField(
                _discountValueCtl,
                l10n.discountManagementDiscountValueLabel,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                suffixText: _discountType == 'PERCENT' ? '%' : null,
              ),
              SwitchListTile(
                value: _active,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.commonActive),
                onChanged: (value) => setState(() => _active = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : Text(l10n.commonSave),
        ),
      ],
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
    String? suffixText,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label, suffixText: suffixText),
      ),
    );
  }
}
