package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.UnitRepository;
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
import org.springframework.transaction.annotation.Transactional;

/**
 * Creating a product is a catalog action; its opening stock is a stock movement. Without a stock permission (INV_ADJUSTMENTS_STOCK_IN,
 * or the legacy INVENTORY_MANAGE, which expands to it) the stock request - and the store that only places it - is IGNORED: the product is
 * created with no stock and no error. INVENTORY_ADJUST was retired (V205 / V206) and no longer counts.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class ProductInitialStockPermissionIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private ApplicationContext ctx;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private UnitRepository unitRepository;

    private Phase1Fixtures fx;
    private Store storeA;
    private Store storeB;
    private User member;     // member of store A only
    private User nobody;     // no store at all

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        storeA = fx.store("Cat A");
        storeB = fx.store("Cat B");
        member = fx.member("catmember", storeA);
        nobody = fx.user("catnobody");
    }

    private String create(User who, Long storeId, String initialStock, String... authorities) throws Exception {
        Category category = categoryRepository.findAll().stream().findFirst().orElseGet(() -> {
            Category c = new Category();
            c.setNameEn("Cat");
            c.setNameKm("Cat");
            c.setActive(true);
            return categoryRepository.save(c);
        });
        Unit unit = unitRepository.findByCode("KG").orElseThrow();
        String sku = "CATIS-" + System.nanoTime();
        String body = """
                { "sku": "%s", "barcode": "%s", "nameEn": "Cat item", "nameKm": "Cat", "cost": 1, "price": 2,
                  "taxRate": 0, "active": true, "sellable": true, "purchasable": true, "trackInventory": true,
                  "productType": "SALE_ITEM", "lowStockThreshold": 1, "categoryId": %d, "saleUnitId": %d,
                  "purchaseUnitId": %d, "stockUnitId": %d, %s"initialStock": %s }
                """.formatted(sku, sku, category.getId(), unit.getId(), unit.getId(), unit.getId(),
                storeId == null ? "" : "\"storeId\": " + storeId + ", ", initialStock);
        MvcResult r = mockMvc.perform(post("/api/products").contentType(MediaType.APPLICATION_JSON).content(body)
                .with(Phase1Fixtures.as(who, authorities))).andReturn();
        lastStatus = r.getResponse().getStatus();
        lastBody = r.getResponse().getContentAsString();
        return sku;
    }

    private int lastStatus;
    private String lastBody;

    private int stockRows(String sku) {
        return fx.count("select count(*) from stock_items si join products p on p.id = si.product_id where p.sku = ?", sku);
    }

    private int openingMovements(String sku) {
        return fx.count("select count(*) from stock_movements m join products p on p.id = m.product_id where p.sku = ? and m.reason = 'Initial stock'", sku);
    }

    private int products(String sku) {
        return fx.count("select count(*) from products where sku = ?", sku);
    }

    @Test
    void withoutAStockPermissionTheOpeningStockIsIgnoredAndTheProductIsStillCreated() throws Exception {
        String sku = create(member, storeA.getId(), "7", "PERM_CATALOG_ITEMS_CREATE");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(1, products(sku));
        assertEquals(0, stockRows(sku), "no stock row");
        assertEquals(0, openingMovements(sku), "no opening movement");
    }

    @Test
    void theCreatePermissionAloneTakesNoOpeningStock() throws Exception {
        String sku = create(member, storeA.getId(), "7", "PERM_CATALOG_ITEMS_CREATE");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(1, products(sku));
        assertEquals(0, stockRows(sku));
    }

    @Test
    void theStoreIsDroppedWithTheStock_soNoStoreIsNeededAndNothingIsRefused() throws Exception {
        // a caller with no store at all, who names none: with a stock permission that is a 400 "choose a store" (see the multi-store
        // tests); without one the stock request is ignored, so there is nothing to place and the product is created
        String ignored = create(nobody, null, "5", "PERM_CATALOG_ITEMS_CREATE");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(1, products(ignored));
        assertEquals(0, stockRows(ignored));
        // ... and a store the caller is not a member of is not even looked at
        String other = create(member, storeB.getId(), "5", "PERM_CATALOG_ITEMS_CREATE");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(0, stockRows(other));
    }

    @Test
    void theStockInPermissionKeepsTheOpeningStock() throws Exception {
        String sku = create(member, storeA.getId(), "7", "PERM_CATALOG_ITEMS_CREATE", "PERM_INV_ADJUSTMENTS_STOCK_IN");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(1, stockRows(sku));
        assertEquals(1, openingMovements(sku));
    }

    /** V206 retired INVENTORY_ADJUST: the name alone places no opening stock (its former holders got INV_ADJUSTMENTS_STOCK_IN from V205). */
    @Test
    void theRetiredInventoryAdjustNameAlonePlacesNoStock() throws Exception {
        String sku = create(member, storeA.getId(), "7", "PERM_CATALOG_ITEMS_CREATE", "PERM_INVENTORY_ADJUST");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(1, products(sku), "the product is still created");
        assertEquals(0, stockRows(sku), "no stock row");
        assertEquals(0, openingMovements(sku), "no opening movement");
    }

    @Test
    void theLegacyInventoryManageKeepsItToo() throws Exception {
        String sku = create(member, storeA.getId(), "7", "PERM_CATALOG_ITEMS_CREATE", "PERM_INVENTORY_MANAGE");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(1, stockRows(sku));
        assertEquals(1, openingMovements(sku));
    }

    @Test
    void aStockPermissionAloneCannotCreateAProduct() throws Exception {
        String sku = create(member, storeA.getId(), "7", "PERM_INV_ADJUSTMENTS_STOCK_IN");
        assertEquals(403, lastStatus);
        assertEquals(0, products(sku));
    }

    @Test
    void aStockPermissionWithNoStoreStillAsksForOne() throws Exception {
        // unchanged behaviour for those who may write stock: an unresolvable store is a 400 and nothing is saved
        String sku = create(nobody, null, "5", "PERM_CATALOG_ITEMS_CREATE", "PERM_INV_ADJUSTMENTS_STOCK_IN");
        assertEquals(400, lastStatus, lastBody);
        assertEquals(0, products(sku));
    }

    @Test
    void aProductWithoutOpeningStockNeedsNoStockPermission() throws Exception {
        String sku = create(nobody, null, "0", "PERM_CATALOG_ITEMS_CREATE");
        assertEquals(200, lastStatus, lastBody);
        assertEquals(1, products(sku));
        assertEquals(0, stockRows(sku));
    }
}
