package com.kaknnea.pos.controller;

import static org.hamcrest.Matchers.hasSize;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.hamcrest.Matchers.is;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Reward;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RewardRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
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
 * The tax rules end to end, against the real schema (so the V142 columns and
 * their persistence are exercised too): the Global Tax master switch, each
 * item's own switch and rate, different rates in one sale, discounts and
 * rewards taken off before tax, and — the point of the redesign — that a
 * completed sale never changes when tax settings do later: its bill, its
 * receipt/reprint, the reports, and any refund of it.
 *
 * <p>Prices are 100.00 per unit so every figure reads directly as a rate, and
 * every state change goes through the same HTTP endpoints the apps use (sale
 * create/pay/refund, settings, receipt); only products are edited through the
 * repository. The persistence context is cleared before each read-back so a
 * value the test sees was really stored, not just still in memory.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
class TaxSnapshotIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private TableRepository tableRepository;
    @Autowired private RewardRepository rewardRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Category category;
    private Product coffee; // 100.00, tax ON, 10%
    private Product cake; // 100.00, tax OFF (keeps a 10% rate on file)
    private Product beer; // 100.00, tax ON, 5%
    private Product pizza; // 100.00, tax ON, 15%

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc()
                .orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Tax Test Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(true);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(true);
        settings.setLoyaltyEarnRate(1_000_000); // effectively no points earned: not what these tests are about
        settings.setLoyaltyMinRedeemPoints(0);
        businessSettingsRepository.saveAndFlush(settings);

        category = new Category();
        category.setNameEn("Tax Test");
        category.setNameKm("Tax Test");
        category.setActive(true);
        category = categoryRepository.save(category);

        coffee = product("Coffee", "100.00", true, 0.10);
        cake = product("Cake", "100.00", false, 0.10);
        beer = product("Beer", "100.00", true, 0.05);
        pizza = product("Pizza", "100.00", true, 0.15);

        User cashier = userRepository.findByEmail("cashier@kaknnea.local")
                .orElseThrow(() -> new IllegalStateException("Seeded cashier@kaknnea.local not found"));
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);
    }

    private Product product(String name, String price, boolean taxEnabled, double taxRate) {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        Product product = new Product();
        product.setSku("TAX-" + name + "-" + suffix);
        product.setBarcode("TAXBC-" + name + "-" + suffix);
        product.setNameEn(name + " " + suffix);
        product.setNameKm(name);
        product.setPrice(new BigDecimal(price));
        product.setCost(new BigDecimal("1.00"));
        product.setTaxEnabled(taxEnabled);
        product.setTaxRate(taxRate);
        product.setActive(true);
        product.setSellable(true);
        product.setCategory(category);
        return productRepository.saveAndFlush(product);
    }

    private void editProductTax(Product product, boolean taxEnabled, double taxRate) {
        product.setTaxEnabled(taxEnabled);
        product.setTaxRate(taxRate);
        productRepository.saveAndFlush(product);
    }

    private void setGlobalTax(boolean enabled) throws Exception {
        mockMvc.perform(put("/api/settings/tax")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"taxEnabled\": " + enabled + " }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.taxEnabled", is(enabled)));
    }

    private static String line(Product product, int quantity) {
        return "{ \"productId\": %d, \"quantity\": %d }".formatted(product.getId(), quantity);
    }

    private long createSale(String extraFields, Product... products) throws Exception {
        StringBuilder lines = new StringBuilder();
        for (Product product : products) {
            if (lines.length() > 0) {
                lines.append(",");
            }
            lines.append(line(product, 1));
        }
        String body = "{ \"lines\": [" + lines + "]" + (extraFields.isEmpty() ? "" : "," + extraFields) + " }";
        String response = mockMvc.perform(post("/api/pos/sales")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    private void pay(long saleId, String amount) throws Exception {
        mockMvc.perform(post("/api/pos/sales/{id}/pay", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": " + amount + " } ] }"))
                .andExpect(status().isOk());
    }

    /** Reads the stored sale back from the database, not from the persistence context. */
    private String sale(long saleId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get("/api/pos/sales/{id}", saleId))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
    }

    private String receipt(long saleId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        return mockMvc.perform(get("/api/pos/sales/{id}/receipt", saleId))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
    }

    private static double num(String json, String path) {
        return ((Number) JsonPath.read(json, path)).doubleValue();
    }

    private static final String CASHIER = "cashier@kaknnea.local";

    // ── 1 & 2 & 4: mixed rates, untaxed item, Global ON ─────────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void differentRatesInOneSale_areTaxedPerItem_andAnUntaxedItemStaysUntaxed() throws Exception {
        long saleId = createSale("", coffee, cake, beer, pizza);

        String json = sale(saleId);
        assertEquals(400.00, num(json, "$.subtotal"), 0.001);
        assertEquals(30.00, num(json, "$.taxAmount"), 0.001, "10 + 0 + 5 + 15, NOT 400 x one rate");
        assertEquals(430.00, num(json, "$.grandTotal"), 0.001);
        assertEquals(10.00, num(json, "$.lines[0].taxAmount"), 0.001);
        assertEquals(0.00, num(json, "$.lines[1].taxAmount"), 0.001);
        assertEquals(5.00, num(json, "$.lines[2].taxAmount"), 0.001);
        assertEquals(15.00, num(json, "$.lines[3].taxAmount"), 0.001);
        assertEquals(0.10, num(json, "$.lines[0].taxRate"), 0.0001);
        assertEquals(0.00, num(json, "$.lines[1].taxRate"), 0.0001, "Tax OFF keeps its rate on the product, not on the line");
    }

    // ── 3: Global OFF beats item ON ─────────────────────────────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void globalOff_chargesNoTax_evenWhenEveryItemIsTaxable() throws Exception {
        setGlobalTax(false);

        long saleId = createSale("", coffee, beer, pizza);

        String json = sale(saleId);
        assertEquals(300.00, num(json, "$.grandTotal"), 0.001);
        assertEquals(0.00, num(json, "$.taxAmount"), 0.001);
        assertEquals(false, JsonPath.read(json, "$.globalTaxEnabled"));
        assertEquals(0.00, num(json, "$.lines[0].taxRate"), 0.0001);
        assertEquals(true, JsonPath.read(json, "$.lines[0].taxEnabled"), "the item's own switch is still recorded");
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void theCatalogAdvertisesTheEffectiveRate_soClientsNeverNeedTheGlobalSwitch() throws Exception {
        mockMvc.perform(get("/api/products/pos-catalog").param("q", coffee.getNameEn()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].taxEnabled", is(true)))
                .andExpect(jsonPath("$[0].effectiveTaxRate", is(0.10)));

        setGlobalTax(false);

        mockMvc.perform(get("/api/products/pos-catalog").param("q", coffee.getNameEn()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].taxRate", is(0.10)))
                .andExpect(jsonPath("$[0].effectiveTaxRate", is(0.0)));
    }

    // ── 5: discount before tax, several rates ───────────────────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void aDiscountComesOffBeforeTax_spreadOverEveryLine() throws Exception {
        long saleId = createSale("\"invoiceDiscount\": 40", coffee, cake, beer, pizza);

        String json = sale(saleId);
        // 10 off each line: 90 x 10% = 9, cake 0, 90 x 5% = 4.5, 90 x 15% = 13.5
        assertEquals(27.00, num(json, "$.taxAmount"), 0.001);
        assertEquals(40.00, num(json, "$.discountAmount"), 0.001);
        assertEquals(387.00, num(json, "$.grandTotal"), 0.001, "400 - 40 + 27");
        assertEquals(90.00, num(json, "$.lines[0].taxableAmount"), 0.001);
    }

    // ── 6: reward before tax, several rates ─────────────────────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void aLoyaltyRewardComesOffBeforeTax() throws Exception {
        Customer customer = customer(500);
        Reward reward = reward("FIXED", "20.00", 100);

        long saleId = createSale("\"customerId\": %d, \"redeemedRewardId\": %d".formatted(customer.getId(), reward.getId()), coffee);

        String json = sale(saleId);
        assertEquals(8.00, num(json, "$.taxAmount"), 0.001, "(100 - 20) x 10%, not 100 x 10%");
        assertEquals(88.00, num(json, "$.grandTotal"), 0.001);
    }

    // ── 7 & 8: settings changes never move a completed sale ─────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void changingAProductsTaxAfterASale_leavesTheOldSaleAsItWas() throws Exception {
        long saleId = createSale("", coffee);
        pay(saleId, "110.00");
        String before = sale(saleId);
        assertEquals(10.00, num(before, "$.taxAmount"), 0.001);
        assertEquals(110.00, num(before, "$.grandTotal"), 0.001);

        editProductTax(coffee, true, 0.15);

        String after = sale(saleId);
        assertEquals(10.00, num(after, "$.taxAmount"), 0.001, "still the 10% it was sold at");
        assertEquals(110.00, num(after, "$.grandTotal"), 0.001);
        assertEquals(0.10, num(after, "$.lines[0].taxRate"), 0.0001);
        // ...while a NEW sale picks up the new rate.
        long newSaleId = createSale("", coffee);
        assertEquals(15.00, num(sale(newSaleId), "$.taxAmount"), 0.001);
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void turningGlobalTaxOffAfterASale_leavesTheOldSaleTaxed() throws Exception {
        long saleId = createSale("", coffee);
        pay(saleId, "110.00");

        setGlobalTax(false);

        String old = sale(saleId);
        assertEquals(10.00, num(old, "$.taxAmount"), 0.001);
        assertEquals(110.00, num(old, "$.grandTotal"), 0.001);
        assertEquals(true, JsonPath.read(old, "$.globalTaxEnabled"), "recorded as ON when it was sold");
        long newSaleId = createSale("", coffee);
        assertEquals(0.00, num(sale(newSaleId), "$.taxAmount"), 0.001);
    }

    // ── 9: reprint ──────────────────────────────────────────────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void reprintingAnOldReceipt_showsTheTaxItWasSoldWith() throws Exception {
        long saleId = createSale("", coffee, beer);
        pay(saleId, "215.00"); // 200 + 10 + 5
        String original = receipt(saleId);

        editProductTax(coffee, true, 0.15);
        editProductTax(beer, false, 0.05);
        setGlobalTax(false);

        String reprint = receipt(saleId);
        assertEquals(original, reprint, "a reprint is the original receipt, byte for byte");
        assertEquals(200.00, num(reprint, "$.subtotal"), 0.001);
        assertEquals(15.00, num(reprint, "$.taxAmount"), 0.001);
        assertEquals(215.00, num(reprint, "$.total"), 0.001);
        assertEquals(2, ((java.util.List<?>) JsonPath.read(reprint, "$.taxBreakdown")).size());
    }

    // ── 10: refund ──────────────────────────────────────────────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE", "PERM_POS_REFUND"})
    void aRefundPaysBackTheOriginalTax_notTodaysRate() throws Exception {
        // 3 coffees at 10.00 each, 10%: line 30.00 + 3.00 tax = 33.00.
        Product cheapCoffee = product("Cheap Coffee", "10.00", true, 0.10);
        String body = "{ \"lines\": [ { \"productId\": %d, \"quantity\": 3 } ] }".formatted(cheapCoffee.getId());
        String created = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long saleId = ((Number) JsonPath.read(created, "$.id")).longValue();
        pay(saleId, "33.00");
        long lineId = ((Number) JsonPath.read(sale(saleId), "$.lines[0].id")).longValue();

        // Tax on that product moves to 50%, then Global Tax goes OFF.
        editProductTax(cheapCoffee, true, 0.50);
        setGlobalTax(false);

        // One unit back = a third of what the customer paid for the line: 11.00.
        mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ] }".formatted(lineId)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status", is("PARTIALLY_REFUNDED")))
                .andExpect(jsonPath("$.paidAmount", is(22.00)));

        mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ] }".formatted(lineId)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.paidAmount", is(11.00)));
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE", "PERM_POS_REFUND"})
    void aRefundOfADiscountedLine_includesItsShareOfTheDiscount() throws Exception {
        // (Small amounts: a refund of 50.00 or more needs a manager's approval.)
        // Coffee 10 (10%) + Cake 10 (untaxed), 2.00 off: 1.00 off each.
        // Coffee: 9.00 taxable + 0.90 tax = 9.90; the whole sale is 20 - 2 + 0.90 = 18.90.
        Product smallCoffee = product("Small Coffee", "10.00", true, 0.10);
        Product smallCake = product("Small Cake", "10.00", false, 0.10);
        long saleId = createSale("\"invoiceDiscount\": 2", smallCoffee, smallCake);
        pay(saleId, "18.90");
        long coffeeLineId = ((Number) JsonPath.read(sale(saleId), "$.lines[0].id")).longValue();

        mockMvc.perform(post("/api/pos/sales/{id}/refund", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"lines\": [ { \"saleLineId\": %d, \"quantity\": 1 } ] }".formatted(coffeeLineId)))
                .andExpect(status().isOk())
                .andExpectAll(jsonPath("$.paidAmount", is(9.00)), jsonPath("$.status", is("PARTIALLY_REFUNDED")));
    }

    // ── table bill: what the customer pays is what the sales recorded ───────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_DINING_SESSION_VIEW"})
    void aRewardOnATableBill_asksForTheRepricedTotal_thatMatchesTheRecordedSale() throws Exception {
        RestaurantTable table = new RestaurantTable();
        table.setTableNumber("TAX-T-" + UUID.randomUUID().toString().substring(0, 8));
        table.setDisplayName("Table Tax");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table = tableRepository.save(table);

        Product drink = product("Bill Drink", "10.00", true, 0.10); // 10.00 + 1.00 tax
        String order = mockMvc.perform(post("/api/pos/waiter-orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"tableId\": %d, \"roundId\": \"tax-round-1\", \"items\": [ { \"productId\": %d, \"quantity\": 1 } ] }"
                                .formatted(table.getId(), drink.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long orderId = ((Number) JsonPath.read(order, "$.saleId")).longValue();
        mockMvc.perform(post("/api/pos/sales/{id}/accept", orderId)).andExpect(status().isOk());

        Customer customer = customer(500);
        Reward reward = reward("FIXED", "2.00", 100);
        entityManager.flush();
        entityManager.clear();
        String session = mockMvc.perform(get("/api/pos/dining-sessions/active").param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.openBill.taxAmount", is(1.00)))
                .andExpect(jsonPath("$.openBill.grandTotal", is(11.00)))
                .andReturn().getResponse().getContentAsString();
        long sessionId = ((Number) JsonPath.read(session, "$.id")).longValue();

        // The bill before payment lists what is taken off, so its rows add up.
        mockMvc.perform(get("/api/pos/dining-sessions/{id}", sessionId))
                .andExpect(status().isOk())
                .andExpectAll(jsonPath("$.openBill.subtotal", is(10.00)), jsonPath("$.openBill.discountAmount", is(0.00)),
                        jsonPath("$.openBill.taxAmount", is(1.00)), jsonPath("$.openBill.grandTotal", is(11.00)));

        // The POS asks the backend what the bill costs with the reward, rather than
        // taking the reward's raw value off the tax-inclusive total: (10 - 2) x 10%
        // = 0.80 tax, so 8.80 — not 11.00 - 2.00 = 9.00.
        mockMvc.perform(post("/api/pos/dining-sessions/bill-preview")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"sessionIds\": [ %d ] }".formatted(sessionId)))
                .andExpect(status().isOk())
                .andExpectAll(jsonPath("$.taxAmount", is(1.00)), jsonPath("$.balanceDue", is(11.00)));
        mockMvc.perform(post("/api/pos/dining-sessions/bill-preview")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"sessionIds\": [ %d ], \"redeemedRewardId\": %d }".formatted(sessionId, reward.getId())))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.subtotal", is(10.00)),
                        jsonPath("$.discountAmount", is(2.00)),
                        jsonPath("$.taxAmount", is(0.80)),
                        jsonPath("$.grandTotal", is(8.80)),
                        jsonPath("$.balanceDue", is(8.80)));

        String paid = mockMvc.perform(post("/api/pos/dining-sessions/{id}/pay", sessionId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"customerId\": %d, \"redeemedRewardId\": %d, \"payments\": [ { \"method\": \"CASH\", \"amount\": 8.80 } ] }"
                                .formatted(customer.getId(), reward.getId())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.subtotal", is(10.00)))
                .andExpect(jsonPath("$.discountAmount", is(2.00)))
                .andExpect(jsonPath("$.taxAmount", is(0.80)))
                .andExpect(jsonPath("$.grandTotal", is(8.80)))
                .andExpect(jsonPath("$.amountPaid", is(8.80)))
                .andExpect(jsonPath("$.changeAmount", is(0.00)))
                .andReturn().getResponse().getContentAsString();

        // Reprinting the bill later shows the same rows: subtotal - discount + tax = total.
        String billNumber = JsonPath.read(paid, "$.billNumber");
        entityManager.flush();
        entityManager.clear();
        mockMvc.perform(get("/api/pos/sales/bill/{n}", billNumber))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.subtotal", is(10.00)),
                        jsonPath("$.discountAmount", is(2.00)),
                        jsonPath("$.taxAmount", is(0.80)),
                        jsonPath("$.grandTotal", is(8.80)));

        String recorded = sale(orderId);
        assertEquals(0.80, num(recorded, "$.taxAmount"), 0.001);
        assertEquals(8.80, num(recorded, "$.grandTotal"), 0.001);
        assertEquals(8.80, num(recorded, "$.paidAmount"), 0.001, "the customer paid exactly what the sale recorded");
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void aHeldTicketReportsItsFrozenLineTax_soAResumedCartKeepsPricingTheSameWay() throws Exception {
        String body = "{ \"items\": [ { \"product\": { \"id\": %d }, \"qty\": 1, \"unitPrice\": 100 } ] }".formatted(coffee.getId());
        mockMvc.perform(post("/api/pos/open-tickets").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.subtotal", is(100.00)))
                .andExpect(jsonPath("$.taxAmount", is(10.00)))
                .andExpect(jsonPath("$.total", is(110.00)))
                .andExpect(jsonPath("$.items", hasSize(1)))
                .andExpect(jsonPath("$.items[0].product.taxRate", is(0.10)))
                .andExpect(jsonPath("$.items[0].product.effectiveTaxRate", is(0.10)));
    }

    // ── Pay Later / Credit ───────────────────────────────────────────────────

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_POS_REGISTER_PAY_LATER", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void aCreditSalesTax_isFrozenAtCreditTime_andSurvivesSettingsChangesUntilItIsRepaid() throws Exception {
        Customer customer = customer(0);
        long saleId = createSale("\"customerId\": %d".formatted(customer.getId()), coffee);

        // Pay Later — no cash tendered; this is what puts a sale on credit.
        mockMvc.perform(post("/api/pos/sales/{id}/credit", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isOk())
                .andExpectAll(jsonPath("$.status", is("CREDIT")), jsonPath("$.taxAmount", is(10.00)));

        // Settings change while the debt is still outstanding — a real gap in
        // time a customer's "pay later" can span.
        editProductTax(coffee, true, 0.20);
        setGlobalTax(false);

        String beforeRepay = sale(saleId);
        assertEquals(10.00, num(beforeRepay, "$.taxAmount"), 0.001, "still frozen while unpaid, on credit");
        assertEquals(110.00, num(beforeRepay, "$.grandTotal"), 0.001);

        // A partial repayment, then the rest — neither should recompute tax.
        mockMvc.perform(post("/api/pos/sales/{id}/repayments", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"amount\": 50.00 }"))
                .andExpect(status().isOk())
                .andExpectAll(jsonPath("$.status", is("CREDIT")), jsonPath("$.taxAmount", is(10.00)));

        mockMvc.perform(post("/api/pos/sales/{id}/repayments", saleId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"method\": \"CASH\", \"amount\": 60.00 }"))
                .andExpect(status().isOk())
                .andExpectAll(
                        jsonPath("$.status", is("PAID")),
                        jsonPath("$.taxAmount", is(10.00)),
                        jsonPath("$.grandTotal", is(110.00)),
                        jsonPath("$.paidAmount", is(110.00)));

        String receipt = receipt(saleId);
        assertEquals(10.00, num(receipt, "$.taxAmount"), 0.001, "the receipt, printed after repayment, still shows the original tax");
    }

    // ── fixtures ────────────────────────────────────────────────────────────

    private Customer customer(int points) {
        Customer customer = new Customer();
        customer.setCustomerCode("TAXC-" + UUID.randomUUID().toString().substring(0, 8));
        customer.setNameEn("Tax Customer");
        customer.setNameKm("Tax Customer");
        customer.setDisplayName("Tax Customer");
        customer.setLoyaltyPoints(points);
        return customerRepository.saveAndFlush(customer);
    }

    private Reward reward(String type, String value, int pointsCost) {
        Reward reward = new Reward();
        reward.setNameEn("Tax Test Reward");
        reward.setPointsCost(pointsCost);
        reward.setDiscountType(type);
        reward.setDiscountValue(new BigDecimal(value));
        reward.setActive(true);
        return rewardRepository.saveAndFlush(reward);
    }
}
