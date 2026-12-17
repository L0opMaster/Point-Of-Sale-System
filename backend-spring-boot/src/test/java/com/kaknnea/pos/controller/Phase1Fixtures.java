package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductUnitConversion;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.ProductionRecipeLine;
import com.kaknnea.pos.domain.Purchase;
import com.kaknnea.pos.domain.PurchaseLine;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.domain.UserStore;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ProductUnitConversionRepository;
import com.kaknnea.pos.repository.ProductionRecipeRepository;
import com.kaknnea.pos.repository.PurchaseRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.SupplierRepository;
import com.kaknnea.pos.repository.UnitRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import org.springframework.context.ApplicationContext;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.transaction.TestTransaction;
import org.springframework.test.web.servlet.request.RequestPostProcessor;

/**
 * Test support for the Phase 1 store-authorization tests (production, transfers, conversions, legacy purchases).
 *
 * <p>Everything it creates is uniquely named and its id is remembered, so a test that COMMITS its data (the
 * concurrency tests, which need real threads) can remove it again with {@link #cleanUp()}. Tests that run inside a
 * rolled-back transaction need no cleanup. It never touches the seeded users or any pre-existing store.
 */
final class Phase1Fixtures {

    private final StoreRepository stores;
    private final UserRepository users;
    private final UserStoreRepository memberships;
    private final CategoryRepository categories;
    private final ProductRepository products;
    private final StockItemRepository stockItems;
    private final ProductionRecipeRepository recipes;
    private final UnitRepository units;
    private final ProductUnitConversionRepository conversions;
    private final SupplierRepository suppliers;
    private final PurchaseRepository purchases;
    private final JdbcTemplate jdbc;
    private final EntityManager em;

    private final List<Long> storeIds = new ArrayList<>();
    private final List<Long> userIds = new ArrayList<>();
    private final List<Long> productIds = new ArrayList<>();
    private final List<Long> categoryIds = new ArrayList<>();
    private final List<Long> recipeIds = new ArrayList<>();
    private final List<Long> unitIds = new ArrayList<>();
    private final List<Long> supplierIds = new ArrayList<>();
    private final List<Long> purchaseIds = new ArrayList<>();
    private final List<Long> conversionIds = new ArrayList<>();
    private Category category;

    Phase1Fixtures(ApplicationContext ctx) {
        stores = ctx.getBean(StoreRepository.class);
        users = ctx.getBean(UserRepository.class);
        memberships = ctx.getBean(UserStoreRepository.class);
        categories = ctx.getBean(CategoryRepository.class);
        products = ctx.getBean(ProductRepository.class);
        stockItems = ctx.getBean(StockItemRepository.class);
        recipes = ctx.getBean(ProductionRecipeRepository.class);
        units = ctx.getBean(UnitRepository.class);
        conversions = ctx.getBean(ProductUnitConversionRepository.class);
        suppliers = ctx.getBean(SupplierRepository.class);
        purchases = ctx.getBean(PurchaseRepository.class);
        jdbc = ctx.getBean(JdbcTemplate.class);
        em = ctx.getBean(EntityManager.class);
    }

    private static String sfx() {
        return UUID.randomUUID().toString().substring(0, 8);
    }

    // ── creation ────────────────────────────────────────────────────────

    Store store(String name) {
        Store s = new Store();
        s.setName(name + " " + sfx());
        s = stores.saveAndFlush(s);
        storeIds.add(s.getId());
        return s;
    }

    /** An active user with NO membership. */
    User user(String prefix) {
        User u = new User();
        u.setEmail(prefix + "-" + sfx() + "@phase1.test");
        u.setPasswordHash("x");
        u.setFullName(prefix);
        u.setActive(true);
        u = users.saveAndFlush(u);
        userIds.add(u.getId());
        return u;
    }

    void grant(User u, Store s) {
        UserStore us = new UserStore();
        us.setUser(u);
        us.setStore(s);
        us.setActive(true);
        memberships.saveAndFlush(us);
    }

    /** An active user who is a member of exactly the given stores. */
    User member(String prefix, Store... of) {
        User u = user(prefix);
        for (Store s : of) {
            grant(u, s);
        }
        return u;
    }

