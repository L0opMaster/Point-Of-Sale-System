package com.kaknnea.pos.controller;

import static org.hamcrest.Matchers.hasSize;
import static org.hamcrest.Matchers.is;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.BusinessTime;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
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
 * The financial reports end to end, through the same HTTP endpoints the apps use, against the
 * real schema (V148's {@code cost_price_at_sale} included): cost is frozen on the sale line when
 * stock is deducted, and revenue / COGS / gross profit then follow the sale's own figures through
 * cost changes, refunds, credit repayments and the POS / QR / waiter channels.
 *
 * <p>Reports are asked for today's business date. They include every sale of the day in the
 * (rolled-back) test database, so assertions are on the lines this test created.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class FinancialReportingIntegrationTest {

    private static final String CASHIER = "cashier@kaknnea.local";
    private static final String AUTH_REPORTS = "PERM_REPORTS_VIEW";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private TableRepository tableRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Category category;
    private final String today = BusinessTime.today().toString();

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Finance Test Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(true);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);

        category = new Category();
        category.setNameEn("Finance Test");
        category.setNameKm("Finance Test");
        category.setActive(true);
        category = categoryRepository.save(category);

        User cashier = userRepository.findByEmail(CASHIER).orElseThrow();
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);
    }

    /** An untracked product (no stock to seed): its configured cost is what a sale freezes. */
    private Product product(String name, String price, String cost, double taxRate) {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product product = new Product();
        product.setSku("FIN-" + name + "-" + suffix);
        product.setBarcode("FINBC-" + name + "-" + suffix);
        product.setNameEn(name + " " + suffix);
        product.setNameKm(name);
        product.setPrice(new BigDecimal(price));
        product.setCost(new BigDecimal(cost));
        product.setTaxEnabled(taxRate > 0);
        product.setTaxRate(taxRate);
        product.setActive(true);
        product.setSellable(true);
        product.setCategory(category);
        return productRepository.saveAndFlush(product);
    }

    private long createSale(Product product, int quantity, String extraFields) throws Exception {
        String body = "{ \"lines\": [ { \"productId\": %d, \"quantity\": %d } ]%s }"
                .formatted(product.getId(), quantity, extraFields.isEmpty() ? "" : "," + extraFields);
        String response = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    private void pay(long saleId, String amount) throws Exception {
        mockMvc.perform(post("/api/pos/sales/{id}/pay", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": " + amount + " } ] }"))
                .andExpect(status().isOk());
    }

    private long firstLineId(long saleId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String json = mockMvc.perform(get("/api/pos/sales/{id}", saleId)).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(json, "$.lines[0].id")).longValue();
    }

    private String cogsFor(Product product) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get("/api/reports/cogs").param("from", today).param("to", today)
                        .param("productId", String.valueOf(product.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
    }

    private static double num(String json, String path) {
        return ((Number) JsonPath.read(json, path)).doubleValue();
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", AUTH_REPORTS, "PERM_COST_VIEW"})
    void aSaleFreezesItsCost_andALaterProductCostChangeDoesNotTouchIt() throws Exception {
        Product coffee = product("Coffee", "4.00", "2.00", 0);
        long saleId = createSale(coffee, 2, "");
        pay(saleId, "8.00");

        String before = cogsFor(coffee);
        assertEquals(2.00, num(before, "$.rows[0].unitCost"), 0.001);
        assertEquals(4.00, num(before, "$.totals.cogs"), 0.001);
        assertEquals(8.00, num(before, "$.totals.revenue"), 0.001);
        assertEquals(4.00, num(before, "$.totals.grossProfit"), 0.001);

        coffee.setCost(new BigDecimal("3.00"));
        productRepository.saveAndFlush(coffee);

        String after = cogsFor(coffee);
        assertEquals(2.00, num(after, "$.rows[0].unitCost"), 0.001);
        assertEquals(4.00, num(after, "$.totals.cogs"), 0.001, "COGS must not become 2 x 3.00");
        assertEquals(4.00, num(after, "$.totals.grossProfit"), 0.001);
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_POS_REFUND", AUTH_REPORTS, "PERM_COST_VIEW"})
    void partialRefundsReverseOnlyTheRefundedQuantity() throws Exception {
        Product tea = product("Tea", "10.00", "6.00", 0);
        long saleId = createSale(tea, 4, "");
        pay(saleId, "40.00");
        long lineId = firstLineId(saleId);

        mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ] }".formatted(lineId)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status", is("PARTIALLY_REFUNDED")));

        String partial = cogsFor(tea);
        assertEquals(30.00, num(partial, "$.totals.revenue"), 0.001);
        assertEquals(18.00, num(partial, "$.totals.cogs"), 0.001);   // 3 x 6.00
        assertEquals(12.00, num(partial, "$.totals.grossProfit"), 0.001);

        // (A refund of the whole sale needs a manager's approval, so the second step stays partial.)
        mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ] }".formatted(lineId)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status", is("PARTIALLY_REFUNDED")));

        String twice = cogsFor(tea);
        assertEquals(20.00, num(twice, "$.totals.revenue"), 0.001);
        assertEquals(12.00, num(twice, "$.totals.cogs"), 0.001);     // 2 x 6.00
        assertEquals(8.00, num(twice, "$.totals.grossProfit"), 0.001);
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", AUTH_REPORTS, "PERM_COST_VIEW"})
    void taxIsNotRevenue() throws Exception {
        Product beer = product("Beer", "10.00", "4.00", 0.10);
        long saleId = createSale(beer, 1, "");
        pay(saleId, "11.00");

        String json = cogsFor(beer);
        assertEquals(10.00, num(json, "$.totals.revenue"), 0.001);
        assertEquals(6.00, num(json, "$.totals.grossProfit"), 0.001);
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", AUTH_REPORTS, "PERM_COST_VIEW"})
    void aCreditSaleIsRevenueOnce_andItsRepaymentIsCashNotMoreRevenue() throws Exception {
        Product feast = product("Feast", "100.00", "60.00", 0);
        Customer customer = new Customer();
        customer.setCustomerCode("FINC-" + UUID.randomUUID().toString().substring(0, 8));
        customer.setNameEn("Finance Debtor");
        customer.setNameKm("Finance Debtor");
        customer.setDisplayName("Finance Debtor");
        customer = customerRepository.saveAndFlush(customer);
        long saleId = createSale(feast, 1, "\"customerId\": %d".formatted(customer.getId()));
        mockMvc.perform(post("/api/pos/sales/{id}/credit", saleId).contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status", is("CREDIT")));

        String owed = cogsFor(feast);
        assertEquals(100.00, num(owed, "$.totals.revenue"), 0.001);

        mockMvc.perform(post("/api/pos/sales/{id}/repayments", saleId).contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"amount\": 100.00 }"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status", is("PAID")));

        String settled = cogsFor(feast);
        assertEquals(100.00, num(settled, "$.totals.revenue"), 0.001, "repayment is not new revenue");
        assertEquals(40.00, num(settled, "$.totals.grossProfit"), 0.001);
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", AUTH_REPORTS, "PERM_COST_VIEW"})
    void posAndWaiterSalesBothLandInTheSameReportsWithTheirChannel() throws Exception {
        Product soda = product("Soda", "5.00", "2.00", 0);
        long posSale = createSale(soda, 1, "");
        pay(posSale, "5.00");

        RestaurantTable table = new RestaurantTable();
        table.setTableNumber("FIN-T-" + UUID.randomUUID().toString().substring(0, 8));
        table.setDisplayName("Finance Table");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table = tableRepository.save(table);
        String order = mockMvc.perform(post("/api/pos/waiter-orders").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"tableId\": %d, \"roundId\": \"fin-1\", \"items\": [ { \"productId\": %d, \"quantity\": 2 } ] }"
                                .formatted(table.getId(), soda.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long waiterSale = ((Number) JsonPath.read(order, "$.saleId")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/accept", waiterSale)).andExpect(status().isOk());
        pay(waiterSale, "10.00");

        String json = cogsFor(soda);
        assertEquals(15.00, num(json, "$.totals.revenue"), 0.001);
        assertEquals(6.00, num(json, "$.totals.cogs"), 0.001);        // 3 sodas x 2.00 across both channels
        mockMvc.perform(get("/api/reports/cogs").param("from", today).param("to", today)
                        .param("productId", String.valueOf(soda.getId())).param("channel", "WAITER"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.rows", hasSize(1)))
                .andExpect(jsonPath("$.rows[0].channel", is("WAITER")));
    }

    @Test
    @WithMockUser(authorities = {AUTH_REPORTS, "PERM_COST_VIEW"})
    void theFinancialEndpointsAnswerWithTheirShape() throws Exception {
        mockMvc.perform(get("/api/reports/profit-loss").param("from", today).param("to", today))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.totals.salesRevenue").exists())
                .andExpect(jsonPath("$.totals.cogs").exists())
                .andExpect(jsonPath("$.totals.netProfit").exists())
                .andExpect(jsonPath("$.timezone", is("Asia/Phnom_Penh")));
        mockMvc.perform(get("/api/reports/income").param("from", today).param("to", today))
                .andExpect(status().isOk()).andExpect(jsonPath("$.totals.totalIncome").exists());
        mockMvc.perform(get("/api/reports/gross-profit").param("from", today).param("to", today))
                .andExpect(status().isOk()).andExpect(jsonPath("$.byProduct").isArray());
        mockMvc.perform(get("/api/reports/expense").param("from", today).param("to", today))
                .andExpect(status().isOk()).andExpect(jsonPath("$.byPaymentMethod").isArray())
                .andExpect(jsonPath("$.byDay").isArray()).andExpect(jsonPath("$.byMonth").isArray());
        mockMvc.perform(get("/api/reports/purchase-cost").param("from", today).param("to", today))
                .andExpect(status().isOk()).andExpect(jsonPath("$.totals.netPurchaseCost").exists());
    }

    @Test
    @WithMockUser(authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT"})
    void financialReportsNeedTheReportsPermission() throws Exception {
        mockMvc.perform(get("/api/reports/profit-loss").param("from", today).param("to", today))
                .andExpect(status().isForbidden());
    }
}
