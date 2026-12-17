import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'customers_api.dart';

/// Rewards (CUSTOMERS_REWARDS_VIEW), ported from the POS's `RewardsManagementScreen`: the catalogue a customer spends points on - name, points
/// cost, the discount it gives (a fixed amount or a percentage), the minimum order and the status - with a two-column dialog to add or edit
/// one (CUSTOMERS_REWARDS_MANAGE).
class RewardsScreen extends ConsumerWidget {
  const RewardsScreen({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final bool manage = CustomersAccess.can(ref.watch(currentUserProvider), CustomersAccess.rewardsManage);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    Future<void> edit([final Reward? r]) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? saved = await showDialog<bool>(context: context, builder: (_) => _RewardDialog(reward: r));
      if (saved != true) return;
      ref.invalidate(rewardsProvider);
      messenger.showSnackBar(SnackBar(content: Text(r == null ? 'Reward created' : 'Reward saved')));
    }

    final actions = [
      if (manage) FilledButton.icon(key: const ValueKey('rewards-add'), onPressed: edit, icon: const Icon(Icons.add), label: const Text('Add reward')),
      IconButton(key: const ValueKey('rewards-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(rewardsProvider), icon: const Icon(Icons.refresh)),
    ];
    return ref.watch(rewardsProvider).when(
          loading: () => DataView(filters: const [], actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
          error: (e, _) => DataView(filters: const [], actions: actions,
              child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the rewards', body: apiErrorText(e), onRetry: () => ref.invalidate(rewardsProvider))),
          data: (all) => DataView(
            filters: const [Text('What customers can spend their points on at the register.')],
            actions: actions,
            child: all.isEmpty
                ? const DataViewMessage(icon: Icons.card_giftcard, title: 'No rewards yet')
                : Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: DataTable(
                      key: const ValueKey('rewards-table'),
                      columns: [
                        if (manage) const DataColumn(label: Text('')),
                        const DataColumn(label: Text('Name (English)')),
                        const DataColumn(label: Text('Name (Khmer)')),
                        const DataColumn(label: Text('Points'), numeric: true),
                        const DataColumn(label: Text('Discount'), numeric: true),
                        const DataColumn(label: Text('Minimum order'), numeric: true),
                        const DataColumn(label: Text('Status')),
                      ],
                      rows: [
                        for (final r in all)
                          DataRow(cells: [
                            if (manage)
                              DataCell(IconButton(key: ValueKey('reward-edit-${r.id}'), tooltip: 'Edit ${r.nameEn}', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => edit(r))),
                            DataCell(Text(r.nameEn, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(r.nameKm ?? '')),
                            DataCell(Text('${r.pointsCost}')),
                            DataCell(Text(r.discountType == 'PERCENT' ? '${r.discountValue}%' : formatAmount(r.discountValue, currency), key: ValueKey('reward-discount-${r.id}'))),
                            DataCell(Text(r.minOrderRequired ? formatAmount(r.minOrderAmount, currency) : '—')),
                            DataCell(Text(r.active ? 'Active' : 'Inactive')),
                          ]),
                      ],
                    ),
                  ),
          ),
        );
  }
}

class _RewardDialog extends ConsumerStatefulWidget {
  const _RewardDialog({this.reward});

  final Reward? reward;

  @override
  ConsumerState<_RewardDialog> createState() => _RewardDialogState();
}

class _RewardDialogState extends ConsumerState<_RewardDialog> {
  late final TextEditingController _en = TextEditingController(text: widget.reward?.nameEn ?? '');
  late final TextEditingController _km = TextEditingController(text: widget.reward?.nameKm ?? '');
  late final TextEditingController _cost = TextEditingController(text: widget.reward == null ? '' : '${widget.reward!.pointsCost}');
  late final TextEditingController _value = TextEditingController(text: widget.reward == null ? '' : '${widget.reward!.discountValue}');
  late final TextEditingController _min = TextEditingController(text: widget.reward == null ? '0' : '${widget.reward!.minOrderAmount}');
  late String _type = widget.reward?.discountType ?? 'FIXED';
  late bool _minRequired = widget.reward?.minOrderRequired ?? false;
  late bool _active = widget.reward?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_en, _km, _cost, _value, _min]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final int? cost = int.tryParse(_cost.text.trim());
    final double? value = double.tryParse(_value.text.trim());
    final double? min = double.tryParse(_min.text.trim().isEmpty ? '0' : _min.text.trim());
    final String? problem = _en.text.trim().isEmpty
        ? 'The English name is required.'
        : (cost == null || cost <= 0)
            ? 'The points cost must be a whole number above zero.'
            : (value == null || value <= 0)
                ? 'The discount must be above zero.'
                : (_type == 'PERCENT' && value > 100)
                    ? 'A percentage cannot be above 100.'
                    : (min == null || min < 0)
                        ? 'The minimum order cannot be negative.'
                        : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await saveReward(ref.read(authServiceProvider), widget.reward?.id, {
        'nameEn': _en.text.trim(),
        'nameKm': _km.text.trim(),
        'pointsCost': cost,
        'discountType': _type,
        'discountValue': value,
        'minOrderAmount': min,
        'minOrderRequired': _minRequired,
        'active': _active,
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    InputDecoration deco(final String label) => InputDecoration(labelText: label, border: const OutlineInputBorder());
    return HeaderedAlertDialog(
      closeEnabled: !_busy,
      key: const ValueKey('reward-dialog'),
      title: Text(widget.reward == null ? 'New reward' : 'Edit reward'),
      content: SizedBox(
        width: 640,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FieldGrid(children: [
            TextField(key: const ValueKey('reward-name-en'), controller: _en, decoration: deco('Name (English) *')),
            TextField(key: const ValueKey('reward-name-km'), controller: _km, decoration: deco('Name (Khmer)')),
            TextField(key: const ValueKey('reward-cost'), controller: _cost, keyboardType: TextInputType.number, decoration: deco('Points cost *')),
            SegmentedButton<String>(
              key: const ValueKey('reward-type'),
              segments: const [ButtonSegment(value: 'FIXED', label: Text('Fixed amount')), ButtonSegment(value: 'PERCENT', label: Text('Percentage'))],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            TextField(
              key: const ValueKey('reward-value'),
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: deco('Discount *').copyWith(suffixText: _type == 'PERCENT' ? '%' : null),
            ),
            TextField(
              key: const ValueKey('reward-min'),
              controller: _min,
              enabled: _minRequired,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: deco('Minimum order'),
            ),
            SwitchListTile(key: const ValueKey('reward-min-required'), title: const Text('Needs a minimum order'), value: _minRequired, onChanged: (v) => setState(() => _minRequired = v)),
            SwitchListTile(key: const ValueKey('reward-active'), title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
          ]),
          if (_error != null) ...[const SizedBox(height: 12), Text(_error!, key: const ValueKey('reward-error'), style: TextStyle(color: Theme.of(context).colorScheme.error))],
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('reward-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
