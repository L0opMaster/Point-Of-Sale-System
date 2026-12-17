import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_state.dart';
import 'customers_api.dart';

/// Add / Edit Customer, ported from the POS's customer editor as a desktop form: who they are (names, contact, address, business details,
/// notes) in a two-column grid on the left; credit and rewards on the right.
///
/// * Saving needs CUSTOMERS_LIST_CREATE (new) or CUSTOMERS_LIST_EDIT; without it the form is read-only.
/// * The credit limit and the credit hold are their own rights (CUSTOMERS_CREDIT_LIMIT_MANAGE / _HOLD_MANAGE): without one the field is
///   read-only and NOT sent, so the server leaves it as it is.
/// * Rewards (an existing customer, CUSTOMERS_LOYALTY_VIEW): the points balance and its history; "Adjust points"
///   (CUSTOMERS_LOYALTY_ADJUST_POINTS) adds or takes points with a reason.
class CustomerFormScreen extends ConsumerStatefulWidget {
  const CustomerFormScreen({super.key, this.customer});

  final Customer? customer;

  @override
  ConsumerState<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends ConsumerState<CustomerFormScreen> {
  Customer? get _c => widget.customer;

  late final Map<String, TextEditingController> _f = {
    'nameEn': TextEditingController(text: _c?.nameEn ?? ''),
    'nameKm': TextEditingController(text: _c?.nameKm ?? ''),
    'displayName': TextEditingController(text: _c?.displayName ?? ''),
    'code': TextEditingController(text: _c?.code ?? ''),
    'phone': TextEditingController(text: _c?.phone ?? ''),
    'email': TextEditingController(text: _c?.email ?? ''),
    'address': TextEditingController(text: _c?.address ?? ''),
    'contactPerson': TextEditingController(text: _c?.contactPerson ?? ''),
    'paymentTerms': TextEditingController(text: _c?.paymentTerms ?? ''),
    'taxNumber': TextEditingController(text: _c?.taxNumber ?? ''),
    'notes': TextEditingController(text: _c?.notes ?? ''),
  };
  late final TextEditingController _limit = TextEditingController(text: _c == null ? '0' : '${_c!.creditLimit}');
  late String _type = _c?.type ?? 'RETAIL';
  late bool _active = (_c?.status ?? 'ACTIVE') == 'ACTIVE';
  late bool _hold = _c?.creditHold ?? false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [..._f.values, _limit]) {
      c.dispose();
    }
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'customers';

  Future<void> _save() async {
    final AdminUser? me = ref.read(currentUserProvider);
    final double? limit = double.tryParse(_limit.text.trim());
    final String? problem = _f['nameEn']!.text.trim().isEmpty
        ? 'The name is required.'
        : (CustomersAccess.can(me, CustomersAccess.creditLimit) && (limit == null || limit < 0))
            ? 'The credit limit must be zero (no limit) or more.'
            : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await saveCustomer(ref.read(authServiceProvider), _c?.id, {
        for (final MapEntry(:key, :value) in _f.entries) key: value.text.trim().isEmpty ? null : value.text.trim(),
        'type': _type,
        'status': _active ? 'ACTIVE' : 'INACTIVE',
        // a credit field without its right is not sent at all: the server keeps what the customer has
        if (CustomersAccess.can(me, CustomersAccess.creditLimit)) 'creditLimit': limit,
        if (CustomersAccess.can(me, CustomersAccess.creditHold)) 'creditHold': _hold,
      });
      ref.invalidate(customersProvider);
      messenger.showSnackBar(SnackBar(content: Text(_c == null ? 'Customer added' : 'Customer saved')));
      if (mounted) _back();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: ${apiErrorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _adjust() async {
    final (int, String)? r = await showDialog<(int, String)>(context: context, builder: (_) => const _AdjustPointsDialog());
    if (r == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await adjustPoints(ref.read(authServiceProvider), _c!.id, points: r.$1, reason: r.$2);
      messenger.showSnackBar(SnackBar(content: Text('${r.$1 > 0 ? '+' : ''}${r.$1} points')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
    ref.invalidate(pointsProvider(_c!.id));
    ref.invalidate(customersProvider);
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool editable = CustomersAccess.can(me, _c == null ? CustomersAccess.create : CustomersAccess.edit);
    final bool limitRight = editable && CustomersAccess.can(me, CustomersAccess.creditLimit);
    final bool holdRight = editable && CustomersAccess.can(me, CustomersAccess.creditHold);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final List<String> types = {...knownCustomerTypes, ...?ref.watch(customersProvider).valueOrNull?.map((c) => c.type), _type}.toList()..sort();
    InputDecoration deco(final String label) => InputDecoration(labelText: label, border: const OutlineInputBorder());
    Widget field(final String key, final String label, {int lines = 1}) => TextField(
          key: ValueKey('customer-$key'),
          controller: _f[key],
          enabled: editable,
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 2,
          decoration: deco(label),
        );
    return FormPage(
      title: _c == null ? 'New customer' : (editable ? 'Edit ${_c!.name}' : _c!.name),
      backLabel: 'Customers',
      onBack: _back,
      onSave: editable ? _save : null,
      saving: _saving,
      error: _error,
      main: [
        FormSection(
          title: 'Customer',
          icon: Icons.person_outline,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(columns: 3, children: [
              field('nameEn', 'Name (English) *'),
              field('nameKm', 'Name (Khmer)'),
              field('displayName', 'Display name'),
              field('code', 'Code'),
              field('phone', 'Phone'),
              field('email', 'Email'),
              DropdownButtonFormField<String>(
                key: const ValueKey('customer-type'),
                initialValue: _type,
                isExpanded: true,
                decoration: deco('Type'),
                items: [for (final t in types) DropdownMenuItem(value: t, child: Text(t.replaceAll('_', ' ')))],
                onChanged: editable ? (v) => setState(() => _type = v ?? _type) : null,
              ),
              SwitchListTile(key: const ValueKey('customer-active'), title: const Text('Active'), value: _active, onChanged: editable ? (v) => setState(() => _active = v) : null),
            ]),
            const SizedBox(height: 16),
            field('address', 'Address', lines: 2),
          ]),
        ),
        FormSection(
          title: 'Business details',
          icon: Icons.business_outlined,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(columns: 3, children: [
              field('contactPerson', 'Contact person'),
              field('paymentTerms', 'Payment terms'),
              field('taxNumber', 'Tax number'),
            ]),
            const SizedBox(height: 16),
            field('notes', 'Notes', lines: 2),
          ]),
        ),
      ],
      side: [
        if (CustomersAccess.can(me, CustomersAccess.creditView) || limitRight || holdRight)
          FormSection(
            title: 'Credit',
            icon: Icons.account_balance_wallet_outlined,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_c != null) ...[
                Text('Owes ${formatAmount(_c!.creditBalance, currency)}${_c!.overdue ? ' · overdue' : ''}', key: const ValueKey('customer-owes'),
                    style: TextStyle(fontWeight: FontWeight.w600, color: _c!.creditBalance > 0 ? Theme.of(context).colorScheme.error : null)),
                const SizedBox(height: 16),
              ],
              TextField(
                key: const ValueKey('customer-credit-limit'),
                controller: _limit,
                enabled: limitRight,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: deco('Credit limit (0 = no limit)').copyWith(helperText: limitRight ? null : 'Needs the credit-limit right'),
              ),
              SwitchListTile(
                key: const ValueKey('customer-credit-hold'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Credit on hold'),
                subtitle: Text(holdRight ? 'No new credit sales while on hold' : 'Needs the credit-hold right'),
                value: _hold,
                onChanged: holdRight ? (v) => setState(() => _hold = v) : null,
              ),
            ]),
          ),
        if (_c != null && CustomersAccess.can(me, CustomersAccess.loyaltyView))
          FormSection(
            title: 'Rewards points',
            icon: Icons.loyalty_outlined,
            trailing: CustomersAccess.can(me, CustomersAccess.adjustPoints)
                ? OutlinedButton.icon(key: const ValueKey('points-adjust'), onPressed: _adjust, icon: const Icon(Icons.exposure, size: 18), label: const Text('Adjust points'))
                : null,
            child: _PointsPanel(customerId: _c!.id),
          ),
      ],
    );
  }
}

