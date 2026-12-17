package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Set;
import java.util.TreeSet;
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
                "COST_VIEW", "SHIFT_MANAGE", "CASH_EVENT", "ORDER_AUDIT_VIEW", "TABLE_MANAGE", "EXPENSE_VIEW")) {
            assertTrue(manager.contains(p), "manager should hold " + p);
        }
        for (String p : List.of("USERS_MANAGE", "ROLE_MANAGE", "STORE_MANAGE", "SETTINGS_MANAGE", "OWNER_REPORT_VIEW", "PAYROLL_MANAGE")) {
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
    void systemAdminHoldsOnlyAdministrationPermissions() {
        assertEquals(new TreeSet<>(Set.of("USERS_MANAGE", "ROLE_MANAGE", "STORE_MANAGE", "SETTINGS_MANAGE")), permissionsOf("SYSTEM_ADMIN"));
    }

    @Test
    void theTestSupportCopyOfTheSeededRolesEqualsTheDatabase() {
        com.kaknnea.pos.testsupport.TestAuthorities.SEEDED.forEach((role, perms) ->
                assertEquals(new TreeSet<>(perms), permissionsOf(role), role));
    }

    @Test
    void ownerRoleHoldsEveryPermission() {
        int all = jdbc.queryForObject("select count(*) from permissions", Integer.class);
        assertEquals(all, permissionsOf("OWNER").size());
    }

    @Test
    void theAuthBypassLockIsPartOfTheApplication() {
        assertTrue(java.util.Arrays.stream(context.getBeanDefinitionNames()).anyMatch(n -> n.toLowerCase().contains("authbypasslock")),
                "the startup check that refuses disable-auth/permit-all outside local+loopback is not registered");
    }

    @Test
    void noLegacyAdminRoleRemains() {
        assertEquals(0, jdbc.queryForObject("select count(*) from roles where name = 'ADMIN'", Integer.class));
    }

    @Test
    void securitySettingsHaveSafeDefaults() {
        assertEquals("AUDIT", setting("security.enforcement_mode"));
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
}
