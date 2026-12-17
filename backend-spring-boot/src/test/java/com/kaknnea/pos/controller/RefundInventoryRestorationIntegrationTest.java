package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductBundleComponent;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.List;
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
 * Inventory phase 1: a refund puts back the stock the sale actually deducted - exactly once, exactly the refunded
 * quantity, in the same transaction as the refund.
 *
 * <p>The rule under test: a refund that takes the WHOLE sale back (the POS "Refund" button sends an amount and no item
 * lines) returns every remaining refundable quantity; a refund that names lines returns those; an amount-only PARTIAL
 * refund is money only. The backend decides - it never takes a stock quantity from the client.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(
        username = RefundInventoryRestorationIntegrationTest.CASHIER,
        authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_POS_REFUND", "PERM_INVENTORY_MANAGE", "PERM_REPORTS_VIEW"})
class RefundInventoryRestorationIntegrationTest {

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
    @Autowired private EntityManager em;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Category category;

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Refund Stock Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(true);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        category = new Category();
        category.setNameEn("Refund Stock");
        category.setNameKm("Refund Stock");
        category.setActive(true);
        category = categoryRepository.save(category);
        User cashier = userRepository.findByEmail(CASHIER).orElseThrow();
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Product product(String price, boolean tracked) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("RFS-" + sfx);
        p.setBarcode("RFSBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("40"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(tracked);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private void stockIn(Product p, int qty) throws Exception {
        mockMvc.perform(post("/api/inventory/stock-in").header(StoreTerminals.HEADER, terminal(1L)).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"storeId\": 1, \"productId\": %d, \"quantity\": %d }".formatted(p.getId(), qty)))
                .andExpect(status().isOk());
    }

    private double stock(Product p) throws Exception {
        em.flush();
        em.clear();
        String json = mockMvc.perform(get("/api/inventory/stocks").param("storeId", "1").header(StoreTerminals.HEADER, terminal(1L))).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        List<Number> q = JsonPath.read(json, "$[?(@.productId == " + p.getId() + ")].quantity");
        return q.stream().mapToDouble(Number::doubleValue).sum();
    }

    /** A paid cash sale of the given (product, quantity) pairs; the total is read back from the sale. */
    private long paidSale(Object... productQty) throws Exception {
        StringBuilder lines = new StringBuilder();
        for (int i = 0; i < productQty.length; i += 2) {
            if (i > 0) lines.append(',');
            lines.append("{ \"productId\": %d, \"quantity\": %d }".formatted(((Product) productQty[i]).getId(), (Integer) productQty[i + 1]));
        }
        String created = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [" + lines + "] }"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(created, "$.id")).longValue();
        Number total = JsonPath.read(created, "$.grandTotal");
        mockMvc.perform(post("/api/pos/sales/{id}/pay", id).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": " + total + " } ] }"))
                .andExpect(status().isOk());
        return id;
    }

    private List<Long> lineIds(long saleId) {
        em.flush();
        @SuppressWarnings("unchecked")
        List<Number> ids = em.createNativeQuery("select id from sale_lines where sale_id = ?1 order by id")
                .setParameter(1, saleId).getResultList();
        return ids.stream().map(Number::longValue).toList();
    }

    private int refund(long saleId, String body) throws Exception {
        return mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId).contentType(MediaType.APPLICATION_JSON).content(body))
                .andReturn().getResponse().getStatus();
    }

    private static String amountRefund(String amount) {
        return "{ \"method\": \"CASH\", \"amount\": %s, \"reason\": \"test\"%s }".formatted(amount, APPROVAL);
    }

    private static String linesRefund(long lineId, int qty) {
        return "{ \"method\": \"CASH\", \"reason\": \"test\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": %d } ]%s }"
                .formatted(lineId, qty, APPROVAL);
    }

    private double refundedQuantity(long lineId) {
        em.flush();
        em.clear();
        return ((Number) em.createNativeQuery("select refunded_quantity from sale_lines where id = ?1")
                .setParameter(1, lineId).getSingleResult()).doubleValue();
    }

    private double deductedQuantity(long lineId) {
        em.flush();
        return ((Number) em.createNativeQuery("select stock_deducted_quantity from sale_lines where id = ?1")
                .setParameter(1, lineId).getSingleResult()).doubleValue();
    }

    private double returnedByMovements(Product p) {
        em.flush();
        return ((Number) em.createNativeQuery("select coalesce(sum(quantity), 0) from stock_movements where product_id = ?1 and movement_type = 'RETURN'")
                .setParameter(1, p.getId()).getSingleResult()).doubleValue();
    }

    private int movementCount(Product p) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from stock_movements where product_id = ?1")
                .setParameter(1, p.getId()).getSingleResult()).intValue();
    }

    private int refundPayments(long saleId) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from payments where sale_id = ?1 and amount < 0")
                .setParameter(1, saleId).getSingleResult()).intValue();
    }

    private String saleStatus(long saleId) {
        em.flush();
        return (String) em.createNativeQuery("select status from sales where id = ?1").setParameter(1, saleId).getSingleResult();
    }

    // ── A. full refund ──────────────────────────────────────────────────

    @Test
    void aFullRefundThatNamesNoItemsPutsTheWholeSaleBack() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 3);
        assertEquals(7, stock(p), 0.001);
        long line = lineIds(sale).get(0);

        assertEquals(200, refund(sale, amountRefund("300")));

        assertEquals(10, stock(p), 0.001, "back to the pre-sale quantity");
        assertEquals(3, refundedQuantity(line), 0.001);
        assertEquals(0, deductedQuantity(line), 0.001);
        assertEquals(3, returnedByMovements(p), 0.001, "one RETURN movement of +3");
        assertEquals("REFUNDED", saleStatus(sale));
    }

    @Test
    void aFullRefundAfterPartialItemRefundsPutsBackOnlyWhatIsLeft() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        long line = lineIds(sale).get(0);
        assertEquals(200, refund(sale, linesRefund(line, 2)));
        assertEquals(7, stock(p), 0.001);

        assertEquals(200, refund(sale, amountRefund("300"))); // the 300 still paid: the rest of the sale

        assertEquals(10, stock(p), 0.001, "2 + 3, never 2 + 5");
        assertEquals(5, refundedQuantity(line), 0.001);
        assertEquals(5, returnedByMovements(p), 0.001);
    }

    // ── B. partial refund ───────────────────────────────────────────────

    @Test
    void aPartialRefundByLinesRestoresOnlyThoseQuantities_andTheRestCanBeRefundedLater() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        long line = lineIds(sale).get(0);
        assertEquals(5, stock(p), 0.001);

        assertEquals(200, refund(sale, linesRefund(line, 2)));
        assertEquals(7, stock(p), 0.001);
        assertEquals(2, refundedQuantity(line), 0.001);
        assertEquals("PARTIALLY_REFUNDED", saleStatus(sale));

        assertEquals(200, refund(sale, linesRefund(line, 3)));
        assertEquals(10, stock(p), 0.001);
        assertEquals(5, refundedQuantity(line), 0.001);
        assertEquals("REFUNDED", saleStatus(sale));

        assertEquals(400, refund(sale, linesRefund(line, 1)), "nothing is left to refund");
        assertEquals(10, stock(p), 0.001);
        assertEquals(5, returnedByMovements(p), 0.001);
    }

    @Test
    void anAmountOnlyPartialRefundIsMoneyOnly_noItemsAreNamedSoNoStockMoves() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        long line = lineIds(sale).get(0);

        assertEquals(200, refund(sale, amountRefund("200")));

        assertEquals(5, stock(p), 0.001);
        assertEquals(0, refundedQuantity(line), 0.001);
        assertEquals(0, returnedByMovements(p), 0.001);
        assertEquals("PARTIALLY_REFUNDED", saleStatus(sale));
    }

    // ── C / D. over-refund and duplicates ───────────────────────────────

    @Test
    void anOverRefundIsRejectedAndChangesNothing() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        long line = lineIds(sale).get(0);
        assertEquals(200, refund(sale, linesRefund(line, 3)));
        int refundsBefore = refundPayments(sale);

        assertEquals(400, refund(sale, linesRefund(line, 3)));

        assertEquals(8, stock(p), 0.001);
        assertEquals(3, refundedQuantity(line), 0.001);
        assertEquals(refundsBefore, refundPayments(sale), "no second refund payment was written");
        assertEquals(3, returnedByMovements(p), 0.001);
    }

    @Test
    void theSameFullRefundTwiceRestoresStockOnce() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 3);

        assertEquals(200, refund(sale, amountRefund("300")));
        assertEquals(400, refund(sale, amountRefund("300")), "the sale is already REFUNDED");

        assertEquals(10, stock(p), 0.001, "not 13");
        assertEquals(3, returnedByMovements(p), 0.001);
        assertEquals(1, refundPayments(sale));
    }

    // ── F-I. bad lines ──────────────────────────────────────────────────

    @Test
    void aSaleLineThatDoesNotExistIsRejectedWithoutAnyChange() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 3);

        assertEquals(400, refund(sale, linesRefund(999_999_999L, 1)));

        assertEquals(7, stock(p), 0.001);
        assertEquals(0, refundPayments(sale));
        assertEquals("PAID", saleStatus(sale));
    }

    @Test
    void aLineOfAnotherSaleIsRejectedWithoutAnyChange() throws Exception {
        Product p = product("100", true);
        stockIn(p, 20);
        long sale = paidSale(p, 3);
        long other = paidSale(p, 2);
        long foreignLine = lineIds(other).get(0);
        assertEquals(15, stock(p), 0.001);

        assertEquals(400, refund(sale, linesRefund(foreignLine, 1)));

        assertEquals(15, stock(p), 0.001);
        assertEquals(0, refundedQuantity(foreignLine), 0.001);
        assertEquals(0, refundPayments(sale));
    }

    @Test
    void zeroAndNegativeQuantitiesAreRejectedWithoutAnyChange() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 3);
        long line = lineIds(sale).get(0);
        for (int qty : new int[] {0, -1}) {
            // an explicit amount, so the request reaches the line check rather than failing on a zero amount
            String body = "{ \"method\": \"CASH\", \"amount\": 100, \"reason\": \"t\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": %d } ]%s }"
                    .formatted(line, qty, APPROVAL);
            assertEquals(400, refund(sale, body), "quantity " + qty);
        }
        assertEquals(7, stock(p), 0.001);
        assertEquals(0, refundPayments(sale));
        assertEquals(0, refundedQuantity(line), 0.001);
    }

    @Test
    void oneBadLineMakesTheWholeRefundFail_theGoodLineIsNotApplied() throws Exception {
        Product a = product("100", true);
        Product b = product("100", true);
        stockIn(a, 10);
        stockIn(b, 10);
        long sale = paidSale(a, 2, b, 2);
        List<Long> lines = lineIds(sale);
        String body = ("{ \"method\": \"CASH\", \"amount\": 100, \"reason\": \"t\", \"lines\": ["
                + "{ \"saleLineId\": %d, \"quantity\": 1 }, { \"saleLineId\": %d, \"quantity\": 3 } ]%s }")
                .formatted(lines.get(0), lines.get(1), APPROVAL);

        assertEquals(400, refund(sale, body));

        assertEquals(8, stock(a), 0.001, "the valid first line was not applied");
        assertEquals(8, stock(b), 0.001);
        assertEquals(0, refundedQuantity(lines.get(0)), 0.001);
        assertEquals(0, refundPayments(sale));
    }

    // ── J. products that are not stock tracked ──────────────────────────

    @Test
    void aProductWithoutInventoryTrackingCreatesNoStockRowAndNoMovement() throws Exception {
        Product p = product("100", false);
        long sale = paidSale(p, 3);
        long line = lineIds(sale).get(0);
        int movementsBefore = movementCount(p);

        assertEquals(200, refund(sale, amountRefund("300")));

        assertEquals(movementsBefore, movementCount(p));
        assertEquals(0, ((Number) em.createNativeQuery("select count(*) from stock_items where product_id = ?1")
                .setParameter(1, p.getId()).getSingleResult()).intValue());
        assertEquals(3, refundedQuantity(line), 0.001, "the quantity is still recorded on the line");
    }

    // ── K. assembled bundles ────────────────────────────────────────────

    @Test
    void anAssembledBundleRefundPutsBackTheComponentsTheSaleTook() throws Exception {
        Product burger = product("0", true);
        Product fries = product("0", true);
        Product bundle = product("500", false);
        bundle.setProductType("BUNDLE");
        bundle.setBundleMode("ASSEMBLED_ON_SALE");
        ProductBundleComponent c1 = new ProductBundleComponent();
        c1.setBundleProduct(bundle);
        c1.setComponentProduct(burger);
        c1.setComponentQuantity(new BigDecimal("2"));
        ProductBundleComponent c2 = new ProductBundleComponent();
        c2.setBundleProduct(bundle);
        c2.setComponentProduct(fries);
        c2.setComponentQuantity(new BigDecimal("1"));
        bundle.getBundleComponents().add(c1);
        bundle.getBundleComponents().add(c2);
        bundle = productRepository.saveAndFlush(bundle);
        stockIn(burger, 20);
        stockIn(fries, 10);
        long sale = paidSale(bundle, 2);
        long line = lineIds(sale).get(0);
        assertEquals(16, stock(burger), 0.001);
        assertEquals(8, stock(fries), 0.001);

        assertEquals(200, refund(sale, linesRefund(line, 1)));
        assertEquals(18, stock(burger), 0.001, "1 bundle x 2 burgers");
        assertEquals(9, stock(fries), 0.001);

        assertEquals(200, refund(sale, amountRefund("500"))); // the other bundle
        assertEquals(20, stock(burger), 0.001);
        assertEquals(10, stock(fries), 0.001);
        assertEquals(2, refundedQuantity(line), 0.001);
        assertEquals(0, movementCount(bundle), "the bundle itself never had stock");
    }

    // ── credit sales ────────────────────────────────────────────────────

    @Test
    void returningAWholeCreditSaleByAmountPutsTheStockBack_aPartialAmountDoesNot() throws Exception {
        com.kaknnea.pos.domain.Customer customer = new com.kaknnea.pos.domain.Customer();
        customer.setCustomerCode("RFS-" + UUID.randomUUID().toString().substring(0, 8));
        customer.setNameEn("Refund Customer");
        customer.setNameKm("Refund Customer");
        customer.setDisplayName("Refund Customer");
        Product p = product("100", true);
        stockIn(p, 10);
        long custId = persistCustomer(customer);
        String created = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 4 } ], \"customerId\": %d }".formatted(p.getId(), custId)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long sale = ((Number) JsonPath.read(created, "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/credit", sale).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        assertEquals(6, stock(p), 0.001);

        assertEquals(200, refund(sale, amountRefund("100"))); // a quarter of the debt cancelled: money only
        assertEquals(6, stock(p), 0.001);

        assertEquals(200, refund(sale, amountRefund("300"))); // the rest: the whole sale is back
        assertEquals(10, stock(p), 0.001);
        assertEquals(4, returnedByMovements(p), 0.001);
    }

    private long persistCustomer(com.kaknnea.pos.domain.Customer c) {
        em.persist(c);
        em.flush();
        return c.getId();
    }
}
