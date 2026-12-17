import '../../../core/utils/money.dart';
import '../../../core/utils/tax_calculator.dart';
import '../models/cart_models.dart';

/// A held ticket's priced breakdown — what its card, its pre-payment bill and
/// its receipt preview all show: `subtotal - discount + tax = total`.
class HeldOrderTotals {
  const HeldOrderTotals({
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.total,
    this.itemDiscounts = 0,
  });

  /// Sum of the lines after their own per-item discounts.
  final double subtotal;

  /// The cart-level discount (already an amount), taken off before tax.
  final double discount;

  /// Tax on what is left after [discount], line by line at each line's own rate.
  final double tax;

  final double total;

  /// Per-item discounts already inside [subtotal] (which is net of them). A
  /// bill that lists each line at its full price adds this back to show the
  /// gross subtotal and counts it in its Discount row, so its rows add up.
  final double itemDiscounts;
}

/// The priced breakdown for [ticket].
///
/// A ticket that came from the backend already carries its own figures
/// ([HeldOrder.serverTotal] and friends — computed and frozen by the backend's
/// `TaxCalculator` when the ticket was saved), and those are used as they are:
/// re-deriving tax on the client would be a second opinion that can disagree
/// with what is actually charged. Only a ticket built locally, without those
/// figures, is priced here — with the same calculation the cart uses
/// ([TaxCalculator]), so the two can't differ.
HeldOrderTotals heldOrderTotals(HeldOrder ticket) {
  final items = ticket.cartItems ?? const <CartItem>[];
  final itemDiscounts = Money.toMajor(
    items.fold<int>(
      0,
      (sum, i) => sum + Money.toMinor((i.discountAmount ?? 0) * i.qty),
    ),
  );

  final serverSubtotal = ticket.serverSubtotal;
  final serverTax = ticket.serverTaxAmount;
  final serverTotal = ticket.serverTotal;
  if (serverSubtotal != null && serverTax != null && serverTotal != null) {
    return HeldOrderTotals(
      subtotal: serverSubtotal,
      discount: ticket.invoiceDiscount ?? 0,
      tax: serverTax,
      total: serverTotal,
      itemDiscounts: itemDiscounts,
    );
  }

  final lines = [
    for (final item in items)
      TaxLine(
        netMinor:
            Money.lineTotalMinor(item.unitPrice, item.qty) -
            Money.toMinor((item.discountAmount ?? 0) * item.qty),
        rate: item.product.effectiveTaxRate,
      ),
  ];
  final subtotalMinor = lines.fold<int>(0, (sum, l) => sum + l.netMinor);
  final discountMinor = Money.toMinor(
    ticket.invoiceDiscount ?? 0,
  ).clamp(0, subtotalMinor);
  final taxMinor = TaxCalculator.compute(
    lines,
    discountMinor: discountMinor,
  ).taxMinor;
  return HeldOrderTotals(
    subtotal: Money.toMajor(subtotalMinor),
    discount: Money.toMajor(discountMinor),
    tax: Money.toMajor(taxMinor),
    total: Money.toMajor(subtotalMinor - discountMinor + taxMinor),
    itemDiscounts: itemDiscounts,
  );
}

/// Grand total for [ticket]'s saved cart — see [heldOrderTotals]. A ticket's
/// on-screen total matches the cart total the cashier saw when they pressed Hold.
double heldOrderTotal(HeldOrder ticket) => heldOrderTotals(ticket).total;

/// Total item quantity across [ticket]'s saved cart items.
int heldOrderItemCount(HeldOrder ticket) =>
    (ticket.cartItems ?? const <CartItem>[]).fold(0, (sum, i) => sum + i.qty);
