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

/** Inventory phase 2: confirmInvoice must never re-deduct stock (or create debt) for a refunded sale. */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(
        username = ConfirmInvoiceAfterRefundIntegrationTest.CASHIER,
        authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_POS_REFUND", "PERM_INVENTORY_MANAGE", "PERM_REPORTS_VIEW"})
class ConfirmInvoiceAfterRefundIntegrationTest {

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

    // ── extra helpers ───────────────────────────────────────────────────

    private int confirm(long saleId) throws Exception {
        return mockMvc.perform(post("/api/pos/sales/{id}/confirm", saleId)).andReturn().getResponse().getStatus();
    }

    private long persistCustomer() {
        com.kaknnea.pos.domain.Customer c = new com.kaknnea.pos.domain.Customer();
        c.setCustomerCode("CIR-" + UUID.randomUUID().toString().substring(0, 8));
        c.setNameEn("Confirm Customer");
        c.setNameKm("Confirm Customer");
        c.setDisplayName("Confirm Customer");
        em.persist(c);
        em.flush();
        return c.getId();
    }

    private long openSale(Product p, int qty, Long customerId) throws Exception {
        String cust = customerId == null ? "" : ", \"customerId\": " + customerId;
        String created = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": %d } ]%s }".formatted(p.getId(), qty, cust)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(created, "$.id")).longValue();
    }

    private long creditSale(Product p, int qty) throws Exception {
        long sale = openSale(p, qty, persistCustomer());
        mockMvc.perform(post("/api/pos/sales/{id}/credit", sale).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk());
        return sale;
    }

    private int movements(Product p, String type) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from stock_movements where product_id = ?1 and movement_type = ?2")
                .setParameter(1, p.getId()).setParameter(2, type).getSingleResult()).intValue();
    }

    private int paymentCount(long saleId) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from payments where sale_id = ?1")
                .setParameter(1, saleId).getSingleResult()).intValue();
    }

    /** status, stock_applied, completed_at is null, paid_amount - the sale row facts a rejected confirm must not move. */
    private String saleSnapshot(long saleId) {
        em.flush();
        Object[] r = (Object[]) em.createNativeQuery(
                "select status, stock_applied, completed_at is null, paid_amount, grand_total from sales where id = ?1")
                .setParameter(1, saleId).getSingleResult();
        return java.util.Arrays.toString(r);
    }

    private Product assembledBundle(Product burger, Product fries) {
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
        return productRepository.saveAndFlush(bundle);
    }

    // ── A. paid sale + partial refund ───────────────────────────────────

    @Test
    void aConfirmAfterAPartialRefundIsRejectedAndChangesNothing() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        long line = lineIds(sale).get(0);
        assertEquals(200, refund(sale, linesRefund(line, 2)));
        String before = saleSnapshot(sale);
        int paymentsBefore = paymentCount(sale);

        assertEquals(400, confirm(sale));

        assertEquals(7, stock(p), 0.001);
        assertEquals(3, deductedQuantity(line), 0.001);
        assertEquals(2, refundedQuantity(line), 0.001);
        assertEquals("PARTIALLY_REFUNDED", saleStatus(sale));
        assertEquals(before, saleSnapshot(sale), "a rejected confirm leaves the sale row untouched");
        assertEquals(paymentsBefore, paymentCount(sale));
        assertEquals(1, movements(p, "SALE"), "no second SALE movement");
        assertEquals(1, movements(p, "RETURN"));
        assertEquals(5, ((Number) em.createNativeQuery("select -sum(quantity) from stock_movements where product_id = ?1 and movement_type = 'SALE'")
                .setParameter(1, p.getId()).getSingleResult()).doubleValue(), 0.001);
        assertEquals(2, returnedByMovements(p), 0.001);
    }

    // ── B. several partial refunds ──────────────────────────────────────

    @Test
    void bConfirmAfterSeveralPartialRefundsIsRejected() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        long line = lineIds(sale).get(0);
        assertEquals(200, refund(sale, linesRefund(line, 1)));
        assertEquals(200, refund(sale, linesRefund(line, 1)));

        assertEquals(400, confirm(sale));

        assertEquals(7, stock(p), 0.001);
        assertEquals(1, movements(p, "SALE"));
        assertEquals(2, movements(p, "RETURN"));
    }

    // ── C. full refund ──────────────────────────────────────────────────

    @Test
    void cConfirmAfterAFullRefundIsRejected() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        assertEquals(200, refund(sale, amountRefund("500")));
        assertEquals(10, stock(p), 0.001);

        assertEquals(400, confirm(sale));

        assertEquals(10, stock(p), 0.001);
        assertEquals("REFUNDED", saleStatus(sale));
        assertEquals(1, movements(p, "SALE"));
        assertEquals(1, movements(p, "RETURN"));
    }

    // ── D. credit sale + partial refund ─────────────────────────────────

    @Test
    void dConfirmAfterAPartialRefundOfACreditSaleIsRejected_noNewDebt() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = creditSale(p, 5);
        long line = lineIds(sale).get(0);
        assertEquals(5, stock(p), 0.001);
        assertEquals(200, refund(sale, linesRefund(line, 2)));
        assertEquals(7, stock(p), 0.001);
        String before = saleSnapshot(sale);
        int paymentsBefore = paymentCount(sale);

        assertEquals(400, confirm(sale));

        assertEquals(7, stock(p), 0.001);
        assertEquals(before, saleSnapshot(sale));
        assertEquals(paymentsBefore, paymentCount(sale));
        assertEquals(1, movements(p, "SALE"));
    }

    // ── E. assembled bundle ─────────────────────────────────────────────

    @Test
    void eConfirmAfterABundleRefundDoesNotDeductComponentsAgain() throws Exception {
        Product burger = product("0", true);
        Product fries = product("0", true);
        Product bundle = assembledBundle(burger, fries);
        stockIn(burger, 20);
        stockIn(fries, 20);
        long sale = paidSale(bundle, 2);
        long line = lineIds(sale).get(0);
        assertEquals(16, stock(burger), 0.001);
        assertEquals(18, stock(fries), 0.001);
        assertEquals(200, refund(sale, linesRefund(line, 1)));
        assertEquals(18, stock(burger), 0.001);
        assertEquals(19, stock(fries), 0.001);

        assertEquals(400, confirm(sale));

        assertEquals(18, stock(burger), 0.001);
        assertEquals(19, stock(fries), 0.001);
    }

    // ── F. fresh confirmation still works ───────────────────────────────

    @Test
    void fAFreshUnrefundedSaleStillConfirmsAndDeductsExactlyOnce() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = openSale(p, 5, persistCustomer());
        assertEquals(10, stock(p), 0.001, "an open sale has not deducted anything");

        assertEquals(200, confirm(sale));

        assertEquals(5, stock(p), 0.001);
        assertEquals("CREDIT", saleStatus(sale));
        assertEquals(1, movements(p, "SALE"));
    }

    // ── G. repeated confirm ─────────────────────────────────────────────

    @Test
    void gRepeatedConfirmDeductsOnlyOnce() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = openSale(p, 5, persistCustomer());

        assertEquals(200, confirm(sale));
        confirm(sale);
        confirm(sale);

        assertEquals(5, stock(p), 0.001);
        assertEquals(1, movements(p, "SALE"));
    }

    // ── H. no customer ──────────────────────────────────────────────────

    @Test
    void hAnUnpaidSaleWithoutACustomerStillCannotBeConfirmed() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = openSale(p, 5, null);

        assertEquals(400, confirm(sale));

        assertEquals(10, stock(p), 0.001);
        assertEquals(0, movements(p, "SALE"));
    }

    // ── I. refunded quantity blocks even when the status looks fine ─────

    @Test
    void iRefundedQuantityBlocksConfirmEvenIfTheStatusIsUnexpected() throws Exception {
        Product p = product("100", true);
        stockIn(p, 10);
        long sale = paidSale(p, 5);
        long line = lineIds(sale).get(0);
        assertEquals(200, refund(sale, linesRefund(line, 1)));
        em.flush();
        em.createNativeQuery("update sales set status = 'PAID', stock_applied = false where id = ?1")
                .setParameter(1, sale).executeUpdate();
        em.clear();

        assertEquals(400, confirm(sale));

        assertEquals(6, stock(p), 0.001);
        assertEquals(1, movements(p, "SALE"));
    }
}
