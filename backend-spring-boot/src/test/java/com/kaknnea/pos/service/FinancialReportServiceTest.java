package com.kaknnea.pos.service;

import static com.kaknnea.pos.service.FinancialTestData.d;
import static com.kaknnea.pos.service.FinancialTestData.line;
import static com.kaknnea.pos.service.FinancialTestData.product;
import static com.kaknnea.pos.service.FinancialTestData.sale;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.DailyPurchase;
import com.kaknnea.pos.domain.EmployeeExpense;
import com.kaknnea.pos.domain.Expense;
import com.kaknnea.pos.domain.OtherIncome;
import com.kaknnea.pos.domain.PayrollRun;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.util.BusinessTime;
import java.time.LocalDateTime;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.dto.FinancialReportDtos;
import com.kaknnea.pos.repository.DailyPurchaseRepository;
import com.kaknnea.pos.repository.EmployeeExpenseRepository;
import com.kaknnea.pos.repository.ExpenseRepository;
import com.kaknnea.pos.repository.OtherIncomeRepository;
import com.kaknnea.pos.repository.PayrollRunRepository;
import com.kaknnea.pos.repository.SaleRepository;
import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

/**
 * Profit &amp; Loss, COGS, Income and Gross Profit with real numbers for one day:
 *
 * <pre>
 *   POS sale     2 x 4,000 (cost 2,000)         revenue  8,000   COGS 4,000
 *   QR sale      1 x 10,000 +10% tax (cost 6,000) revenue 10,000  COGS 6,000   (customer pays 11,000)
 *   Waiter sale  1 x 1,000,000 on CREDIT (cost 600,000)
 *   other income 500        rent expense 3,000   payroll 2,000   daily purchases 1,000
 * </pre>
 * There is deliberately no supplier repository here: purchases are not part of profit.
 */
class FinancialReportServiceTest {

    static final LocalDate DAY = LocalDate.parse("2026-10-06");

    SaleRepository sales = mock(SaleRepository.class);
    ExpenseRepository expenses = mock(ExpenseRepository.class);
    OtherIncomeRepository otherIncomes = mock(OtherIncomeRepository.class);
    PayrollRunRepository payrollRuns = mock(PayrollRunRepository.class);
    EmployeeExpenseRepository employeeExpenses = mock(EmployeeExpenseRepository.class);
    DailyPurchaseRepository dailyPurchases = mock(DailyPurchaseRepository.class);
    com.kaknnea.pos.repository.PaymentRepository payments = mock(com.kaknnea.pos.repository.PaymentRepository.class);
    com.kaknnea.pos.repository.CustomerCreditAllocationRepository allocations =
            mock(com.kaknnea.pos.repository.CustomerCreditAllocationRepository.class);
    FinancialReportService service;

    List<Sale> saleList = new ArrayList<>();

