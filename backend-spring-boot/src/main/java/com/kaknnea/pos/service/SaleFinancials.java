package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;

/**
 * Revenue and cost of ONE finalized sale, derived only from what the sale itself
 * recorded — never from today's product price or cost.
 *
 * <pre>
 *   revenue (before refunds) = original grandTotal - original taxAmount   (tax is collected for the state,
 *                                                             not earned; delivery/other charges ARE revenue)
 *   (a CREDIT sale that had goods returned has a reduced grandTotal; "original" adds credit_return_* back)
 *   refunded revenue         = sum of REFUNDED payments x (1 - tax / grandTotal)
 *   net revenue              = revenue - refunded revenue
 *   COGS (line)              = cost_price_at_sale x (quantity - refundedQuantity)
 * </pre>
 *
 * <p>A refund is netted against the ORIGINAL sale's date (the report period of the
 * sale), not the refund's date. A refund that names no items (amount-only) reverses
 * revenue but not COGS, because no stock came back — the goods are still gone.
 * Refund revenue is spread over the refunded lines by (taxable x refundedQty/qty).
 * A refund with no refunded lines stays in {@link SaleFigures#refundNotTiedToItems}.
 *
 * <p>A line whose {@code cost_price_at_sale} is null has an UNKNOWN cost: it
 * contributes nothing to COGS and is counted in {@code uncostedLines}/{@code
 * uncostedRevenue} so reports can say gross profit is incomplete.
 */
public final class SaleFinancials {

    /** Sale statuses that carry revenue: refunded ones stay in so the refund is netted, not forgotten. */
    public static final Set<String> FINANCIAL_STATUSES =
            Set.of("PAID", "CREDIT", "PARTIALLY_REFUNDED", "REFUNDED");

    private SaleFinancials() {}

    public record LineFigures(
            SaleLine line,
            BigDecimal grossSales,      // unit price x quantity, before any discount
            BigDecimal lineDiscount,
            BigDecimal invoiceDiscountShare,
            BigDecimal revenueBeforeRefund, // taxable amount: after every discount, excluding tax
            BigDecimal refundedRevenue,     // this line's allocated part of the sale's refund
            BigDecimal netRevenue,
            BigDecimal soldQty,
            BigDecimal returnedQty,
            BigDecimal unitCost,            // null = unknown
            BigDecimal cogs,                // net of returned quantity; zero when unknown
            boolean costKnown) {

        public BigDecimal netQty() {
            return soldQty.subtract(returnedQty);
        }
    }

    public record SaleFigures(
            Sale sale,
            List<LineFigures> lines,
            BigDecimal revenueBeforeRefund,
            BigDecimal refundedRevenue,
            BigDecimal netRevenue,
            BigDecimal chargesRevenue,        // delivery + other charge (revenue not tied to a product line)
            BigDecimal refundNotTiedToItems,  // refunded revenue no line accounts for
            BigDecimal taxCollected,
            BigDecimal cogs,
            BigDecimal uncostedRevenue,
            int uncostedLines) {

        public BigDecimal grossProfit() {
            return netRevenue.subtract(cogs);
        }
    }

