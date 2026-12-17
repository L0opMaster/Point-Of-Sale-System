package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;

/**
 * RBAC refactor, Items / Catalog: every endpoint accepts its new CATALOG_* permission NEXT TO the legacy one (so external clients keep
 * working), the shared reads serve the screens that need them, and the sample-data seeding is locked to its own permission. Reads the
 * {@code @PreAuthorize} expressions, so it needs no database.
 */
class CatalogPermissionGuardsTest {

    private static String guard(Class<?> controller, String method) {
        List<String> found = new ArrayList<>();
        for (Method m : controller.getDeclaredMethods()) {
            PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
            if (pa != null && m.getName().equals(method)) found.add(pa.value());
        }
        assertEquals(1, found.size(), controller.getSimpleName() + "#" + method + " must have exactly one @PreAuthorize");
        return found.get(0);
    }

    private static Set<String> perms(String expression) {
        Set<String> out = new TreeSet<>();
        Matcher m = Pattern.compile("'PERM_([A-Z_]+)'").matcher(expression);
        while (m.find()) out.add(m.group(1));
        return out;
    }

    private static void accepts(Class<?> c, String method, String... expected) {
        Set<String> actual = perms(guard(c, method));
        for (String e : expected) assertTrue(actual.contains(e), c.getSimpleName() + "#" + method + " should accept " + e + " but accepts " + actual);
    }

    private static final List<String> INVENTORY_VIEWS_THAT_PICK_PRODUCTS = List.of("INV_STOCK_LEVELS_VIEW", "INV_PURCHASES_VIEW",
            "INV_TRANSFERS_VIEW", "INV_ADJUSTMENTS_VIEW", "INV_COUNTS_VIEW", "INV_PRODUCTION_VIEW", "INV_HISTORY_VIEW");

    // ── products ────────────────────────────────────────────────────────

