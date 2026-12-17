package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.DailyPurchase;
import com.kaknnea.pos.domain.GoodsReceipt;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.SupplierInvoice;
import com.kaknnea.pos.dto.ReportDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DailyPurchaseRepository;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.repository.PurchaseOrderRepository;
import com.kaknnea.pos.repository.SupplierInvoiceRepository;
import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * Purchase cost per supplier, per day and in total, with day-to-day purchases
 * added in. Two suppliers, one day-to-day buyer (no supplier).
 */
@ExtendWith(MockitoExtension.class)
class PurchaseCostReportServiceTest {

    static final LocalDate DAY1 = LocalDate.parse("2026-10-05");
    static final LocalDate DAY2 = LocalDate.parse("2026-10-06");

    @Mock PurchaseOrderRepository orders;
    @Mock GoodsReceiptRepository receipts;
    @Mock SupplierInvoiceRepository bills;
    @Mock DailyPurchaseRepository dailyRepo;
    @Mock com.kaknnea.pos.repository.PurchaseReturnRepository returnsRepo;

    PurchaseCostReportService service;
    Supplier acme;
    Supplier beta;

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    private static void assertMoney(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual);
    }

    private static Supplier supplier(long id, String name) {
        Supplier s = new Supplier();
        ReflectionTestUtils.setField(s, "id", id);
        s.setName(name);
        return s;
    }

    private static Instant noon(LocalDate day) {
        return day.atTime(12, 0).toInstant(java.time.ZoneOffset.UTC);
    }

    private PurchaseOrder order(Supplier s, String total, String status) {
        PurchaseOrder o = new PurchaseOrder();
        o.setSupplier(s);
        o.setTotalAmount(d(total));
        o.setStatus(status);
        o.setOrderedAt(noon(DAY1));
        return o;
    }

    private GoodsReceipt receipt(Supplier s, String total, LocalDate day) {
        GoodsReceipt r = new GoodsReceipt();
        r.setSupplier(s);
        r.setTotalAmount(d(total));
        r.setStatus("POSTED");
        r.setReceivedAt(noon(day));
        return r;
    }

    private SupplierInvoice bill(Supplier s, String total, String paid, String outstanding, LocalDate day, String status) {
        SupplierInvoice i = new SupplierInvoice();
        i.setSupplier(s);
        i.setTotalAmount(d(total));
        i.setPaidAmount(d(paid));
        i.setOutstandingAmount(d(outstanding));
        i.setInvoiceDate(day);
        i.setStatus(status);
        return i;
    }

    private DailyPurchase daily(LocalDate day, String total) {
        DailyPurchase p = new DailyPurchase();
        p.setPurchaseDate(day);
        p.setTotalPrice(d(total));
        return p;
    }

    @BeforeEach
    void setUp() {
        service = new PurchaseCostReportService(orders, receipts, bills, dailyRepo, returnsRepo);
        acme = supplier(1, "Acme Meats");
        beta = supplier(2, "Beta Drinks");

        lenient().when(orders.findReportOrders(any(), any())).thenReturn(List.of(
                order(acme, "500000", "APPROVED"),
                order(acme, "100000", "CANCELLED"), // not a commitment: left out
                order(beta, "200000", "RECEIVED")));
        lenient().when(receipts.findReportReceipts(any(), any())).thenReturn(List.of(
                receipt(acme, "300000", DAY1),
                receipt(beta, "200000", DAY2)));
        lenient().when(bills.findReportInvoices(any(), any())).thenReturn(List.of(
                bill(acme, "320000", "100000", "220000", DAY1, "OPEN"),
                bill(beta, "200000", "200000", "0", DAY2, "PAID"),
                bill(beta, "999999", "0", "999999", DAY2, "DRAFT"),   // a draft is not a cost yet
                bill(acme, "888888", "0", "888888", DAY2, "VOID")));   // neither is a voided one
        lenient().when(dailyRepo.findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(any(), any()))
                .thenReturn(List.of(daily(DAY1, "45000"), daily(DAY1, "11500"), daily(DAY2, "12000")));
    }

    @Test
    void breaksDownEachSupplierFromOrderedToOutstanding() {
        var r = service.purchaseCost(DAY1, DAY2, CostBasis.BILLED);

        assertEquals(2, r.getSuppliers().size());
        var acmeRow = r.getSuppliers().stream().filter(x -> x.getSupplierId() == 1).findFirst().orElseThrow();
        assertEquals("Acme Meats", acmeRow.getSupplierName());
        assertEquals(1, acmeRow.getPurchaseOrders()); // the cancelled one is not counted
        assertMoney("500000", acmeRow.getOrderedValue());
        assertMoney("300000", acmeRow.getReceivedValue());
        assertMoney("320000", acmeRow.getBilledValue());
        assertMoney("100000", acmeRow.getPaidValue());
        assertMoney("220000", acmeRow.getOutstandingValue());

        var betaRow = r.getSuppliers().stream().filter(x -> x.getSupplierId() == 2).findFirst().orElseThrow();
        assertEquals(1, betaRow.getSupplierBills()); // the draft is not counted
        assertMoney("200000", betaRow.getBilledValue());
    }

    @Test
    void billedBasisCountsWhatSuppliersBilledPlusDailyPurchases() {
        var r = service.purchaseCost(DAY1, DAY2, CostBasis.BILLED);
        var t = r.getTotals();

        assertEquals("BILLED", r.getCostBasis());
        assertMoney("520000", t.getSupplierCost());      // 320,000 + 200,000
        assertMoney("68500", t.getDailyPurchases());     // 45,000 + 11,500 + 12,000
        assertEquals(3, t.getDailyPurchaseCount());
        assertMoney("588500", t.getTotalPurchaseCost()); // 520,000 + 68,500
        assertEquals(2, t.getSuppliers());
        // The other figures are still reported, just not counted as cost.
        assertMoney("700000", t.getOrderedValue());      // 500,000 + 200,000 (cancelled left out)
        assertMoney("500000", t.getReceivedValue());
    }

    @Test
    void receivedBasisCountsWhatArrivedInstead() {
        var t = service.purchaseCost(DAY1, DAY2, CostBasis.RECEIVED).getTotals();

        assertMoney("500000", t.getSupplierCost());      // 300,000 + 200,000
        assertMoney("568500", t.getTotalPurchaseCost()); // 500,000 + 68,500
    }

    @Test
    void biggestCostSupplierIsListedFirst() {
        // Billed: Acme 320,000 beats Beta 200,000.
        assertEquals("Acme Meats", service.purchaseCost(DAY1, DAY2, CostBasis.BILLED).getSuppliers().get(0).getSupplierName());
    }

    @Test
    void dayRowsCombineSupplierCostAndDailyPurchases() {
        var days = service.purchaseCost(DAY1, DAY2, CostBasis.BILLED).getDaily();

        assertEquals(List.of(DAY1, DAY2), days.stream().map(ReportDtos.PurchaseCostDayRow::getDate).toList());
        var d1 = days.get(0);
        assertMoney("320000", d1.getSupplierCost());
        assertMoney("56500", d1.getDailyPurchases());
        assertEquals(2, d1.getDailyPurchaseCount());
        assertMoney("376500", d1.getTotalCost());
        var d2 = days.get(1);
        assertMoney("200000", d2.getSupplierCost());
        assertMoney("12000", d2.getDailyPurchases());
        assertMoney("212000", d2.getTotalCost());
        // The days add up to the total.
        assertMoney("588500", d1.getTotalCost().add(d2.getTotalCost()));
    }

    @Test
    void receivedBasisPutsEachReceiptOnTheDayItArrived() {
        var days = service.purchaseCost(DAY1, DAY2, CostBasis.RECEIVED).getDaily();

        assertMoney("300000", days.get(0).getSupplierCost()); // received on day 1
        assertMoney("200000", days.get(1).getSupplierCost()); // received on day 2
    }

    @Test
    void aPeriodWithNothingIsAllZero() {
        when(orders.findReportOrders(any(), any())).thenReturn(List.of());
        when(receipts.findReportReceipts(any(), any())).thenReturn(List.of());
        when(bills.findReportInvoices(any(), any())).thenReturn(List.of());
        when(dailyRepo.findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(any(), any()))
                .thenReturn(List.of());

        var r = service.purchaseCost(DAY1, DAY2, CostBasis.BILLED);

        assertEquals(0, r.getSuppliers().size());
        assertEquals(0, r.getDaily().size());
        assertMoney("0", r.getTotals().getTotalPurchaseCost());
    }

    @Test
    void badDatesAreRefused() {
        assertThrows(ApiException.class, () -> service.purchaseCost(DAY2, DAY1, CostBasis.BILLED));
        assertThrows(ApiException.class, () -> service.purchaseCost(null, DAY1, CostBasis.BILLED));
    }

    @Test
    void aPurchaseReturnLowersPurchaseCostButIsNotRevenueOrCogs() {
        com.kaknnea.pos.domain.PurchaseReturn posted = new com.kaknnea.pos.domain.PurchaseReturn();
        posted.setStatus("POSTED");
        posted.setTotalAmount(d("20000"));
        com.kaknnea.pos.domain.PurchaseReturn voided = new com.kaknnea.pos.domain.PurchaseReturn();
        voided.setStatus("VOID");
        voided.setTotalAmount(d("99999"));
        when(returnsRepo.findAllByReturnDateBetween(any(), any())).thenReturn(List.of(posted, voided));

        var t = service.purchaseCost(DAY1, DAY2, CostBasis.BILLED).getTotals();

        assertMoney("20000", t.getPurchaseReturns());
        assertMoney(t.getTotalPurchaseCost().subtract(d("20000")).toPlainString(), t.getNetPurchaseCost());
    }

    @Test
    void purchaseLinesCarryTheItemDetailOfTheChosenBasisAndDailyPurchases() {
        var r = service.purchaseCost(DAY1, DAY2, CostBasis.BILLED);

        // bills in the fixture have no lines; the three daily purchases are always listed
        assertEquals(3, r.getLines().stream().filter(l -> "DAILY".equals(l.getDocumentType())).count());
    }
}
