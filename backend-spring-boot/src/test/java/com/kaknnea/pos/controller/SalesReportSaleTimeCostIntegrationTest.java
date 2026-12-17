package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import com.kaknnea.pos.testsupport.LegacyAuditMode;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.BusinessTime;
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
 * A sale's cost is frozen on its lines when stock is deducted ({@code SaleLine.costPriceAtSale}). The sales report must
 * show THAT cost, not the product's current cost, so an old sale's cost does not change when a later purchase moves the
 * product's weighted-average cost. Lines created before the snapshot existed have none and fall back to the current cost.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@LegacyAuditMode
@TestPropertySource(locations = "classpath:application-test.properties")
@WithMockUser(
        username = SalesReportSaleTimeCostIntegrationTest.CASHIER,
        authorities = {"ROLE_CASHIER", "PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_REPORTS_VIEW"})
class SalesReportSaleTimeCostIntegrationTest {

    static final String CASHIER = "cashier@kaknnea.local";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;
    @Autowired private BusinessSettingsRepository businessSettingsRepository;

    private Product product;

    @BeforeEach
    void setUp() {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElseGet(BusinessSettings::new);
        if (settings.getId() == null) {
            settings.setBusinessName("Cost Shop");
            settings.setCurrency("USD");
            settings.setTaxRate(0);
        }
        settings.setTaxEnabled(true);
        settings.setRequireShiftForSales(true);
        settings.setLoyaltyEnabled(false);
        businessSettingsRepository.saveAndFlush(settings);

        Category category = new Category();
        category.setNameEn("Cost");
        category.setNameKm("Cost");
        category.setActive(true);
        category = categoryRepository.save(category);

        Store store = new Store();
        store.setName("Cost Store " + UUID.randomUUID().toString().substring(0, 6));
        store = storeRepository.saveAndFlush(store);

        String sfx = UUID.randomUUID().toString().substring(0, 8);
        product = new Product();
        product.setSku("SC-" + sfx);
        product.setBarcode("SCBC-" + sfx);
        product.setNameEn("Cost item " + sfx);
        product.setNameKm("Cost item");
        product.setPrice(new BigDecimal("100"));
        product.setCost(new BigDecimal("40"));
        product.setTaxEnabled(false);
        product.setTaxRate(0);
        product.setActive(true);
        product.setSellable(true);
        product.setTrackInventory(true);
        product.setCategory(category);
        product = productRepository.saveAndFlush(product);

        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(store);
        item.setQuantity(new BigDecimal("10"));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);

        User cashier = userRepository.findByEmail(CASHIER).orElseThrow();
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shift.setStore(store);
        shiftRepository.saveAndFlush(shift);
    }

    private long paidSaleOfTwo() throws Exception {
        String created = mockMvc.perform(post("/api/pos/sales").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"lines\": [ { \"productId\": %d, \"quantity\": 2 } ] }".formatted(product.getId())))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long id = ((Number) JsonPath.read(created, "$.id")).longValue();
        mockMvc.perform(post("/api/pos/sales/" + id + "/pay").contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"payments\": [ { \"method\": \"CASH\", \"amount\": 200 } ] }"))
                .andExpect(status().isOk());
        return id;
    }

    /** The report line for this test's product: {unitCost, totalCost}. */
    private BigDecimal[] reportedCost() throws Exception {
        String today = BusinessTime.today().toString();
        String json = mockMvc.perform(get("/api/reports/sales").param("from", today).param("to", today).param("size", "200"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        List<Number> unit = JsonPath.read(json, "$..items[?(@.productId == " + product.getId() + ")].unitCost");
        List<Number> total = JsonPath.read(json, "$..items[?(@.productId == " + product.getId() + ")].totalCost");
        assertEquals(1, unit.size(), "exactly one report line for the product");
        return new BigDecimal[] {new BigDecimal(unit.get(0).toString()), new BigDecimal(total.get(0).toString())};
    }

    @Test
    void theReportShowsTheCostFrozenAtSale_notTheProductsCurrentCost() throws Exception {
        paidSaleOfTwo();
        em.flush();
        em.clear();

        // a later purchase moves the product's cost
        Product current = productRepository.findById(product.getId()).orElseThrow();
        current.setCost(new BigDecimal("99"));
        productRepository.saveAndFlush(current);
        em.clear();

        BigDecimal[] cost = reportedCost();
        assertEquals(0, cost[0].compareTo(new BigDecimal("40")), "unit cost is the cost at sale time, was " + cost[0]);
        assertEquals(0, cost[1].compareTo(new BigDecimal("80")), "total cost is 2 x 40, was " + cost[1]);
    }

    @Test
    void aLineWithoutASnapshotFallsBackToTheCurrentCost() throws Exception {
        paidSaleOfTwo();
        em.flush();
        em.createNativeQuery("update sale_lines set cost_price_at_sale = null where product_id = ?1")
                .setParameter(1, product.getId()).executeUpdate();
        em.clear();
        Product current = productRepository.findById(product.getId()).orElseThrow();
        current.setCost(new BigDecimal("55"));
        productRepository.saveAndFlush(current);
        em.clear();

        BigDecimal[] cost = reportedCost();
        assertEquals(0, cost[0].compareTo(new BigDecimal("55")));
        assertEquals(0, cost[1].compareTo(new BigDecimal("110")));
    }
}
