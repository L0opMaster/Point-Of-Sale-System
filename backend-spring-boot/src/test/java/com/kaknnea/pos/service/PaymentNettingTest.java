package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.dto.ReportDtos;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;

/**
 * Payment-method totals must count what was KEPT, not what the customer handed
 * over. The report showed 1,696,500 of cash against 808,000 of net sales because
 * three sales were paid with big notes and the change was never taken off.
 */
class PaymentNettingTest {

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    private static void assertMoney(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual);
    }

    private static Payment pay(String method, String amount) {
        return Payment.builder().method(method).amount(d(amount)).build();
    }

    private static Sale sale(String paid, Payment... payments) {
        Sale s = new Sale();
        s.setPaidAmount(d(paid));
        s.setPayments(new ArrayList<>(List.of(payments)));
        return s;
    }

    private static List<String> kept(Sale s) {
        return PaymentNetting.keptAmounts(s.getPayments(), s.getPaidAmount()).stream()
                .map(BigDecimal::toPlainString).toList();
    }

    @Test
    void cashHandedOverIsReducedByTheChangeGivenBack() {
        // A 125,000 bill paid with a 1,000,000 note: 875,000 goes straight back.
        assertEquals(List.of("125000"), kept(sale("125000", pay("CASH", "1000000"))));
    }

    @Test
    void payingExactlyChangesNothing() {
        assertEquals(List.of("31000"), kept(sale("31000", pay("CASH", "31000"))));
    }

    @Test
    void changeComesOutOfTheCashNotTheCard() {
        // 120,000 bill: 50,000 on card + 100,000 cash -> 30,000 change, all from the cash.
        assertEquals(List.of("50000", "70000"),
                kept(sale("120000", pay("CARD", "50000"), pay("CASH", "100000"))));
    }

    @Test
    void changeIsSpreadOverSeveralCashPaymentsIfNeeded() {
        // 120,000 bill paid 50,000 + 100,000 cash = 150,000 -> 30,000 change.
        assertEquals(List.of("20000", "100000"),
                kept(sale("120000", pay("CASH", "50000"), pay("CASH", "100000"))));
    }

    @Test
    void aRefundIsNotMistakenForChange() {
        // 9,000 paid, then 3,000 refunded: a negative payment AND paidAmount down to 6,000.
        assertEquals(List.of("9000", "-3000"),
                kept(sale("6000", pay("CASH", "9000"), pay("CASH", "-3000"))));
    }

    @Test
    void withNoPaidAmountThePaymentsAreLeftAlone() {
        Sale s = new Sale();
        s.setPayments(new ArrayList<>(List.of(pay("CASH", "500"))));
        assertEquals(List.of("500"), PaymentNetting.keptAmounts(s.getPayments(), null).stream()
                .map(BigDecimal::toPlainString).toList());
    }

    @Test
    void theReportedCase_cashTotalsMatchTheSalesAgain() {
        // Three sales paid with big notes, plus one paid exactly.
        List<Sale> sales = List.of(
                sale("125000", pay("CASH", "1000000")), // 875,000 change
                sale("69000", pay("CASH", "80000")),    // 11,000 change
                sale("7500", pay("CASH", "10000")),     // 2,500 change
                sale("31000", pay("CASH", "31000")));

        // Before the fix this was 1,121,000 (the cash handed over). Now it is what the sales brought in.
        List<ReportDtos.PaymentBreakdown> rows = PaymentNetting.breakdown(sales);

        assertEquals(1, rows.size());
        assertEquals("CASH", rows.get(0).getMethod());
        assertMoney("232500", rows.get(0).getTotal()); // 125,000 + 69,000 + 7,500 + 31,000
        assertEquals(4, rows.get(0).getCount());        // still four payments
        assertMoney("232500", PaymentNetting.cashKept(sales));
    }

    @Test
    void methodsAreTotalledSeparately() {
        List<Sale> sales = List.of(
                sale("120000", pay("CARD", "50000"), pay("CASH", "100000")),
                sale("40000", pay("CARD", "40000")));

        var totals = PaymentNetting.methodTotals(sales);

        assertMoney("90000", totals.get("CARD"));
        assertMoney("70000", totals.get("CASH"));
        // Cash kept ignores the card.
        assertMoney("70000", PaymentNetting.cashKept(sales));
    }

    @Test
    void aSaleWithNoPaymentsAddsNothing() {
        Sale credit = new Sale();
        credit.setPaidAmount(BigDecimal.ZERO);
        assertEquals(0, PaymentNetting.breakdown(List.of(credit)).size());
    }
}
