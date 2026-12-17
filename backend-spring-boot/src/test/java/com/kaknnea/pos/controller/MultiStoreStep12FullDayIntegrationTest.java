package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CashEventRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.security.DeviceContextFilter;
import com.kaknnea.pos.service.ShiftCashService;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.UUID;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import java.util.List;
import org.springframework.transaction.annotation.Transactional;

/**
 * A whole day in a ONE-store database through the HTTP API, using only what existed before step 12 (so the SAME class runs against the
 * pre-step-12 code): open a shift, sell for cash and card, hold a ticket, take a QR order, refund, void, close the shift, read the Z Report and the
 * reports. The figures are fixed, so passing on both code versions means old and new give the same answers.
 */
@SpringBootTest
@ExtendWith(SeededUsersStoreAccess.class)
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
class MultiStoreStep12FullDayIntegrationTest {

    private static final String MGR = "\"managerEmail\":\"manager@kaknnea.local\",\"managerPassword\":\"Password123!\"";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private CustomerRepository customerRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;
    @Autowired private CashEventRepository cashEventRepository;
    @Autowired private PaymentRepository paymentRepository;
    @Autowired private SaleRepository saleRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private ShiftCashService shiftCashService;

    private RequestPostProcessor john;   // cashier on register A
    private RequestPostProcessor mary;   // cashier on register B
    private RequestPostProcessor boss;   // owner
    private Long regA;
    private Long regB;
    private long shiftA;
    private long shiftB;
    private Category category;
    private Customer customer;

    private static RequestPostProcessor as(String email, String... authorities) {
        return user(email).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    @BeforeEach
    void setUp() throws Exception {
        john = as("cashier@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE");
        mary = as("accountant@kaknnea.local", "ROLE_CASHIER", "PERM_POS_SALE");
        boss = as("owner@kaknnea.local", "ROLE_OWNER", "PERM_SHIFT_MANAGE", "PERM_POS_SALE", "PERM_SETTINGS_MANAGE",
                "PERM_REPORTS_VIEW", "PERM_POS_REFUND");
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("CartRefund Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setTaxEnabled(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        Store store = storeRepository.findAll().stream().findFirst().orElseGet(() -> {
            Store s = new Store();
            s.setName("Store A");
            return storeRepository.save(s);
        });
        String sfx = UUID.randomUUID().toString().substring(0, 6);
        regA = register(store, "RA-" + sfx);
        regB = register(store, "RB-" + sfx);
        category = new Category();
        category.setNameEn("CartRefund");
        category.setNameKm("CartRefund");
        category.setActive(true);
        category = categoryRepository.save(category);
        customer = new Customer();
        customer.setCustomerCode("CR-" + sfx);
        customer.setNameEn("X Customer");
        customer.setNameKm("X Customer");
        customer.setType("REGULAR");
        customer = customerRepository.save(customer);
        shiftA = openShift(john, regA);
        shiftB = openShift(mary, regB);
    }

    // ── helpers ──────────────────────────────────────────────────────────

    private Long register(Store store, String code) throws Exception {
        String body = mockMvc.perform(post("/api/registers").with(com.kaknnea.pos.testsupport.SystemAdminCaller.systemAdmin()).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"storeId\":%d,\"code\":\"%s\",\"name\":\"%s\"}".formatted(store.getId(), code, code)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private long openShift(RequestPostProcessor who, Long reg) throws Exception {
        SeededUsersStoreAccess.grantAll();
        String body = mockMvc.perform(post("/api/shifts/open").with(who).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"openingCash\":100,\"registerId\":%d}".formatted(reg)))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(body, "$.id")).longValue();
    }

