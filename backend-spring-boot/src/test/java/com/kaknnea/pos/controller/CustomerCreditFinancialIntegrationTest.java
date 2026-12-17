package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.ExpenseCategory;
import com.kaknnea.pos.domain.OtherIncomeCategory;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ExpenseCategoryRepository;
import com.kaknnea.pos.repository.OtherIncomeCategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.SupplierRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.BusinessTime;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/**
 * Customer credit against the financial reports, end to end through the app's own endpoints.
 *
 * <p>The rule under test: a credit sale is REVENUE, COGS and gross profit on the day it is made, and
 * is a receivable until paid. A repayment is cash received and a smaller receivable — never income,
 * never profit. Money is plain units (price 1,000 = 1,000៛); each test reads the day's reports before
 * and after and asserts on the difference, so other data in the database cannot disturb it.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(
        username = CustomerCreditFinancialIntegrationTest.CASHIER,
        authorities = {
            "ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_REPORTS_VIEW", "PERM_COST_VIEW", "PERM_POS_REFUND", "PERM_EXPENSE_MANAGE",
            "PERM_CUSTOMER_MANAGE", "PERM_INVENTORY_MANAGE", "PERM_PURCHASE_MANAGE", "PERM_FINANCE_PAYABLES_VIEW", "PERM_FINANCE_PAYABLES_MANAGE", "PERM_ADMIN"
        })
class CustomerCreditFinancialIntegrationTest {

    // Store-scoped inventory trusts only a device bound to a register of that store (P2C-3A): these tests act as
    // the terminal of the store they use.
    @Autowired private com.kaknnea.pos.repository.DeviceRepository terminalDevices;
    @Autowired private com.kaknnea.pos.repository.RegisterRepository terminalRegisters;
    @Autowired private com.kaknnea.pos.repository.StoreRepository terminalStores;
    private StoreTerminals terminalSupport;

    private String terminal(long storeId) {
        if (terminalSupport == null) {
            terminalSupport = new StoreTerminals(terminalDevices, terminalRegisters, terminalStores);
        }
        return terminalSupport.forStore(storeId);
    }

    static final String CASHIER = "cashier@kaknnea.local";
    private static final String APPROVAL = ", \"managerEmail\": \"manager@kaknnea.local\", \"managerPassword\": \"Password123!\"";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private org.springframework.context.ApplicationContext applicationContext;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private SaleRepository saleRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private SupplierRepository supplierRepository;
    @Autowired private TableRepository tableRepository;
    @Autowired private ExpenseCategoryRepository expenseCategoryRepository;
    @Autowired private OtherIncomeCategoryRepository otherIncomeCategoryRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Category category;
    private Customer customer;
    private final String today = BusinessTime.today().toString();

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Credit Test Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(true);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);

        category = new Category();
        category.setNameEn("Credit Test");
        category.setNameKm("Credit Test");
        category.setActive(true);
        category = categoryRepository.save(category);

        User cashier = userRepository.findByEmail(CASHIER).orElseThrow();
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);

        customer = customer();
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Customer customer() {
        Customer c = new Customer();
        c.setCustomerCode("CRF-" + UUID.randomUUID().toString().substring(0, 8));
        c.setNameEn("Credit Customer");
        c.setNameKm("Credit Customer");
        c.setDisplayName("Credit Customer");
        return customerRepository.saveAndFlush(c);
    }

    private Product product(String price, String cost, boolean tracked) {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("CRF-" + suffix);
        p.setBarcode("CRFBC-" + suffix);
        p.setNameEn("Item " + suffix);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal(cost));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(tracked);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private long creditSale(Product product, int qty) throws Exception {
        return creditSale(product, qty, customer);
    }

    private long creditSale(Product product, int qty, Customer buyer) throws Exception {
        long id = createSale(product, qty, buyer);
        mockMvc.perform(post("/api/pos/sales/{id}/credit", id).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status").value("CREDIT"));
        return id;
    }

    private long createSale(Product product, int qty, Customer buyer) throws Exception {
        String customerPart = buyer == null ? "" : ", \"customerId\": " + buyer.getId();
        String body = "{ \"lines\": [ { \"productId\": %d, \"quantity\": %d } ]%s }".formatted(product.getId(), qty, customerPart);
        String response = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    private void payCash(long saleId, String amount) throws Exception {
        mockMvc.perform(post("/api/pos/sales/{id}/pay", saleId).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": " + amount + " } ] }"))
                .andExpect(status().isOk());
    }

    private void repay(long saleId, String amount) throws Exception {
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", saleId).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"amount\": " + amount + " }"))
                .andExpect(status().isOk());
    }

    private String collect(String amount, String idempotencyKey) throws Exception {
        return mockMvc.perform(post("/api/customers/{id}/collections", customer.getId())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"amount\": %s, \"paymentMethod\": \"CASH\", \"strategy\": \"FIFO\", \"idempotencyKey\": \"%s\" }"
                                .formatted(amount, idempotencyKey)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private String refund(long saleId, String body) throws Exception {
        var result = mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId).contentType(MediaType.APPLICATION_JSON).content(body))
                .andReturn().getResponse();
        assertEquals(200, result.getStatus(), result.getContentAsString());
        return result.getContentAsString();
    }

    private long firstLineId(long saleId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String json = mockMvc.perform(get("/api/pos/sales/{id}", saleId)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(json, "$.lines[0].id")).longValue();
    }

    private double balance() throws Exception {
        entityManager.flush();
        entityManager.clear();
        String json = mockMvc.perform(get("/api/customers/{id}", customer.getId())).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(json, "$.creditBalance")).doubleValue();
    }

    /** The day's figures at one moment; a test compares two of these. */
    private record Day(double revenue, double cogs, double gross, double opex, double net, double otherIncome,
            double totalIncome, double immediate, double repayments, double refunds, double receivable) {
        Day minus(Day o) {
            return new Day(revenue - o.revenue, cogs - o.cogs, gross - o.gross, opex - o.opex, net - o.net,
                    otherIncome - o.otherIncome, totalIncome - o.totalIncome, immediate - o.immediate,
                    repayments - o.repayments, refunds - o.refunds, receivable - o.receivable);
        }
    }

    private Day day() throws Exception {
        return day(today, today);
    }

    private Day day(String from, String to) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String pl = mockMvc.perform(get("/api/reports/profit-loss").param("from", from).param("to", to)
                        .param("includeDailyPurchases", "false"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        String inc = mockMvc.perform(get("/api/reports/income").param("from", from).param("to", to))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return new Day(
                n(pl, "$.totals.salesRevenue"), n(pl, "$.totals.cogs"), n(pl, "$.totals.grossProfit"),
                n(pl, "$.totals.operatingExpenses"), n(pl, "$.totals.netProfit"), n(pl, "$.totals.otherIncome"),
                n(inc, "$.totals.totalIncome"), n(inc, "$.collectionTotals.immediatePayments"),
                n(inc, "$.collectionTotals.creditRepayments"), n(inc, "$.collectionTotals.refundsPaid"),
                n(inc, "$.collectionTotals.receivableOutstandingNow"));
    }

    private static double n(String json, String path) {
        return ((Number) JsonPath.read(json, path)).doubleValue();
    }

    private static void assertDay(Day d, double revenue, double cogs, double opex, double immediate,
            double repayments, double receivable) {
        assertEquals(revenue, d.revenue, 0.001, "revenue");
        assertEquals(cogs, d.cogs, 0.001, "cogs");
        assertEquals(revenue - cogs, d.gross, 0.001, "gross profit");
        assertEquals(opex, d.opex, 0.001, "operating expenses");
        assertEquals(revenue - cogs - opex, d.net, 0.001, "net profit");
        assertEquals(immediate, d.immediate, 0.001, "immediate cash");
        assertEquals(repayments, d.repayments, 0.001, "credit repayments");
        assertEquals(receivable, d.receivable, 0.001, "receivable");
    }

    // ── 1. cash sale ────────────────────────────────────────────────────

    @Test
    void aCashSaleIsRevenueAndImmediateCashAndNoReceivable() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        long id = createSale(p, 1, null);
        payCash(id, "100000");
        assertDay(day().minus(before), 100000, 60000, 0, 100000, 0, 0);
    }

    // ── 2 + 8. credit sale and COGS ─────────────────────────────────────

    @Test
    void aCreditSaleIsRevenueCogsAndProfitNowAndAReceivable_withNoCash() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        creditSale(p, 1);
        Day d = day().minus(before);
        assertDay(d, 100000, 60000, 0, 0, 0, 100000);
        assertEquals(40000, d.gross, 0.001);
        assertEquals(100000, balance(), 0.001);
    }

    // ── 3 + 4. partial then full payment ────────────────────────────────

    @Test
    void repaymentsSettleTheReceivableButNeverChangeRevenueOrProfit() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        long id = creditSale(p, 1);
        Day afterSale = day().minus(before);

        repay(id, "30000");
        Day afterPartial = day().minus(before);
        assertDay(afterPartial, 100000, 60000, 0, 0, 30000, 70000);
        assertEquals(afterSale.totalIncome, afterPartial.totalIncome, 0.001, "a payment is not income");
        assertEquals(afterSale.net, afterPartial.net, 0.001, "a payment is not profit");
        assertEquals(70000, balance(), 0.001);

        repay(id, "70000");
        Day afterFull = day().minus(before);
        assertDay(afterFull, 100000, 60000, 0, 0, 100000, 0);
        assertEquals(afterSale.net, afterFull.net, 0.001);
        assertEquals(0, balance(), 0.001);
    }

    // ── 5. multiple payments ────────────────────────────────────────────

    @Test
    void severalRepaymentsCountTheSaleOnce() throws Exception {
        Product p = product("1000000", "600000", false);
        Day before = day();
        long id = creditSale(p, 1);
        repay(id, "300000");
        repay(id, "200000");
        repay(id, "500000");
        assertDay(day().minus(before), 1000000, 600000, 0, 0, 1000000, 0);
    }

    // ── 6. multiple credit sales, one collection ────────────────────────

    @Test
    void oneCollectionAcrossTwoCreditSalesAllocatesFifoAndAddsNoIncome() throws Exception {
        Product a = product("100000", "60000", false);
        Product b = product("200000", "120000", false);
        Day before = day();
        long saleA = creditSale(a, 1);
        long saleB = creditSale(b, 1);

        collect("150000", "k-" + UUID.randomUUID());

        assertDay(day().minus(before), 300000, 180000, 0, 0, 150000, 150000);
        assertEquals(150000, balance(), 0.001);
        entityManager.flush();
        entityManager.clear();
        // FIFO: the older sale is settled first, the rest goes to the newer one.
        assertEquals("PAID", saleRepository.findById(saleA).orElseThrow().getStatus());
        assertEquals(0, new BigDecimal("50000").compareTo(saleRepository.findById(saleB).orElseThrow().getPaidAmount()));
    }

    // ── 7. credit + expense, payment timing irrelevant ──────────────────

    @Test
    void expensesAndProfitDoNotDependOnWhenTheCustomerPays() throws Exception {
        Product p = product("1000000", "600000", false);
        ExpenseCategory ec = new ExpenseCategory();
        ec.setNameEn("Rent");
        ec.setNameKm("Rent");
        ec = expenseCategoryRepository.saveAndFlush(ec);
        Day before = day();

        long id = creditSale(p, 1);
        mockMvc.perform(post("/api/expenses").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"expenseDate\": \"%s\", \"categoryId\": %d, \"description\": \"Rent\", \"amount\": 100000 }"
                                .formatted(today, ec.getId())))
                .andExpect(status().isOk());

        Day unpaid = day().minus(before);
        assertDay(unpaid, 1000000, 600000, 100000, 0, 0, 1000000);
        assertEquals(300000, unpaid.net, 0.001);

        repay(id, "500000");

        Day halfPaid = day().minus(before);
        assertDay(halfPaid, 1000000, 600000, 100000, 0, 500000, 500000);
        assertEquals(300000, halfPaid.net, 0.001, "the 500,000 payment must not change net profit");
        assertEquals(unpaid.revenue, halfPaid.revenue, 0.001);
    }

    // ── 9. other income ─────────────────────────────────────────────────

    @Test
    void otherIncomeIsSeparateAndARepaymentIsNotOtherIncome() throws Exception {
        Product p = product("100000", "60000", false);
        OtherIncomeCategory oc = new OtherIncomeCategory();
        oc.setNameEn("Interest");
        oc.setNameKm("Interest");
        oc = otherIncomeCategoryRepository.saveAndFlush(oc);
        Day before = day();

        long id = creditSale(p, 1);
        mockMvc.perform(post("/api/other-incomes").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"incomeDate\": \"%s\", \"categoryId\": %d, \"description\": \"Interest\", \"amount\": 5000 }"
                                .formatted(today, oc.getId())))
                .andExpect(status().isOk());
        repay(id, "100000");

        Day d = day().minus(before);
        assertEquals(5000, d.otherIncome, 0.001, "only the real other income");
        assertEquals(105000, d.totalIncome, 0.001, "sales revenue + other income, no repayment");
        assertEquals(100000, d.repayments, 0.001);
    }

    // ── 10. dates: the sale day vs the payment day ──────────────────────

    @Test
    void creditSaleAndItsRepaymentLandOnTheirOwnDays() throws Exception {
        Product p = product("1000000", "600000", false);
        LocalDate saleDay = BusinessTime.today().minusDays(3);
        String yesterday = saleDay.toString();
        Day saleDayBefore = day(yesterday, yesterday);
        Day todayBefore = day();

        long id = creditSale(p, 1);
        Sale sale = saleRepository.findById(id).orElseThrow();
        sale.setOrderDate(saleDay); // the sale was made three days ago
        saleRepository.saveAndFlush(sale);

        repay(id, "1000000"); // and paid today

        Day onSaleDay = day(yesterday, yesterday).minus(saleDayBefore);
        assertEquals(1000000, onSaleDay.revenue, 0.001, "revenue is on the sale day");
        assertEquals(600000, onSaleDay.cogs, 0.001);
        assertEquals(0, onSaleDay.repayments, 0.001, "no cash was collected on the sale day");

        Day onPaymentDay = day().minus(todayBefore);
        assertEquals(0, onPaymentDay.revenue, 0.001, "paying must not add revenue today");
        assertEquals(0, onPaymentDay.gross, 0.001);
        assertEquals(1000000, onPaymentDay.repayments, 0.001, "the cash is on the payment day");
    }

    // ── 11. duplicate protection ────────────────────────────────────────

    @Test
    void theSameCollectionKeyTwiceIsOnePayment() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        creditSale(p, 1);
        String key = "dup-" + UUID.randomUUID();

        String first = collect("40000", key);
        String second = collect("40000", key);

        assertEquals(((Number) JsonPath.read(first, "$.paymentId")).longValue(),
                ((Number) JsonPath.read(second, "$.paymentId")).longValue());
        assertDay(day().minus(before), 100000, 60000, 0, 0, 40000, 60000);
        assertEquals(60000, balance(), 0.001);
    }

    @Test
    void aCollectionCannotExceedWhatIsOwed() throws Exception {
        creditSale(product("100000", "60000", false), 1);
        mockMvc.perform(post("/api/customers/{id}/collections", customer.getId())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"amount\": 100001, \"paymentMethod\": \"CASH\", \"strategy\": \"FIFO\", \"idempotencyKey\": \"over-%s\" }"
                                .formatted(UUID.randomUUID())))
                .andExpect(status().is4xxClientError());
    }

    // ── 12. customer balance across sales and payments ──────────────────

    @Test
    void theCustomerBalanceFollowsSalesAndPayments() throws Exception {
        long a = creditSale(product("100000", "60000", false), 1);
        long b = creditSale(product("200000", "120000", false), 1);
        assertEquals(300000, balance(), 0.001);
        repay(a, "100000");
        assertEquals(200000, balance(), 0.001);
        repay(b, "50000");
        assertEquals(150000, balance(), 0.001);
    }

    // ── 13. refunds of credit sales ─────────────────────────────────────

    @Test
    void refundingAWholeUnpaidCreditSaleReversesRevenueCogsReceivableAndStock() throws Exception {
        Product p = product("10000", "6000", true);
        stockIn(p, 10);
        Day before = day();
        long id = creditSale(p, 10);
        assertEquals(0, stock(p), 0.001);
        long lineId = firstLineId(id);

        String body = refund(id, "{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 10 } ]%s }".formatted(lineId, APPROVAL));

        assertEquals("REFUNDED", JsonPath.read(body, "$.status"));
        assertDay(day().minus(before), 0, 0, 0, 0, 0, 0);
        assertEquals(0, balance(), 0.001, "nothing is owed any more, and never negative");
        assertEquals(10, stock(p), 0.001, "the goods are back");
    }

    @Test
    void aPartialReturnOnAnUnpaidCreditSaleReducesOnlyThatQuantity() throws Exception {
        Product p = product("10000", "6000", true);
        stockIn(p, 10);
        Day before = day();
        long id = creditSale(p, 4);
        long lineId = firstLineId(id);

        String body = refund(id, "{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ]%s }".formatted(lineId, APPROVAL));

        assertEquals("CREDIT", JsonPath.read(body, "$.status"), "still owes for the other three");
        assertDay(day().minus(before), 30000, 18000, 0, 0, 0, 30000);
        assertEquals(30000, balance(), 0.001);
        assertEquals(7, stock(p), 0.001);
    }

    @Test
    void returningGoodsAfterAPartialPaymentRefundsOnlyTheCashAlreadyPaid() throws Exception {
        Product p = product("10000", "6000", true);
        stockIn(p, 10);
        Day before = day();
        long id = creditSale(p, 10); // 100,000 owed
        repay(id, "40000");           // 60,000 still owed
        long lineId = firstLineId(id);

        String body = refund(id, "{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 10 } ]%s }"
                .formatted(lineId, APPROVAL));

        assertEquals("REFUNDED", JsonPath.read(body, "$.status"));
        Day d = day().minus(before);
        assertEquals(0, d.revenue, 0.001);
        assertEquals(0, d.cogs, 0.001);
        assertEquals(0, d.receivable, 0.001, "no debt left");
        assertEquals(40000, d.repayments, 0.001, "the 40,000 was really collected");
        assertEquals(40000, d.refunds, 0.001, "and really handed back");
        assertEquals(0, balance(), 0.001);
        assertEquals(10, stock(p), 0.001);
    }

    @Test
    void aReturnSmallerThanWhatIsOwedLeavesTheRestOwedAndPaymentIntact() throws Exception {
        Product p = product("10000", "6000", false);
        Day before = day();
        long id = creditSale(p, 10);  // 100,000
        repay(id, "40000");           // 60,000 owed
        long lineId = firstLineId(id);

        refund(id, "{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 2 } ]%s }".formatted(lineId, APPROVAL));

        // 20,000 of goods back: owed 60,000 - 20,000 = 40,000; nothing handed back in cash.
        Day d = day().minus(before);
        assertDay(d, 80000, 48000, 0, 0, 40000, 40000);
        assertEquals(0, d.refunds, 0.001);
        assertEquals(40000, balance(), 0.001);
    }

    // ── 14. void ────────────────────────────────────────────────────────

    @Test
    void aCompletedCreditSaleCannotBeVoidedOrDeleted_revenueDebtAndStockStay() throws Exception {
        Product p = product("10000", "6000", true);
        stockIn(p, 10);
        long id = creditSale(p, 5);
        Day credited = day();
        assertEquals(5, stock(p), 0.001);

        mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"reason\": \"mistake\" }"))
                .andExpect(status().is4xxClientError());
        mockMvc.perform(delete("/api/pos/sales/{id}", id).param("reason", "mistake"))
                .andExpect(status().is4xxClientError());

        entityManager.flush();
        entityManager.clear();
        mockMvc.perform(get("/api/pos/sales/{id}", id)).andExpect(jsonPath("$.status").value("CREDIT"));
        Day after = day();
        assertEquals(credited.revenue, after.revenue, 0.001);
        assertEquals(5, stock(p), 0.001);
    }

    @Test
    void aCreditSaleWithRepaymentsCannotBeVoided() throws Exception {
        long id = creditSale(product("10000", "6000", false), 1);
        repay(id, "1000");
        mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"reason\": \"x\" }"))
                .andExpect(status().is4xxClientError());
    }

    @Test
    void aPaidSaleIsVoidedByAFullRefund_soItsPaymentIsNeverLeftBehindASaleThatReadsVoid() throws Exception {
        Product p = product("10000", "6000", true);
        stockIn(p, 10);
        long id = createSale(p, 2, null);
        payCash(id, "20000");
        Day paid = day();
        assertEquals(20000, paid.revenue, 0.001);

        // Voiding a completed sale gives everything back as a refund (status REFUNDED, never VOID with the payment still counting).
        mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"reason\": \"x\" }"))
                .andExpect(status().isOk());

        entityManager.flush();
        entityManager.clear();
        mockMvc.perform(get("/api/pos/sales/{id}", id)).andExpect(jsonPath("$.status").value("REFUNDED"));
        assertEquals(10, stock(p), 0.001, "stock is back");
        assertEquals(1, ((Number) entityManager.createNativeQuery("select count(*) from payments where sale_id = ?1 and amount < 0")
                .setParameter(1, id).getSingleResult()).intValue(), "the payment was reversed");
        Day after = day();
        assertEquals(paid.revenue - 20000, after.revenue, 0.001, "the refund takes the revenue back");
    }

    @Test
    void aSalePaidWithCashAndAnotherMethodIsVoidedByOneRefundPerMethod() throws Exception {
        Product p = product("10000", "6000", true);
        stockIn(p, 10);
        long id = createSale(p, 2, null);
        // 20000 = 12000 in cash + 8000 by KHQR
        mockMvc.perform(post("/api/pos/sales/{id}/pay", id).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 12000 }, { \"method\": \"KHQR\", \"amount\": 8000 } ] }"))
                .andExpect(status().isOk());
        entityManager.flush();
        entityManager.clear();
        assertEquals(8, stock(p), 0.001, "sold");
        long cashEventsBefore = ((Number) entityManager.createNativeQuery("select count(*) from cash_events where type = 'REFUND_CASH'").getSingleResult()).longValue();

        mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"reason\": \"customer returned everything\" }"))
                .andExpect(status().isOk());

        entityManager.flush();
        entityManager.clear();
        mockMvc.perform(get("/api/pos/sales/{id}", id)).andExpect(jsonPath("$.status").value("REFUNDED"));
        assertEquals(10, stock(p), 0.001, "all the stock is back");
        @SuppressWarnings("unchecked")
        java.util.List<Object[]> refunds = entityManager.createNativeQuery(
                "select method, amount from payments where sale_id = ?1 and amount < 0 order by method").setParameter(1, id).getResultList();
        assertEquals(2, refunds.size(), "one refund per payment method");
        assertEquals("CASH", refunds.get(0)[0]);
        assertEquals(0, new BigDecimal("-12000").compareTo((BigDecimal) refunds.get(0)[1]));
        assertEquals("KHQR", refunds.get(1)[0]);
        assertEquals(0, new BigDecimal("-8000").compareTo((BigDecimal) refunds.get(1)[1]));
        @SuppressWarnings("unchecked")
        java.util.List<Object[]> drawer = entityManager.createNativeQuery(
                "select amount from cash_events where type = 'REFUND_CASH' order by id desc").getResultList();
        assertEquals(cashEventsBefore + 1, drawer.size(), "a drawer event for the cash part only");
        assertEquals(0, new BigDecimal("-12000").compareTo(new BigDecimal(String.valueOf(drawer.get(0)))), "and for 12000, not 20000");
        assertEquals(0, new BigDecimal("0").compareTo((BigDecimal) entityManager.createNativeQuery(
                "select paid_amount from sales where id = ?1").setParameter(1, id).getSingleResult()));
    }

    @Test
    void anUnpaidSaleCanStillBeVoided() throws Exception {
        Product p = product("10000", "6000", true);
        stockIn(p, 10);
        long id = createSale(p, 2, null);

        mockMvc.perform(put("/api/pos/sales/{id}/void", id).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"reason\": \"changed mind\" }"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status").value("VOID"));
    }

    // ── 15. channels ────────────────────────────────────────────────────

    @Test
    void aWaiterOrderOnCreditFollowsTheSameRule() throws Exception {
        Product p = product("100000", "60000", false);
        RestaurantTable table = new RestaurantTable();
        table.setTableNumber("CRF-T-" + UUID.randomUUID().toString().substring(0, 8));
        table.setDisplayName("Credit Table");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table = tableRepository.save(table);
        Day before = day();

        String order = mockMvc.perform(post("/api/pos/waiter-orders").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"tableId\": %d, \"roundId\": \"crf-1\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                                .formatted(table.getId(), p.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(order, "$.saleId")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/accept", id)).andExpect(status().isOk());
        Sale sale = saleRepository.findById(id).orElseThrow();
        sale.setCustomer(customer);
        saleRepository.saveAndFlush(sale);

        mockMvc.perform(post("/api/pos/sales/{id}/credit", id).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        assertDay(day().minus(before), 100000, 60000, 0, 0, 0, 100000);

        repay(id, "100000");
        assertDay(day().minus(before), 100000, 60000, 0, 0, 100000, 0);

        String income = mockMvc.perform(get("/api/reports/income").param("from", today).param("to", today)
                        .param("channel", "WAITER"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertTrue(n(income, "$.totals.salesRevenue") >= 100000);
    }

    @Test
    void aQrOrderOnCreditFollowsTheSameRuleAndIsReportedAsQr() throws Exception {
        Product p = product("100000", "60000", false);
        RestaurantTable table = new RestaurantTable();
        table.setTableNumber("CRF-QR-" + UUID.randomUUID().toString().substring(0, 8));
        table.setDisplayName("QR Table");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table.setQrToken("crf-qr-" + UUID.randomUUID());
        table = tableRepository.save(table);
        Day before = day();

        String order = mockMvc.perform(post("/api/public/qr/orders").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"tableToken\": \"%s\", \"roundId\": \"crf-qr-1\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                                .formatted(table.getQrToken(), p.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(order, "$.saleId")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/accept", id)).andExpect(status().isOk());
        Sale sale = saleRepository.findById(id).orElseThrow();
        assertEquals("CUSTOMER", sale.getOrderSource());
        sale.setCustomer(customer);
        saleRepository.saveAndFlush(sale);

        mockMvc.perform(post("/api/pos/sales/{id}/credit", id).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        assertDay(day().minus(before), 100000, 60000, 0, 0, 0, 100000);
        repay(id, "100000");
        assertDay(day().minus(before), 100000, 60000, 0, 0, 100000, 0);

        String income = mockMvc.perform(get("/api/reports/income").param("from", today).param("to", today)
                        .param("channel", "QR"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertTrue(n(income, "$.totals.salesRevenue") >= 100000, "a QR sale is in the QR channel");
    }

    // ═══ Hardening: refund limits, refund accounting, cost, discount, purchases ═══

    private static String amountRefund(String amount) {
        return "{ \"method\": \"CASH\", \"amount\": %s, \"reason\": \"test\"%s }".formatted(amount, APPROVAL);
    }

    private int refundStatus(long saleId, String body) throws Exception {
        return mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId).contentType(MediaType.APPLICATION_JSON).content(body))
                .andReturn().getResponse().getStatus();
    }

    @Test
    void aFullAmountOnlyRefundOfAnUnpaidCreditSaleReversesRevenueAndCostBecauseTheGoodsComeBack() throws Exception {
        // Inventory phase 1: a refund that takes the whole sale back returns the stock the sale deducted, so the cost
        // of those goods is reversed with it (it used to stay, because no item quantities were sent and none came back).
        Product p = product("100000", "60000", true);
        stockIn(p, 10);
        Day before = day();
        long id = creditSale(p, 1);
        assertEquals(9, stock(p), 0.001);

        String body = refund(id, amountRefund("100000"));

        assertEquals("REFUNDED", JsonPath.read(body, "$.status"));
        Day d = day().minus(before);
        assertEquals(0, d.revenue, 0.001, "revenue reversed");
        assertEquals(0, d.cogs, 0.001, "the goods came back, so their cost is reversed too");
        assertEquals(0, d.receivable, 0.001);
        assertEquals(0, d.refunds, 0.001, "nothing was paid, so no cash goes back");
        assertEquals(0, balance(), 0.001);
        assertEquals(10, stock(p), 0.001, "the stock is back");
    }

    @Test
    void aRefundSmallerThanWhatIsStillOwedReducesTheDebtOnly() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        long id = creditSale(p, 1);
        repay(id, "40000"); // 60,000 owed

        refund(id, amountRefund("30000")); // 30,000 of the debt cancelled

        Day d = day().minus(before);
        assertEquals(70000, d.revenue, 0.001);
        assertEquals(60000, d.cogs, 0.001);
        assertEquals(30000, d.receivable, 0.001, "100,000 - 40,000 paid - 30,000 refunded");
        assertEquals(40000, d.repayments, 0.001);
        assertEquals(0, d.refunds, 0.001, "no cash moved");
        assertEquals(30000, balance(), 0.001);
    }

    @Test
    void aRefundLargerThanWhatIsStillOwedHandsBackOnlyTheExcessAsCash() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        long id = creditSale(p, 1);
        repay(id, "40000"); // 60,000 owed

        String body = refund(id, amountRefund("70000")); // debt 60,000 -> 0, and 10,000 of the paid 40,000 back

        assertEquals("PARTIALLY_REFUNDED", JsonPath.read(body, "$.status"), "settled, goods partly kept");
        Day d = day().minus(before);
        assertEquals(30000, d.revenue, 0.001);
        assertEquals(0, d.receivable, 0.001);
        assertEquals(10000, d.refunds, 0.001, "only the excess goes back");
        assertEquals(0, balance(), 0.001, "never a negative balance");
    }

    @Test
    void refundingAFullyPaidCreditSaleGivesTheMoneyBackAndLeavesNoDebt() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        long id = creditSale(p, 1);
        repay(id, "100000");

        String body = refund(id, amountRefund("100000"));

        assertEquals("REFUNDED", JsonPath.read(body, "$.status"));
        Day d = day().minus(before);
        assertEquals(0, d.revenue, 0.001);
        assertEquals(100000, d.repayments, 0.001);
        assertEquals(100000, d.refunds, 0.001);
        assertEquals(0, d.receivable, 0.001, "no surprise receivable");
        assertEquals(0, balance(), 0.001);
    }

    @Test
    void theBackendRefusesARefundAboveTheSaleAndAnyFurtherRefundOnceItIsGone() throws Exception {
        long credit = creditSale(product("100000", "60000", false), 1);
        assertEquals(400, refundStatus(credit, amountRefund("150000")), "more than the sale");
        refund(credit, amountRefund("100000"));
        assertEquals(400, refundStatus(credit, amountRefund("1")), "nothing left to refund");

        long cash = createSale(product("100000", "60000", false), 1, null);
        payCash(cash, "100000");
        assertEquals(400, refundStatus(cash, amountRefund("150000")));
        refund(cash, amountRefund("100000"));
        assertEquals(400, refundStatus(cash, amountRefund("1")));

        long partial = creditSale(product("100000", "60000", false), 1);
        refund(partial, amountRefund("60000"));
        assertEquals(400, refundStatus(partial, amountRefund("40001")), "only 40,000 is left of the sale");
        refund(partial, amountRefund("40000"));
    }

    @Test
    void aPaymentOfASaleCannotBeRefundedBehindTheSalesBack() throws Exception {
        long id = createSale(product("100000", "60000", false), 1, null);
        payCash(id, "100000");
        entityManager.flush();
        entityManager.clear();
        long paymentId = ((Number) saleRepository.findById(id).orElseThrow().getPayments().get(0).getId()).longValue();

        mockMvc.perform(post("/api/payments/{id}/refund", paymentId).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"refundAmount\": 100000, \"reason\": \"x\" }"))
                // refused with the standard 403 body (code FORBIDDEN), not a 500
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("FORBIDDEN"));
    }

    @Test
    void aDiscountLowersRevenueButNotCost() throws Exception {
        Product p = product("100000", "60000", false);
        Day before = day();
        String body = "{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ], \"invoiceDiscount\": 10000 }".formatted(p.getId());
        String created = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(created, "$.id")).longValue();
        payCash(id, "90000");

        assertDay(day().minus(before), 90000, 60000, 0, 90000, 0, 0);
    }

    // ── cost history ────────────────────────────────────────────────────

    @Test
    void anOldSaleKeepsItsCostWhenTheProductCostChangesLater() throws Exception {
        Product p = product("4000", "2000", false);
        long id = createSale(p, 1, null);
        payCash(id, "4000");
        p.setCost(new BigDecimal("3000"));
        productRepository.saveAndFlush(p);

        String cogs = mockMvc.perform(get("/api/reports/cogs").param("from", today).param("to", today)
                        .param("productId", String.valueOf(p.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(2000, n(cogs, "$.totals.cogs"), 0.001);
        assertEquals(2000, n(cogs, "$.rows[0].unitCost"), 0.001);
    }

    @Test
    void aSaleWithNoRecordedCostIsFlaggedAndNeverCostedAtTodaysProductCost() throws Exception {
        Product p = product("4000", "2000", false);
        long id = createSale(p, 1, null);
        payCash(id, "4000");
        entityManager.flush();
        entityManager.clear();
        Sale sale = saleRepository.findById(id).orElseThrow();
        for (SaleLine line : sale.getLines()) {
            line.setCostPriceAtSale(null); // as a sale from before cost snapshots
        }
        saleRepository.saveAndFlush(sale);

        String cogs = mockMvc.perform(get("/api/reports/cogs").param("from", today).param("to", today)
                        .param("productId", String.valueOf(p.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(0, n(cogs, "$.totals.cogs"), 0.001, "today's 2,000 must not be used");
        assertEquals(1, n(cogs, "$.totals.uncostedLines"), 0.001);
        assertEquals(4000, n(cogs, "$.totals.uncostedRevenue"), 0.001);
        assertEquals(false, JsonPath.read(cogs, "$.totals.costComplete"));

        String pl = mockMvc.perform(get("/api/reports/profit-loss").param("from", today).param("to", today))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertEquals(false, JsonPath.read(pl, "$.totals.costComplete"));
    }

    // ── purchases are not COGS ──────────────────────────────────────────

    @Test
    void buyingStockIsPurchaseCostAndOnlyWhatIsSoldBecomesCogs() throws Exception {
        Supplier supplier = new Supplier();
        supplier.setName("Hardening Supplier");
        supplier.setEmail("hardening@example.com");
        supplier.setDefaultCurrency("KHR");
        supplier.setActive(true);
        supplier = supplierRepository.save(supplier);
        Store store = storeRepository.findAll().get(0);
        // supplier bills are authorized against the bill's store: the seeded cashier must be a member of it
        SeededUsersStoreAccess.grantAll(applicationContext);
        Product p = product("15000", "0", true);
        p.setPurchasable(true);
        productRepository.saveAndFlush(p);
        Day before = day();

        // buy 100 units at 10,000 = 1,000,000 of stock
        mockMvc.perform(post("/api/supplier-invoices").contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                { "supplierId": %d, "storeId": %d, "invoiceNumber": "HARD-%s", "invoiceDate": "%s",
                                  "lines": [ { "productId": %d, "quantity": 100, "unitCost": 10000 } ] }
                                """.formatted(supplier.getId(), store.getId(), UUID.randomUUID().toString().substring(0, 6), today, p.getId())))
                .andExpect(status().isOk());
        // sell 30 of them: 30 x 10,000 = 300,000 of cost
        long id = createSale(p, 30, null);
        payCash(id, "450000");

        String purchase = mockMvc.perform(get("/api/reports/purchase-cost").param("from", today).param("to", today))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        assertTrue(n(purchase, "$.totals.billedValue") >= 1000000, "the whole purchase is purchase cost");

        Day d = day().minus(before);
        assertEquals(450000, d.revenue, 0.001);
        assertEquals(300000, d.cogs, 0.001, "COGS is the cost of what was sold, not 1,000,000");
        assertEquals(150000, d.gross, 0.001);
    }

    // ═══ The mandatory two-day scenario (also captures real responses for the Flutter consistency tests) ═══

    private void writeFixture(String name, String json) throws Exception {
        java.nio.file.Path dir = java.nio.file.Path.of("target", "consistency-fixtures");
        java.nio.file.Files.createDirectories(dir);
        java.nio.file.Files.writeString(dir.resolve(name + ".json"), json);
    }

    private String fetch(String path, String from, String to) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get(path).param("from", from).param("to", to))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    @Test
    void twoDayScenario_creditSaleThenRepayment_profitStaysOnTheSaleDay() throws Exception {
        String day1 = BusinessTime.today().minusDays(2).toString();
        Product cashItem = product("500000", "300000", false);
        Product creditItem = product("1000000", "600000", false);
        ExpenseCategory ec = new ExpenseCategory();
        ec.setNameEn("Rent");
        ec.setNameKm("ថ្លៃជួល");
        ec = expenseCategoryRepository.saveAndFlush(ec);
        OtherIncomeCategory oc = new OtherIncomeCategory();
        oc.setNameEn("Interest");
        oc.setNameKm("ការប្រាក់");
        oc = otherIncomeCategoryRepository.saveAndFlush(oc);

        Day d1Before = day(day1, day1);
        Day d2Before = day();

        // ── DAY 1 ──
        String cashBody = "{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ], \"orderDate\": \"%s\" }"
                .formatted(cashItem.getId(), day1);
        long cashSale = ((Number) JsonPath.read(mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content(cashBody)).andExpect(status().isOk()).andReturn().getResponse().getContentAsString(), "$.id")).longValue();
        payCash(cashSale, "500000");
        String creditBody = "{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ], \"customerId\": %d, \"orderDate\": \"%s\" }"
                .formatted(creditItem.getId(), customer.getId(), day1);
        long creditSaleId = ((Number) JsonPath.read(mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content(creditBody)).andExpect(status().isOk()).andReturn().getResponse().getContentAsString(), "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/credit", creditSaleId).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        mockMvc.perform(post("/api/other-incomes").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"incomeDate\": \"%s\", \"categoryId\": %d, \"description\": \"Interest\", \"amount\": 100000, \"paymentMethod\": \"CASH\" }"
                                .formatted(day1, oc.getId())))
                .andExpect(status().isOk());
        mockMvc.perform(post("/api/expenses").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"expenseDate\": \"%s\", \"categoryId\": %d, \"description\": \"Rent\", \"amount\": 100000, \"paymentMethod\": \"CASH\" }"
                                .formatted(day1, ec.getId())))
                .andExpect(status().isOk());
        // the cash was taken on day 1 too (the test clock is "now", so move that payment's timestamp)
        entityManager.flush();
        entityManager.createNativeQuery("UPDATE payments SET created_at = ?1 WHERE sale_id = ?2")
                .setParameter(1, java.sql.Timestamp.valueOf(BusinessTime.today().minusDays(2).atTime(5, 0)))
                .setParameter(2, cashSale).executeUpdate();

        Day d1 = day(day1, day1).minus(d1Before);
        assertEquals(1500000, d1.revenue, 0.001, "sales revenue");
        assertEquals(100000, d1.otherIncome, 0.001, "other income");
        assertEquals(1600000, d1.totalIncome, 0.001, "total income");
        assertEquals(900000, d1.cogs, 0.001, "COGS");
        assertEquals(600000, d1.gross, 0.001, "gross profit");
        assertEquals(100000, d1.opex, 0.001, "expense");
        assertEquals(600000, d1.net, 0.001, "net profit");
        assertEquals(1000000, day().minus(d2Before).receivable, 0.001, "accounts receivable");
        assertEquals(0, d1.repayments, 0.001, "customer collections");
        assertEquals(500000, d1.immediate, 0.001, "the cash sale's cash");

        boolean pristine = d1Before.revenue == 0 && d1Before.opex == 0 && d1Before.otherIncome == 0;
        String pl1 = fetch("/api/reports/profit-loss", day1, day1);
        String inc1 = fetch("/api/reports/income", day1, day1);
        String cogs1 = fetch("/api/reports/cogs", day1, day1);
        String gp1 = fetch("/api/reports/gross-profit", day1, day1);

        // ── DAY 2: the customer pays 500,000 ──
        repay(creditSaleId, "500000");

        Day d1After = day(day1, day1).minus(d1Before);
        assertEquals(d1.revenue, d1After.revenue, 0.001, "day 1 revenue untouched by the payment");
        assertEquals(d1.net, d1After.net, 0.001, "day 1 profit untouched by the payment");
        assertEquals(0, d1After.repayments, 0.001, "the cash did not arrive on day 1");

        Day d2 = day().minus(d2Before);
        assertEquals(0, d2.revenue, 0.001, "new sales revenue");
        assertEquals(0, d2.otherIncome, 0.001, "new other income");
        assertEquals(0, d2.totalIncome, 0.001, "new total income");
        assertEquals(0, d2.cogs, 0.001, "new COGS");
        assertEquals(0, d2.gross, 0.001, "new gross profit");
        assertEquals(0, d2.net, 0.001, "new profit");
        assertEquals(500000, d2.repayments, 0.001, "customer collections");
        assertEquals(500000, d2.receivable, 0.001, "AR down to 500,000");
        assertEquals(500000, balance(), 0.001);

        if (pristine) {
            writeFixture("profit-loss-day1", pl1);
            writeFixture("income-day1", inc1);
            writeFixture("cogs-day1", cogs1);
            writeFixture("gross-profit-day1", gp1);
            writeFixture("profit-loss-day2", fetch("/api/reports/profit-loss", today, today));
            writeFixture("income-day2", fetch("/api/reports/income", today, today));
        }
    }

    // ── AR report + ledger ──────────────────────────────────────────────

    @Test
    void theReceivablesReportShowsPaidOutstandingAndWhenTheCustomerLastPaid() throws Exception {
        long id = creditSale(product("100000", "60000", false), 1);
        repay(id, "30000");
        entityManager.flush();
        entityManager.clear();

        String ar = mockMvc.perform(get("/api/finance/ar-summary")).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        java.util.List<java.util.Map<String, Object>> rows =
                JsonPath.read(ar, "$.invoices[?(@.saleId == " + id + ")]");
        assertEquals(1, rows.size());
        assertEquals(30000, ((Number) rows.get(0).get("paidAmount")).doubleValue(), 0.001);
        assertEquals(70000, ((Number) rows.get(0).get("outstandingAmount")).doubleValue(), 0.001);
        assertTrue(rows.get(0).get("lastPaymentAt") != null, "shows when the customer last paid");
    }

    @Test
    void theCustomerStatementShowsTheSaleThePaymentsAndAReturn() throws Exception {
        Product p = product("10000", "6000", false);
        long id = creditSale(p, 10);
        repay(id, "20000");
        long lineId = firstLineId(id);
        refund(id, "{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ]%s }".formatted(lineId, APPROVAL));
        entityManager.flush();
        entityManager.clear();

        String ledger = mockMvc.perform(get("/api/customers/{id}/credit-ledger", customer.getId()))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();

        java.util.List<Number> sale = JsonPath.read(ledger, "$.entries[?(@.entryType == 'CREDIT_SALE')].amount");
        java.util.List<Number> collection = JsonPath.read(ledger, "$.entries[?(@.entryType == 'COLLECTION')].amount");
        java.util.List<Number> ret = JsonPath.read(ledger, "$.entries[?(@.entryType == 'CREDIT_RETURN')].amount");
        assertEquals(100000, sale.get(0).doubleValue(), 0.001, "billed 100,000 originally");
        assertEquals(-20000, collection.get(0).doubleValue(), 0.001);
        assertEquals(-10000, ret.get(0).doubleValue(), 0.001);
        assertEquals(70000, n(ledger, "$.creditBalance"), 0.001); // 100,000 - 20,000 - 10,000
    }

    // ── fixtures for stock ──────────────────────────────────────────────

    private void stockIn(Product p, int qty) throws Exception {
        mockMvc.perform(post("/api/inventory/stock-in").header(StoreTerminals.HEADER, terminal(1L)).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"storeId\": 1, \"productId\": %d, \"quantity\": %d }".formatted(p.getId(), qty)))
                .andExpect(status().isOk());
    }

    private double stock(Product p) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String json = mockMvc.perform(get("/api/inventory/stocks").param("storeId", "1").header(StoreTerminals.HEADER, terminal(1L))).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        java.util.List<Number> q = JsonPath.read(json, "$[?(@.productId == " + p.getId() + ")].quantity");
        return q.stream().mapToDouble(Number::doubleValue).sum();
    }
}