class _PointsPanel extends ConsumerWidget {
  const _PointsPanel({required this.customerId});

  final int customerId;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) => ref.watch(pointsProvider(customerId)).when(
        loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => Text(apiErrorText(e), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        data: (b) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${b.points} points', key: const ValueKey('points-balance'), style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          if (b.history.isEmpty)
            const Text('No points earned or spent yet.')
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                key: const ValueKey('points-history'),
                columnSpacing: 16,
                horizontalMargin: 0,
                columns: const [
                  DataColumn(label: Text('When')),
                  DataColumn(label: Text('Type')),
                  DataColumn(label: Text('Points'), numeric: true),
                  DataColumn(label: Text('Balance'), numeric: true),
                  DataColumn(label: Text('Note')),
                ],
                rows: [
                  for (final h in b.history.take(20))
                    DataRow(cells: [
                      DataCell(Text((h.createdAt ?? '').split('T').first)),
                      DataCell(Text(h.type)),
                      DataCell(Text('${h.points > 0 ? '+' : ''}${h.points}')),
                      DataCell(Text('${h.balanceAfter}')),
                      DataCell(Text(h.note ?? '')),
                    ]),
                ],
              ),
            ),
        ]),
      );
}

class _AdjustPointsDialog extends StatefulWidget {
  const _AdjustPointsDialog();

  @override
  State<_AdjustPointsDialog> createState() => _AdjustPointsDialogState();
}

class _AdjustPointsDialogState extends State<_AdjustPointsDialog> {
  final TextEditingController _points = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  bool _add = true;
  String? _error;

  @override
  void dispose() {
    _points.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _ok() {
    final int? n = int.tryParse(_points.text.trim());
    if (n == null || n <= 0) return setState(() => _error = 'Enter a whole number of points above zero.');
    if (_reason.text.trim().isEmpty) return setState(() => _error = 'Say why the points change.');
    Navigator.of(context).pop((_add ? n : -n, _reason.text.trim()));
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('points-dialog'),
        title: const Text('Adjust points'),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<bool>(
              key: const ValueKey('points-direction'),
              segments: const [
                ButtonSegment(value: true, label: Text('Add points'), icon: Icon(Icons.add)),
                ButtonSegment(value: false, label: Text('Take points'), icon: Icon(Icons.remove)),
              ],
              selected: {_add},
              onSelectionChanged: (s) => setState(() => _add = s.first),
            ),
            const SizedBox(height: 16),
            FieldGrid(children: [
              TextField(key: const ValueKey('points-amount'), controller: _points, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Points', border: OutlineInputBorder())),
              TextField(key: const ValueKey('points-reason'), controller: _reason, decoration: const InputDecoration(labelText: 'Reason', border: OutlineInputBorder())),
            ]),
            if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('points-save'), onPressed: _ok, child: const Text('Apply')),
        ],
      );
}