    private Product product(String price) {
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("FD-" + sfx);
        p.setBarcode("FDBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal(price));
        p.setCost(new BigDecimal("1"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(false);
        p.setCategory(category);
        return productRepository.saveAndFlush(p);
    }

    private String body(MockHttpServletRequestBuilder b) throws Exception {
        ResultActions r = mockMvc.perform(b);
        String s = r.andReturn().getResponse().getContentAsString();
        assertEquals(200, r.andReturn().getResponse().getStatus(), s);
        return s;
    }

    private long newSale(String price) throws Exception {
        Product p = product(price);
        return ((Number) JsonPath.read(body(post("/api/pos/sales").with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"lines\":[{\"productId\":%d,\"quantity\":1}]}".formatted(p.getId()))), "$.id")).longValue();
    }

    private void pay(long sale, String method, String amount) throws Exception {
        body(post("/api/pos/sales/{id}/pay", sale).with(john).contentType(MediaType.APPLICATION_JSON)
                .content("{\"payments\":[{\"method\":\"%s\",\"amount\":%s}]}".formatted(method, amount)));
    }

    private static double n(String json, String path) {
        return ((Number) JsonPath.read(json, path)).doubleValue();
    }

    @Test
    void aWholeDayInAOneStoreShop() throws Exception {
        assertEquals(1, storeRepository.findAll().size(), "the premise: one store");
        String day = com.kaknnea.pos.util.BusinessTime.today().toString();

        // sell: 30 in cash (customer hands 50, 20 change), 20 by card
        long cash = newSale("30");
        pay(cash, "CASH", "50");
        long card = newSale("20");
        pay(card, "CARD", "20");

        // a held ticket and a voided sale
        long held = newSale("7");
        body(put("/api/pos/sales/{id}/hold", held).with(john));
        long mistake = newSale("9");
        body(put("/api/pos/sales/{id}/void", mistake).with(john).contentType(MediaType.APPLICATION_JSON).content("{\"reason\":\"wrong item\"}"));

        // a QR order from a table
        long table = ((Number) JsonPath.read(body(post("/api/tables").with(boss).contentType(MediaType.APPLICATION_JSON)
                .content("{\"tableNumber\":\"FD-1\",\"capacity\":2}")), "$.id")).longValue();
        String token = JsonPath.read(body(post("/api/tables/{id}/qr-token", table).with(boss)), "$.qrToken");
        Product qrItem = product("4");
        entityManager.flush();
        entityManager.clear();
        String order = body(post("/api/public/qr/orders").contentType(MediaType.APPLICATION_JSON).content(
                "{\"tableToken\":\"%s\",\"roundId\":\"%s\",\"items\":[{\"productId\":%d,\"quantity\":1}]}".formatted(token, UUID.randomUUID(), qrItem.getId())));
        assertTrue(((Number) JsonPath.read(order, "$.saleId")).longValue() > 0);

        // a refund of 10 in cash on the cash sale (a manager approves)
        body(post("/api/pos/sales/{id}/refund", cash).with(boss).header("X-Register-Id", regA).contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":10,\"method\":\"CASH\",\"reason\":\"test\",\"approvalReason\":\"approved\",\"forceApproval\":true,"
                        + MGR + "}"));

        // the drawer: 100 opening + 30 cash kept - 10 refunded = 120
        entityManager.flush();
        entityManager.clear();
        String x = body(get("/api/shifts/{id}/x-report", shiftA).with(boss));
        assertEquals(120.0, n(x, "$.cashDrawer.expectedCash"), 0.001);

        // close the shift, counted exactly
        body(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON).content("{\"closingCash\":120}"));
        entityManager.flush();
        entityManager.clear();

        // the Z Report: old number format, the day's figures
        String z = body(get("/api/shifts/{id}/z-report", shiftA).with(boss));
        assertTrue(((String) JsonPath.read(z, "$.reportNumber")).matches("Z-\\d{4}-\\d{6}"), z);
        assertEquals(50.0, n(z, "$.sales.netSales"), 0.001);
        assertEquals(2, ((Number) JsonPath.read(z, "$.sales.salesCount")).intValue());
        assertEquals(30.0, n(z, "$.payments.cash"), 0.001);
        assertEquals(20.0, n(z, "$.payments.nonCash"), 0.001);
        assertEquals(-10.0, n(z, "$.refunds.cashRefunds"), 0.001);
        assertEquals(120.0, n(z, "$.cashDrawer.expectedCash"), 0.001);
        assertEquals(0.0, n(z, "$.shift.variance"), 0.001);
        assertTrue(((List<?>) JsonPath.read(body(get("/api/shifts/z-report/history").with(boss)), "$[?(@.shiftId==" + shiftA + ")]")).size() == 1);

        // the reports of the day answer, with the day's sales
        String daily = body(get("/api/reports/daily").param("date", day).with(boss));
        System.out.println("FULLDAY daily=" + daily.length());
        body(get("/api/reports/sales-summary").param("from", day).param("to", day).with(boss));
        body(get("/api/reports/sales").param("from", day).param("to", day).with(boss));
        body(get("/api/reports/payment-mix").param("from", day).param("to", day).with(boss));
        body(get("/api/reports/profit-loss").param("from", day).param("to", day).with(boss));
        body(get("/api/finance/ap-summary").with(boss));
        body(get("/api/finance/ar-summary").with(boss));
        body(get("/api/expenses/summary").with(boss));
        body(get("/api/owner/eod").param("date", day).with(boss));
    }

    /** NEW in step 12 (so it is left out when this class is run against the pre-step-12 code): the daily close of a one-store shop is its day. */
    @Test
    void theDailyCloseOfAOneStoreShop_isItsDay() throws Exception {
        long sale = newSale("30");
        pay(sale, "CASH", "30");
        body(post("/api/shifts/{id}/close", shiftA).with(john).contentType(MediaType.APPLICATION_JSON).content("{\"closingCash\":130}"));
        entityManager.flush();
        entityManager.clear();
        String day = com.kaknnea.pos.util.BusinessTime.today().toString();
        String z = body(get("/api/shifts/{id}/z-report", shiftA).with(boss));
        String close = body(get("/api/shifts/daily-close").param("date", day).with(boss));
        assertEquals(storeRepository.findAll().get(0).getId().longValue(), ((Number) JsonPath.read(close, "$.storeId")).longValue());
        assertTrue(((Number) JsonPath.read(close, "$.shiftCount")).intValue() >= 1);
        assertTrue(((List<?>) JsonPath.read(close, "$.shiftReports[?(@.reportNumber=='" + JsonPath.read(z, "$.reportNumber") + "')]")).size() == 1);
        assertTrue(close.indexOf("\"byStore\"") < 0 || JsonPath.read(close, "$.byStore") == null, "a one-store shop has no per-store part");
    }
}