    private static void assertMoney(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual);
    }

    @BeforeEach
    void setUp() {
        service = new FinancialReportService(sales, expenses, otherIncomes, payrollRuns, employeeExpenses, dailyPurchases,
                payments, allocations);

        saleList.add(sale("PAID", "POS", DAY, line(product(1, "Coffee", "9999"), "2", "4000", "2000", 0)));
        saleList.add(sale("PAID", "CUSTOMER", DAY, line(product(2, "Burger", "9999"), "1", "10000", "6000", 0.10)));
        saleList.add(sale("CREDIT", "WAITER", DAY, line(product(3, "Banquet", "9999"), "1", "1000000", "600000", 0)));
        when(sales.findReportSalesByInvoiceDate(any(), any(), any(), any(), any())).thenReturn(saleList);

        OtherIncome income = new OtherIncome();
        income.setStatus("APPROVED");
        income.setIncomeDate(DAY);
        income.setAmount(d("500"));
        OtherIncome draft = new OtherIncome();
        draft.setStatus("DRAFT");
        draft.setIncomeDate(DAY);
        draft.setAmount(d("77777"));
        when(otherIncomes.findAllByActiveTrueAndIncomeDateBetween(any(), any(), any())).thenReturn(List.of(income, draft));

        Expense rent = new Expense();
        rent.setStatus("APPROVED");
        rent.setExpenseDate(DAY);
        rent.setAmount(d("3000"));
        Expense unapproved = new Expense();
        unapproved.setStatus("DRAFT");
        unapproved.setExpenseDate(DAY);
        unapproved.setAmount(d("99999"));
        when(expenses.findAllByActiveTrueAndExpenseDateBetween(any(), any(), any())).thenReturn(List.of(rent, unapproved));

        PayrollRun paid = new PayrollRun();
        paid.setStatus("PAID");
        paid.setPayDate(DAY);
        paid.setTotalGross(d("2000"));
        PayrollRun draftRun = new PayrollRun();
        draftRun.setStatus("DRAFT");
        draftRun.setPayDate(DAY);
        draftRun.setTotalGross(d("88888"));
        PayrollRun otherMonth = new PayrollRun();
        otherMonth.setStatus("PAID");
        otherMonth.setPayDate(DAY.minusMonths(1));
        otherMonth.setTotalGross(d("55555"));
        when(payrollRuns.findAllByActiveTrue(any())).thenReturn(List.of(paid, draftRun, otherMonth));

        when(employeeExpenses.findAllByActiveTrue(any())).thenReturn(List.of());

        DailyPurchase purchase = new DailyPurchase();
        purchase.setPurchaseDate(DAY);
        purchase.setTotalPrice(d("1000"));
        when(dailyPurchases.findByActiveTrueAndPurchaseDateBetweenOrderByPurchaseDateDescIdDesc(any(), any()))
                .thenReturn(List.of(purchase));
    }

    @Test
    void profitAndLossFollowsTheFinancialModel() {
        var totals = service.profitLoss(DAY, DAY, true).getTotals();

        assertMoney("1018000", totals.getSalesRevenue());     // 8,000 + 10,000 (tax excluded) + 1,000,000
        assertMoney("1000", totals.getTaxCollected());        // memo only
        assertMoney("500", totals.getOtherIncome());          // the DRAFT 77,777 is ignored
        assertMoney("1018500", totals.getTotalIncome());
        assertMoney("610000", totals.getCogs());              // 4,000 + 6,000 + 600,000
        assertMoney("408000", totals.getGrossProfit());       // 1,018,000 - 610,000
        assertMoney("3000", totals.getExpenses());            // the DRAFT 99,999 is ignored
        assertMoney("2000", totals.getPayroll());             // counted once; DRAFT run and other month ignored
        assertMoney("1000", totals.getDailyPurchases());
        assertMoney("6000", totals.getOperatingExpenses());
        assertMoney("402500", totals.getNetProfit());         // 408,000 + 500 - 6,000
        assertMoney("40.08", totals.getGrossMarginPercent()); // 408,000 / 1,018,000
        assertMoney("39.52", totals.getNetMarginPercent());   // 402,500 / 1,018,500
        assertEquals(true, totals.isCostComplete());
    }

    @Test
    void dailyPurchasesCanBeLeftOut() {
        var totals = service.profitLoss(DAY, DAY, false).getTotals();

        assertMoney("0", totals.getDailyPurchases());
        assertFalse(totals.isDailyPurchasesIncluded());
        assertMoney("5000", totals.getOperatingExpenses());
    }

    @Test
    void payrollIsCountedExactlyOnce() {
        var response = service.profitLoss(DAY, DAY, false);

        assertMoney("2000", response.getTotals().getPayroll());
        var payrollBuckets = response.getExpenseByCategory().stream().filter(b -> "payroll".equals(b.getKey())).toList();
        assertEquals(1, payrollBuckets.size());
        assertMoney("2000", payrollBuckets.get(0).getAmount());
    }

    @Test
    void approvedEmployeeExpensesAreOperatingExpenses() {
        EmployeeExpense claim = new EmployeeExpense();
        claim.setStatus("PAID");
        claim.setExpenseDate(DAY);
        claim.setAmount(d("700"));
        EmployeeExpense draft = new EmployeeExpense();
        draft.setStatus("DRAFT");
        draft.setExpenseDate(DAY);
        draft.setAmount(d("9"));
        when(employeeExpenses.findAllByActiveTrue(any())).thenReturn(List.of(claim, draft));

        assertMoney("700", service.profitLoss(DAY, DAY, false).getTotals().getEmployeeExpenses());
    }

    @Test
    void aCreditSaleIsRevenueOnceAndTheRepaymentIsNotMoreRevenue() {
        var before = service.profitLoss(DAY, DAY, true).getTotals().getSalesRevenue();

        // the customer pays the 1,000,000 debt later: only the sale's paid amount changes
        Sale credit = saleList.get(2);
        credit.setPaidAmount(d("1000000"));
        credit.setStatus("PAID");

        assertMoney(before.toPlainString(), service.profitLoss(DAY, DAY, true).getTotals().getSalesRevenue());
    }

    @Test
    void incomeReportKeepsSalesAndOtherIncomeApartAndShowsCashVersusOwed() {
        var report = service.income(DAY, DAY, null);

        assertMoney("1018000", report.getTotals().getSalesRevenue());
        assertMoney("500", report.getTotals().getOtherIncome());
        assertMoney("1018500", report.getTotals().getTotalIncome());
        assertMoney("1000000", report.getTotals().getReceivableOutstanding()); // the credit sale
        assertMoney("19000", report.getTotals().getCashReceivedOnSales());     // 8,000 + 11,000 (tax included)
        assertEquals(List.of("POS", "QR", "WAITER", "OTHER"),
                report.getByChannel().stream().map(FinancialReportDtos.AmountBucket::getKey).toList());
    }

    @Test
    void incomeCanBeFilteredToOneChannel() {
        var report = service.income(DAY, DAY, "qr");

        assertMoney("10000", report.getTotals().getSalesRevenue());
        assertMoney("0", report.getTotals().getOtherIncome());
    }

    @Test
    void cogsReportListsEachLineWithItsHistoricalCost() {
        var report = service.cogs(DAY, DAY, 1L, null, null, null);

        assertEquals(1, report.getRows().size());
        var row = report.getRows().get(0);
        assertMoney("2000", row.getUnitCost());            // not the product's current 9,999
        assertMoney("4000", row.getCogs());
        assertMoney("8000", row.getRevenue());
        assertMoney("4000", row.getGrossProfit());
        assertEquals("POS", row.getChannel());
    }

    @Test
    void cogsReportFlagsLinesWithNoHistoricalCost() {
        saleList.add(sale("PAID", "POS", DAY, line(product(4, "Legacy", "123"), "1", "5000", null, 0)));

        var report = service.cogs(DAY, DAY, 4L, null, null, null);

        assertFalse(report.getTotals().isCostComplete());
        assertEquals(1, report.getTotals().getUncostedLines());
        assertMoney("0", report.getTotals().getCogs());
        assertEquals(null, report.getRows().get(0).getGrossProfit());
    }

    @Test
    void grossProfitBreakdownsAddUpToTheTotal() {
        var report = service.grossProfit(DAY, DAY);

        assertMoney("1018000", report.getTotals().getRevenue());
        assertMoney("610000", report.getTotals().getCogs());
        for (var buckets : List.of(report.getByDay(), report.getByProduct(), report.getByCategory(),
                report.getByChannel())) {
            assertMoney("1018000", buckets.stream().map(FinancialReportDtos.ProfitBucket::getRevenue)
                    .reduce(BigDecimal.ZERO, BigDecimal::add));
        }
        assertEquals(List.of("POS", "QR", "WAITER").size(), report.getByChannel().size());
    }

    @Test
    void withNoSalesTheMarginsAreZeroNotAnError() {
        saleList.clear();

        var totals = service.profitLoss(DAY, DAY, false).getTotals();

        assertMoney("0", totals.getSalesRevenue());
        assertMoney("0", totals.getGrossMarginPercent());
        assertMoney("500", totals.getTotalIncome());
        assertMoney("-4500", totals.getNetProfit()); // 500 other income - 5,000 expenses
    }

    @Test
    void zeroIncomeGivesAZeroNetMargin() {
        saleList.clear();
        when(otherIncomes.findAllByActiveTrueAndIncomeDateBetween(any(), any(), any())).thenReturn(List.of());

        assertMoney("0", service.profitLoss(DAY, DAY, false).getTotals().getNetMarginPercent());
    }

    @Test
    void salesAreLookedUpByTheBusinessDayInPhnomPenh() {
        service.profitLoss(DAY, DAY, false);

        ArgumentCaptor<Instant> from = ArgumentCaptor.forClass(Instant.class);
        ArgumentCaptor<Instant> to = ArgumentCaptor.forClass(Instant.class);
        verify(sales).findReportSalesByInvoiceDate(eq(DAY), eq(DAY), from.capture(), to.capture(), any());
        // Phnom Penh is UTC+7: 2026-10-06 starts at 2026-10-05T17:00Z and lasts 24 hours
        assertEquals(Instant.parse("2026-10-05T17:00:00Z"), from.getValue());
        assertEquals(Instant.parse("2026-10-06T17:00:00Z"), to.getValue());
    }

    @Test
    void aSaleWithoutAnOrderDateIsFiledUnderItsPhnomPenhDay() {
        // 2026-10-06T18:30Z is already 2026-10-07 01:30 in Phnom Penh
        Sale late = sale("PAID", "POS", null, line(product(5, "Late", "1"), "1", "100", "50", 0));
        late.setCreatedAt(Instant.parse("2026-10-06T18:30:00Z"));
        saleList.clear();
        saleList.add(late);

        var daily = service.profitLoss(DAY, DAY.plusDays(1), false).getDaily();

        assertMoney("0", daily.get(0).getSalesRevenue());
        assertMoney("100", daily.get(1).getSalesRevenue());
    }

    @Test
    void purchaseSpendingIsNotCogs() {
        // the service has no supplier or goods-receipt data at all: COGS only comes from sale lines
        saleList.clear();

        var totals = service.profitLoss(DAY, DAY, false).getTotals();

        assertMoney("0", totals.getCogs());
    }

    // ── business day: Phnom Penh midnight ───────────────────────────────

    @Test
    void salesAroundPhnomPenhMidnightLandOnTheRightDay() {
        // Phnom Penh is UTC+7. 23:59 on Oct 1 is 16:59Z; 00:00 and 00:30 on Oct 2 are 17:00Z and 17:30Z.
        Sale at2359 = sale("PAID", "POS", null, line(product(5, "A", "1"), "1", "100", "50", 0));
        at2359.setCreatedAt(Instant.parse("2026-10-01T16:59:00Z"));
        Sale at0000 = sale("PAID", "POS", null, line(product(6, "B", "1"), "1", "200", "50", 0));
        at0000.setCreatedAt(Instant.parse("2026-10-01T17:00:00Z"));
        Sale at0030 = sale("PAID", "POS", null, line(product(7, "C", "1"), "1", "400", "50", 0));
        at0030.setCreatedAt(Instant.parse("2026-10-01T17:30:00Z"));
        saleList.clear();
        saleList.addAll(List.of(at2359, at0000, at0030));

        var daily = service.profitLoss(LocalDate.parse("2026-10-01"), LocalDate.parse("2026-10-02"), false).getDaily();

        assertMoney("100", daily.get(0).getSalesRevenue());   // October 1: only the 23:59 sale
        assertMoney("600", daily.get(1).getSalesRevenue());   // October 2: 00:00 and 00:30
    }

    @Test
    void aCreditRepaymentIsFiledUnderItsPhnomPenhPaymentDay() {
        java.time.ZoneId server = java.time.ZoneId.systemDefault();
        Payment late = repayment(LocalDateTime.ofInstant(Instant.parse("2026-10-01T16:30:00Z"), server), 11L);   // 23:30 Oct 1
        Payment after = repayment(LocalDateTime.ofInstant(Instant.parse("2026-10-01T17:30:00Z"), server), 12L);  // 00:30 Oct 2
        when(payments.findReportPayments(eq(Payment.PaymentStatus.COMPLETED), any(), any())).thenReturn(List.of(late, after));
        when(payments.findReportPayments(eq(Payment.PaymentStatus.REFUNDED), any(), any())).thenReturn(List.of());
        when(allocations.findPaymentIdsWithAllocations(any())).thenReturn(List.of(11L, 12L));

        var rows = service.income(LocalDate.parse("2026-10-01"), LocalDate.parse("2026-10-02"), null).getCollections();

        assertEquals(LocalDate.parse("2026-10-01"), rows.stream().filter(r -> "REF-11".equals(r.getReference())).findFirst().orElseThrow().getDate());
        assertEquals(LocalDate.parse("2026-10-02"), rows.stream().filter(r -> "REF-12".equals(r.getReference())).findFirst().orElseThrow().getDate());
    }

    private static Payment repayment(LocalDateTime createdAt, long id) {
        Payment payment = new Payment();
        payment.setId(id);
        payment.setStatus(Payment.PaymentStatus.COMPLETED);
        payment.setAmount(d("500000"));
        payment.setCreatedAt(createdAt);
        payment.setReferenceNumber("REF-" + id);
        return payment;
    }

    // ── refunds: reported on the ORIGINAL sale date (intentional) ───────

    @Test
    void aRefundMadeLaterReducesTheOriginalSaleDayNotTheRefundDay() {
        LocalDate oct1 = LocalDate.parse("2026-10-01");
        LocalDate oct5 = LocalDate.parse("2026-10-05");
        Sale original = sale("PARTIALLY_REFUNDED", "POS", oct1, line(product(8, "Cake", "1"), "2", "5000", "2000", 0));
        // refunded on Oct 5: a separate negative REFUNDED payment dated Oct 5 (16:00 Phnom Penh)
        Payment refund = FinancialTestData.refundPayment(original, "4000");
        refund.setCreatedAt(LocalDateTime.ofInstant(Instant.parse("2026-10-05T09:00:00Z"), java.time.ZoneId.systemDefault()));
        saleList.clear();
        saleList.add(original);

        var response = service.profitLoss(oct1, oct5, false);

        var day1 = response.getDaily().stream().filter(x -> oct1.equals(x.getDate())).findFirst().orElseThrow();
        var day5 = response.getDaily().stream().filter(x -> oct5.equals(x.getDate())).findFirst().orElseThrow();
        assertMoney("6000", day1.getSalesRevenue());   // 10,000 sold - 4,000 refunded, shown on Oct 1
        assertMoney("0", day5.getSalesRevenue());      // the refund day itself is not touched
        assertMoney("6000", response.getTotals().getSalesRevenue());
        assertMoney("4000", response.getTotals().getRefundedRevenue());
    }

    @Test
    void theCashViewDatesARefundByTheDayTheMoneyWentOut() {
        LocalDate oct1 = LocalDate.parse("2026-10-01");
        Sale original = sale("REFUNDED", "POS", oct1, line(product(9, "Tea", "1"), "1", "3000", "1000", 0));
        Payment refund = FinancialTestData.refundPayment(original, "3000");
        refund.setStatus(Payment.PaymentStatus.REFUNDED);
        when(payments.findReportPayments(eq(Payment.PaymentStatus.COMPLETED), any(), any())).thenReturn(List.of());
        when(payments.findReportPayments(eq(Payment.PaymentStatus.REFUNDED), any(), any())).thenReturn(List.of(refund));
        saleList.clear();

        var income = service.income(LocalDate.parse("2026-10-05"), LocalDate.parse("2026-10-05"), null);

        ArgumentCaptor<LocalDateTime> start = ArgumentCaptor.forClass(LocalDateTime.class);
        verify(payments).findReportPayments(eq(Payment.PaymentStatus.REFUNDED), start.capture(), any());
        assertEquals(LocalDateTime.class, start.getValue().getClass());
        assertEquals(LocalDate.parse("2026-10-05"), BusinessTime.dateOf(start.getValue().plusHours(8)));
        assertMoney("3000", income.getCollectionTotals().getRefundsPaid());
    }

    @Test
    void collectionTotalsSeparatePhysicalCashFromBankPayments() {
        LocalDate oct5 = LocalDate.parse("2026-10-05");
        Sale bankSale = sale("PAID", "POS", oct5, line(product(10, "Coffee", "1"), "1", "4", "1", 0));
        Payment khqr = new Payment();
        khqr.setSale(bankSale);
        khqr.setMethod("KHQR");
        khqr.setAmount(new BigDecimal("4"));
        khqr.setStatus(Payment.PaymentStatus.COMPLETED);
        when(payments.findReportPayments(eq(Payment.PaymentStatus.COMPLETED), any(), any())).thenReturn(List.of(khqr));
        when(payments.findReportPayments(eq(Payment.PaymentStatus.REFUNDED), any(), any())).thenReturn(List.of());
        saleList.clear();
        saleList.add(bankSale);

        var income = service.income(oct5, oct5, null);

        var totals = income.getCollectionTotals();
        assertMoney("0", totals.getCashPayments());
        assertMoney("4", totals.getNonCashPayments());
        assertMoney("0", totals.getNetPhysicalCash());
        assertMoney("4", totals.getNetNonCash());
        assertEquals(1, totals.getByMethod().size());
        assertEquals("KHQR", totals.getByMethod().get(0).getKey());
        assertMoney("4", totals.getByMethod().get(0).getAmount());
    }

    @Test
    void collectionTotalsNetCashChangeInsteadOfCountingTenderedCash() {
        LocalDate oct5 = LocalDate.parse("2026-10-05");
        Sale cashSale = sale("PAID", "POS", oct5, line(product(11, "Latte", "1"), "1", "5", "2", 0));
        cashSale.setPaidAmount(new BigDecimal("5"));
        cashSale.setChangeAmount(new BigDecimal("15"));
        Payment cashTender = new Payment();
        cashTender.setSale(cashSale);
        cashTender.setMethod("CASH");
        cashTender.setAmount(new BigDecimal("20")); // customer handed $20 for $5 coffee, $15 change returned
        cashTender.setStatus(Payment.PaymentStatus.COMPLETED);
        when(payments.findReportPayments(eq(Payment.PaymentStatus.COMPLETED), any(), any())).thenReturn(List.of(cashTender));
        when(payments.findReportPayments(eq(Payment.PaymentStatus.REFUNDED), any(), any())).thenReturn(List.of());
        saleList.clear();
        saleList.add(cashSale);

        var totals = service.income(oct5, oct5, null).getCollectionTotals();

        assertMoney("5", totals.getCashPayments());
        assertMoney("5", totals.getNetPhysicalCash());
        assertMoney("5", totals.getImmediatePayments());
        assertMoney("5", totals.getByMethod().get(0).getAmount());
    }

    @Test
    void purchasesModeZerosCogsAndSubtractsSupplierReceiptsWithoutDoubleCounting() {
        com.kaknnea.pos.repository.GoodsReceiptRepository grns =
                mock(com.kaknnea.pos.repository.GoodsReceiptRepository.class);
        com.kaknnea.pos.repository.PurchaseReturnRepository returnsRepo =
                mock(com.kaknnea.pos.repository.PurchaseReturnRepository.class);
        org.springframework.test.util.ReflectionTestUtils.setField(service, "goodsReceiptRepository", grns);
        org.springframework.test.util.ReflectionTestUtils.setField(service, "purchaseReturnRepository", returnsRepo);

        com.kaknnea.pos.domain.GoodsReceipt grn = new com.kaknnea.pos.domain.GoodsReceipt();
        grn.setTotalAmount(new BigDecimal("20"));
        grn.setStatus("POSTED");
        grn.setReceivedAt(BusinessTime.startOfDay(DAY).plusSeconds(3600));
        when(grns.findReportReceipts(any(), any())).thenReturn(List.of(grn));
        when(returnsRepo.findAllByReturnDateBetween(any(), any())).thenReturn(List.of());

        saleList.clear();
        saleList.add(sale("PAID", "POS", DAY, line(product(1, "Coca", "1"), "1", "11", "10", 0)));
        when(otherIncomes.findAllByActiveTrueAndIncomeDateBetween(any(), any(), any())).thenReturn(List.of());
        when(expenses.findAllByActiveTrueAndExpenseDateBetween(any(), any(), any())).thenReturn(List.of());
        when(payrollRuns.findAllByActiveTrue(any())).thenReturn(List.of());
        when(employeeExpenses.findAllByActiveTrue(any())).thenReturn(List.of());

        var res = service.profitLoss(DAY, DAY, false, "PURCHASES");

        assertEquals("PURCHASES", res.getProfitMode());
        assertMoney("11", res.getTotals().getSalesRevenue());
        assertMoney("0", res.getTotals().getCogs());
        assertMoney("20", res.getTotals().getSupplierPurchases());
        assertMoney("-9", res.getTotals().getNetProfit());
        assertMoney("20", res.getInventoryContext().getReceivedValue());
    }
}
