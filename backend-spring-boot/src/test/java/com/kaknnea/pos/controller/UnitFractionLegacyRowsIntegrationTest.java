package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UnitRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

/**
 * V162 makes COUNT-group units whole-only, and that rule is for NEW input only. Rows that were written while the unit still
 * allowed fractions (2.5 of something, a sale of 1.5) must keep loading, displaying and reporting; only a new write that
 * is a fraction is refused.
 *
 * <p>The legacy state is built the realistic way: the data is written through the real API while the unit allows fractions,
 * then the unit is switched to whole-only (what V162 does to every existing COUNT unit, and what an administrator can do).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class UnitFractionLegacyRowsIntegrationTest {

    private static final String[] ALL = {"ROLE_OWNER", "ROLE_CASHIER", "PERM_INVENTORY_MANAGE", "PERM_CATALOG_ITEMS_VIEW", "PERM_CATALOG_ITEMS_CREATE", "PERM_CATALOG_ITEMS_EDIT", "PERM_CATALOG_ITEMS_COST_ADJUST", "PERM_CATALOG_ITEMS_DELETE", "PERM_CATALOG_PRICE_LISTS_VIEW", "PERM_CATALOG_PRICE_LISTS_MANAGE", "PERM_CATALOG_UNITS_VIEW", "PERM_CATALOG_MODIFIERS_VIEW", "PERM_CATALOG_MODIFIERS_CREATE", "PERM_CATALOG_MODIFIERS_EDIT", "PERM_CATALOG_MODIFIERS_DELETE",
            "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL", "PERM_PURCHASE_MANAGE", "PERM_POS_SALE", "PERM_REPORTS_VIEW", "PERM_SETTINGS_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private UnitRepository unitRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private User user;
    private Unit unit;
    private Product legacy;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Legacy A");
        user = fx.member("legacyUser", storeA);

        // a COUNT-group unit that (still) allows fractions, as every unit did before V162
        unit = new Unit();
        unit.setCode("LG" + Long.toString(System.nanoTime(), 36).toUpperCase());
        unit.setName("Legacy tray");
        unit.setNameEn("Legacy tray");
        unit.setNameKm("Legacy tray");
        unit.setSymbol("lt");
        unit.setBaseUnitGroup("COUNT");
        unit.setConversionFactor(BigDecimal.ONE);
        unit.setActive(true);
        unit.setAllowsFraction(true);
        unit = unitRepository.saveAndFlush(unit);

        legacy = fx.product("Legacy tray goods", "2");
        legacy.setSaleUnit(unit);
        legacy.setPurchaseUnit(unit);
        legacy.setStockUnit(unit);
        legacy = productRepository.saveAndFlush(legacy);

        openShift();
    }

    private void openShift() {
        com.kaknnea.pos.domain.BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc()
                .orElseGet(com.kaknnea.pos.domain.BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Legacy Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);
        Shift shift = new Shift();
        shift.setOpenedBy(userRepository.findByEmail(user.getEmail()).orElseThrow());
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shift.setStore(storeA);
        shiftRepository.saveAndFlush(shift);
    }

    private MvcResult call(MockHttpServletRequestBuilder b, String body) throws Exception {
        if (body != null) {
            b = b.contentType(MediaType.APPLICATION_JSON).content(body);
        }
        return mockMvc.perform(b.with(Phase1Fixtures.as(user, ALL))).andReturn();
    }

    private int status(MockHttpServletRequestBuilder b, String body) throws Exception {
        return call(b, body).getResponse().getStatus();
    }

    private String ok(MockHttpServletRequestBuilder b) throws Exception {
        MvcResult r = call(b, null);
        assertEquals(200, r.getResponse().getStatus(), r.getResponse().getContentAsString());
        return r.getResponse().getContentAsString();
    }

    private int stockIn(String qty) throws Exception {
        return status(post("/api/inventory/stocks/in"),
                "{\"productId\":%d,\"storeId\":%d,\"quantity\":%s}".formatted(legacy.getId(), storeA.getId(), qty));
    }

    private int adjust(String qty) throws Exception {
        return status(post("/api/inventory/stocks/adjust"),
                "{\"productId\":%d,\"storeId\":%d,\"quantity\":%s}".formatted(legacy.getId(), storeA.getId(), qty));
    }

    /** Creates a sale (the status is the create call's) and, when it was created, pays it in cash so stock is deducted. */
    private int sell(String qty) throws Exception {
        MvcResult created = call(post("/api/pos/sales"), "{\"lines\":[{\"productId\":%d,\"quantity\":%s}]}".formatted(legacy.getId(), qty));
        int createStatus = created.getResponse().getStatus();
        if (createStatus != 200) {
            return createStatus;
        }
        long saleId = ((Number) JsonPath.read(created.getResponse().getContentAsString(), "$.id")).longValue();
        MvcResult paid = call(post("/api/pos/sales/{id}/pay", saleId), "{\"payments\":[{\"method\":\"CASH\",\"amount\":1000}]}");
        assertEquals(200, paid.getResponse().getStatus(), paid.getResponse().getContentAsString());
        return createStatus;
    }

    private void makeWholeOnly() {
        unit.setAllowsFraction(false);
        unit = unitRepository.saveAndFlush(unit);
    }

    /** Stock 6.75 in, 1.5 sold: 5.25 on hand and a fractional sale line, all written while fractions were allowed. */
    private void writeLegacyFractionalData() throws Exception {
        assertEquals(200, stockIn("6.75"));
        assertEquals(200, sell("1.5"));
        assertEquals("5.25", fx.qty(legacy, storeA).stripTrailingZeros().toPlainString());
    }

    private BigDecimal valueAt(String json, String path) {
        List<Number> found = JsonPath.read(json, path);
        assertEquals(1, found.size(), path);
        return new BigDecimal(found.get(0).toString());
    }

    @Test
    void existingFractionalStockAndSalesStillLoadThroughTheApi() throws Exception {
        writeLegacyFractionalData();
        makeWholeOnly();

        String stocks = ok(get("/api/inventory/stocks").param("storeId", storeA.getId().toString()));
        assertEquals(0, valueAt(stocks, "$[?(@.productId == " + legacy.getId() + ")].quantity").compareTo(new BigDecimal("5.25")));

        String catalog = ok(get("/api/products/inventory-catalog").param("storeId", storeA.getId().toString()));
        assertEquals(0, valueAt(catalog, "$[?(@.id == " + legacy.getId() + ")].stock").compareTo(new BigDecimal("5.25")));
        List<Boolean> flag = JsonPath.read(catalog, "$[?(@.id == " + legacy.getId() + ")].stockUnitAllowsFraction");
        assertEquals(List.of(false), flag, "the product response tells the apps the unit is now whole-only");
        List<Boolean> saleFlag = JsonPath.read(catalog, "$[?(@.id == " + legacy.getId() + ")].saleUnitAllowsFraction");
        assertEquals(List.of(false), saleFlag);

        String movements = ok(get("/api/inventory/movements").param("storeId", storeA.getId().toString()));
        List<Number> moved = JsonPath.read(movements, "$[?(@.productId == " + legacy.getId() + ")].quantity");
        assertTrue(moved.stream().anyMatch(n -> new BigDecimal(n.toString()).compareTo(new BigDecimal("6.75")) == 0), "stock-in 6.75: " + moved);
        assertTrue(moved.stream().anyMatch(n -> new BigDecimal(n.toString()).abs().compareTo(new BigDecimal("1.5")) == 0), "sale -1.5: " + moved);
    }

    @Test
    void existingFractionalRowsAppearInReports() throws Exception {
        writeLegacyFractionalData();
        makeWholeOnly();

        LocalDate today = LocalDate.now();
        String byItem = ok(get("/api/reports/sales-by-item").param("from", today.minusDays(1).toString())
                .param("to", today.plusDays(1).toString()).param("size", "200"));
        assertEquals(0, valueAt(byItem, "$.content[?(@.productId == " + legacy.getId() + ")].quantitySold").compareTo(new BigDecimal("1.5")),
                "the fractional sale line is reported at its real quantity");

        String valuation = ok(get("/api/reports/inventory-valuation").param("storeId", storeA.getId().toString()));
        // 5.25 on hand at cost 2.00 is 10.50 of the total value
        assertEquals(0, valueAt(valuation, "$.items[?(@.productId == " + legacy.getId() + ")].quantity").compareTo(new BigDecimal("5.25")), valuation);

        String movementsReport = ok(get("/api/reports/stock-movements").param("from", today.minusDays(1).toString())
                .param("to", today.plusDays(1).toString()));
        List<Number> reported = JsonPath.read(movementsReport, "$[?(@.productId == " + legacy.getId() + ")].quantity");
        assertTrue(reported.stream().anyMatch(n -> new BigDecimal(n.toString()).compareTo(new BigDecimal("6.75")) == 0), "stock movements report: " + reported);
    }

    @Test
    void onlyNewFractionalWritesAreRefused_wholeOnesStillWork() throws Exception {
        writeLegacyFractionalData();
        makeWholeOnly();
        BigDecimal before = fx.qty(legacy, storeA);

        // new input that is a fraction: refused, and nothing changes
        assertEquals(400, stockIn("0.5"));
        assertEquals(400, adjust("-0.5"));
        assertEquals(400, sell("0.5"));
        assertEquals(0, fx.qty(legacy, storeA).compareTo(before));

        // new input that is whole: accepted, even though the stock on hand carries a fraction
        assertEquals(200, stockIn("1"));
        assertEquals(200, adjust("-1"));
        assertEquals(200, sell("1"));
        assertEquals(0, fx.qty(legacy, storeA).compareTo(before.subtract(BigDecimal.ONE)),
                "1 in, 1 adjusted out and 1 sold leaves the fractional remainder untouched");
    }

    @Test
    void aWholeUnitReadsBackAsWholeAndAFractionalUnitDoesNot() throws Exception {
        String before = ok(get("/api/products/inventory-catalog").param("storeId", storeA.getId().toString()));
        assertEquals(List.of(true), JsonPath.read(before, "$[?(@.id == " + legacy.getId() + ")].stockUnitAllowsFraction"));
        makeWholeOnly();
        String after = ok(get("/api/products/inventory-catalog").param("storeId", storeA.getId().toString()));
        assertEquals(List.of(false), JsonPath.read(after, "$[?(@.id == " + legacy.getId() + ")].stockUnitAllowsFraction"));
    }
}
