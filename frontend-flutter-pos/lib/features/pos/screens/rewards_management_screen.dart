import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/customers_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../models/loyalty_models.dart';
import '../services/loyalty_service.dart';
import '../../../core/widgets/dialog_header.dart';

/// Manager-facing CRUD screen for the redeemable reward catalog — the one
/// piece of loyalty management with no other UI (customer search/creation
/// already lives at `/customers`; this is genuinely new). Deliberately
/// small: a plain list with a quick-toggle Switch (mirrors the Currencies
/// section's pattern in `settings_modules_screen.dart`) plus a full add/edit
/// dialog for every field — no pagination or multi-select, since a reward
/// catalog is expected to stay small (a handful to a few dozen rows),
/// unlike Customers/Products.
class RewardsManagementScreen extends ConsumerStatefulWidget {
  const RewardsManagementScreen({super.key});

  @override
  ConsumerState<RewardsManagementScreen> createState() =>
      _RewardsManagementScreenState();
}

class _RewardsManagementScreenState
    extends ConsumerState<RewardsManagementScreen> {
  Future<void> _refresh() async {
    ref.invalidate(rewardsProvider);
    // rewardsProvider is a plain FutureProvider — invalidating starts the
    // refetch, but RefreshIndicator needs something to await so it doesn't
    // just spin forever.
    await ref.read(rewardsProvider.future);
  }

  Future<void> _openCreateReward() async {
    final saved = await _showRewardDialog(context);
    if (saved == true && mounted) await _refresh();
  }

  Future<void> _openEditReward(Reward reward) async {
    final saved = await _showRewardDialog(context, reward: reward);
    if (saved == true && mounted) await _refresh();
  }

  /// Quick active/inactive flip straight from the list row, without opening
  /// the full dialog — sends every other field back unchanged.
  Future<void> _toggleActive(Reward reward, bool active) async {
    final l10n = context.l10n;
    try {
      await ref.read(loyaltyServiceProvider).updateReward(reward.id, {
        'nameEn': reward.nameEn,
        'nameKm': reward.nameKm,
        'pointsCost': reward.pointsCost,
        'discountType': reward.discountType,
        'discountValue': reward.discountValue,
        'minOrderAmount': reward.minOrderAmount,
        'minOrderRequired': reward.minOrderRequired,
        'active': active,
      });
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.rewardsManagementSaveFailed(
              e is ApiException ? e.message : '$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  /// Add/edit dialog — returns true once a save actually succeeded, so the
  /// caller knows to refresh the list; null/false means cancelled.
  Future<bool?> _showRewardDialog(BuildContext context, {Reward? reward}) {
    return showDialog<bool>(
      context: context,
      builder: (_) => _RewardFormDialog(reward: reward),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final rewardsAsync = ref.watch(rewardsProvider);
    // Creating, editing and switching rewards active / inactive is one right (CUSTOMERS_REWARDS_MANAGE): without it
    // the list is read-only (no add button, no edit on tap, the switch is locked).
    final canManage = CustomersAccess.canManageRewards(ref.watch(currentUserProvider));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.rewardsManagementTitle),
        actions: [
          if (canManage)
          IconButton(
            key: const ValueKey('rewards-add'),
            onPressed: _openCreateReward,
            icon: const Icon(Icons.add),
            tooltip: l10n.rewardsManagementAddTooltip,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: rewardsAsync.when(
          loading: () => const SingleChildScrollView(
              child: AdminListSkeleton(rowCount: 5)),
          error: (error, _) => _ErrorView(
            message: l10n.rewardsManagementLoadFailed('$error'),
            onRetry: _refresh,
          ),
          data: (rewards) {
            if (rewards.isEmpty) {
              return LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight),
                    child: Center(child: Text(l10n.rewardsManagementEmpty)),
                  ),
                ),
              );
            }
            return ListView.separated(
              // Extra bottom padding so the last row's Switch isn't sitting
              // under the floating add button, which would otherwise
              // intercept the tap.
              padding: const EdgeInsets.fromLTRB(
                PosTheme.spacingMd,
                PosTheme.spacingMd,
                PosTheme.spacingMd,
                96,
              ),
              itemCount: rewards.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: PosTheme.spacingSm),
              itemBuilder: (context, index) {
                final reward = rewards[index];
                return _RewardTile(
                  reward: reward,
                  currency: watchCurrency(ref),
                  onTap: canManage ? () => _openEditReward(reward) : null,
                  onToggleActive: canManage ? (value) => _toggleActive(reward, value) : null,
                );
              },
            );
          },
        ),
      ),
      floatingActionButton: canManage
          ? FloatingActionButton(
              key: const ValueKey('rewards-add-fab'),
              onPressed: _openCreateReward,
              tooltip: l10n.rewardsManagementAddTooltip,
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}

class _RewardTile extends StatelessWidget {
  const _RewardTile({
    required this.reward,
    required this.currency,
    required this.onTap,
    required this.onToggleActive,
  });

  final Reward reward;
  final String currency;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onToggleActive;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final discountLabel = reward.discountType == 'PERCENT'
        ? '${reward.discountValue.toStringAsFixed(0)}%'
        : '-${formatAmount(reward.discountValue, currency)}';
    final subtitleText = reward.minOrderRequired
        ? '${l10n.rewardsManagementPointsCostSubtitle('${reward.pointsCost}')} · '
            '$discountLabel · '
            '${l10n.rewardsManagementMinOrderSubtitle(formatAmount(reward.minOrderAmount, currency))}'
        : '${l10n.rewardsManagementPointsCostSubtitle('${reward.pointsCost}')} · $discountLabel';
    return Container(
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: ListTile(
        onTap: onTap,
        title: Text(
          reward.nameEn,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: reward.active
                ? PosTheme.textPrimaryOf(context)
                : PosTheme.textHintOf(context),
          ),
        ),
        subtitle: Text(subtitleText),
        trailing: Switch(
          value: reward.active,
          activeColor: PosTheme.primaryGreen,
          onChanged: onToggleActive,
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
                      style: TextStyle(color: PosTheme.textSecondaryOf(context))),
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
/// `settings_modules_screen.dart`'s `_editCurrency` convention) since a
/// reward is only five fields.
class _RewardFormDialog extends ConsumerStatefulWidget {
  const _RewardFormDialog({this.reward});

  /// Null means "create a new reward"; non-null means "editing this one".
  final Reward? reward;

  @override
  ConsumerState<_RewardFormDialog> createState() => _RewardFormDialogState();
}

class _RewardFormDialogState extends ConsumerState<_RewardFormDialog> {
  late final TextEditingController _nameEnCtl;
  late final TextEditingController _nameKmCtl;
  late final TextEditingController _pointsCostCtl;
  late final TextEditingController _discountValueCtl;
  late final TextEditingController _minOrderAmountCtl;
  late String _discountType;
  late bool _active;
  late bool _requireMinOrder;
  bool _saving = false;

  bool get _isEditing => widget.reward != null;

  @override
  void initState() {
    super.initState();
    final reward = widget.reward;
    _nameEnCtl = TextEditingController(text: reward?.nameEn ?? '');
    _nameKmCtl = TextEditingController(text: reward?.nameKm ?? '');
    _pointsCostCtl =
        TextEditingController(text: reward != null ? '${reward.pointsCost}' : '');
    _discountValueCtl = TextEditingController(
        text: reward != null ? _trimZeros(reward.discountValue) : '');
    _minOrderAmountCtl = TextEditingController(
        text: reward != null && reward.minOrderAmount > 0
            ? _trimZeros(reward.minOrderAmount)
            : '');
    _discountType = reward?.discountType ?? 'FIXED';
    _active = reward?.active ?? true;
    _requireMinOrder = reward?.minOrderRequired ?? false;
  }

  static String _trimZeros(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    _nameEnCtl.dispose();
    _nameKmCtl.dispose();
    _pointsCostCtl.dispose();
    _discountValueCtl.dispose();
    _minOrderAmountCtl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final nameEn = _nameEnCtl.text.trim();
    final pointsCost = int.tryParse(_pointsCostCtl.text.trim());
    final discountValue = double.tryParse(_discountValueCtl.text.trim());
    final minOrderAmountText = _minOrderAmountCtl.text.trim();
    // Parsed (and saved) regardless of _requireMinOrder, so the number
    // staff already typed survives toggling the requirement off — it just
    // stops being enforced (see LoyaltyService#applyReward's
    // minOrderRequired gate) until switched back on.
    final minOrderAmount =
        minOrderAmountText.isEmpty ? 0.0 : double.tryParse(minOrderAmountText);
    if (nameEn.isEmpty ||
        pointsCost == null ||
        pointsCost <= 0 ||
        discountValue == null ||
        discountValue <= 0 ||
        minOrderAmount == null ||
        minOrderAmount < 0 ||
        (_requireMinOrder && minOrderAmount <= 0)) {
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
      'pointsCost': pointsCost,
      'discountType': _discountType,
      'discountValue': discountValue,
      'minOrderAmount': minOrderAmount,
      'minOrderRequired': _requireMinOrder,
      'active': _active,
    };

    setState(() => _saving = true);
    try {
      final service = ref.read(loyaltyServiceProvider);
      if (_isEditing) {
        await service.updateReward(widget.reward!.id, request);
      } else {
        await service.createReward(request);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.rewardsManagementSaveFailed(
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
          ? l10n.rewardsManagementEditTitle
          : l10n.rewardsManagementAddTitle),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _textField(_nameEnCtl, l10n.formNameEn),
              _textField(_nameKmCtl, l10n.formNameKm),
              _textField(
                _pointsCostCtl,
                l10n.rewardsManagementPointsCostLabel,
                keyboardType: TextInputType.number,
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
                child: DropdownButtonFormField<String>(
                  initialValue: _discountType,
                  decoration: InputDecoration(
                      labelText: l10n.rewardsManagementDiscountTypeLabel),
                  items: [
                    DropdownMenuItem(
                      value: 'FIXED',
                      child: Text(l10n.rewardsManagementDiscountTypeFixed),
                    ),
                    DropdownMenuItem(
                      value: 'PERCENT',
                      child: Text(l10n.rewardsManagementDiscountTypePercent),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _discountType = value ?? _discountType),
                ),
              ),
              _textField(
                _discountValueCtl,
                l10n.rewardsManagementDiscountValueLabel,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                suffixText: _discountType == 'PERCENT' ? '%' : null,
              ),
              _textField(
                _minOrderAmountCtl,
                l10n.rewardsManagementMinOrderAmountLabel,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
              SwitchListTile(
                value: _active,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.commonActive),
                onChanged: (value) => setState(() => _active = value),
              ),
              SwitchListTile(
                value: _requireMinOrder,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.rewardsManagementMinOrderLabel),
                onChanged: (value) => setState(() => _requireMinOrder = value),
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
