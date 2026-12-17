package com.kaknnea.pos.service;

import static com.kaknnea.pos.service.FinancialTestData.d;
import static com.kaknnea.pos.service.FinancialTestData.line;
import static com.kaknnea.pos.service.FinancialTestData.product;
import static com.kaknnea.pos.service.FinancialTestData.refundPayment;
import static com.kaknnea.pos.service.FinancialTestData.sale;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import java.math.BigDecimal;
import java.time.LocalDate;
import org.junit.jupiter.api.Test;

/** Revenue and COGS of one sale, from the sale's own recorded figures. */
class SaleFinancialsTest {

    static final LocalDate DAY = LocalDate.parse("2026-10-06");

    private static void assertMoney(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual);
    }

    @Test
    void historicalCostSurvivesALaterProductCostChange() {
        Product coffee = product(1, "Coffee", "2000");
        // sold 2 at 4,000 when the cost was 2,000
        Sale sale = sale("PAID", "POS", DAY, line(coffee, "2", "4000", "2000", 0));
        coffee.setCost(d("3000")); // later the product cost changes

        var figures = SaleFinancials.of(sale);

        assertMoney("8000", figures.netRevenue());
        assertMoney("4000", figures.cogs());          // 2 x 2,000, NOT 2 x 3,000
        assertMoney("4000", figures.grossProfit());
    }

    @Test
    void cogsMultipliesByQuantity() {
        var figures = SaleFinancials.of(sale("PAID", "POS", DAY,
                line(product(1, "A", "0"), "5", "1000", "400", 0),
                line(product(2, "B", "0"), "3", "2000", "1500", 0)));

        assertMoney("11000", figures.netRevenue());
        assertMoney("6500", figures.cogs());          // 5x400 + 3x1,500
    }

    @Test
    void taxIsNotRevenue() {
        // 10,000 of goods + 10% tax: the customer pays 11,000, revenue is 10,000
        var figures = SaleFinancials.of(sale("PAID", "POS", DAY,
                line(product(1, "A", "0"), "1", "10000", "6000", 0.10)));

        assertMoney("10000", figures.netRevenue());
        assertMoney("1000", figures.taxCollected());
    }

    @Test
    void anInvoiceDiscountLowersRevenueButNotCost() {
        SaleLine l = line(product(1, "A", "0"), "1", "10000", "6000", 0);
        l.setTaxableAmount(d("9000")); // 1,000 invoice discount spread onto the line
        Sale s = sale("PAID", "POS", DAY, l);
        s.setGrandTotal(d("9000"));

        var figures = SaleFinancials.of(s);

        assertMoney("9000", figures.netRevenue());
        assertMoney("6000", figures.cogs());
        assertMoney("3000", figures.grossProfit());
        assertMoney("1000", figures.lines().get(0).invoiceDiscountShare());
    }

    @Test
    void deliveryAndOtherChargesAreRevenueNotTiedToAProduct() {
        Sale s = sale("PAID", "POS", DAY, line(product(1, "A", "0"), "1", "10000", "6000", 0));
        s.setGrandTotal(d("12000"));
        s.setDeliveryCharge(d("2000"));

        var figures = SaleFinancials.of(s);

        assertMoney("12000", figures.netRevenue());
        assertMoney("2000", figures.chargesRevenue());
    }

    @Test
    void fullRefundByItemReversesRevenueAndCogs() {
        SaleLine l = line(product(1, "A", "0"), "1", "10000", "6000", 0);
        Sale s = sale("REFUNDED", "POS", DAY, l);
        l.setRefundedQuantity(d("1"));
        refundPayment(s, "10000");

        var figures = SaleFinancials.of(s);

        assertMoney("0", figures.netRevenue());
        assertMoney("0", figures.cogs());
        assertMoney("0", figures.grossProfit());
    }

    @Test
    void partialRefundReversesOnlyTheRefundedQuantity() {
        SaleLine l = line(product(1, "A", "0"), "4", "1000", "600", 0);
        Sale s = sale("PARTIALLY_REFUNDED", "POS", DAY, l);
        l.setRefundedQuantity(d("1"));
        refundPayment(s, "1000");

        var figures = SaleFinancials.of(s);

        assertMoney("3000", figures.netRevenue());   // 4,000 - 1,000
        assertMoney("1800", figures.cogs());          // 3 x 600
        assertMoney("1200", figures.grossProfit());
        assertMoney("1000", figures.lines().get(0).refundedRevenue());
    }

    @Test
    void aRefundOfATaxedSaleReversesTheNetOfTaxAmount() {
        SaleLine l = line(product(1, "A", "0"), "1", "10000", "6000", 0.10);
        Sale s = sale("REFUNDED", "POS", DAY, l);
        l.setRefundedQuantity(d("1"));
        refundPayment(s, "11000"); // the customer got 11,000 back, 1,000 of it tax

        var figures = SaleFinancials.of(s);

        assertMoney("0", figures.netRevenue());
        assertMoney("10000", figures.refundedRevenue());
    }

    @Test
    void anAmountOnlyRefundReversesRevenueButNotCogsBecauseNoStockCameBack() {
        SaleLine l = line(product(1, "A", "0"), "1", "10000", "6000", 0);
        Sale s = sale("PARTIALLY_REFUNDED", "POS", DAY, l);
        refundPayment(s, "2000"); // goodwill refund, no items named

        var figures = SaleFinancials.of(s);

        assertMoney("8000", figures.netRevenue());
        assertMoney("6000", figures.cogs());
        assertMoney("2000", figures.refundNotTiedToItems());
    }

    @Test
    void aLineWithNoRecordedCostIsUnknownNotZeroCostAndIsFlagged() {
        var figures = SaleFinancials.of(sale("PAID", "POS", DAY,
                line(product(1, "Old", "999"), "1", "5000", null, 0))); // product cost today is 999

        assertMoney("0", figures.cogs());               // today's 999 is NOT used
        assertEquals(1, figures.uncostedLines());
        assertMoney("5000", figures.uncostedRevenue());
        assertFalse(figures.lines().get(0).costKnown());
    }

    @Test
    void aCreditSaleCountsAsRevenueEvenThoughNothingWasPaid() {
        Sale s = sale("CREDIT", "POS", DAY, line(product(1, "A", "0"), "1", "1000000", "600000", 0));

        var figures = SaleFinancials.of(s);

        assertMoney("1000000", figures.netRevenue());
        assertMoney("0", s.getPaidAmount());
        assertTrue(figures.lines().get(0).costKnown());
    }

    // ── goods returned against a CREDIT sale (V149) ─────────────────────

    /** The state refundCreditSale leaves behind: totals reduced, originals kept in credit_return_*. */
    private static Sale returnedCreditSale(String origGrand, String returned, String cashBack) {
        SaleLine l = line(product(1, "A", "0"), "10", "10000", "6000", 0);
        l.setRefundedQuantity(d(returned).divide(d("10000")));
        Sale s = sale("CREDIT", "POS", DAY, l);
        s.setGrandTotal(d(origGrand).subtract(d(returned)));
        s.setCreditReturnAmount(d(returned));
        s.setCreditReturnCash(d(cashBack));
        s.setPaidAmount(d("0"));
        return s;
    }

    @Test
    void aCreditReturnReducesRevenueAndCogsByTheReturnedQuantityOnly() {
        Sale s = returnedCreditSale("100000", "20000", "0"); // 2 of 10 units back

        var figures = SaleFinancials.of(s);

        assertMoney("80000", figures.netRevenue());       // 100,000 original - 20,000 returned
        assertMoney("48000", figures.cogs());              // 8 x 6,000
        assertMoney("20000", figures.refundedRevenue());
    }

    @Test
    void aFullyReturnedCreditSaleIsWorthNothing() {
        Sale s = returnedCreditSale("100000", "100000", "0");
        s.getLines().get(0).setRefundedQuantity(d("10"));

        var figures = SaleFinancials.of(s);

        assertMoney("0", figures.netRevenue());
        assertMoney("0", figures.cogs());
    }

    @Test
    void cashHandedBackOnACreditReturnIsNotCountedAsASecondRefund() {
        Sale s = returnedCreditSale("100000", "100000", "40000");
        s.getLines().get(0).setRefundedQuantity(d("10"));
        refundPayment(s, "40000"); // the cash part of the same return

        var figures = SaleFinancials.of(s);

        assertMoney("100000", figures.refundedRevenue()); // once, not 140,000
        assertMoney("0", figures.netRevenue());
    }

    @Test
    void aLaterRefundAfterACreditReturnIsStillCounted() {
        // 20,000 returned while on credit, then the sale was paid and 10,000 more was refunded in cash
        Sale s = returnedCreditSale("100000", "20000", "0");
        s.getLines().get(0).setRefundedQuantity(d("3"));
        refundPayment(s, "10000");

        var figures = SaleFinancials.of(s);

        assertMoney("30000", figures.refundedRevenue());
        assertMoney("70000", figures.netRevenue());
        assertMoney("42000", figures.cogs()); // 7 x 6,000
    }

    @Test
    void theCreditReturnsTaxIsAddedBackWhenWorkingOutRevenue() {
        SaleLine l = line(product(1, "A", "0"), "1", "10000", "6000", 0.10); // 10,000 + 1,000 tax
        Sale s = sale("CREDIT", "POS", DAY, l);
        // all returned: totals reduced to nothing, originals kept
        s.setGrandTotal(BigDecimal.ZERO);
        s.setTaxAmount(BigDecimal.ZERO);
        s.setCreditReturnAmount(d("11000"));
        s.setCreditReturnTax(d("1000"));
        l.setRefundedQuantity(d("1"));

        var figures = SaleFinancials.of(s);

        assertMoney("10000", figures.revenueBeforeRefund());
        assertMoney("0", figures.netRevenue());
    }
}
