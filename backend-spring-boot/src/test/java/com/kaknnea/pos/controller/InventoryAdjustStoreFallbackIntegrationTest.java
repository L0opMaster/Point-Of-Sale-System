package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * Stock adjustment with the store id left out (older clients never sent one): it falls back to the caller's single permitted
 * store (the only ACTIVE membership, or the bound device's register store); with no store or several stores it is a 400
 * that says so, and nothing changes. A store id that is sent is still authorized exactly as before.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryAdjustStoreFallbackIntegrationTest {

    private static final String[] INVENTORY = {"ROLE_CASHIER", "PERM_INVENTORY_MANAGE"};

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager em;
    @Autowired private UserRepository userRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private DeviceRepository deviceRepository;
    @Autowired private RegisterRepository registerRepository;

    private StoreTerminals terminals;
    private Store storeA;
    private Store storeB;
    private Product product;
    private String terminalA;
    private User member;
    private User admin;

    @BeforeEach
    void setUp() {
        terminals = new StoreTerminals(deviceRepository, registerRepository, storeRepository);
        storeA = newStore("Member A");
        storeB = newStore("Member B");
        Category c = new Category();
        c.setNameEn("Member");
        c.setNameKm("Member");
        c.setActive(true);
        c = categoryRepository.save(c);
        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product p = new Product();
        p.setSku("MEM-" + sfx);
        p.setBarcode("MEMBC-" + sfx);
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
        stockRow(storeA, "10");
        stockRow(storeB, "20");
        terminalA = terminals.forStore(storeA.getId());
        member = newUser("member", true);
        admin = newUser("admin", true);
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private Store newStore(String name) {
        Store s = new Store();
        s.setName(name + " " + UUID.randomUUID().toString().substring(0, 6));
        s.setAddress("Street " + UUID.randomUUID().toString().substring(0, 4));
        return storeRepository.saveAndFlush(s);
    }

    private User newUser(String prefix, boolean active) {
        User u = new User();
        u.setEmail(prefix + "-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setPasswordHash("x");
        u.setFullName(prefix);
        u.setActive(active);
        return userRepository.saveAndFlush(u);
    }

    private void stockRow(Store s, String qty) {
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(s);
        item.setQuantity(new BigDecimal(qty));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
    }

    private double stock(Store s) {
        em.flush();
        em.clear();
        return ((Number) em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, product.getId()).setParameter(2, s.getId()).getSingleResult()).doubleValue();
    }

    private int memberships(User u, Store s) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from user_stores where user_id = ?1 and store_id = ?2")
                .setParameter(1, u.getId()).setParameter(2, s.getId()).getSingleResult()).intValue();
    }

    private static RequestPostProcessor as(User u, String... authorities) {
        return user(u.getEmail()).authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    private RequestPostProcessor asAdmin() {
        return as(admin, "ROLE_OWNER");
    }

    /** Grants through the real administration endpoint, so the tests also exercise it. */
    private void grant(User u, Store s) throws Exception {
        assertEquals(200, mockMvc.perform(put("/api/users/{u}/stores/{s}", u.getId(), s.getId()).with(asAdmin()))
                .andReturn().getResponse().getStatus());
    }

    private void revoke(User u, Store s) throws Exception {
        assertEquals(200, mockMvc.perform(delete("/api/users/{u}/stores/{s}", u.getId(), s.getId()).with(asAdmin()))
                .andReturn().getResponse().getStatus());
    }

    private int status(MockHttpServletRequestBuilder b, RequestPostProcessor who, String terminal) throws Exception {
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(who)).andReturn().getResponse().getStatus();
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private static final String PATH = "/api/inventory/stocks/adjust";
    private static final String ALIAS = "/api/inventory/adjust";

    private String adjustBody(String storePart) {
        return "{ \"productId\": %d, %s\"quantity\": 1, \"reason\": \"fallback test\" }".formatted(product.getId(), storePart);
    }

    private MvcResult adjust(String path, String storePart, RequestPostProcessor who, String terminal) throws Exception {
        MockHttpServletRequestBuilder b = json(post(path), adjustBody(storePart));
        if (terminal != null) {
            b = b.header(StoreTerminals.HEADER, terminal);
        }
        return mockMvc.perform(b.with(who)).andReturn();
    }

    private int movementsIn(Store s) {
        em.flush();
        return ((Number) em.createNativeQuery("select count(*) from stock_movements where product_id = ?1 and store_id = ?2")
                .setParameter(1, product.getId()).setParameter(2, s.getId()).getSingleResult()).intValue();
    }

    // ── storeId given ───────────────────────────────────────────────────

    @Test
    void aGivenStoreIdIsUsedAsBefore_evenWhenTheUserHasSeveralStores() throws Exception {
        grant(member, storeA);
        grant(member, storeB);
        for (String path : new String[] {PATH, ALIAS}) {
            assertEquals(200, adjust(path, "\"storeId\": " + storeB.getId() + ", ", as(member, INVENTORY), null).getResponse().getStatus(), path);
        }
        assertEquals(22, stock(storeB), 0.001, "both calls hit the store that was named");
        assertEquals(10, stock(storeA), 0.001);
    }

    @Test
    void aGivenStoreIdTheUserWasNotGrantedIsStillRefused_noFallbackToTheirOwnStore() throws Exception {
        grant(member, storeA);
        assertEquals(403, adjust(PATH, "\"storeId\": " + storeB.getId() + ", ", as(member, INVENTORY), null).getResponse().getStatus());
        assertEquals(20, stock(storeB), 0.001);
        assertEquals(10, stock(storeA), 0.001);
        assertEquals(0, movementsIn(storeA));
    }

    // ── storeId missing, exactly one store ──────────────────────────────

    @Test
    void aMissingStoreIdUsesTheOnlyAssignedStore() throws Exception {
        grant(member, storeA);
        for (String path : new String[] {PATH, ALIAS}) {
            assertEquals(200, adjust(path, "", as(member, INVENTORY), null).getResponse().getStatus(), path);
        }
        assertEquals(12, stock(storeA), 0.001, "both calls adjusted the user's only store");
        assertEquals(20, stock(storeB), 0.001, "the other store is untouched");
        assertEquals(2, movementsIn(storeA));
    }

    @Test
    void aMissingStoreIdOnABoundDeviceUsesTheRegistersStore() throws Exception {
        assertEquals(200, adjust(PATH, "", as(member, INVENTORY), terminalA).getResponse().getStatus());
        assertEquals(11, stock(storeA), 0.001);
        assertEquals(20, stock(storeB), 0.001);
    }

    @Test
    void aRevokedOnlyStoreIsNotUsedAsAFallback() throws Exception {
        grant(member, storeA);
        revoke(member, storeA);
        MvcResult r = adjust(PATH, "", as(member, INVENTORY), null);
        assertEquals(400, r.getResponse().getStatus());
        assertEquals(10, stock(storeA), 0.001);
    }

    // ── storeId missing, several stores or none ─────────────────────────

    @Test
    void aMissingStoreIdWithSeveralStoresIs400WithAClearMessage_andNothingChanges() throws Exception {
        grant(member, storeA);
        grant(member, storeB);
        for (String path : new String[] {PATH, ALIAS}) {
            MvcResult r = adjust(path, "", as(member, INVENTORY), null);
            assertEquals(400, r.getResponse().getStatus(), path);
            String message = JsonPath.read(r.getResponse().getContentAsString(), "$.message");
            assertTrue(message.contains("several stores") && message.contains("storeId"), message);
        }
        assertEquals(10, stock(storeA), 0.001);
        assertEquals(20, stock(storeB), 0.001);
        assertEquals(0, movementsIn(storeA) + movementsIn(storeB));
    }

    @Test
    void aMissingStoreIdWithNoAssignedStoreIs400WithAClearMessage_andNothingChanges() throws Exception {
        MvcResult r = adjust(PATH, "", as(member, INVENTORY), null);
        assertEquals(400, r.getResponse().getStatus());
        String message = JsonPath.read(r.getResponse().getContentAsString(), "$.message");
        assertTrue(message.contains("no assigned store"), message);
        assertEquals(10, stock(storeA), 0.001);
        assertEquals(20, stock(storeB), 0.001);
    }
}
