package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockTransfer;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockTransferRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.security.AuthorityService;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * "All stores" reads of inventory (stocks, valuation, movements, transfers): explicit {@code allStores=true}, Top Management only.
 * A branch manager keeps exactly what they had - their own store by default, 403 for another store or for "all".
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryAllStoresIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private StockTransferRepository stockTransferRepository;
    @Autowired private AuthorityService authorityService;

    private Store storeA;
    private Store storeB;
    private Product product;
    private String managerEmail;
    private String kingEmail;

    private Store newStore() {
        Store s = new Store();
        s.setName("All " + UUID.randomUUID().toString().substring(0, 6));
        return storeRepository.saveAndFlush(s);
    }

    private void stock(Store s, String qty) {
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(s);
        item.setQuantity(new BigDecimal(qty));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
    }

    @BeforeEach
    void setUp() {
        storeA = newStore();
        storeB = newStore();
        Category c = new Category();
        c.setNameEn("All");
        c.setNameKm("All");
        c.setActive(true);
        c = categoryRepository.save(c);
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("ALL-" + sfx);
        p.setBarcode("ALLBC-" + sfx);
        p.setNameEn("Item " + sfx);
        p.setNameKm("Item");
        p.setPrice(new BigDecimal("50"));
        p.setCost(new BigDecimal("20"));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(true);
        p.setCategory(c);
        product = productRepository.saveAndFlush(p);
        stock(storeA, "3");
        stock(storeB, "5");

        managerEmail = "inv-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test";
        jdbc.update("insert into users (email, full_name, password_hash, active, token_version) values (?, 'Mgr', 'x', 1, 0)", managerEmail);
        long id = jdbc.queryForObject("select id from users where email = ?", Long.class, managerEmail);
        jdbc.update("insert into user_roles (user_id, role_id) select ?, id from roles where name = 'MANAGER'", id);
        jdbc.update("insert into user_stores (user_id, store_id, active) values (?, ?, 1)", id, storeA.getId());
        // a king, as in production: the OWNER role plus a membership in every store ("All stores" grants one per store)
        kingEmail = "king-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test";
        jdbc.update("insert into users (email, full_name, password_hash, active, token_version) values (?, 'King', 'x', 1, 0)", kingEmail);
        long kingId = jdbc.queryForObject("select id from users where email = ?", Long.class, kingEmail);
        jdbc.update("insert into user_roles (user_id, role_id) select ?, id from roles where name = 'OWNER'", kingId);
        jdbc.update("insert into user_stores (user_id, store_id, active) select ?, id, 1 from stores", kingId);
        authorityService.invalidateAll();
    }

    private static final String[] PERMS = {"PERM_INVENTORY_MANAGE", "PERM_REPORTS_VIEW", "PERM_COST_VIEW", "PERM_INV_TRANSFERS_VIEW", "PERM_INV_TRANSFERS_CREATE", "PERM_INV_TRANSFERS_COMPLETE", "PERM_INV_TRANSFERS_CANCEL"};

    private RequestPostProcessor king() {
        return user(kingEmail).authorities(
                java.util.stream.Stream.concat(java.util.stream.Stream.of("ROLE_OWNER"), java.util.Arrays.stream(PERMS)).map(SimpleGrantedAuthority::new).toList());
    }

    private RequestPostProcessor manager() {
        return user(managerEmail).authorities(
                java.util.stream.Stream.concat(java.util.stream.Stream.of("ROLE_MANAGER"), java.util.Arrays.stream(PERMS)).map(SimpleGrantedAuthority::new).toList());
    }

    private MvcResult call(String url, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(get(url).with(who)).andReturn();
    }

    private List<Integer> storeIdsOfProduct(String json) {
        return JsonPath.read(json, "$[?(@.productId == " + product.getId() + ")].storeId");
    }

    @Test
    void aKingSeesEveryStoreWithAllStores_oneStoreWithStoreId() throws Exception {
        MvcResult all = call("/api/inventory/stocks?allStores=true", king());
        assertEquals(200, all.getResponse().getStatus());
        List<Integer> ids = storeIdsOfProduct(all.getResponse().getContentAsString());
        assertTrue(ids.contains(storeA.getId().intValue()) && ids.contains(storeB.getId().intValue()), ids.toString());

        MvcResult one = call("/api/inventory/stocks?storeId=" + storeB.getId(), king());
        assertEquals(List.of(storeB.getId().intValue()), storeIdsOfProduct(one.getResponse().getContentAsString()));
    }

    @Test
    void valuationOfAllStoresCoversBothStores() throws Exception {
        double a = ((Number) JsonPath.read(call("/api/inventory/valuation?storeId=" + storeA.getId(), king()).getResponse().getContentAsString(), "$.totalValue")).doubleValue();
        double b = ((Number) JsonPath.read(call("/api/inventory/valuation?storeId=" + storeB.getId(), king()).getResponse().getContentAsString(), "$.totalValue")).doubleValue();
        MvcResult all = call("/api/inventory/valuation?allStores=true", king());
        assertEquals(200, all.getResponse().getStatus());
        double total = ((Number) JsonPath.read(all.getResponse().getContentAsString(), "$.totalValue")).doubleValue();
        assertEquals(60.0, a, 0.001, "3 x 20");
        assertEquals(100.0, b, 0.001, "5 x 20");
        assertTrue(total >= a + b - 0.001, "all stores include both: " + total);
    }

    @Test
    void movementsAllStoresIsOkForAKing() throws Exception {
        assertEquals(200, call("/api/inventory/movements?allStores=true", king()).getResponse().getStatus());
    }

    @Test
    void aBranchManagerGets403ForAllStoresOnEveryRead() throws Exception {
        for (String url : List.of("/api/inventory/stocks?allStores=true", "/api/inventory/valuation?allStores=true",
                "/api/inventory/movements?allStores=true", "/api/inventory/transfers?allStores=true")) {
            MvcResult r = call(url, manager());
            assertEquals(403, r.getResponse().getStatus(), url);
            assertTrue(r.getResponse().getContentAsString().contains("Top Management"), url + " " + r.getResponse().getContentAsString());
        }
    }

    @Test
    void aBranchManagerStaysLockedToTheirOwnStore() throws Exception {
        String own = call("/api/inventory/stocks?storeId=" + storeA.getId(), manager()).getResponse().getContentAsString();
        assertEquals(List.of(storeA.getId().intValue()), storeIdsOfProduct(own));
        assertEquals(403, call("/api/inventory/stocks?storeId=" + storeB.getId(), manager()).getResponse().getStatus());
        assertEquals(403, call("/api/inventory/valuation?storeId=" + storeB.getId(), manager()).getResponse().getStatus());
        assertEquals(403, call("/api/inventory/movements?storeId=" + storeB.getId(), manager()).getResponse().getStatus());
        assertEquals(403, call("/api/inventory/transfers?storeId=" + storeB.getId(), manager()).getResponse().getStatus());
    }

    @Test
    void productionOrdersAllStoresIsForKingsOnly() throws Exception {
        assertEquals(200, call("/api/production/orders?allStores=true", king()).getResponse().getStatus());
        assertEquals(403, call("/api/production/orders?allStores=true", manager()).getResponse().getStatus());
        assertEquals(400, call("/api/production/orders?allStores=true&storeId=" + storeA.getId(), king()).getResponse().getStatus());
        assertEquals(200, call("/api/production/orders?storeId=" + storeA.getId(), manager()).getResponse().getStatus());
        assertEquals(403, call("/api/production/orders?storeId=" + storeB.getId(), manager()).getResponse().getStatus());
    }

    @Test
    void namingAStoreAndAllStoresTogetherIsRejected() throws Exception {
        assertEquals(400, call("/api/inventory/stocks?allStores=true&storeId=" + storeA.getId(), king()).getResponse().getStatus());
        assertEquals(400, call("/api/inventory/transfers?allStores=true&storeId=" + storeA.getId(), king()).getResponse().getStatus());
    }

    @Test
    void transferListFiltersByStore_andAllStoresIsForKingsOnly() throws Exception {
        StockTransfer t = new StockTransfer();
        t.setFromStore(storeA);
        t.setToStore(storeB);
        t.setStatus("PENDING");
        t.setTransferNumber("TX-" + UUID.randomUUID().toString().substring(0, 8));
        t = stockTransferRepository.saveAndFlush(t);
        String number = t.getTransferNumber();

        assertTrue(call("/api/inventory/transfers?allStores=true", king()).getResponse().getContentAsString().contains(number));
        assertTrue(call("/api/inventory/transfers?storeId=" + storeB.getId(), king()).getResponse().getContentAsString().contains(number));
        // the manager's own store is the sender: they see it with or without the filter
        assertTrue(call("/api/inventory/transfers?storeId=" + storeA.getId(), manager()).getResponse().getContentAsString().contains(number));
        assertTrue(call("/api/inventory/transfers", manager()).getResponse().getContentAsString().contains(number));
        // a store with no such transfer
        Store other = newStore();
        assertFalse(call("/api/inventory/transfers?storeId=" + other.getId(), king()).getResponse().getContentAsString().contains(number));
    }
}