    @Test
    void productActionsAcceptTheirOwnPermission() {
        Class<?> c = ProductController.class;
        accepts(c, "create", "CATALOG_ITEMS_CREATE");
        accepts(c, "update", "CATALOG_ITEMS_EDIT");
        accepts(c, "adjustCost", "CATALOG_ITEMS_COST_ADJUST");
        accepts(c, "delete", "CATALOG_ITEMS_DELETE");
        accepts(c, "archive", "CATALOG_ITEMS_DELETE");
        accepts(c, "generateSku", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT");
        accepts(c, "generateBarcode", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT");
        // one action never opens another
        assertFalse(perms(guard(c, "adjustCost")).contains("CATALOG_ITEMS_EDIT"));
        assertFalse(perms(guard(c, "delete")).contains("CATALOG_ITEMS_EDIT"));
        assertFalse(perms(guard(c, "update")).contains("CATALOG_ITEMS_COST_ADJUST"));
    }

    @Test
    void sampleSeedingIsLockedToItsOwnPermissionWithNoLegacyFallback() {
        assertEquals(Set.of("CATALOG_ITEMS_SEED"), perms(guard(ProductController.class, "seedSamples")));
    }

    @Test
    void productReadsServeTheCatalogViewAndTheSevenInventoryScreensThatPickProducts() {
        for (String method : List.of("search", "posCatalog", "getById")) {
            accepts(ProductController.class, method, "CATALOG_ITEMS_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
            accepts(ProductController.class, method, INVENTORY_VIEWS_THAT_PICK_PRODUCTS.toArray(new String[0]));
            // the screens that never load products are not let in
            for (String no : List.of("INV_VALUATION_VIEW", "INV_SUPPLIERS_VIEW", "INV_DAILY_PURCHASE_VIEW", "INV_SUMMARY_VIEW")) {
                assertFalse(perms(guard(ProductController.class, method)).contains(no), method + " must not accept " + no);
            }
        }
        accepts(ProductController.class, "inventoryCatalog", "CATALOG_ITEMS_VIEW");
        accepts(ProductController.class, "purchasableCatalog", "CATALOG_ITEMS_VIEW");
        accepts(ProductController.class, "history", "CATALOG_ITEMS_VIEW");
    }

    // ── categories ──────────────────────────────────────────────────────

    @Test
    void categoriesSplitViewCreateEditAndFeedTheProductForm() {
        Class<?> c = CategoryController.class;
        accepts(c, "list", "CATALOG_CATEGORIES_VIEW", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
        accepts(c, "create", "CATALOG_CATEGORIES_CREATE");
        accepts(c, "update", "CATALOG_CATEGORIES_EDIT");
        assertFalse(perms(guard(c, "create")).contains("CATALOG_CATEGORIES_EDIT"));
        // the product form may READ the dropdown, never write categories
        assertFalse(perms(guard(c, "create")).contains("CATALOG_ITEMS_CREATE"));
        assertFalse(perms(guard(c, "update")).contains("CATALOG_ITEMS_EDIT"));
    }

    // ── modifiers ───────────────────────────────────────────────────────

    @Test
    void modifierAssignmentAcceptsAssignAndItemsEdit() {
        accepts(ModifierController.class, "updateGroupProducts", "CATALOG_MODIFIERS_ASSIGN", "CATALOG_ITEMS_EDIT");
        // the product form assigns groups right after it saves a NEW product too
        accepts(ModifierController.class, "updateGroupProducts", "CATALOG_ITEMS_CREATE");
        assertFalse(perms(guard(ModifierController.class, "updateGroupProducts")).contains("CATALOG_MODIFIERS_VIEW"));
    }

    @Test
    void modifiersSplitViewCreateEditDelete() {
        Class<?> c = ModifierController.class;
        accepts(c, "createGroup", "CATALOG_MODIFIERS_CREATE");
        accepts(c, "addOption", "CATALOG_MODIFIERS_CREATE", "CATALOG_MODIFIERS_EDIT");
        accepts(c, "updateGroup", "CATALOG_MODIFIERS_EDIT");
        accepts(c, "updateOption", "CATALOG_MODIFIERS_EDIT");
        accepts(c, "deleteGroup", "CATALOG_MODIFIERS_DELETE");
        accepts(c, "deleteOption", "CATALOG_MODIFIERS_DELETE");
        assertFalse(perms(guard(c, "deleteGroup")).contains("CATALOG_MODIFIERS_EDIT"));
        accepts(c, "listGroups", "CATALOG_MODIFIERS_VIEW", "CATALOG_MODIFIERS_ASSIGN", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT");
        accepts(c, "getGroupProducts", "CATALOG_MODIFIERS_VIEW", "CATALOG_MODIFIERS_ASSIGN", "CATALOG_ITEMS_EDIT");
        accepts(c, "getProductModifiers", "CATALOG_MODIFIERS_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER");
    }

    // ── units ───────────────────────────────────────────────────────────

    @Test
    void unitWritesFollowSETTINGS_MANAGEAsTheyAlwaysDidNotPRODUCT_MANAGE() {
        Class<?> c = UnitController.class;
        accepts(c, "create", "CATALOG_UNITS_CREATE");
        accepts(c, "update", "CATALOG_UNITS_EDIT");
        accepts(c, "updateStatus", "CATALOG_UNITS_EDIT");
        accepts(c, "get", "CATALOG_UNITS_VIEW");
        for (String w : List.of("create", "update", "updateStatus")) {
            assertFalse(perms(guard(c, w)).contains("PRODUCT_MANAGE"), w + " never took PRODUCT_MANAGE and still must not");
        }
    }

    @Test
    void unitListServesTheProductFormAndThePurchasesTransfersAndAdjustmentsScreens() {
        accepts(UnitController.class, "list", "CATALOG_UNITS_VIEW", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT",
                "INV_PURCHASES_VIEW", "INV_TRANSFERS_VIEW", "INV_ADJUSTMENTS_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER");
    }

    // ── discounts and price lists ───────────────────────────────────────

    @Test
    void discountsAndPriceListsSplitViewFromActions() {
        Class<?> d = DiscountController.class;
        accepts(d, "list", "CATALOG_DISCOUNTS_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
        accepts(d, "create", "CATALOG_DISCOUNTS_CREATE");
        accepts(d, "update", "CATALOG_DISCOUNTS_EDIT");
        accepts(d, "delete", "CATALOG_DISCOUNTS_DELETE");
        Class<?> p = PriceListController.class;
        accepts(p, "list", "CATALOG_PRICE_LISTS_VIEW");
        accepts(p, "create", "CATALOG_PRICE_LISTS_MANAGE");
        accepts(p, "update", "CATALOG_PRICE_LISTS_MANAGE");
    }

    // ── the store picker ────────────────────────────────────────────────

    @Test
    void theStoreListServesTheProductFormsStorePicker() {
        accepts(StoreController.class, "list", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT", "STORE_MANAGE", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER");
    }

    // ── cross-cutting ───────────────────────────────────────────────────

    @Test
    void noWriteAcceptsAViewPermissionOrARetiredLegacyName_andEveryWriteHasItsCatalogPermission() {
        // V205 / V206 retired PRODUCT_MANAGE, CATEGORY_MANAGE, MODIFIER_MANAGE and DISCOUNT_MANAGE: a write answers to its CATALOG_ permission alone
        Set<String> retired = Set.of("PRODUCT_MANAGE", "CATEGORY_MANAGE", "MODIFIER_MANAGE", "DISCOUNT_MANAGE");
        for (Class<?> c : List.of(ProductController.class, CategoryController.class, ModifierController.class, UnitController.class,
                DiscountController.class, PriceListController.class)) {
            int writes = 0;
            for (Method m : c.getDeclaredMethods()) {
                boolean write = m.isAnnotationPresent(PostMapping.class) || m.isAnnotationPresent(PutMapping.class)
                        || m.isAnnotationPresent(DeleteMapping.class) || m.isAnnotationPresent(PatchMapping.class);
                PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
                if (!write) continue;
                assertTrue(pa != null, c.getSimpleName() + "#" + m.getName() + " has no guard");
                writes++;
                Set<String> p = perms(pa.value());
                assertFalse(p.stream().anyMatch(x -> x.endsWith("_VIEW")), c.getSimpleName() + "#" + m.getName() + " is a write and accepts a view: " + p);
                assertFalse(p.stream().anyMatch(retired::contains), c.getSimpleName() + "#" + m.getName() + " still accepts a retired name: " + p);
                assertTrue(p.stream().anyMatch(x -> x.startsWith("CATALOG_")), c.getSimpleName() + "#" + m.getName() + " has no CATALOG_ permission: " + p);
            }
            assertTrue(writes > 0, c.getSimpleName());
        }
    }
}