    Product product(String name, String cost) {
        if (category == null) {
            Category c = new Category();
            c.setNameEn("Phase1");
            c.setNameKm("Phase1");
            c.setActive(true);
            category = categories.saveAndFlush(c);
            categoryIds.add(category.getId());
        }
        String s = sfx();
        Product p = new Product();
        p.setSku("P1-" + s);
        p.setBarcode("P1BC-" + s);
        p.setNameEn(name + " " + s);
        p.setNameKm(name);
        p.setPrice(new BigDecimal("50"));
        p.setCost(new BigDecimal(cost));
        p.setTaxEnabled(false);
        p.setTaxRate(0);
        p.setActive(true);
        p.setSellable(true);
        p.setTrackInventory(true);
        p.setPurchasable(true);
        p.setCategory(category);
        p = products.saveAndFlush(p);
        productIds.add(p.getId());
        return p;
    }

    void stock(Product p, Store s, String qty) {
        StockItem item = new StockItem();
        item.setProduct(p);
        item.setStore(s);
        item.setQuantity(new BigDecimal(qty));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItems.saveAndFlush(item);
    }

    /** output <- component: {@code compQty} of the component makes {@code outQty} of the output. */
    ProductionRecipe recipe(Product output, String outQty, Product component, String compQty) {
        ProductionRecipe r = new ProductionRecipe();
        r.setName("Recipe " + sfx());
        r.setOutputProduct(output);
        r.setOutputQuantity(new BigDecimal(outQty));
        r.setActive(true);
        ProductionRecipeLine line = new ProductionRecipeLine();
        line.setRecipe(r);
        line.setComponentProduct(component);
        line.setComponentQuantity(new BigDecimal(compQty));
        r.getLines().add(line);
        r = recipes.saveAndFlush(r);
        recipeIds.add(r.getId());
        return r;
    }

    ProductUnitConversion conversion(Product source, Product target, String ratio) {
        Unit unit = new Unit();
        unit.setCode("U" + sfx());
        unit.setName("unit " + sfx());
        unit.setNameEn("unit");
        unit.setNameKm("unit");
        unit.setBaseUnitGroup("COUNT");
        unit.setSymbol("u");
        unit = units.saveAndFlush(unit);
        unitIds.add(unit.getId());
        ProductUnitConversion c = new ProductUnitConversion();
        c.setSourceProduct(source);
        c.setTargetProduct(target);
        c.setSourceUnit(unit);
        c.setTargetUnit(unit);
        c.setRatio(new BigDecimal(ratio));
        c.setConversionType("PACK");
        c.setActive(true);
        c = conversions.saveAndFlush(c);
        conversionIds.add(c.getId());
        return c;
    }

    Supplier supplier() {
        Supplier supplier = new Supplier();
        supplier.setName("Supplier " + sfx());
        supplier = suppliers.saveAndFlush(supplier);
        supplierIds.add(supplier.getId());
        return supplier;
    }

    /** A legacy purchase for {@code product}; {@code store} may be null (a legacy row with no destination). */
    Purchase purchase(Store store, Product product, String qty, String unitCost) {
        Supplier supplier = supplier();
        BigDecimal total = new BigDecimal(qty).multiply(new BigDecimal(unitCost));
        Purchase p = new Purchase();
        p.setSupplier(supplier);
        p.setStore(store);
        p.setStatus("APPROVED");
        p.setSubtotal(total);
        p.setTaxAmount(BigDecimal.ZERO);
        p.setTotalAmount(total);
        p.setPaidAmount(BigDecimal.ZERO);
        PurchaseLine line = new PurchaseLine();
        line.setPurchase(p);
        line.setProduct(product);
        line.setQuantity(new BigDecimal(qty));
        line.setUnitCost(new BigDecimal(unitCost));
        line.setLineTotal(total);
        p.getLines().add(line);
        p = purchases.saveAndFlush(p);
        purchaseIds.add(p.getId());
        return p;
    }

    // ── observation (always a fresh read of what is really in the database) ─

    private void flush() {
        if (TestTransaction.isActive()) {
            em.flush();
        }
    }