    public static SaleFigures of(Sale sale) {
        // Goods returned against a CREDIT sale shrank grandTotal/taxAmount (V149); the sale was
        // worth the original figures, and the return is one of its refunds.
        BigDecimal creditReturn = nz(sale.getCreditReturnAmount());
        BigDecimal creditReturnTax = nz(sale.getCreditReturnTax());
        BigDecimal grand = nz(sale.getGrandTotal()).add(creditReturn);
        BigDecimal tax = nz(sale.getTaxAmount()).add(creditReturnTax);
        BigDecimal revenue = grand.subtract(tax);
        BigDecimal creditReturnRevenue = creditReturn.subtract(creditReturnTax);
        BigDecimal refundedRevenue = creditReturnRevenue
                .add(refundedRevenue(sale, nz(sale.getGrandTotal()), nz(sale.getTaxAmount())))
                .min(revenue).max(BigDecimal.ZERO);

        List<SaleLine> saleLines = sale.getLines() == null ? List.of() : sale.getLines();
        BigDecimal[] lineRefundWeight = new BigDecimal[saleLines.size()];
        BigDecimal weightSum = BigDecimal.ZERO;
        BigDecimal taxableSum = BigDecimal.ZERO;
        for (int i = 0; i < saleLines.size(); i++) {
            SaleLine line = saleLines.get(i);
            BigDecimal qty = nz(line.getQuantity());
            BigDecimal returned = returnedQty(line);
            BigDecimal taxable = nz(line.getTaxableAmount());
            taxableSum = taxableSum.add(taxable);
            lineRefundWeight[i] = qty.signum() == 0
                    ? BigDecimal.ZERO
                    : taxable.multiply(returned).divide(qty, 6, RoundingMode.HALF_UP);
            weightSum = weightSum.add(lineRefundWeight[i]);
        }

        List<LineFigures> figures = new ArrayList<>();
        BigDecimal allocated = BigDecimal.ZERO;
        BigDecimal weightSoFar = BigDecimal.ZERO;
        BigDecimal cogsTotal = BigDecimal.ZERO;
        BigDecimal uncostedRevenue = BigDecimal.ZERO;
        int uncosted = 0;
        for (int i = 0; i < saleLines.size(); i++) {
            SaleLine line = saleLines.get(i);
            BigDecimal qty = nz(line.getQuantity());
            BigDecimal returned = returnedQty(line);
            BigDecimal taxable = nz(line.getTaxableAmount());

            // Cumulative rounding so the per-line shares add up to exactly the sale's refund.
            BigDecimal lineRefund = BigDecimal.ZERO;
            if (weightSum.signum() > 0 && refundedRevenue.signum() > 0) {
                weightSoFar = weightSoFar.add(lineRefundWeight[i]);
                BigDecimal through = refundedRevenue.multiply(weightSoFar)
                        .divide(weightSum, 2, RoundingMode.HALF_UP);
                lineRefund = through.subtract(allocated);
                allocated = through;
            }

            BigDecimal unitCost = line.getCostPriceAtSale();
            boolean known = unitCost != null;
            BigDecimal netQty = qty.subtract(returned);
            BigDecimal cogs = known ? unitCost.multiply(netQty).setScale(2, RoundingMode.HALF_UP) : BigDecimal.ZERO;
            BigDecimal net = taxable.subtract(lineRefund);
            if (!known) {
                uncosted++;
                uncostedRevenue = uncostedRevenue.add(net);
            }
            cogsTotal = cogsTotal.add(cogs);
            BigDecimal lineTotal = nz(line.getLineTotal());
            figures.add(new LineFigures(
                    line,
                    nz(line.getUnitPrice()).multiply(qty),
                    nz(line.getLineDiscount()),
                    lineTotal.subtract(taxable).max(BigDecimal.ZERO),
                    taxable, lineRefund, net, qty, returned, unitCost, cogs, known));
        }

        BigDecimal notTied = weightSum.signum() > 0 ? BigDecimal.ZERO : refundedRevenue;
        BigDecimal charges = revenue.subtract(taxableSum).max(BigDecimal.ZERO);
        return new SaleFigures(sale, figures, revenue, refundedRevenue, revenue.subtract(refundedRevenue),
                charges, notTied, tax, cogsTotal, uncostedRevenue, uncosted);
    }

    /**
     * Money paid back to the customer by item refunds, excluding the tax portion. The cash handed back
     * on a credit return is already inside the credit return itself, so it is not counted twice.
     * [grand] and [tax] are the sale's CURRENT totals, which is what the refund was priced against.
     */
    static BigDecimal refundedRevenue(Sale sale, BigDecimal grand, BigDecimal tax) {
        if (sale.getPayments() == null || grand.signum() <= 0) {
            return BigDecimal.ZERO;
        }
        BigDecimal refundedGross = BigDecimal.ZERO;
        for (Payment payment : sale.getPayments()) {
            if (payment.getStatus() == Payment.PaymentStatus.REFUNDED && payment.getAmount() != null) {
                refundedGross = refundedGross.add(payment.getAmount().abs());
            }
        }
        refundedGross = refundedGross.subtract(nz(sale.getCreditReturnCash())).max(BigDecimal.ZERO);
        if (refundedGross.signum() == 0) {
            return BigDecimal.ZERO;
        }
        BigDecimal revenue = grand.subtract(tax);
        return refundedGross.multiply(revenue).divide(grand, 2, RoundingMode.HALF_UP).max(BigDecimal.ZERO);
    }

    private static BigDecimal returnedQty(SaleLine line) {
        BigDecimal qty = nz(line.getQuantity());
        return nz(line.getRefundedQuantity()).min(qty).max(BigDecimal.ZERO);
    }

    private static BigDecimal nz(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }
}
