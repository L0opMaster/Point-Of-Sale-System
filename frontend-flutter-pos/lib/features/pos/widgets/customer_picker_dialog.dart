import '../../../core/widgets/dialog_header.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../models/customer_models.dart';
import '../providers/customer_provider.dart';

/// What [showCustomerPickerDialog] resolved to — distinguishes "picked a
/// customer" from "explicitly cleared to walk-in/no customer" from
/// "cancelled, don't change anything" (the dialog barrier or a bare
/// `Navigator.pop()`, which resolves the future to `null` and never reaches
/// this class at all). Callers must tell "cleared" and "cancelled" apart:
/// the former is an explicit instruction to remove any existing selection,
/// the latter means leave whatever was already selected untouched.
class CustomerPickerResult {
  const CustomerPickerResult.picked(this.customerId) : cleared = false;
  const CustomerPickerResult.cleared()
      : customerId = null,
        cleared = true;

  final int? customerId;
  final bool cleared;
}

/// Shows the search + select customer dialog and returns the result — used
/// by the walk-in cart's customer chip (`cart_panel.dart`) and the table-
/// session credit flow (`dining_session_ticket_card.dart`) alike, so both
/// "pick who a bill is charged/credited to" flows share one implementation
/// instead of two independently-drifting copies.
///
/// [allowWalkIn] shows the "Walk-in (no customer)" action, which resolves to
/// [CustomerPickerResult.cleared]. Pass false where removing the customer
/// isn't possible, so the dialog doesn't offer an action that would do
/// nothing — e.g. the payment screen's customer button for a table bill.
Future<CustomerPickerResult?> showCustomerPickerDialog(
  BuildContext context,
  WidgetRef ref, {
  bool allowWalkIn = true,
}) {
  ref.read(customerProvider.notifier).load();
  return showDialog<CustomerPickerResult>(
    context: context,
    builder: (_) => CustomerPickerDialog(allowWalkIn: allowWalkIn),
  );
}

/// Search + select dialog for picking a customer — the widget itself never
/// mutates any provider; it only pops a [CustomerPickerResult] (or `null`
/// on cancel) for the caller to act on. See [showCustomerPickerDialog].
class CustomerPickerDialog extends ConsumerStatefulWidget {
  const CustomerPickerDialog({super.key, this.allowWalkIn = true});

  /// Whether to offer the "Walk-in (no customer)" action — see
  /// [showCustomerPickerDialog].
  final bool allowWalkIn;

  @override
  ConsumerState<CustomerPickerDialog> createState() =>
      _CustomerPickerDialogState();
}

class _CustomerPickerDialogState extends ConsumerState<CustomerPickerDialog> {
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
    final CustomerState state = ref.watch(customerProvider);
    final mediaQuery = MediaQuery.of(context);
    // Shrink to fit whatever room is left above the on-screen keyboard
    // (and on short viewports) instead of a fixed height that can overflow
    // once the search field's autofocus opens the keyboard.
    final maxContentHeight =
        (mediaQuery.size.height - mediaQuery.viewInsets.bottom - 180)
            .clamp(160.0, 420.0);

    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      title: DialogHeader(
        icon: Icons.person_search_outlined,
        title: context.l10n.cartSelectCustomer,
        onClose: () => Navigator.of(context).pop(),
      ),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      content: SizedBox(
        width: 360,
        height: maxContentHeight,
        child: Column(
          children: [
            TextField(
              controller: _searchCtl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: context.l10n.cartPanelSearchCustomerHint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: _onSearchChanged,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _buildBody(state),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.allowWalkIn)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(const CustomerPickerResult.cleared()),
            child: Text(context.l10n.cartPanelWalkInNoCustomerButton),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
      ],
    );
  }

  Widget _buildBody(CustomerState state) {
    if (state.loading) {
      return const SingleChildScrollView(child: AdminListSkeleton(rowCount: 4));
    }
    if (state.error != null) {
      return Center(
          child: Text(
              context.l10n.cartPanelLoadCustomersFailed('${state.error}')));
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
          onTap: () => Navigator.of(context)
              .pop(CustomerPickerResult.picked(customer.id)),
        );
      },
    );
  }
}