    /** The stock row's quantity, or null when the product has no row in that store. */
    BigDecimal qty(Product p, Store s) {
        flush();
        List<BigDecimal> rows = jdbc.query("select quantity from stock_items where product_id = ? and store_id = ?",
                (rs, i) -> rs.getBigDecimal(1), p.getId(), s.getId());
        return rows.isEmpty() ? null : rows.get(0);
    }

    int movements(Store s) {
        flush();
        return jdbc.queryForObject("select count(*) from stock_movements where store_id = ?", Integer.class, s.getId());
    }

    int movements(Store s, String type) {
        flush();
        return jdbc.queryForObject("select count(*) from stock_movements where store_id = ? and movement_type = ?",
                Integer.class, s.getId(), type);
    }

    int count(String sql, Object... args) {
        flush();
        return jdbc.queryForObject(sql, Integer.class, args);
    }

    String purchaseStatus(long id) {
        flush();
        return jdbc.queryForObject("select status from purchases where id = ?", String.class, id);
    }

    String productionStatus(long orderId) {
        flush();
        List<String> rows = jdbc.query("select status from production_orders where id = ?", (rs, i) -> rs.getString(1), orderId);
        return rows.isEmpty() ? null : rows.get(0);
    }

    String productCost(Product p) {
        flush();
        return jdbc.queryForObject("select cost from products where id = ?", BigDecimal.class, p.getId()).toPlainString();
    }

    // ── identity ────────────────────────────────────────────────────────

    static RequestPostProcessor as(User u, String... authorities) {
        return org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user(u.getEmail())
                .authorities(Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList());
    }

    /** For direct service calls from test threads: the verified identity the services read. */
    static void signInAs(User u, String... authorities) {
        List<SimpleGrantedAuthority> auths = Arrays.stream(com.kaknnea.pos.testsupport.TestAuthorities.expand(authorities)).map(SimpleGrantedAuthority::new).toList();
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(u.getEmail(), "x", auths));
    }

    // ── cleanup for tests that commit ───────────────────────────────────

    private static String in(List<Long> ids) {
        return ids.isEmpty() ? "(-1)" : "(" + ids.toString().replaceAll("[\\[\\]]", "") + ")";
    }

    private void quietly(String sql) {
        try {
            jdbc.update(sql);
        } catch (Exception ignored) {
            // a row already gone, or a table this build does not have
        }
    }

    /** Removes everything this fixture created, children before parents. Safe to call twice. */
    void cleanUp() {
        String st = in(storeIds);
        String pr = in(productIds);
        quietly("delete from audit_logs where entity in ('Product','StockItem','StockTransfer','ProductionOrder')"
                + " and entity_id in (select cast(id as char) from products where id in " + pr + ")");
        quietly("delete from stock_movements where store_id in " + st + " or product_id in " + pr);
        quietly("delete from production_order_lines where production_order_id in (select id from production_orders where store_id in " + st + ")");
        quietly("delete from production_orders where store_id in " + st);
        quietly("delete from production_recipe_lines where recipe_id in " + in(recipeIds));
        quietly("delete from production_recipes where id in " + in(recipeIds));
        quietly("delete from stock_transfer_lines where transfer_id in (select id from stock_transfers where from_store_id in " + st + " or to_store_id in " + st + ")");
        quietly("delete from stock_transfers where from_store_id in " + st + " or to_store_id in " + st);
        quietly("delete from purchase_lines where purchase_id in " + in(purchaseIds));
        quietly("delete from purchases where id in " + in(purchaseIds));
        quietly("delete from suppliers where id in " + in(supplierIds));
        quietly("delete from product_unit_conversions where id in " + in(conversionIds));
        quietly("delete from units where id in " + in(unitIds));
        quietly("delete from stock_items where store_id in " + st + " or product_id in " + pr);
        quietly("delete from products where id in " + pr);
        quietly("delete from categories where id in " + in(categoryIds));
        quietly("delete from user_stores where user_id in " + in(userIds) + " or store_id in " + st);
        quietly("delete from users where id in " + in(userIds));
        quietly("delete from stores where id in " + st);
        storeIds.clear();
        userIds.clear();
        productIds.clear();
        categoryIds.clear();
        recipeIds.clear();
        unitIds.clear();
        supplierIds.clear();
        purchaseIds.clear();
        conversionIds.clear();
        category = null;
    }
}
