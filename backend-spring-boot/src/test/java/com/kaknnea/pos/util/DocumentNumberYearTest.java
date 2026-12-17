package com.kaknnea.pos.util;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.kaknnea.pos.domain.CustomerAdjustment;
import com.kaknnea.pos.domain.DiningSession;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.Sale;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * A derived document number (PREFIX-yyyy-id) is built from the document's CREATION date, never from the day it is displayed (decision 31):
 * a document created in 2026 shows 2026 when it is rendered with the clock in 2027. The year is the one of the business day in
 * Phnom Penh (UTC+7), not the UTC year.
 */
class DocumentNumberYearTest {

    private static final Instant CREATED_2026 = Instant.parse("2026-06-01T03:00:00Z");

    @BeforeEach
    void clockIs2027() {
        DocumentNumberUtil.useClockForTests(Clock.fixed(Instant.parse("2027-03-01T03:00:00Z"), ZoneOffset.UTC));
    }

    @AfterEach
    void restoreClock() {
        DocumentNumberUtil.useClockForTests(null);
    }

    private static Sale sale(String number) {
        Sale s = new Sale();
        s.setId(12L);
        s.setSaleNumber(number);
        s.setCreatedAt(CREATED_2026);
        return s;
    }

    @Test
    void saleTicketReceiptInvoiceAndEstimateNumbers_showTheYearTheSaleWasCreated() {
        assertEquals("TKT-2026-00012", DocumentNumberUtil.heldTicketNumber(sale(null)));
        assertEquals("TKT-2026-00012", DocumentNumberUtil.heldTicketNumber(sale("TKT-2026-00012")));
        assertEquals("INV-2026-00012", DocumentNumberUtil.saleNumber(sale(null)));
        assertEquals("INV-2026-00012", DocumentNumberUtil.saleNumber(sale("INV-2026-00012")));
        assertEquals("SR-2026-00012", DocumentNumberUtil.saleReceiptNumber(sale(null)));
        assertEquals("SR-2026-00012", DocumentNumberUtil.saleReceiptNumber(sale("SR-2026-00012")));
        assertEquals("EST-2026-00012", DocumentNumberUtil.estimateNumber(sale(null)));
    }

    @Test
    void aLegacyNumberStoredWithAnotherYear_isStillShownWithTheCreationYear() {
        assertEquals("INV-2026-00012", DocumentNumberUtil.saleNumber(sale("INV-2027-00012")));
        assertEquals("SR-2026-00012", DocumentNumberUtil.saleReceiptNumber(sale("12")));
    }

    @Test
    void theDisplayedSaleNumber_doesNotChangeWithTheClock() {
        Sale s = sale(null);
        s.setStatus("PAID");
        s.setPaymentTerms("CASH");
        s.setPaidAmount(java.math.BigDecimal.TEN);
        s.setGrandTotal(java.math.BigDecimal.TEN);
        String in2027 = DocumentNumberUtil.displaySaleNumber(s);
        DocumentNumberUtil.useClockForTests(Clock.fixed(Instant.parse("2031-01-01T00:00:00Z"), ZoneOffset.UTC));
        assertEquals(in2027, DocumentNumberUtil.displaySaleNumber(s));
    }

    @Test
    void paymentBillComboAdjustmentAndPurchaseNumbers_useTheirOwnCreationYear() {
        Payment p = new Payment();
        p.setId(5L);
        p.setCreatedAt(LocalDateTime.of(2026, 6, 1, 10, 0));
        assertEquals("PAY-2026-00005", DocumentNumberUtil.paymentReference(p));

        DiningSession d = new DiningSession();
        d.setId(8L);
        d.setCreatedAt(CREATED_2026);
        assertEquals("BILL-2026-00008", DocumentNumberUtil.billNumber(d));
        assertEquals("TK-2026-00008", DocumentNumberUtil.ticketNumber(d));
        assertEquals("CBILL-2026-00008", DocumentNumberUtil.combinedBillNumber(8L, CREATED_2026));

        CustomerAdjustment a = new CustomerAdjustment();
        a.setId(4L);
        a.setCreatedAt(CREATED_2026);
        assertEquals("ADJ-2026-00004", DocumentNumberUtil.adjustmentNumber(a));

        PurchaseOrder po = new PurchaseOrder();
        po.setId(3L);
        po.setCreatedAt(CREATED_2026);
        assertEquals("PO-2026-00003", DocumentNumberUtil.purchaseOrderNumber(po));
        GoodsReceipt grn = new GoodsReceipt();
        grn.setId(2L);
        grn.setCreatedAt(CREATED_2026);
        assertEquals("GRN-2026-00002", DocumentNumberUtil.goodsReceiptNumber(grn));
    }

    @Test
    void theYearIsTheBusinessDayInPhnomPenh_notTheUtcYear() {
        Sale s = sale(null);
        s.setCreatedAt(Instant.parse("2026-12-31T20:00:00Z")); // 03:00 on 1 January 2027 in Phnom Penh
        assertEquals("INV-2027-00012", DocumentNumberUtil.saleNumber(s));
    }

    @Test
    void aDocumentThatIsNotSavedYet_usesTheClock() {
        Sale s = sale(null);
        s.setCreatedAt(null);
        assertEquals("INV-2027-00012", DocumentNumberUtil.saleNumber(s));
    }
}
