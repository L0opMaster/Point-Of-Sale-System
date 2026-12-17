import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../models/customer_models.dart';
import '../providers/customer_provider.dart';

/// What [showCombinedBillCustomerScreen] resolved to — `null` means the
/// cashier backed out of the screen entirely (the combined payment attempt
/// should be aborted, same as cancelling the Held Tickets dialog). A
/// non-null result always means "proceed to payment", either with a picked
/// customer or, if [skipped], as a walk-in bill.
class CombinedBillCustomerSelection {
  const CombinedBillCustomerSelection.picked(this.customerId) : skipped = false;
  const CombinedBillCustomerSelection.skipped()
    : customerId = null,
      skipped = true;

  final int? customerId;
  final bool skipped;
}

/// Full-screen (not dialog) customer picker shown before a combined
/// multi-table payment, when the selected tables don't already agree on one
/// customer — see `held_tickets_dialog.dart`/`open_ticket_page.dart`'s
/// `_startCombinedPayment`, the only callers. A dedicated screen rather than
/// [showCustomerPickerDialog]'s dialog since "who is this whole combined
/// bill charged to" is a deliberate, consequential choice for a payment
/// spanning several tables, not a quick inline pick.
Future<CombinedBillCustomerSelection?> showCombinedBillCustomerScreen(
  BuildContext context,
  WidgetRef ref,
) {
  ref.read(customerProvider.notifier).load();
  return Navigator.of(context).push<CombinedBillCustomerSelection>(
    MaterialPageRoute(builder: (_) => const CombinedBillCustomerScreen()),
  );
}

class CombinedBillCustomerScreen extends ConsumerStatefulWidget {
  const CombinedBillCustomerScreen({super.key});

  @override
  ConsumerState<CombinedBillCustomerScreen> createState() =>
      _CombinedBillCustomerScreenState();
}

class _CombinedBillCustomerScreenState
    extends ConsumerState<CombinedBillCustomerScreen> {
  final TextEditingController _searchCtl = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      ref.read(customerProvider.notifier).load(query: query);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(customerProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.combinedBillCustomerScreenTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              context.l10n.combinedBillCustomerScreenSubtitle,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchCtl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: context.l10n.cartPanelSearchCustomerHint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: _onSearchChanged,
            ),
          ),
          Expanded(child: _buildBody(state)),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.of(
                  context,
                ).pop(const CombinedBillCustomerSelection.skipped()),
                child: Text(context.l10n.cartPanelWalkInNoCustomerButton),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(CustomerState state) {
    if (state.loading) {
      return const SingleChildScrollView(child: AdminListSkeleton(rowCount: 5));
    }
    if (state.error != null) {
      return Center(
        child: Text(
          context.l10n.cartPanelLoadCustomersFailed('${state.error}'),
        ),
      );
    }
    if (state.customers.isEmpty) {
      return Center(child: Text(context.l10n.cartPanelNoCustomersFound));
    }
    final lang = ref.watch(appLanguageProvider);
    return ListView.separated(
      itemCount: state.customers.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final Customer customer = state.customers[index];
        final displayName = customer.localizedName(lang);
        return ListTile(
          leading: CircleAvatar(
            child: Text(
              displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
            ),
          ),
          title: Text(displayName),
          subtitle: customer.phone != null ? Text(customer.phone!) : null,
          onTap: () => Navigator.of(
            context,
          ).pop(CombinedBillCustomerSelection.picked(customer.id)),
        );
      },
    );
  }
}
