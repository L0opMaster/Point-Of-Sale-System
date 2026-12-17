package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;

/** V164-V170: the roles-and-permissions release's schema and seed, on the fully migrated test schema. */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class RolesPermissionsMigrationsIntegrationTest {

    static final List<String> NEW_PERMISSIONS = List.of("DISCOUNT_APPLY", "DISCOUNT_OVER_LIMIT", "PRICE_OVERRIDE", "COST_VIEW",
            "SHIFT_OPEN", "SHIFT_CLOSE", "CASH_EVENT", "ORDER_AUDIT_VIEW", "KITCHEN_OPERATE", "ROLE_MANAGE", "TABLE_MANAGE",
            "CUSTOMER_CREDIT_MANAGE", "OWNER_REPORT_VIEW", "EXPENSE_VIEW", "EXPENSE_APPROVE");

    @Autowired private JdbcTemplate jdbc;
    @Autowired private org.springframework.context.ApplicationContext context;

    private Set<String> permissionsOf(String role) {
        return new TreeSet<>(jdbc.queryForList("select p.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where r.name = ?", String.class, role));
    }

    @Test
    void allNewPermissionsExistExactlyOnce() {
        for (String p : NEW_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
    }

    @Test
    void cashierGetsTillPermissionsButNeverPriceCostOrApprovalRights() {
        Set<String> cashier = permissionsOf("CASHIER");
        for (String p : List.of("POS_SALE", "PAYMENT_PROCESS", "DISCOUNT_APPLY", "SHIFT_OPEN", "SHIFT_CLOSE", "CASH_EVENT",
                "KITCHEN_OPERATE", "CUSTOMER_VIEW")) {
            assertTrue(cashier.contains(p), "cashier should hold " + p);
        }
        for (String p : List.of("VOID_SALE", "POS_REFUND", "DISCOUNT_OVER_LIMIT", "PRICE_OVERRIDE", "COST_VIEW", "ROLE_MANAGE",
                "USERS_MANAGE", "STORE_MANAGE", "SETTINGS_MANAGE", "REPORTS_VIEW")) {
            assertFalse(cashier.contains(p), "cashier must not hold " + p);
        }
    }

    @Test
    void managerKeepsEverythingItHadAndGainsTheApprovalRights() {
        Set<String> manager = permissionsOf("MANAGER");
        for (String p : List.of("POS_SALE", "POS_REFUND", "REPORTS_VIEW", "VOID_SALE", "DISCOUNT_OVER_LIMIT", "PRICE_OVERRIDE",
                "COST_VIEW", "SHIFT_MANAGE", "CASH_EVENT", "ORDER_AUDIT_VIEW", "TABLE_MANAGE", "EXPENSE_VIEW",
                "USERS_MANAGE", "SETTINGS_MANAGE")) { // V186: a branch manager manages their store's staff and settings
            assertTrue(manager.contains(p), "manager should hold " + p);
        }
        for (String p : List.of("ROLE_MANAGE", "STORE_MANAGE", "OWNER_REPORT_VIEW", "PAYROLL_MANAGE")) {
            assertFalse(manager.contains(p), "manager must not hold " + p);
        }
    }

    @Test
    void accountantSeesCostAndExpensesButCannotSell() {
        Set<String> accountant = permissionsOf("ACCOUNTANT");
        for (String p : List.of("REPORTS_VIEW", "COST_VIEW", "EXPENSE_VIEW", "EXPENSE_MANAGE", "EXPENSE_APPROVE", "CUSTOMER_VIEW")) {
            assertTrue(accountant.contains(p), "accountant should hold " + p);
        }
        assertFalse(accountant.contains("POS_SALE"));
        assertFalse(accountant.contains("PRICE_OVERRIDE"));
    }

    @Test
    void deviceTerminatePermissionsExistOnceAndAreGrantedAsDesigned() {
        for (String p : List.of("DEVICE_TERMINATE", "DEVICE_TERMINATE_ALL")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        // V208: stopping a device of one's own store is an emergency, so OWNER and MANAGER hold that; any store and reinstating stay the administrator's
        assertTrue(permissionsOf("SYSTEM_ADMIN").containsAll(Set.of("DEVICE_TERMINATE", "DEVICE_TERMINATE_ALL")));
        for (String role : List.of("OWNER", "MANAGER")) {
            assertTrue(permissionsOf(role).contains("DEVICE_TERMINATE"), role);
            assertFalse(permissionsOf(role).contains("DEVICE_TERMINATE_ALL"), role);
        }
        for (String role : List.of("CASHIER", "ACCOUNTANT")) {
            assertFalse(permissionsOf(role).contains("DEVICE_TERMINATE"), role);
            assertFalse(permissionsOf(role).contains("DEVICE_TERMINATE_ALL"), role);
        }
    }

    static final List<String> INVENTORY_SCREEN_PERMISSIONS = List.of("INV_STOCK_LEVELS", "INV_PURCHASES", "INV_TRANSFERS",
            "INV_ADJUSTMENTS", "INV_COUNTS", "INV_PRODUCTION", "INV_SUPPLIERS", "INV_HISTORY", "INV_VALUATION", "INV_DAILY_PURCHASE",
            "INV_SUMMARY");

    @Test
    void inventoryScreenPermissionsExistOnceAndGoToOwnerAndManagerOnly() {
        for (String p : INVENTORY_SCREEN_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        for (String role : List.of("OWNER", "MANAGER")) {
            assertTrue(permissionsOf(role).containsAll(INVENTORY_SCREEN_PERMISSIONS), role);
        }
        for (String role : List.of("CASHIER", "ACCOUNTANT", "SYSTEM_ADMIN")) {
            for (String p : INVENTORY_SCREEN_PERMISSIONS) assertFalse(permissionsOf(role).contains(p), role + " should not hold " + p);
        }
    }

    @Test
    void theOldInventoryPermissionsAreStillThere_exceptThoseV206Retired() {
        for (String p : List.of("INVENTORY_MANAGE", "PURCHASE_MANAGE")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        for (String p : List.of("INVENTORY_ADJUST", "TRANSFER_MANAGE", "SUPPLIER_MANAGE")) {
            assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p + " was retired by V206");
        }
        assertTrue(permissionsOf("MANAGER").containsAll(List.of("INVENTORY_MANAGE", "PURCHASE_MANAGE")));
    }

    static final List<String> INVENTORY_VIEWS = List.of("INV_STOCK_LEVELS_VIEW", "INV_PURCHASES_VIEW", "INV_TRANSFERS_VIEW", "INV_ADJUSTMENTS_VIEW", "INV_COUNTS_VIEW", "INV_PRODUCTION_VIEW", "INV_SUPPLIERS_VIEW", "INV_HISTORY_VIEW", "INV_VALUATION_VIEW", "INV_DAILY_PURCHASE_VIEW", "INV_SUMMARY_VIEW");
    static final List<String> INVENTORY_ACTIONS = List.of("INV_PURCHASES_CREATE", "INV_PURCHASES_APPROVE", "INV_PURCHASES_CANCEL", "INV_PURCHASES_RECEIVE", "INV_PURCHASES_RETURN", "INV_TRANSFERS_CREATE", "INV_TRANSFERS_COMPLETE", "INV_TRANSFERS_CANCEL", "INV_ADJUSTMENTS_CREATE", "INV_ADJUSTMENTS_STOCK_IN", "INV_ADJUSTMENTS_CONVERT", "INV_COUNTS_START", "INV_COUNTS_ENTER", "INV_COUNTS_POST", "INV_PRODUCTION_RECIPE_MANAGE", "INV_PRODUCTION_CREATE", "INV_PRODUCTION_START", "INV_PRODUCTION_COMPLETE", "INV_PRODUCTION_CANCEL", "INV_SUPPLIERS_MANAGE", "INV_SUPPLIERS_DELETE", "INV_DAILY_PURCHASE_MANAGE", "INV_DAILY_PURCHASE_DELETE");

    @Autowired private javax.sql.DataSource dataSource;

    @Test
    void v189ThreeLevelInventoryPermissionsExistOnceAndOwnerAndManagerHoldAll() {
        assertEquals(11, INVENTORY_VIEWS.size());
        assertEquals(23, INVENTORY_ACTIONS.size());
        for (String p : concat(INVENTORY_VIEWS, INVENTORY_ACTIONS)) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        for (String role : List.of("OWNER", "MANAGER")) {
            assertTrue(permissionsOf(role).containsAll(concat(INVENTORY_VIEWS, INVENTORY_ACTIONS)), role);
        }
        for (String role : List.of("CASHIER", "SYSTEM_ADMIN")) {
            for (String p : concat(INVENTORY_VIEWS, INVENTORY_ACTIONS)) assertFalse(permissionsOf(role).contains(p), role + " " + p);
        }
        // the accountant (COST_VIEW + REPORTS_VIEW) could open the valuation screen, so only that view is mapped to them; V207 adds reading purchases
        Set<String> accountant = new TreeSet<>(permissionsOf("ACCOUNTANT"));
        accountant.retainAll(concat(INVENTORY_VIEWS, INVENTORY_ACTIONS));
        assertEquals(Set.of("INV_VALUATION_VIEW", "INV_PURCHASES_VIEW"), accountant);
        // no stored parent-menu permission and no inventory permission for money (supplier payments / bills stay in Finance)
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('INV_MENU', 'INV_PURCHASES_PAY')", Integer.class));
    }

    private static List<String> concat(List<String> a, List<String> b) {
        List<String> out = new java.util.ArrayList<>(a);
        out.addAll(b);
        return out;
    }

    /** A custom role that only holds legacy permissions gets exactly the new ones the legacy permission opened, and a second run adds nothing. */
    @Test
    void v189GrantsTheNewPermissionsToAnyRoleHoldingTheLegacyEquivalent() throws Exception {
        jdbc.update("insert into roles (name, description, active) values ('TMP_LEGACY_INV', 'test', true), ('TMP_LEGACY_BUY', 'test', true), "
                + "('TMP_V188', 'test', true), ('TMP_NONE', 'test', true)");
        try {
            grant("TMP_LEGACY_INV", "INVENTORY_MANAGE");
            grant("TMP_LEGACY_BUY", "PURCHASE_MANAGE");
            grant("TMP_V188", "INV_COUNTS");
            grant("TMP_NONE", "POS_SALE");
            // a per-user delegation of a V188 name follows to the new permission; one of a legacy permission is left alone (guards accept it)
            Long userId = jdbc.queryForObject("select id from users where email = 'cashier@kaknnea.local'", Long.class);
            jdbc.update("insert into user_permissions (user_id, permission_id) select ?, id from permissions where name in ('INV_HISTORY', 'INVENTORY_MANAGE')", userId);
            runV189();
            Set<String> userPerms = new TreeSet<>(jdbc.queryForList("select p.name from user_permissions up join permissions p on p.id = up.permission_id where up.user_id = ?", String.class, userId));
            assertTrue(userPerms.contains("INV_HISTORY_VIEW"), userPerms.toString());
            assertFalse(userPerms.contains("INV_COUNTS_POST"), "a legacy per-user grant is not copied");
            Set<String> inv = permissionsOf("TMP_LEGACY_INV");
            assertTrue(inv.containsAll(Set.of("INV_STOCK_LEVELS_VIEW", "INV_HISTORY_VIEW", "INV_SUMMARY_VIEW", "INV_ADJUSTMENTS_VIEW",
                    "INV_ADJUSTMENTS_CREATE", "INV_ADJUSTMENTS_STOCK_IN", "INV_ADJUSTMENTS_CONVERT", "INV_COUNTS_VIEW", "INV_COUNTS_START",
                    "INV_COUNTS_ENTER", "INV_COUNTS_POST", "INV_PRODUCTION_VIEW", "INV_PRODUCTION_RECIPE_MANAGE", "INV_PRODUCTION_COMPLETE")), inv.toString());
            assertFalse(inv.contains("INV_PURCHASES_VIEW"), "INVENTORY_MANAGE never opened the purchase orders screen");
            assertFalse(inv.contains("INV_TRANSFERS_VIEW"));
            Set<String> buy = permissionsOf("TMP_LEGACY_BUY");
            assertTrue(buy.containsAll(Set.of("INV_PURCHASES_VIEW", "INV_PURCHASES_CREATE", "INV_PURCHASES_APPROVE", "INV_PURCHASES_CANCEL",
                    "INV_PURCHASES_RECEIVE", "INV_PURCHASES_RETURN", "INV_DAILY_PURCHASE_VIEW", "INV_DAILY_PURCHASE_MANAGE", "INV_DAILY_PURCHASE_DELETE")), buy.toString());
            assertFalse(buy.contains("INV_STOCK_LEVELS_VIEW"));
            assertFalse(buy.contains("INV_SUPPLIERS_VIEW"), "PURCHASE_MANAGE never opened the suppliers screen");
            Set<String> v188 = permissionsOf("TMP_V188");
            assertTrue(v188.containsAll(Set.of("INV_COUNTS_VIEW", "INV_COUNTS_START", "INV_COUNTS_ENTER", "INV_COUNTS_POST")));
            assertFalse(v188.contains("INV_STOCK_LEVELS_VIEW"));
            assertEquals(Set.of("POS_SALE"), permissionsOf("TMP_NONE"));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV189();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete up from user_permissions up join users u on u.id = up.user_id join permissions p on p.id = up.permission_id "
                    + "where u.email = 'cashier@kaknnea.local' and (p.name like 'INV\\_%' or p.name = 'INVENTORY_MANAGE')");
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_%'");
        }
    }

    /**
     * The legacy names V206 deleted ("PERM_CATEGORY_MANAGE" is the malformed row an early seed stored). The replays below of the migrations that
     * mapped them need the rows back: {@link #grant} recreates one on demand, marked, and {@link #dropRestoredRows} removes them again (their test
     * grants go with them, ON DELETE CASCADE).
     */
    static final Set<String> RETIRED = Set.of("PRODUCT_MANAGE", "SUPPLIER_MANAGE", "MODIFIER_MANAGE", "TRANSFER_MANAGE", "DISCOUNT_MANAGE",
            "CATEGORY_MANAGE", "PERM_CATEGORY_MANAGE", "INVENTORY_ADJUST");
    private static final String RESTORED = "restored by a migration replay test";

    private void grant(String role, String permission) {
        if (RETIRED.contains(permission)) {
            jdbc.update("insert ignore into permissions (name, description) values (?, ?)", permission, RESTORED);
        }
        jdbc.update("insert into role_permissions (role_id, permission_id) select r.id, p.id from roles r, permissions p where r.name = ? and p.name = ?",
                role, permission);
    }

    @AfterEach
    void dropRestoredRows() {
        jdbc.update("delete from permissions where description = ?", RESTORED);
        // the replays commit, and an older migration puts back grants V207 took away: leave the roles as a migrated database has them
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V207__infrastructure_permissions_system_admin_only.sql"),
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V208__restore_device_terminate.sql"))
                .execute(dataSource);
    }

    private void runV189() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V189__granular_inventory_actions.sql"))
                .execute(dataSource);
    }

    static final List<String> CATALOG_PERMISSIONS = List.of("CATALOG_ITEMS_VIEW", "CATALOG_CATEGORIES_VIEW", "CATALOG_MODIFIERS_VIEW", "CATALOG_UNITS_VIEW", "CATALOG_DISCOUNTS_VIEW", "CATALOG_PRICE_LISTS_VIEW", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT", "CATALOG_ITEMS_COST_ADJUST", "CATALOG_ITEMS_DELETE", "CATALOG_ITEMS_SEED", "CATALOG_CATEGORIES_CREATE", "CATALOG_CATEGORIES_EDIT", "CATALOG_MODIFIERS_CREATE", "CATALOG_MODIFIERS_EDIT", "CATALOG_MODIFIERS_DELETE", "CATALOG_MODIFIERS_ASSIGN", "CATALOG_UNITS_CREATE", "CATALOG_UNITS_EDIT", "CATALOG_DISCOUNTS_CREATE", "CATALOG_DISCOUNTS_EDIT", "CATALOG_DISCOUNTS_DELETE", "CATALOG_PRICE_LISTS_MANAGE");

    private Set<String> catalogOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.removeIf(n -> !n.startsWith("CATALOG_"));
        return out;
    }

    @Test
    void v190CatalogPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(23, CATALOG_PERMISSIONS.size());
        for (String p : CATALOG_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertEquals(23, jdbc.queryForObject("select count(*) from permissions where name like 'CATALOG\\_%'", Integer.class), "no other CATALOG_ permission");
        // OWNER holds everything, including the sample-data one
        assertEquals(new TreeSet<>(CATALOG_PERMISSIONS), catalogOf("OWNER"));
        // MANAGER holds PRODUCT / CATEGORY / MODIFIER / DISCOUNT / SETTINGS_MANAGE, so everything except the sample-data permission
        Set<String> expectedManager = new TreeSet<>(CATALOG_PERMISSIONS);
        expectedManager.remove("CATALOG_ITEMS_SEED");
        assertEquals(expectedManager, catalogOf("MANAGER"));
        // SYSTEM_ADMIN holds SETTINGS_MANAGE: the units permissions follow it, nothing else
        assertEquals(Set.of("CATALOG_UNITS_CREATE", "CATALOG_UNITS_EDIT", "CATALOG_UNITS_VIEW"), catalogOf("SYSTEM_ADMIN"));
        assertEquals(Set.of(), catalogOf("CASHIER"));
        assertEquals(Set.of(), catalogOf("ACCOUNTANT"));
        // only OWNER holds the sample-data permission
        assertEquals(List.of("OWNER"), jdbc.queryForList("select r.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where p.name = 'CATALOG_ITEMS_SEED' order by r.name", String.class));
        // the parent menu is not a stored permission
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('CATALOG_MENU', 'CATALOG')", Integer.class));
    }

    @Test
    void v190LegacyPermissionsAreStillThere_exceptThoseV206Retired() {
        assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = 'SETTINGS_MANAGE'", Integer.class));
        for (String p : List.of("PRODUCT_MANAGE", "PERM_CATEGORY_MANAGE", "MODIFIER_MANAGE", "DISCOUNT_MANAGE")) {
            assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p + " was retired by V206");
        }
    }

    /** A custom role holding one legacy permission gets exactly the catalog permissions that go with it; a second run adds nothing. */
    @Test
    void v190GrantsTheNewPermissionsToAnyRoleHoldingTheLegacyEquivalent() throws Exception {
        jdbc.update("insert into roles (name, description, active) values ('TMP_CAT_PRODUCT', 't', true), ('TMP_CAT_CATEGORY', 't', true), "
                + "('TMP_CAT_MODIFIER', 't', true), ('TMP_CAT_DISCOUNT', 't', true), ('TMP_CAT_SETTINGS', 't', true), ('TMP_CAT_NONE', 't', true)");
        try {
            grant("TMP_CAT_PRODUCT", "PRODUCT_MANAGE");
            grant("TMP_CAT_CATEGORY", "PERM_CATEGORY_MANAGE");
            grant("TMP_CAT_MODIFIER", "MODIFIER_MANAGE");
            grant("TMP_CAT_DISCOUNT", "DISCOUNT_MANAGE");
            grant("TMP_CAT_SETTINGS", "SETTINGS_MANAGE");
            grant("TMP_CAT_NONE", "POS_SALE");
            runV190();
            assertEquals(Set.of("CATALOG_ITEMS_VIEW", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT", "CATALOG_ITEMS_COST_ADJUST", "CATALOG_ITEMS_DELETE",
                    "CATALOG_PRICE_LISTS_VIEW", "CATALOG_PRICE_LISTS_MANAGE", "CATALOG_UNITS_VIEW"), catalogOf("TMP_CAT_PRODUCT"));
            assertEquals(Set.of("CATALOG_CATEGORIES_VIEW", "CATALOG_CATEGORIES_CREATE", "CATALOG_CATEGORIES_EDIT"), catalogOf("TMP_CAT_CATEGORY"));
            assertEquals(Set.of("CATALOG_MODIFIERS_VIEW", "CATALOG_MODIFIERS_CREATE", "CATALOG_MODIFIERS_EDIT", "CATALOG_MODIFIERS_DELETE",
                    "CATALOG_MODIFIERS_ASSIGN"), catalogOf("TMP_CAT_MODIFIER"));
            assertEquals(Set.of("CATALOG_DISCOUNTS_VIEW", "CATALOG_DISCOUNTS_CREATE", "CATALOG_DISCOUNTS_EDIT", "CATALOG_DISCOUNTS_DELETE"),
                    catalogOf("TMP_CAT_DISCOUNT"));
            assertEquals(Set.of("CATALOG_UNITS_VIEW", "CATALOG_UNITS_CREATE", "CATALOG_UNITS_EDIT"), catalogOf("TMP_CAT_SETTINGS"));
            assertEquals(Set.of(), catalogOf("TMP_CAT_NONE"), "a till-only role gets nothing");
            // PRODUCT_MANAGE never opened the unit WRITES, and never the sample-data permission
            assertFalse(catalogOf("TMP_CAT_PRODUCT").contains("CATALOG_UNITS_EDIT"));
            assertFalse(catalogOf("TMP_CAT_PRODUCT").contains("CATALOG_ITEMS_SEED"));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV190();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_CAT\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_CAT\\_%'");
        }
    }

    private void runV190() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V190__granular_catalog_actions.sql"))
                .execute(dataSource);
    }

    static final List<String> POS_PERMISSIONS = List.of("POS_REGISTER_VIEW", "POS_RECEIPTS_VIEW", "POS_ORDER_AUDIT_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "POS_REGISTER_DISCOUNT", "POS_REGISTER_DISCOUNT_OVER_LIMIT", "POS_REGISTER_PRICE_OVERRIDE", "POS_RECEIPTS_VIEW_ALL", "POS_RECEIPTS_REPRINT_ANY", "POS_RECEIPTS_REFUND", "POS_RECEIPTS_REFUND_APPROVE", "POS_RECEIPTS_VOID", "POS_RECEIPTS_RESTORE");

    private Set<String> posOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(POS_PERMISSIONS);
        return out;
    }

    @Test
    void v191PosPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(15, POS_PERMISSIONS.size());
        for (String p : POS_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertEquals(15, jdbc.queryForObject("select count(*) from permissions where name like 'POS\\_REGISTER\\_%' or name like 'POS\\_RECEIPTS\\_%' "
                + "or name = 'POS_ORDER_AUDIT_VIEW'", Integer.class), "no other POS_REGISTER_ / POS_RECEIPTS_ permission");
        assertEquals(new TreeSet<>(POS_PERMISSIONS), posOf("OWNER"));
        // MANAGER holds all eight legacy permissions that V191 maps from, so all fifteen
        assertEquals(new TreeSet<>(POS_PERMISSIONS), posOf("MANAGER"));
        // CASHIER: POS_SALE + DISCOUNT_APPLY. No void, refund, over-limit discount, price override, view-all or reprint-any.
        assertEquals(Set.of("POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "POS_RECEIPTS_VIEW",
                "POS_REGISTER_DISCOUNT"), posOf("CASHIER"));
        // ACCOUNTANT holds REPORTS_VIEW only (of the eight): it gets the two receipts widenings, no register, no receipts view
        assertEquals(Set.of("POS_RECEIPTS_VIEW_ALL", "POS_RECEIPTS_REPRINT_ANY"), posOf("ACCOUNTANT"));
        assertEquals(Set.of(), posOf("SYSTEM_ADMIN"));
        // the parent menus are not stored permissions
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('POS_REGISTER', 'POS_RECEIPTS', 'POS_MENU')", Integer.class));
    }

    @Test
    void v191LegacyPermissionsAreStillThere() {
        for (String p : List.of("POS_SALE", "VOID_SALE", "POS_REFUND", "DISCOUNT_APPLY", "DISCOUNT_OVER_LIMIT", "PRICE_OVERRIDE", "REPORTS_VIEW", "ORDER_AUDIT_VIEW")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
    }

    /** A custom role holding one legacy permission gets exactly the POS permissions that go with it; a second run adds nothing. */
    @Test
    void v191GrantsTheNewPermissionsToAnyRoleHoldingTheLegacyEquivalent() throws Exception {
        String[][] roles = {
            {"TMP_POS_SALE", "POS_SALE"}, {"TMP_POS_VOID", "VOID_SALE"}, {"TMP_POS_REFUND", "POS_REFUND"}, {"TMP_POS_DISC", "DISCOUNT_APPLY"},
            {"TMP_POS_OVER", "DISCOUNT_OVER_LIMIT"}, {"TMP_POS_PRICE", "PRICE_OVERRIDE"}, {"TMP_POS_REPORTS", "REPORTS_VIEW"},
            {"TMP_POS_AUDIT", "ORDER_AUDIT_VIEW"}, {"TMP_POS_NONE", "SHIFT_OPEN"}};
        for (String[] r : roles) {
            jdbc.update("insert into roles (name, description, active) values (?, 't', true)", r[0]);
        }
        try {
            for (String[] r : roles) grant(r[0], r[1]);
            runV191();
            assertEquals(Set.of("POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "POS_RECEIPTS_VIEW"), posOf("TMP_POS_SALE"));
            assertEquals(Set.of("POS_RECEIPTS_VOID", "POS_RECEIPTS_RESTORE"), posOf("TMP_POS_VOID"));
            assertEquals(Set.of("POS_RECEIPTS_REFUND", "POS_RECEIPTS_REFUND_APPROVE"), posOf("TMP_POS_REFUND"));
            assertEquals(Set.of("POS_REGISTER_DISCOUNT"), posOf("TMP_POS_DISC"));
            assertEquals(Set.of("POS_REGISTER_DISCOUNT_OVER_LIMIT"), posOf("TMP_POS_OVER"));
            assertEquals(Set.of("POS_REGISTER_PRICE_OVERRIDE"), posOf("TMP_POS_PRICE"));
            assertEquals(Set.of("POS_RECEIPTS_VIEW_ALL", "POS_RECEIPTS_REPRINT_ANY"), posOf("TMP_POS_REPORTS"));
            assertEquals(Set.of("POS_ORDER_AUDIT_VIEW"), posOf("TMP_POS_AUDIT"));
            assertEquals(Set.of(), posOf("TMP_POS_NONE"), "an unrelated permission maps to nothing");
            // the legacy permission itself is untouched
            assertTrue(permissionsOf("TMP_POS_SALE").contains("POS_SALE"));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV191();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_POS\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_POS\\_%'");
        }
    }

    private void runV191() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V191__granular_pos_sales_actions.sql"))
                .execute(dataSource);
    }

    static final List<String> DINING_PERMISSIONS = List.of(
            "DINING_TABLES_VIEW", "DINING_RESERVATIONS_VIEW", "DINING_TICKETS_VIEW", "DINING_KITCHEN_VIEW",
            "DINING_TABLES_EDIT", "DINING_TABLES_DELETE", "DINING_TABLES_QR", "DINING_TABLES_QR_REGENERATE", "DINING_TABLES_ASSIGN_STORE",
            "DINING_RESERVATIONS_CREATE", "DINING_RESERVATIONS_ARRIVE", "DINING_RESERVATIONS_CANCEL",
            "DINING_TICKETS_RELEASE", "DINING_TICKETS_VOID", "DINING_TICKETS_MOVE", "DINING_TICKETS_SPLIT_MERGE", "DINING_TICKETS_CLOSE_SESSION",
            "DINING_KITCHEN_SEND", "DINING_KITCHEN_OPERATE", "DINING_KITCHEN_CANCEL", "DINING_KITCHEN_DELIVER");

    private static final Set<String> TABLES_ALL = Set.of("DINING_TABLES_VIEW", "DINING_TABLES_EDIT", "DINING_TABLES_DELETE", "DINING_TABLES_QR",
            "DINING_TABLES_QR_REGENERATE", "DINING_TABLES_ASSIGN_STORE");

    private Set<String> diningOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(DINING_PERMISSIONS);
        return out;
    }

    @Test
    void v192DiningPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(21, DINING_PERMISSIONS.size());
        assertEquals(21, new TreeSet<>(DINING_PERMISSIONS).size());
        for (String p : DINING_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertEquals(21, jdbc.queryForObject("select count(*) from permissions where name like 'DINING\\_TABLES\\_%' or name like 'DINING\\_RESERVATIONS\\_%' "
                + "or name like 'DINING\\_TICKETS\\_%' or name like 'DINING\\_KITCHEN\\_%'", Integer.class), "no other DINING_<SCREEN>_ permission");
        assertEquals(new TreeSet<>(DINING_PERMISSIONS), diningOf("OWNER"));
        // MANAGER holds every legacy permission V192 maps from (and PRODUCT_MANAGE / TABLE_MANAGE), plus split / merge by default: all 21
        assertEquals(new TreeSet<>(DINING_PERMISSIONS), diningOf("MANAGER"));
        // CASHIER: POS_SALE, KITCHEN_OPERATE, RESERVATION_*, DINING_SESSION_*. No tables, release, void or split / merge.
        assertEquals(Set.of("DINING_TICKETS_VIEW", "DINING_TICKETS_MOVE", "DINING_TICKETS_CLOSE_SESSION", "DINING_RESERVATIONS_VIEW",
                "DINING_RESERVATIONS_CREATE", "DINING_RESERVATIONS_ARRIVE", "DINING_RESERVATIONS_CANCEL", "DINING_KITCHEN_VIEW",
                "DINING_KITCHEN_SEND", "DINING_KITCHEN_OPERATE", "DINING_KITCHEN_CANCEL", "DINING_KITCHEN_DELIVER"), diningOf("CASHIER"));
        assertEquals(Set.of(), diningOf("ACCOUNTANT"));
        assertEquals(Set.of(), diningOf("SYSTEM_ADMIN"));
        // split / merge is held by exactly MANAGER and OWNER
        assertEquals(Set.of("MANAGER", "OWNER"), new TreeSet<>(jdbc.queryForList("select r.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where p.name = 'DINING_TICKETS_SPLIT_MERGE'", String.class)));
        // the parent menu is not a stored permission
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('DINING', 'DINING_MENU', 'DINING_TABLES', 'DINING_TICKETS')", Integer.class));
    }

    @Test
    void v192LegacyPermissionsAreStillThere() {
        // PRODUCT_MANAGE, which V192 also mapped from, was retired by V206
        for (String p : List.of("RESERVATION_VIEW", "RESERVATION_MANAGE", "TABLE_MANAGE", "DINING_SESSION_VIEW", "DINING_SESSION_MANAGE",
                "HELD_TICKET_RELEASE", "VOID_SALE", "KITCHEN_OPERATE", "POS_SALE")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
    }

    /** A custom role holding one legacy permission gets exactly the dining permissions that go with it; a second run adds nothing. */
    @Test
    void v192GrantsTheNewPermissionsToAnyRoleHoldingTheLegacyEquivalent() throws Exception {
        String[][] roles = {
            {"TMP_DIN_RES_VIEW", "RESERVATION_VIEW"}, {"TMP_DIN_RES_MANAGE", "RESERVATION_MANAGE"}, {"TMP_DIN_TABLE", "TABLE_MANAGE"},
            {"TMP_DIN_PRODUCT", "PRODUCT_MANAGE"}, {"TMP_DIN_SESS_VIEW", "DINING_SESSION_VIEW"}, {"TMP_DIN_SESS_MANAGE", "DINING_SESSION_MANAGE"},
            {"TMP_DIN_RELEASE", "HELD_TICKET_RELEASE"}, {"TMP_DIN_VOID", "VOID_SALE"}, {"TMP_DIN_KITCHEN", "KITCHEN_OPERATE"},
            {"TMP_DIN_SALE", "POS_SALE"}, {"TMP_DIN_NONE", "SHIFT_OPEN"}};
        for (String[] r : roles) {
            jdbc.update("insert into roles (name, description, active) values (?, 't', true)", r[0]);
        }
        try {
            for (String[] r : roles) grant(r[0], r[1]);
            runV192();
            assertEquals(Set.of("DINING_RESERVATIONS_VIEW"), diningOf("TMP_DIN_RES_VIEW"));
            assertEquals(Set.of("DINING_RESERVATIONS_CREATE", "DINING_RESERVATIONS_ARRIVE", "DINING_RESERVATIONS_CANCEL"), diningOf("TMP_DIN_RES_MANAGE"));
            assertEquals(TABLES_ALL, diningOf("TMP_DIN_TABLE"));
            assertEquals(TABLES_ALL, diningOf("TMP_DIN_PRODUCT"), "the table endpoints are guarded by PRODUCT_MANAGE today");
            assertEquals(Set.of("DINING_TICKETS_VIEW"), diningOf("TMP_DIN_SESS_VIEW"));
            assertEquals(Set.of("DINING_TICKETS_MOVE", "DINING_TICKETS_CLOSE_SESSION"), diningOf("TMP_DIN_SESS_MANAGE"));
            assertEquals(Set.of("DINING_TICKETS_RELEASE"), diningOf("TMP_DIN_RELEASE"));
            assertEquals(Set.of("DINING_TICKETS_VOID"), diningOf("TMP_DIN_VOID"));
            assertEquals(Set.of("DINING_KITCHEN_OPERATE", "DINING_KITCHEN_CANCEL", "DINING_KITCHEN_DELIVER"), diningOf("TMP_DIN_KITCHEN"));
            assertEquals(Set.of("DINING_TICKETS_VIEW", "DINING_KITCHEN_VIEW", "DINING_KITCHEN_SEND"), diningOf("TMP_DIN_SALE"));
            assertEquals(Set.of(), diningOf("TMP_DIN_NONE"), "an unrelated permission maps to nothing");
            for (String[] r : roles) {
                assertFalse(diningOf(r[0]).contains("DINING_TICKETS_SPLIT_MERGE"), r[0] + ": split / merge is never mapped from a legacy permission");
            }
            // the legacy permission itself is untouched
            assertTrue(permissionsOf("TMP_DIN_SALE").contains("POS_SALE"));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV192();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_DIN\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_DIN\\_%'");
        }
    }

    private void runV192() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V192__granular_dining_tickets_actions.sql"))
                .execute(dataSource);
    }

    static final List<String> SHIFTS_PERMISSIONS = List.of(
            "SHIFTS_CURRENT_VIEW", "SHIFTS_CASH_VIEW", "SHIFTS_HISTORY_VIEW", "SHIFTS_XREPORT_VIEW", "SHIFTS_ZREPORT_VIEW", "SHIFTS_REGISTERS_VIEW",
            "SHIFTS_CURRENT_OPEN", "SHIFTS_CURRENT_CLOSE", "SHIFTS_CURRENT_FORCE_CLOSE", "SHIFTS_VARIANCE_APPROVE",
            "SHIFTS_CASH_IN", "SHIFTS_CASH_OUT", "SHIFTS_CASH_OUT_OVER_LIMIT", "SHIFTS_CASH_OPEN_DRAWER",
            "SHIFTS_REPORTS_VIEW_ALL", "SHIFTS_ZREPORT_DAILY_CLOSE",
            "SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE");

    private Set<String> shiftsOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(SHIFTS_PERMISSIONS);
        return out;
    }

    @Test
    void v193ShiftsPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(18, SHIFTS_PERMISSIONS.size());
        assertEquals(18, new TreeSet<>(SHIFTS_PERMISSIONS).size());
        for (String p : SHIFTS_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertEquals(18, jdbc.queryForObject("select count(*) from permissions where name like 'SHIFTS\\_%'", Integer.class), "no other SHIFTS_ permission");
        // V207: the registers' administration is SYSTEM_ADMIN's, so OWNER and MANAGER (SHIFT_MANAGE) hold the other 16
        Set<String> withoutInfrastructure = new TreeSet<>(SHIFTS_PERMISSIONS);
        withoutInfrastructure.removeIf(com.kaknnea.pos.security.InfrastructurePermissions::contains);
        assertEquals(16, withoutInfrastructure.size());
        assertEquals(withoutInfrastructure, shiftsOf("OWNER"));
        assertEquals(withoutInfrastructure, shiftsOf("MANAGER"));
        // CASHIER: SHIFT_OPEN, SHIFT_CLOSE, CASH_EVENT, POS_SALE. No history, force close, variance approval, over-limit, view all, daily close, registers.
        assertEquals(Set.of("SHIFTS_CURRENT_VIEW", "SHIFTS_CURRENT_OPEN", "SHIFTS_CURRENT_CLOSE", "SHIFTS_CASH_VIEW", "SHIFTS_CASH_IN", "SHIFTS_CASH_OUT",
                "SHIFTS_CASH_OPEN_DRAWER", "SHIFTS_XREPORT_VIEW", "SHIFTS_ZREPORT_VIEW"), shiftsOf("CASHIER"));
        // ACCOUNTANT holds REPORTS_VIEW (of the seven): the Z report, the daily close and every shift's report
        assertEquals(Set.of("SHIFTS_ZREPORT_VIEW", "SHIFTS_ZREPORT_DAILY_CLOSE", "SHIFTS_REPORTS_VIEW_ALL"), shiftsOf("ACCOUNTANT"));
        // SYSTEM_ADMIN holds SETTINGS_MANAGE: the register / device administration it already had
        assertEquals(Set.of("SHIFTS_REGISTERS_VIEW", "SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE"), shiftsOf("SYSTEM_ADMIN"));
        // the over-limit cash-out exemption and variance approval are a manager's: no seeded till role holds them
        for (String role : List.of("CASHIER", "ACCOUNTANT", "SYSTEM_ADMIN")) {
            assertFalse(shiftsOf(role).contains("SHIFTS_CASH_OUT_OVER_LIMIT"), role);
            assertFalse(shiftsOf(role).contains("SHIFTS_VARIANCE_APPROVE"), role);
            assertFalse(shiftsOf(role).contains("SHIFTS_CURRENT_FORCE_CLOSE"), role);
        }
        // the parent menu is not a stored permission
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('SHIFTS', 'SHIFTS_MENU', 'SHIFTS_CURRENT', 'SHIFTS_CASH')", Integer.class));
    }

    @Test
    void v193LegacyPermissionsAreStillThere() {
        for (String p : List.of("SHIFT_OPEN", "SHIFT_CLOSE", "CASH_EVENT", "SHIFT_MANAGE", "SETTINGS_MANAGE", "POS_SALE", "REPORTS_VIEW")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
    }

    /** A custom role holding one legacy permission gets exactly the shift permissions that go with it; a second run adds nothing. */
    @Test
    void v193GrantsTheNewPermissionsToAnyRoleHoldingTheLegacyEquivalent() throws Exception {
        String[][] roles = {
            {"TMP_SH_OPEN", "SHIFT_OPEN"}, {"TMP_SH_CLOSE", "SHIFT_CLOSE"}, {"TMP_SH_CASH", "CASH_EVENT"}, {"TMP_SH_MANAGE", "SHIFT_MANAGE"},
            {"TMP_SH_SETTINGS", "SETTINGS_MANAGE"}, {"TMP_SH_SALE", "POS_SALE"}, {"TMP_SH_REPORTS", "REPORTS_VIEW"}, {"TMP_SH_NONE", "COST_VIEW"}};
        for (String[] r : roles) {
            jdbc.update("insert into roles (name, description, active) values (?, 't', true)", r[0]);
        }
        try {
            for (String[] r : roles) grant(r[0], r[1]);
            runV193();
            assertEquals(Set.of("SHIFTS_CURRENT_VIEW", "SHIFTS_CURRENT_OPEN"), shiftsOf("TMP_SH_OPEN"));
            assertEquals(Set.of("SHIFTS_CURRENT_VIEW", "SHIFTS_CURRENT_CLOSE"), shiftsOf("TMP_SH_CLOSE"));
            assertEquals(Set.of("SHIFTS_CASH_VIEW", "SHIFTS_CASH_IN", "SHIFTS_CASH_OUT", "SHIFTS_CASH_OPEN_DRAWER"), shiftsOf("TMP_SH_CASH"));
            assertEquals(new TreeSet<>(SHIFTS_PERMISSIONS), shiftsOf("TMP_SH_MANAGE"), "SHIFT_MANAGE opened all of it");
            assertEquals(Set.of("SHIFTS_REGISTERS_VIEW", "SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE"), shiftsOf("TMP_SH_SETTINGS"));
            assertEquals(Set.of("SHIFTS_XREPORT_VIEW", "SHIFTS_ZREPORT_VIEW"), shiftsOf("TMP_SH_SALE"));
            assertEquals(Set.of("SHIFTS_ZREPORT_VIEW", "SHIFTS_ZREPORT_DAILY_CLOSE", "SHIFTS_REPORTS_VIEW_ALL"), shiftsOf("TMP_SH_REPORTS"));
            assertEquals(Set.of(), shiftsOf("TMP_SH_NONE"), "an unrelated permission maps to nothing");
            // CASH_EVENT never gives the manager-only rights
            assertFalse(shiftsOf("TMP_SH_CASH").contains("SHIFTS_CASH_OUT_OVER_LIMIT"));
            // the legacy permission itself is untouched
            assertTrue(permissionsOf("TMP_SH_MANAGE").contains("SHIFT_MANAGE"));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV193();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_SH\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_SH\\_%'");
        }
    }

    private void runV193() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V193__granular_shifts_cash_actions.sql"))
                .execute(dataSource);
    }

    static final List<String> SETTINGS_PERMISSIONS = List.of(
            "SETTINGS_GENERAL_VIEW", "SETTINGS_COMPANY_VIEW", "SETTINGS_TAX_VIEW", "SETTINGS_PAYMENT_METHODS_VIEW", "SETTINGS_CURRENCIES_VIEW",
            "SETTINGS_PRINTERS_VIEW", "SETTINGS_POS_VIEW", "SETTINGS_STORE_VIEW",
            "SETTINGS_GENERAL_MANAGE", "SETTINGS_COMPANY_MANAGE", "SETTINGS_TAX_MANAGE", "SETTINGS_PAYMENT_METHODS_MANAGE", "SETTINGS_CURRENCIES_MANAGE",
            "SETTINGS_CURRENCIES_RATE_MANAGE", "SETTINGS_PRINTERS_MANAGE", "SETTINGS_POS_MANAGE", "SETTINGS_POS_SECURITY_MANAGE", "SETTINGS_STORE_MANAGE",
            "SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_LIMITS_MANAGE",
            "SETTINGS_MAINTENANCE_RUN");

    /** What SETTINGS_MANAGE maps to: all of them but the maintenance one. */
    private static Set<String> mappedFromSettingsManage() {
        Set<String> out = new TreeSet<>(SETTINGS_PERMISSIONS);
        out.remove("SETTINGS_MAINTENANCE_RUN");
        return out;
    }

    private Set<String> settingsOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(SETTINGS_PERMISSIONS);
        return out;
    }

    @Test
    void v194SettingsPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(21, SETTINGS_PERMISSIONS.size());
        assertEquals(21, new TreeSet<>(SETTINGS_PERMISSIONS).size());
        for (String p : SETTINGS_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        // the legacy SETTINGS_MANAGE is the only other SETTINGS_ permission
        assertEquals(22, jdbc.queryForObject("select count(*) from permissions where name like 'SETTINGS\\_%'", Integer.class), "21 new + SETTINGS_MANAGE");
        assertEquals(8, SETTINGS_PERMISSIONS.stream().filter(p -> p.endsWith("_VIEW")).count());
        // OWNER holds all 21, the maintenance one included
        assertEquals(new TreeSet<>(SETTINGS_PERMISSIONS), settingsOf("OWNER"));
        // the roles that hold SETTINGS_MANAGE get the 20 that go with it - never the maintenance one; V207 took the company-wide writes back from MANAGER
        Set<String> branchSettings = new TreeSet<>(mappedFromSettingsManage());
        branchSettings.removeAll(Set.of("SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_COMPANY_MANAGE", "SETTINGS_GENERAL_MANAGE", "SETTINGS_TAX_MANAGE",
                "SETTINGS_PRINTERS_MANAGE", "SETTINGS_PAYMENT_METHODS_MANAGE", "SETTINGS_CURRENCIES_MANAGE", "SETTINGS_CURRENCIES_RATE_MANAGE"));
        assertEquals(branchSettings, settingsOf("MANAGER"));
        assertEquals(mappedFromSettingsManage(), settingsOf("SYSTEM_ADMIN"));
        // the roles that do not hold it get nothing
        assertEquals(Set.of(), settingsOf("CASHIER"));
        assertEquals(Set.of(), settingsOf("ACCOUNTANT"));
        // SETTINGS_MAINTENANCE_RUN: exactly the OWNER
        assertEquals(Set.of("OWNER"), new TreeSet<>(jdbc.queryForList("select r.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where p.name = 'SETTINGS_MAINTENANCE_RUN'", String.class)));
        // the parent menu is not a stored permission
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('SETTINGS', 'SETTINGS_MENU', 'SETTINGS_GENERAL', 'SETTINGS_POS')", Integer.class));
    }

    @Test
    void v194LegacyPermissionIsStillThere() {
        assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = 'SETTINGS_MANAGE'", Integer.class));
        for (String role : List.of("MANAGER", "SYSTEM_ADMIN", "OWNER")) {
            assertTrue(permissionsOf(role).contains("SETTINGS_MANAGE"), role);
        }
    }

    /** A custom role holding SETTINGS_MANAGE gets the 20 (not the maintenance one); a role without it gets nothing; a second run adds nothing. */
    @Test
    void v194GrantsTheNewPermissionsToAnyRoleHoldingSettingsManage() throws Exception {
        jdbc.update("insert into roles (name, description, active) values ('TMP_SET_MANAGE', 't', true), ('TMP_SET_NONE', 't', true), ('TMP_SET_OTHER', 't', true)");
        try {
            grant("TMP_SET_MANAGE", "SETTINGS_MANAGE");
            grant("TMP_SET_NONE", "COST_VIEW");
            grant("TMP_SET_OTHER", "SHIFT_MANAGE"); // another legacy permission maps to nothing here
            runV194();
            assertEquals(mappedFromSettingsManage(), settingsOf("TMP_SET_MANAGE"));
            assertFalse(settingsOf("TMP_SET_MANAGE").contains("SETTINGS_MAINTENANCE_RUN"), "the maintenance permission is never mapped");
            assertEquals(Set.of(), settingsOf("TMP_SET_NONE"));
            assertEquals(Set.of(), settingsOf("TMP_SET_OTHER"));
            // the legacy permission itself is untouched
            assertTrue(permissionsOf("TMP_SET_MANAGE").contains("SETTINGS_MANAGE"));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV194();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_SET\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_SET\\_%'");
        }
    }

    private void runV194() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V194__granular_settings_actions.sql"))
                .execute(dataSource);
    }

    static final List<String> CUSTOMERS_PERMISSIONS = List.of(
            "CUSTOMERS_LIST_VIEW", "CUSTOMERS_CREDIT_VIEW", "CUSTOMERS_LOYALTY_VIEW", "CUSTOMERS_REWARDS_VIEW",
            "CUSTOMERS_LIST_CREATE", "CUSTOMERS_LIST_EDIT", "CUSTOMERS_LIST_DELETE", "CUSTOMERS_CREDIT_LIMIT_MANAGE", "CUSTOMERS_CREDIT_COLLECT",
            "CUSTOMERS_CREDIT_OPENING_BALANCE", "CUSTOMERS_CREDIT_ADJUST", "CUSTOMERS_CREDIT_HOLD_MANAGE",
            "CUSTOMERS_LOYALTY_ADJUST_POINTS", "CUSTOMERS_REWARDS_MANAGE");

    private Set<String> customersOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(CUSTOMERS_PERMISSIONS);
        return out;
    }

    private void runV195() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V195__granular_customers_loyalty_actions.sql"))
                .execute(dataSource);
    }

    @Test
    void v195CustomersPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(14, CUSTOMERS_PERMISSIONS.size());
        assertEquals(14, new TreeSet<>(CUSTOMERS_PERMISSIONS).size());
        assertEquals(4, CUSTOMERS_PERMISSIONS.stream().filter(p -> p.endsWith("_VIEW")).count());
        for (String p : CUSTOMERS_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        // the only CUSTOMERS_ permissions are these 14 (the legacy CUSTOMER_* names have no S)
        assertEquals(14, jdbc.queryForObject("select count(*) from permissions where name like 'CUSTOMERS\\_%'", Integer.class));
        // OWNER holds all 14, explicitly
        assertEquals(new TreeSet<>(CUSTOMERS_PERMISSIONS), customersOf("OWNER"));
        // MANAGER (CUSTOMER_VIEW, CUSTOMER_MANAGE, CUSTOMER_CREDIT_MANAGE, LOYALTY_MANAGE, POS_SALE): all 14, delete included
        assertEquals(new TreeSet<>(CUSTOMERS_PERMISSIONS), customersOf("MANAGER"));
        // CASHIER (CUSTOMER_VIEW, CUSTOMER_MANAGE, POS_SALE): views, add / edit, collect - never delete, credit limit, hold, notes, opening balance, points, rewards
        assertEquals(new TreeSet<>(Set.of("CUSTOMERS_LIST_VIEW", "CUSTOMERS_CREDIT_VIEW", "CUSTOMERS_LOYALTY_VIEW", "CUSTOMERS_REWARDS_VIEW",
                "CUSTOMERS_LIST_CREATE", "CUSTOMERS_LIST_EDIT", "CUSTOMERS_CREDIT_COLLECT")), customersOf("CASHIER"));
        // ACCOUNTANT (CUSTOMER_VIEW, CUSTOMER_CREDIT_MANAGE): the list and every credit right, no add / edit / delete; V207 took loyalty and rewards away
        assertEquals(new TreeSet<>(Set.of("CUSTOMERS_LIST_VIEW", "CUSTOMERS_CREDIT_VIEW",
                "CUSTOMERS_CREDIT_COLLECT", "CUSTOMERS_CREDIT_OPENING_BALANCE", "CUSTOMERS_CREDIT_ADJUST", "CUSTOMERS_CREDIT_LIMIT_MANAGE",
                "CUSTOMERS_CREDIT_HOLD_MANAGE")), customersOf("ACCOUNTANT"));
        // SYSTEM_ADMIN holds none of the legacy customer permissions, so none of the new ones
        assertEquals(Set.of(), customersOf("SYSTEM_ADMIN"));
        // delete is held by exactly MANAGER and OWNER
        assertEquals(Set.of("MANAGER", "OWNER"), new TreeSet<>(jdbc.queryForList("select r.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where p.name = 'CUSTOMERS_LIST_DELETE'", String.class)));
        // the parent menu is not a stored permission
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('CUSTOMERS', 'CUSTOMERS_MENU')", Integer.class));
    }

    @Test
    void v195LegacyPermissionsAreStillThere() {
        for (String p : List.of("CUSTOMER_VIEW", "CUSTOMER_MANAGE", "CUSTOMER_CREDIT_MANAGE", "LOYALTY_MANAGE", "POS_SALE")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertTrue(permissionsOf("CASHIER").containsAll(List.of("CUSTOMER_VIEW", "CUSTOMER_MANAGE", "POS_SALE")));
        assertTrue(permissionsOf("MANAGER").containsAll(List.of("CUSTOMER_CREDIT_MANAGE", "LOYALTY_MANAGE")));
    }

    /** Each legacy permission maps to exactly its set on a custom role; CUSTOMER_MANAGE never to delete; a second run adds nothing. */
    @Test
    void v195MapsEachLegacyPermissionOnACustomRole() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_CUS_VIEW', 't', true), ('TMP_CUS_MANAGE', 't', true), ('TMP_CUS_CREDIT', 't', true), "
                + "('TMP_CUS_LOYALTY', 't', true), ('TMP_CUS_POS', 't', true), ('TMP_CUS_NONE', 't', true), ('TMP_CUS_OTHER', 't', true)");
        try {
            grant("TMP_CUS_VIEW", "CUSTOMER_VIEW");
            grant("TMP_CUS_MANAGE", "CUSTOMER_MANAGE");
            grant("TMP_CUS_CREDIT", "CUSTOMER_CREDIT_MANAGE");
            grant("TMP_CUS_LOYALTY", "LOYALTY_MANAGE");
            grant("TMP_CUS_POS", "POS_SALE");
            grant("TMP_CUS_NONE", "COST_VIEW");
            grant("TMP_CUS_OTHER", "SETTINGS_MANAGE"); // another legacy permission maps to nothing here
            runV195();
            assertEquals(Set.of("CUSTOMERS_LIST_VIEW", "CUSTOMERS_CREDIT_VIEW", "CUSTOMERS_LOYALTY_VIEW", "CUSTOMERS_REWARDS_VIEW"), customersOf("TMP_CUS_VIEW"));
            assertEquals(Set.of("CUSTOMERS_LIST_VIEW", "CUSTOMERS_LIST_CREATE", "CUSTOMERS_LIST_EDIT"), customersOf("TMP_CUS_MANAGE"));
            assertFalse(customersOf("TMP_CUS_MANAGE").contains("CUSTOMERS_LIST_DELETE"), "CUSTOMER_MANAGE never maps to delete");
            assertEquals(Set.of("CUSTOMERS_CREDIT_VIEW", "CUSTOMERS_CREDIT_COLLECT", "CUSTOMERS_CREDIT_OPENING_BALANCE", "CUSTOMERS_CREDIT_ADJUST",
                    "CUSTOMERS_CREDIT_LIMIT_MANAGE", "CUSTOMERS_CREDIT_HOLD_MANAGE"), customersOf("TMP_CUS_CREDIT"));
            assertEquals(Set.of("CUSTOMERS_REWARDS_VIEW", "CUSTOMERS_REWARDS_MANAGE", "CUSTOMERS_LOYALTY_VIEW", "CUSTOMERS_LOYALTY_ADJUST_POINTS"), customersOf("TMP_CUS_LOYALTY"));
            assertEquals(Set.of("CUSTOMERS_CREDIT_COLLECT", "CUSTOMERS_CREDIT_VIEW"), customersOf("TMP_CUS_POS"));
            assertEquals(Set.of(), customersOf("TMP_CUS_NONE"));
            assertEquals(Set.of(), customersOf("TMP_CUS_OTHER"));
            // the legacy permission itself is untouched
            assertTrue(permissionsOf("TMP_CUS_MANAGE").contains("CUSTOMER_MANAGE"));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV195();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_CUS\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_CUS\\_%'");
        }
    }

    static final List<String> REPORTS_PERMISSIONS = List.of(
            "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW",
            "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW",
            "REPORTS_SALES_EXPORT", "REPORTS_DAILY_EXPORT", "REPORTS_INVENTORY_EXPORT", "REPORTS_PROFIT_EXPORT");

    /** What REPORTS_VIEW alone maps to: everything but the two profit permissions (those need COST_VIEW as well). */
    private static Set<String> mappedFromReportsView() {
        Set<String> out = new TreeSet<>(REPORTS_PERMISSIONS);
        out.remove("REPORTS_PROFIT_VIEW");
        out.remove("REPORTS_PROFIT_EXPORT");
        return out;
    }

    private Set<String> reportsOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(REPORTS_PERMISSIONS);
        return out;
    }

    private void runV196() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V196__granular_reports_actions.sql"))
                .execute(dataSource);
    }

    @Test
    void v196ReportsPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(12, REPORTS_PERMISSIONS.size());
        assertEquals(12, new TreeSet<>(REPORTS_PERMISSIONS).size());
        assertEquals(8, REPORTS_PERMISSIONS.stream().filter(p -> p.endsWith("_VIEW")).count());
        assertEquals(4, REPORTS_PERMISSIONS.stream().filter(p -> p.endsWith("_EXPORT")).count());
        for (String p : REPORTS_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        // the only REPORTS_ permissions are these 12 and the legacy REPORTS_VIEW
        assertEquals(13, jdbc.queryForObject("select count(*) from permissions where name like 'REPORTS\\_%'", Integer.class), "12 new + REPORTS_VIEW");
        // OWNER holds all 12, explicitly
        assertEquals(new TreeSet<>(REPORTS_PERMISSIONS), reportsOf("OWNER"));
        // MANAGER and ACCOUNTANT hold REPORTS_VIEW and COST_VIEW: all 12, profit included
        assertEquals(new TreeSet<>(REPORTS_PERMISSIONS), reportsOf("MANAGER"));
        assertEquals(new TreeSet<>(REPORTS_PERMISSIONS), reportsOf("ACCOUNTANT"));
        // nobody else holds a reports permission
        assertEquals(Set.of(), reportsOf("CASHIER"));
        assertEquals(Set.of(), reportsOf("SYSTEM_ADMIN"));
        // the parent menu is not a stored permission
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('REPORTS', 'REPORTS_MENU')", Integer.class));
    }

    @Test
    void v196LegacyPermissionsAreStillThere() {
        for (String p : List.of("REPORTS_VIEW", "COST_VIEW", "INV_SUMMARY_VIEW")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        for (String role : List.of("MANAGER", "ACCOUNTANT", "OWNER")) {
            assertTrue(permissionsOf(role).containsAll(List.of("REPORTS_VIEW", "COST_VIEW")), role);
        }
    }

    /** Each legacy permission maps to exactly its set on a custom role; the profit pair needs REPORTS_VIEW AND COST_VIEW; a second run adds nothing. */
    @Test
    void v196MapsEachLegacyPermissionOnACustomRole() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_RPT_VIEW', 't', true), ('TMP_RPT_BOTH', 't', true), ('TMP_RPT_COST', 't', true), "
                + "('TMP_RPT_SUMMARY', 't', true), ('TMP_RPT_ALL3', 't', true), ('TMP_RPT_NONE', 't', true)");
        try {
            grant("TMP_RPT_VIEW", "REPORTS_VIEW");
            grant("TMP_RPT_BOTH", "REPORTS_VIEW");
            grant("TMP_RPT_BOTH", "COST_VIEW");
            grant("TMP_RPT_COST", "COST_VIEW");
            grant("TMP_RPT_SUMMARY", "INV_SUMMARY_VIEW");
            grant("TMP_RPT_ALL3", "REPORTS_VIEW");
            grant("TMP_RPT_ALL3", "COST_VIEW");
            grant("TMP_RPT_ALL3", "INV_SUMMARY_VIEW");
            grant("TMP_RPT_NONE", "SETTINGS_MANAGE");
            runV196();
            assertEquals(mappedFromReportsView(), reportsOf("TMP_RPT_VIEW"));
            assertEquals(new TreeSet<>(REPORTS_PERMISSIONS), reportsOf("TMP_RPT_BOTH"));
            assertEquals(Set.of(), reportsOf("TMP_RPT_COST"), "COST_VIEW alone opened no report, so it maps to nothing");
            assertEquals(Set.of("REPORTS_INVENTORY_VIEW", "REPORTS_INVENTORY_EXPORT"), reportsOf("TMP_RPT_SUMMARY"));
            assertEquals(new TreeSet<>(REPORTS_PERMISSIONS), reportsOf("TMP_RPT_ALL3"));
            assertEquals(Set.of(), reportsOf("TMP_RPT_NONE"));
            // the legacy permissions themselves are untouched
            assertTrue(permissionsOf("TMP_RPT_BOTH").containsAll(List.of("REPORTS_VIEW", "COST_VIEW")));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV196();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_RPT\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_RPT\\_%'");
        }
    }

    static final List<String> FINANCE_PERMISSIONS = List.of(
            "FINANCE_EXPENSES_VIEW", "FINANCE_INCOME_VIEW",
            "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_EDIT", "FINANCE_EXPENSES_DELETE", "FINANCE_EXPENSES_APPROVE", "FINANCE_EXPENSES_CATEGORIES_MANAGE",
            "FINANCE_INCOME_CREATE", "FINANCE_INCOME_EDIT", "FINANCE_INCOME_DELETE", "FINANCE_INCOME_APPROVE", "FINANCE_INCOME_CATEGORIES_MANAGE");

    private Set<String> financeOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(FINANCE_PERMISSIONS);
        return out;
    }

    private void runV197() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V197__granular_finance_actions.sql"))
                .execute(dataSource);
    }

    @Test
    void v197FinancePermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(12, FINANCE_PERMISSIONS.size());
        assertEquals(12, new TreeSet<>(FINANCE_PERMISSIONS).size());
        for (String p : FINANCE_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertEquals(14, jdbc.queryForObject("select count(*) from permissions where name like 'FINANCE\\_%'", Integer.class), "the 12 of V197 and the 2 payables of V199");
        // OWNER holds all 12, explicitly
        assertEquals(new TreeSet<>(FINANCE_PERMISSIONS), financeOf("OWNER"));
        // ACCOUNTANT holds EXPENSE_VIEW, EXPENSE_MANAGE and EXPENSE_APPROVE: all 12
        assertEquals(new TreeSet<>(FINANCE_PERMISSIONS), financeOf("ACCOUNTANT"));
        // MANAGER holds EXPENSE_VIEW and EXPENSE_MANAGE but not EXPENSE_APPROVE: everything but the two approvals
        Set<String> noApprove = new TreeSet<>(FINANCE_PERMISSIONS);
        noApprove.remove("FINANCE_EXPENSES_APPROVE");
        noApprove.remove("FINANCE_INCOME_APPROVE");
        assertEquals(noApprove, financeOf("MANAGER"));
        assertEquals(Set.of(), financeOf("CASHIER"));
        assertEquals(Set.of(), financeOf("SYSTEM_ADMIN"));
        // the parent menu is not a stored permission
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('FINANCE', 'FINANCE_MENU')", Integer.class));
    }

    @Test
    void v197LegacyPermissionsAreStillThere() {
        for (String p : List.of("EXPENSE_VIEW", "EXPENSE_MANAGE", "EXPENSE_APPROVE", "REPORTS_VIEW")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertTrue(permissionsOf("ACCOUNTANT").containsAll(List.of("EXPENSE_VIEW", "EXPENSE_MANAGE", "EXPENSE_APPROVE")));
    }

    /** Each legacy permission maps to exactly its set on a custom role; a second run adds nothing. */
    @Test
    void v197MapsEachLegacyPermissionOnACustomRole() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_FIN_VIEW', 't', true), ('TMP_FIN_MANAGE', 't', true), "
                + "('TMP_FIN_APPROVE', 't', true), ('TMP_FIN_REPORTS', 't', true), ('TMP_FIN_ALL', 't', true), ('TMP_FIN_NONE', 't', true)");
        try {
            grant("TMP_FIN_VIEW", "EXPENSE_VIEW");
            grant("TMP_FIN_MANAGE", "EXPENSE_MANAGE");
            grant("TMP_FIN_APPROVE", "EXPENSE_APPROVE");
            grant("TMP_FIN_REPORTS", "REPORTS_VIEW");
            grant("TMP_FIN_ALL", "EXPENSE_VIEW");
            grant("TMP_FIN_ALL", "EXPENSE_MANAGE");
            grant("TMP_FIN_ALL", "EXPENSE_APPROVE");
            grant("TMP_FIN_NONE", "SETTINGS_MANAGE");
            runV197();
            assertEquals(Set.of("FINANCE_EXPENSES_VIEW", "FINANCE_INCOME_VIEW"), financeOf("TMP_FIN_VIEW"));
            assertEquals(new TreeSet<>(Set.of("FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_CREATE", "FINANCE_EXPENSES_EDIT", "FINANCE_EXPENSES_DELETE",
                    "FINANCE_EXPENSES_CATEGORIES_MANAGE", "FINANCE_INCOME_VIEW", "FINANCE_INCOME_CREATE", "FINANCE_INCOME_EDIT",
                    "FINANCE_INCOME_DELETE", "FINANCE_INCOME_CATEGORIES_MANAGE")), financeOf("TMP_FIN_MANAGE"));
            assertEquals(new TreeSet<>(Set.of("FINANCE_EXPENSES_VIEW", "FINANCE_EXPENSES_APPROVE", "FINANCE_INCOME_VIEW", "FINANCE_INCOME_APPROVE")),
                    financeOf("TMP_FIN_APPROVE"));
            assertEquals(Set.of("FINANCE_INCOME_VIEW"), financeOf("TMP_FIN_REPORTS"));
            assertEquals(new TreeSet<>(FINANCE_PERMISSIONS), financeOf("TMP_FIN_ALL"));
            assertEquals(Set.of(), financeOf("TMP_FIN_NONE"));
            // the legacy permissions themselves are untouched
            assertTrue(permissionsOf("TMP_FIN_ALL").containsAll(List.of("EXPENSE_VIEW", "EXPENSE_MANAGE", "EXPENSE_APPROVE")));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV197();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_FIN\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_FIN\\_%'");
        }
    }

    static final List<String> HR_PERMISSIONS = List.of(
            "HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_SALARY_VIEW", "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_DELETE",
            "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE",
            "USERS_VIEW", "USERS_CREATE", "USERS_STATUS_MANAGE", "USERS_ROLE_ASSIGN", "USERS_PERMISSIONS_MANAGE", "USERS_STORES_MANAGE",
            "ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_GRANT_ALL", "ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW");

    private Set<String> hrOf(String role) {
        Set<String> out = new TreeSet<>(permissionsOf(role));
        out.retainAll(HR_PERMISSIONS);
        return out;
    }

    private void runV198() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V198__granular_hr_users_roles.sql"))
                .execute(dataSource);
    }

    @Test
    void v198HrUsersRolesPermissionsExistOnceAndAreSeededAsDesigned() {
        assertEquals(18, HR_PERMISSIONS.size());
        assertEquals(18, new TreeSet<>(HR_PERMISSIONS).size());
        for (String p : HR_PERMISSIONS) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        // OWNER holds all 18, explicitly - ROLES_GRANT_ALL included
        assertEquals(new TreeSet<>(HR_PERMISSIONS), hrOf("OWNER"));
        // MANAGER: EMPLOYEE_VIEW + EMPLOYEE_MANAGE + USERS_MANAGE, no ROLE_MANAGE
        assertEquals(new TreeSet<>(Set.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_SALARY_VIEW", "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_DELETE",
                "USERS_VIEW", "USERS_CREATE", "USERS_STATUS_MANAGE", "USERS_PERMISSIONS_MANAGE", "USERS_STORES_MANAGE",
                "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE")), hrOf("MANAGER"));
        // ACCOUNTANT: nothing since V207
        assertEquals(Set.of(), hrOf("ACCOUNTANT"));
        // SYSTEM_ADMIN: USERS_MANAGE + ROLE_MANAGE - the user and role rights and USERS_ROLE_ASSIGN, no employee rights
        assertEquals(new TreeSet<>(Set.of("USERS_VIEW", "USERS_CREATE", "USERS_STATUS_MANAGE", "USERS_ROLE_ASSIGN", "USERS_PERMISSIONS_MANAGE",
                "USERS_STORES_MANAGE", "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE", "ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_AUDIT_VIEW",
                "ROLES_CATALOG_VIEW", "ROLES_GRANT_ALL")), hrOf("SYSTEM_ADMIN"));
        assertEquals(Set.of(), hrOf("CASHIER"));
        // ROLES_GRANT_ALL belongs to the OWNER role, and since V207 to SYSTEM_ADMIN
        assertEquals(List.of("OWNER", "SYSTEM_ADMIN"), jdbc.queryForList("select r.name from role_permissions rp join permissions p on p.id = rp.permission_id "
                + "join roles r on r.id = rp.role_id where p.name = 'ROLES_GRANT_ALL' order by r.name", String.class));
    }

    @Test
    void v198LegacyPermissionsAreStillThere() {
        for (String p : List.of("EMPLOYEE_VIEW", "EMPLOYEE_MANAGE", "USERS_MANAGE", "ROLE_MANAGE", "SETTINGS_MANAGE")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
        }
        assertTrue(permissionsOf("MANAGER").containsAll(List.of("EMPLOYEE_VIEW", "EMPLOYEE_MANAGE", "USERS_MANAGE")));
        assertTrue(permissionsOf("SYSTEM_ADMIN").containsAll(List.of("USERS_MANAGE", "ROLE_MANAGE")));
    }

    /** Each legacy permission maps to exactly its set on a custom role; USERS_ROLE_ASSIGN needs both legacy permissions; a second run adds nothing. */
    @Test
    void v198MapsEachLegacyPermissionOnACustomRole() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_HR_EVIEW', 't', true), ('TMP_HR_EMANAGE', 't', true), "
                + "('TMP_HR_USERS', 't', true), ('TMP_HR_ROLE', 't', true), ('TMP_HR_BOTH', 't', true), ('TMP_HR_SETTINGS', 't', true), ('TMP_HR_NONE', 't', true)");
        try {
            grant("TMP_HR_EVIEW", "EMPLOYEE_VIEW");
            grant("TMP_HR_EMANAGE", "EMPLOYEE_MANAGE");
            grant("TMP_HR_USERS", "USERS_MANAGE");
            grant("TMP_HR_ROLE", "ROLE_MANAGE");
            grant("TMP_HR_BOTH", "USERS_MANAGE");
            grant("TMP_HR_BOTH", "ROLE_MANAGE");
            grant("TMP_HR_SETTINGS", "SETTINGS_MANAGE");
            grant("TMP_HR_NONE", "REPORTS_VIEW");
            runV198();
            assertEquals(Set.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_SALARY_VIEW"), hrOf("TMP_HR_EVIEW"));
            assertEquals(new TreeSet<>(Set.of("HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_SALARY_VIEW", "HR_EMPLOYEES_CREATE", "HR_EMPLOYEES_EDIT", "HR_EMPLOYEES_DELETE")),
                    hrOf("TMP_HR_EMANAGE"));
            Set<String> users = new TreeSet<>(Set.of("USERS_VIEW", "USERS_CREATE", "USERS_STATUS_MANAGE", "USERS_PERMISSIONS_MANAGE", "USERS_STORES_MANAGE",
                    "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE"));
            assertEquals(users, hrOf("TMP_HR_USERS"), "USERS_MANAGE alone: no role assignment, no employee view");
            Set<String> roles = new TreeSet<>(Set.of("ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW"));
            assertEquals(roles, hrOf("TMP_HR_ROLE"), "ROLE_MANAGE alone: no ROLES_GRANT_ALL, no USERS_ROLE_ASSIGN");
            Set<String> both = new TreeSet<>(users);
            both.addAll(roles);
            both.add("USERS_ROLE_ASSIGN");
            assertEquals(both, hrOf("TMP_HR_BOTH"), "both legacy permissions add USERS_ROLE_ASSIGN, still no ROLES_GRANT_ALL");
            assertEquals(Set.of(), hrOf("TMP_HR_SETTINGS"), "SETTINGS_MANAGE is not mapped (the position / department guards keep accepting it)");
            assertEquals(Set.of(), hrOf("TMP_HR_NONE"));
            // the legacy permissions themselves are untouched
            assertTrue(permissionsOf("TMP_HR_BOTH").containsAll(List.of("USERS_MANAGE", "ROLE_MANAGE")));
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV198();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_HR\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_HR\\_%'");
        }
    }

    // ── V199: the per-user backfill and the gap-fillers ─────────────────

    static final List<String> V199_NEW = List.of("SYSTEM_GLOBAL_ACCESS", "FINANCE_PAYABLES_VIEW", "FINANCE_PAYABLES_MANAGE", "POS_DELIVERY_MANAGE",
            "POS_RECURRING_INVOICE_MANAGE", "POS_PREDEFINED_TICKETS_MANAGE");

    /** Single legacy -> granular pairs of V199's gap-fillers (the same list the migration carries). */
    static final java.util.Map<String, List<String>> V199_GAPS = java.util.Map.of(
            "PURCHASE_MANAGE", List.of("FINANCE_PAYABLES_VIEW", "FINANCE_PAYABLES_MANAGE"),
            "SUPPLIER_MANAGE", List.of("FINANCE_PAYABLES_VIEW"),
            "REPORTS_VIEW", List.of("FINANCE_PAYABLES_VIEW"),
            "EXPENSE_MANAGE", List.of("FINANCE_PAYABLES_MANAGE"),
            "PAYMENT_PROCESS", List.of("POS_REGISTER_PAY"),
            "SETTINGS_MANAGE", List.of("HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE"),
            "POS_SALE", List.of("POS_DELIVERY_MANAGE", "POS_RECURRING_INVOICE_MANAGE", "POS_PREDEFINED_TICKETS_MANAGE"));

    @Autowired private com.kaknnea.pos.repository.UserRepository userRepository;

    private void runV199() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V199__rbac_purge_backfill_and_gaps.sql"))
                .execute(dataSource);
    }

    private long tmpUser(String name) {
        com.kaknnea.pos.domain.User u = new com.kaknnea.pos.domain.User();
        u.setEmail("tmp-v199-" + name + "@test.local");
        u.setPasswordHash("x");
        u.setFullName(name);
        u.setActive(true);
        return userRepository.save(u).getId();
    }

    private void userGrant(long user, String permission) {
        jdbc.update("insert into user_permissions (user_id, permission_id, granted_by) select ?, p.id, null from permissions p where p.name = ?", user, permission);
    }

    private void giveRole(long user, String role) {
        jdbc.update("insert into user_roles (user_id, role_id) select ?, r.id from roles r where r.name = ?", user, role);
    }

    private Set<String> userExtras(long user) {
        return new TreeSet<>(jdbc.queryForList("select p.name from user_permissions up join permissions p on p.id = up.permission_id where up.user_id = ?",
                String.class, user));
    }

    private void cleanV199() {
        jdbc.update("delete up from user_permissions up join users u on u.id = up.user_id where u.email like 'tmp-v199-%'");
        jdbc.update("delete ur from user_roles ur join users u on u.id = ur.user_id where u.email like 'tmp-v199-%'");
        jdbc.update("delete from users where email like 'tmp-v199-%'");
        jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_V199\\_%'");
        jdbc.update("delete from roles where name like 'TMP\\_V199\\_%'");
    }

    /** The legacy -> granular pairs of V189 - V198, read from those files (the same source the V199 generator used). */
    private static List<java.util.Map<String, Set<String>>> pairsOfV189ToV198() throws Exception {
        List<java.util.Map<String, Set<String>>> out = new java.util.ArrayList<>();
        java.util.regex.Pattern pair = java.util.regex.Pattern.compile("SELECT '([A-Z0-9_]+)' AS old_name, '([A-Z0-9_]+)' AS new_name");
        try (java.util.stream.Stream<java.nio.file.Path> files = java.nio.file.Files.list(java.nio.file.Path.of("src/main/resources/db/migration"))) {
            for (java.nio.file.Path f : files.sorted().toList()) {
                String name = f.getFileName().toString();
                if (!name.matches("V(189|19[0-8])__.*\\.sql")) continue;
                String sql = String.join("\n", java.nio.file.Files.readAllLines(f).stream().filter(l -> !l.trim().startsWith("--")).toList());
                java.util.regex.Matcher m = pair.matcher(sql);
                java.util.Map<String, Set<String>> ofFile = new java.util.TreeMap<>();
                while (m.find()) ofFile.computeIfAbsent(m.group(1), k -> new TreeSet<>()).add(m.group(2));
                out.add(ofFile);
            }
        }
        return out;
    }

    @Test
    void v199NewPermissionsExistOnceAndGoToTheRightRoles() {
        for (String p : V199_NEW) {
            assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, p), p);
            assertTrue(permissionsOf("OWNER").contains(p), "OWNER holds " + p);
        }
        // SYSTEM_GLOBAL_ACCESS: the OWNER and SYSTEM_ADMIN roles, nobody else
        assertEquals(new TreeSet<>(Set.of("OWNER", "SYSTEM_ADMIN")), new TreeSet<>(jdbc.queryForList("select r.name from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where p.name = 'SYSTEM_GLOBAL_ACCESS'", String.class)));
        // the seeded roles: the till user's three POS tools, the payables for whoever pays suppliers or reads the reports
        assertTrue(permissionsOf("CASHIER").containsAll(Set.of("POS_DELIVERY_MANAGE", "POS_RECURRING_INVOICE_MANAGE", "POS_PREDEFINED_TICKETS_MANAGE")));
        assertFalse(permissionsOf("CASHIER").contains("FINANCE_PAYABLES_VIEW"));
        assertTrue(permissionsOf("MANAGER").containsAll(Set.of("FINANCE_PAYABLES_VIEW", "FINANCE_PAYABLES_MANAGE", "POS_DELIVERY_MANAGE")));
        assertTrue(permissionsOf("ACCOUNTANT").containsAll(Set.of("FINANCE_PAYABLES_VIEW", "FINANCE_PAYABLES_MANAGE")),
                "the accountant pays supplier bills today (EXPENSE_MANAGE) and reads them (REPORTS_VIEW)");
        assertFalse(permissionsOf("ACCOUNTANT").contains("POS_DELIVERY_MANAGE"));
        assertFalse(permissionsOf("SYSTEM_ADMIN").contains("FINANCE_PAYABLES_VIEW"));
    }

    @Test
    void v199GapFillersMapOnACustomRole() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_V199_PAY', 't', true), ('TMP_V199_SET', 't', true), ('TMP_V199_POS', 't', true), "
                + "('TMP_V199_EXP', 't', true), ('TMP_V199_SUP', 't', true), ('TMP_V199_NONE', 't', true)");
        try {
            grant("TMP_V199_PAY", "PAYMENT_PROCESS");
            grant("TMP_V199_SET", "SETTINGS_MANAGE");
            grant("TMP_V199_POS", "POS_SALE");
            grant("TMP_V199_EXP", "EXPENSE_MANAGE");
            grant("TMP_V199_SUP", "SUPPLIER_MANAGE");
            grant("TMP_V199_NONE", "COST_VIEW");
            runV199();
            Set<String> own = new TreeSet<>(V199_NEW);
            own.addAll(List.of("POS_REGISTER_PAY", "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE"));
            java.util.function.Function<String, Set<String>> gained = r -> {
                Set<String> g = new TreeSet<>(permissionsOf(r));
                g.retainAll(own);
                return g;
            };
            assertEquals(Set.of("POS_REGISTER_PAY"), gained.apply("TMP_V199_PAY"));
            assertEquals(Set.of("HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE"), gained.apply("TMP_V199_SET"));
            assertEquals(Set.of("POS_DELIVERY_MANAGE", "POS_RECURRING_INVOICE_MANAGE", "POS_PREDEFINED_TICKETS_MANAGE"), gained.apply("TMP_V199_POS"));
            assertEquals(Set.of("FINANCE_PAYABLES_MANAGE"), gained.apply("TMP_V199_EXP"), "EXPENSE_MANAGE records and pays, it never read the list");
            assertEquals(Set.of("FINANCE_PAYABLES_VIEW"), gained.apply("TMP_V199_SUP"));
            assertEquals(Set.of(), gained.apply("TMP_V199_NONE"));
            assertEquals(Set.of(), gained.apply("TMP_V199_NONE"), "SYSTEM_GLOBAL_ACCESS is never mapped from anything");
            int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            runV199();
            assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent");
        } finally {
            cleanV199();
        }
    }

    /** THE point of V199: a user who holds a legacy permission individually receives exactly the granular permissions V189 - V198 gave a role that holds it. */
    @Test
    void v199BackfillsEveryLegacyPairOfV189ToV198ForAUserHoldingItIndividually() throws Exception {
        List<java.util.Map<String, Set<String>>> files = pairsOfV189ToV198();
        Set<String> legacyNames = new TreeSet<>();
        files.forEach(f -> legacyNames.addAll(f.keySet()));
        legacyNames.addAll(V199_GAPS.keySet());
        assertTrue(legacyNames.size() > 25, "the pair extraction found the maps: " + legacyNames.size());
        // what a role holding only L ended up with, file after file (a permission one file hands out can be the legacy name of a later one)
        java.util.function.Function<String, Set<String>> closure = legacy -> {
            Set<String> held = new TreeSet<>(Set.of(legacy));
            for (var file : files) {
                Set<String> before = new TreeSet<>(held);
                for (String h : before) held.addAll(file.getOrDefault(h, Set.of()));
            }
            held.addAll(V199_GAPS.getOrDefault(legacy, List.of()));
            return held;
        };
        java.util.Map<String, Long> users = new java.util.TreeMap<>();
        try {
            for (String legacy : legacyNames) {
                if (jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, legacy) == 0) continue;
                long id = tmpUser("pair" + users.size());
                userGrant(id, legacy);
                users.put(legacy, id);
            }
            long untouched = tmpUser("untouched");
            runV199();
            for (var e : users.entrySet()) {
                Set<String> want = new TreeSet<>(closure.apply(e.getKey()));
                want.removeIf(n -> jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, n) == 0);
                assertEquals(want, userExtras(e.getValue()), "a user holding only " + e.getKey());
            }
            assertEquals(Set.of(), userExtras(untouched), "a user with no individual grant gets nothing");
            int rows = jdbc.queryForObject("select count(*) from user_permissions", Integer.class);
            runV199();
            assertEquals(rows, jdbc.queryForObject("select count(*) from user_permissions", Integer.class), "idempotent");
        } finally {
            cleanV199();
        }
    }

    @Test
    void v199BackfillsTheCommonlyDelegatedBundles() {
        try {
            long till = tmpUser("till");
            userGrant(till, "POS_SALE");
            runV199();
            // what a role holding POS_SALE received in V191 / V192 / V193 / V199, spot-checked by name
            assertTrue(userExtras(till).containsAll(Set.of("POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "POS_RECEIPTS_VIEW",
                    "DINING_TICKETS_VIEW", "DINING_KITCHEN_VIEW", "DINING_KITCHEN_SEND", "SHIFTS_XREPORT_VIEW", "SHIFTS_ZREPORT_VIEW",
                    "POS_DELIVERY_MANAGE", "POS_RECURRING_INVOICE_MANAGE", "POS_PREDEFINED_TICKETS_MANAGE")), userExtras(till).toString());
            assertFalse(userExtras(till).contains("POS_RECEIPTS_VOID"), "POS_SALE never gave the right to void");
            assertTrue(userExtras(till).contains("POS_SALE"), "the legacy grant itself is untouched");
        } finally {
            cleanV199();
        }
    }

    @Test
    void v199SkipsWhatTheUsersRoleAlreadyGives() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_V199_HAS', 't', true)");
        try {
            grant("TMP_V199_HAS", "POS_REGISTER_VIEW");
            grant("TMP_V199_HAS", "POS_DELIVERY_MANAGE");
            long user = tmpUser("redundant");
            giveRole(user, "TMP_V199_HAS");
            userGrant(user, "POS_SALE");
            runV199();
            Set<String> extras = userExtras(user);
            assertFalse(extras.contains("POS_REGISTER_VIEW"), "the role gives it, so it is not stored a second time");
            assertFalse(extras.contains("POS_DELIVERY_MANAGE"));
            assertTrue(extras.contains("POS_REGISTER_SELL") && extras.contains("POS_PREDEFINED_TICKETS_MANAGE"), extras.toString());
        } finally {
            cleanV199();
        }
    }

    /** The three rules that needed two legacy permissions together are judged on what the user holds in all (role plus individual grants). */
    @Test
    void v199BothTogetherRulesUseTheEffectivePermissions() {
        jdbc.update("insert into roles (name, description, active) values ('TMP_V199_REP', 't', true), ('TMP_V199_ROLEMGR', 't', true), ('TMP_V199_INV', 't', true)");
        try {
            grant("TMP_V199_REP", "REPORTS_VIEW");
            grant("TMP_V199_ROLEMGR", "ROLE_MANAGE");
            grant("TMP_V199_INV", "INVENTORY_MANAGE");

            long profit = tmpUser("profit");        // the role has REPORTS_VIEW, the user was given COST_VIEW
            giveRole(profit, "TMP_V199_REP");
            userGrant(profit, "COST_VIEW");
            long reportsOnly = tmpUser("reportsonly"); // REPORTS_VIEW individually, no COST_VIEW anywhere
            userGrant(reportsOnly, "REPORTS_VIEW");
            long assign = tmpUser("assign");        // the role has ROLE_MANAGE, the user was given USERS_MANAGE
            giveRole(assign, "TMP_V199_ROLEMGR");
            userGrant(assign, "USERS_MANAGE");
            long usersOnly = tmpUser("usersonly");
            userGrant(usersOnly, "USERS_MANAGE");
            long valuation = tmpUser("valuation");  // the role has INVENTORY_MANAGE, the user was given COST_VIEW
            giveRole(valuation, "TMP_V199_INV");
            userGrant(valuation, "COST_VIEW");
            long costOnly = tmpUser("costonly");
            userGrant(costOnly, "COST_VIEW");
            runV199();

            assertTrue(userExtras(profit).containsAll(Set.of("REPORTS_PROFIT_VIEW", "REPORTS_PROFIT_EXPORT", "INV_VALUATION_VIEW")), userExtras(profit).toString());
            assertFalse(userExtras(reportsOnly).contains("REPORTS_PROFIT_VIEW"));
            assertTrue(userExtras(reportsOnly).contains("REPORTS_SALES_VIEW"), "REPORTS_VIEW alone still maps to the report views");
            assertTrue(userExtras(assign).contains("USERS_ROLE_ASSIGN"), userExtras(assign).toString());
            assertFalse(userExtras(usersOnly).contains("USERS_ROLE_ASSIGN"));
            assertTrue(userExtras(valuation).contains("INV_VALUATION_VIEW"));
            assertFalse(userExtras(valuation).contains("REPORTS_PROFIT_VIEW"), "no REPORTS_VIEW anywhere");
            assertFalse(userExtras(costOnly).contains("INV_VALUATION_VIEW"));
            assertEquals(Set.of("COST_VIEW"), userExtras(costOnly), "COST_VIEW alone opened none of them");
        } finally {
            cleanV199();
        }
    }

    @Test
    void v199LeavesNoScratchViewBehind() {
        assertEquals(0, jdbc.queryForObject("select count(*) from information_schema.views where table_schema = database() and table_name = 'v199_user_effective_permissions'",
                Integer.class));
    }

    @Test
    void systemAdminHoldsOnlyAdministrationPermissions() {
        assertEquals(new TreeSet<>(Set.of(
                // V198: USERS_MANAGE and ROLE_MANAGE became the user and role rights (never the employee ones, never ROLES_GRANT_ALL)
                "USERS_VIEW", "USERS_CREATE", "USERS_STATUS_MANAGE", "USERS_ROLE_ASSIGN", "USERS_PERMISSIONS_MANAGE", "USERS_STORES_MANAGE",
                "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE", "ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW",
                // V199: the Top Management scope
                "SYSTEM_GLOBAL_ACCESS",
                // V207: creating roles and granting all, next to the infrastructure this role alone holds
                "ROLES_CREATE", "ROLES_GRANT_ALL",
                "DEVICE_TERMINATE", "DEVICE_TERMINATE_ALL", "USERS_MANAGE", "ROLE_MANAGE", "STORE_MANAGE", "SETTINGS_MANAGE",
                "CATALOG_UNITS_VIEW", "CATALOG_UNITS_CREATE", "CATALOG_UNITS_EDIT",
                // V193: SETTINGS_MANAGE has always opened the register / device administration
                "SHIFTS_REGISTERS_VIEW", "SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE",
                // V194: ... and every Settings category (SETTINGS_MAINTENANCE_RUN is the OWNER's alone)
                "SETTINGS_GENERAL_VIEW", "SETTINGS_COMPANY_VIEW", "SETTINGS_TAX_VIEW",
                "SETTINGS_PAYMENT_METHODS_VIEW", "SETTINGS_CURRENCIES_VIEW", "SETTINGS_PRINTERS_VIEW",
                "SETTINGS_POS_VIEW", "SETTINGS_STORE_VIEW", "SETTINGS_GENERAL_MANAGE",
                "SETTINGS_COMPANY_MANAGE", "SETTINGS_TAX_MANAGE", "SETTINGS_PAYMENT_METHODS_MANAGE",
                "SETTINGS_CURRENCIES_MANAGE", "SETTINGS_CURRENCIES_RATE_MANAGE", "SETTINGS_PRINTERS_MANAGE",
                "SETTINGS_POS_MANAGE", "SETTINGS_POS_SECURITY_MANAGE", "SETTINGS_STORE_MANAGE",
                "SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_LIMITS_MANAGE")), permissionsOf("SYSTEM_ADMIN"));
    }

    @Test
    void theTestSupportCopyOfTheSeededRolesEqualsTheDatabase() {
        com.kaknnea.pos.testsupport.TestAuthorities.SEEDED.forEach((role, perms) ->
                assertEquals(new TreeSet<>(perms), permissionsOf(role), role));
    }

    @Test
    void ownerRoleHoldsEveryPermissionButTheInfrastructureOnes() {
        Set<String> expected = new TreeSet<>(jdbc.queryForList("select name from permissions", String.class));
        expected.removeIf(com.kaknnea.pos.security.InfrastructurePermissions::contains);
        assertEquals(expected, permissionsOf("OWNER"));
    }

    @Test
    void theAuthBypassLockIsPartOfTheApplication() {
        assertTrue(java.util.Arrays.stream(context.getBeanDefinitionNames()).anyMatch(n -> n.toLowerCase().contains("authbypasslock")),
                "the startup check that refuses disable-auth/permit-all outside local+loopback is not registered");
    }

    @Test
    void thePolicyLimitsAreStoreSettingsWithTheirDefaults() {
        assertEquals(0, new java.math.BigDecimal("10").compareTo(jdbc.queryForObject("select discount_limit_percent from business_settings limit 1", java.math.BigDecimal.class)));
        String currency = jdbc.queryForObject("select currency from business_settings limit 1", String.class);
        java.math.BigDecimal expected = new java.math.BigDecimal("KHR".equalsIgnoreCase(currency.trim()) ? "400000" : "100");
        assertEquals(0, expected.compareTo(jdbc.queryForObject("select cash_out_limit from business_settings limit 1", java.math.BigDecimal.class)));
    }

    @Test
    void noLegacyAdminRoleRemains() {
        assertEquals(0, jdbc.queryForObject("select count(*) from roles where name = 'ADMIN'", Integer.class));
    }

    @Test
    void securitySettingsHaveSafeDefaults() {
        assertEquals("ENFORCE", setting("security.enforcement_mode"));
        assertEquals("10", setting("security.discount_limit_percent"));
        assertTrue(new java.math.BigDecimal(setting("security.cash_event_limit")).signum() > 0);
    }

    private String setting(String key) {
        return jdbc.queryForObject("select setting_value from system_settings where setting_key = ?", String.class, key);
    }

    @Test
    void supportingTablesAndColumnsExist() {
        for (String t : List.of("role_permission_audit", "permission_violations", "approval_tokens")) {
            assertEquals(1, jdbc.queryForObject("select count(*) from information_schema.tables where table_schema = database() "
                    + "and table_name = ?", Integer.class, t), t);
        }
        assertEquals(1, jdbc.queryForObject("select count(*) from information_schema.columns where table_schema = database() "
                + "and table_name = 'users' and column_name = 'token_version'", Integer.class));
    }

    // ── V205 / V206: the last broad legacy permissions retired ─────────

    /** What V205 gives a holder of each retired name (the "Legacy Permission Migration Map": guard-derived parity, D1 / D2 / D4 included). */
    static final java.util.Map<String, Set<String>> V205_PARITY = java.util.Map.of(
            "PRODUCT_MANAGE", Set.of("CATALOG_ITEMS_VIEW", "CATALOG_ITEMS_CREATE", "CATALOG_ITEMS_EDIT", "CATALOG_ITEMS_COST_ADJUST", "CATALOG_ITEMS_DELETE",
                    "CATALOG_PRICE_LISTS_VIEW", "CATALOG_PRICE_LISTS_MANAGE", "CATALOG_UNITS_VIEW", "CATALOG_MODIFIERS_VIEW", "CATALOG_MODIFIERS_CREATE",
                    "CATALOG_MODIFIERS_EDIT", "CATALOG_MODIFIERS_DELETE"),
            "MODIFIER_MANAGE", Set.of("CATALOG_MODIFIERS_VIEW", "CATALOG_MODIFIERS_CREATE", "CATALOG_MODIFIERS_EDIT", "CATALOG_MODIFIERS_DELETE",
                    "CATALOG_MODIFIERS_ASSIGN"),
            "SUPPLIER_MANAGE", Set.of("INV_SUPPLIERS_VIEW", "INV_SUPPLIERS_MANAGE", "INV_SUPPLIERS_DELETE", "FINANCE_PAYABLES_VIEW", "INV_PURCHASES_VIEW"),
            "TRANSFER_MANAGE", Set.of("INV_TRANSFERS_VIEW", "INV_TRANSFERS_CREATE", "INV_TRANSFERS_COMPLETE", "INV_TRANSFERS_CANCEL"),
            "DISCOUNT_MANAGE", Set.of("CATALOG_DISCOUNTS_VIEW", "CATALOG_DISCOUNTS_CREATE", "CATALOG_DISCOUNTS_EDIT", "CATALOG_DISCOUNTS_DELETE"),
            "INVENTORY_ADJUST", Set.of("INV_ADJUSTMENTS_VIEW", "INV_ADJUSTMENTS_CREATE", "INV_ADJUSTMENTS_STOCK_IN"));

    private void runV205() {
        new org.springframework.jdbc.datasource.init.ResourceDatabasePopulator(
                new org.springframework.core.io.FileSystemResource("src/main/resources/db/migration/V205__backfill_granular_permissions.sql"))
                .execute(dataSource);
    }

    private Set<String> directOf(long userId) {
        return new TreeSet<>(jdbc.queryForList("select p.name from user_permissions up join permissions p on p.id = up.permission_id where up.user_id = ?",
                String.class, userId));
    }

    @Test
    void v206RetiredTheRows_andTheSeededHoldersKeptEveryParityPermission() {
        assertEquals(0, jdbc.queryForObject("select count(*) from permissions where name in ('PRODUCT_MANAGE', 'SUPPLIER_MANAGE', 'MODIFIER_MANAGE', "
                + "'TRANSFER_MANAGE', 'DISCOUNT_MANAGE', 'CATEGORY_MANAGE', 'PERM_CATEGORY_MANAGE', 'INVENTORY_ADJUST')", Integer.class));
        // OWNER and MANAGER held six of the names: they hold every granular permission those names stood for
        for (String role : List.of("OWNER", "MANAGER")) {
            Set<String> held = permissionsOf(role);
            for (var e : V205_PARITY.entrySet()) {
                assertTrue(held.containsAll(e.getValue()), role + " lacks part of " + e.getKey() + "'s parity: " + e.getValue());
            }
        }
        // every granular name the map hands out exists (V205 would otherwise skip it silently)
        for (Set<String> names : V205_PARITY.values()) {
            for (String n : names) assertEquals(1, jdbc.queryForObject("select count(*) from permissions where name = ?", Integer.class, n), n);
        }
    }

    /** V205 replayed: a custom role and an individual grant get exactly the parity set, a user's role is not duplicated, a second run adds nothing. */
    @Test
    void v205GivesARoleAndAnIndividualHolderExactlyTheirParitySet() throws Exception {
        jdbc.update("insert into roles (name, description, active) values ('TMP_V205_PRODUCT', 't', true), ('TMP_V205_TRANSFER', 't', true), "
                + "('TMP_V205_NONE', 't', true)");
        jdbc.update("insert into users (email, password_hash, full_name, active) values ('v205-sup@test.local', 'x', 'V205 Supplier', true), "
                + "('v205-adj@test.local', 'x', 'V205 Adjuster', true)");
        long sup = jdbc.queryForObject("select id from users where email = 'v205-sup@test.local'", Long.class);
        long adj = jdbc.queryForObject("select id from users where email = 'v205-adj@test.local'", Long.class);
        try {
            grant("TMP_V205_PRODUCT", "PRODUCT_MANAGE");
            grant("TMP_V205_TRANSFER", "TRANSFER_MANAGE");
            grant("TMP_V205_NONE", "POS_SALE");
            grant("TMP_V205_PRODUCT", "CATALOG_ITEMS_VIEW"); // already held: not duplicated
            // individual grants: SUPPLIER_MANAGE alone; INVENTORY_ADJUST for a user whose role already gives one of its parity names
            jdbc.update("insert ignore into permissions (name, description) values ('SUPPLIER_MANAGE', ?), ('INVENTORY_ADJUST', ?)", RESTORED, RESTORED);
            jdbc.update("insert into user_permissions (user_id, permission_id) select ?, id from permissions where name = 'SUPPLIER_MANAGE'", sup);
            jdbc.update("insert into user_permissions (user_id, permission_id) select ?, id from permissions where name = 'INVENTORY_ADJUST'", adj);
            grant("TMP_V205_NONE", "INV_ADJUSTMENTS_VIEW");
            jdbc.update("insert into user_roles (user_id, role_id) select ?, id from roles where name = 'TMP_V205_NONE'", adj);

            runV205();

            Set<String> product = new TreeSet<>(V205_PARITY.get("PRODUCT_MANAGE"));
            product.add("PRODUCT_MANAGE");
            assertEquals(product, permissionsOf("TMP_V205_PRODUCT"), "D1: the modifier rights included, nothing wider (no dining tables)");
            Set<String> transfer = new TreeSet<>(V205_PARITY.get("TRANSFER_MANAGE"));
            transfer.add("TRANSFER_MANAGE");
            assertEquals(transfer, permissionsOf("TMP_V205_TRANSFER"));
            assertEquals(Set.of("POS_SALE", "INV_ADJUSTMENTS_VIEW"), permissionsOf("TMP_V205_NONE"), "a role without a retired name gets nothing");
            Set<String> supplier = new TreeSet<>(V205_PARITY.get("SUPPLIER_MANAGE"));
            supplier.add("SUPPLIER_MANAGE");
            assertEquals(supplier, directOf(sup), "D2 included; never INV_PURCHASES_CREATE (D3)");
            assertEquals(Set.of("INVENTORY_ADJUST", "INV_ADJUSTMENTS_CREATE", "INV_ADJUSTMENTS_STOCK_IN"), directOf(adj),
                    "what the user's role already gives (INV_ADJUSTMENTS_VIEW) is not stored again");
            int roleGrants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
            int userGrants = jdbc.queryForObject("select count(*) from user_permissions", Integer.class);
            runV205();
            assertEquals(roleGrants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class), "idempotent (roles)");
            assertEquals(userGrants, jdbc.queryForObject("select count(*) from user_permissions", Integer.class), "idempotent (users)");
        } finally {
            jdbc.update("delete from user_permissions where user_id in (?, ?)", sup, adj);
            jdbc.update("delete from user_roles where user_id in (?, ?)", sup, adj);
            jdbc.update("delete from users where id in (?, ?)", sup, adj);
            jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id where r.name like 'TMP\\_V205\\_%'");
            jdbc.update("delete from roles where name like 'TMP\\_V205\\_%'");
        }
    }
}
