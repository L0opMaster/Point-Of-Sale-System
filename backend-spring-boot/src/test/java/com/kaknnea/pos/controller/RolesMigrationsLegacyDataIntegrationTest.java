package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/**
 * V164-V170 against a LEGACY database: V1..V163 are migrated into a scratch schema, users with the old roles are planted
 * (one holding several roles, one holding the never-seeded ADMIN role), then the roles release migrates it. Every
 * legacy user must keep at least the access they had, except SYSTEM_ADMIN (deliberately narrowed), and a second run of the
 * seed scripts must change nothing. Needs the disposable server (same guard as the V160 data test); skipped otherwise.
 */
class RolesMigrationsLegacyDataIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_roles";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC&allowMultiQueries=true";

    private static String adminUrl;
    private static String fixtureUrl;
    private static String user;
    private static String password;

    @BeforeAll
    static void guard() {
        Assumptions.assumeTrue(System.getenv("TEST_DB_PORT") != null, "no disposable test server configured: skipped");
        String endpoint = DisposableTestEndpoint.verifyEnvironment();
        user = System.getenv("TEST_DB_USER");
        password = System.getenv("TEST_DB_PASSWORD");
        adminUrl = "jdbc:mysql://" + endpoint + "/" + DisposableTestEndpoint.DATABASE + PARAMS;
        fixtureUrl = "jdbc:mysql://" + endpoint + "/" + FIXTURE_DB + PARAMS;
    }

    @AfterAll
    static void dropFixture() {
        if (adminUrl == null) {
            return;
        }
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
        } catch (SQLException ignored) {
            // nothing to drop
        }
    }

    private Connection fixture() throws SQLException {
        return DriverManager.getConnection(fixtureUrl, user, password);
    }

    private Flyway flyway(String target) {
        var cfg = Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration");
        if (target != null) {
            cfg.target(target);
        }
        return cfg.load();
    }

    private void exec(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute(sql);
        }
    }

    private Map<String, Set<String>> effectivePermissionsByUser() throws SQLException {
        Map<String, Set<String>> out = new LinkedHashMap<>();
        try (Connection c = fixture(); Statement s = c.createStatement();
                ResultSet rs = s.executeQuery("select u.email, p.name from users u join user_roles ur on ur.user_id = u.id "
                        + "join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id")) {
            while (rs.next()) {
                out.computeIfAbsent(rs.getString(1), k -> new TreeSet<>()).add(rs.getString(2));
            }
        }
        return out;
    }

    private List<String> rolesOf(String email) throws SQLException {
        List<String> out = new ArrayList<>();
        try (Connection c = fixture(); Statement s = c.createStatement();
                ResultSet rs = s.executeQuery("select r.name from users u join user_roles ur on ur.user_id = u.id join roles r on r.id = ur.role_id "
                        + "where u.email = '" + email + "' order by r.name")) {
            while (rs.next()) {
                out.add(rs.getString(1));
            }
        }
        return out;
    }

    private int count(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            rs.next();
            return rs.getInt(1);
        }
    }

    private void plantLegacyUsers() throws SQLException {
        String hash = "$2a$10$wSr0RBFuDlX17/BqATEoseZLW.j74GsTVj7KV19HK.tyiPBCymlP.";
        exec("INSERT INTO users (email, password_hash, full_name, active, created_at) VALUES "
                + "('multi@legacy.test', '" + hash + "', 'Multi', 1, NOW()), ('admin@legacy.test', '" + hash + "', 'Legacy Admin', 1, NOW())");
        exec("INSERT INTO user_roles (user_id, role_id) SELECT u.id, r.id FROM users u, roles r WHERE u.email = 'multi@legacy.test' AND r.name IN ('CASHIER','ACCOUNTANT')");
        exec("INSERT INTO roles (name, description, active) VALUES ('ADMIN', 'hand-made legacy role', 1)");
        exec("INSERT INTO user_roles (user_id, role_id) SELECT u.id, r.id FROM users u, roles r WHERE u.email = 'admin@legacy.test' AND r.name = 'ADMIN'");
    }

    @Test
    void legacyUsersKeepEquivalentAccessAfterTheRolesRelease() throws Exception {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("163").migrate();
        plantLegacyUsers();
        Map<String, Set<String>> before = effectivePermissionsByUser();
        int userRolesBefore = count("select count(*) from user_roles ur join users u on u.id = ur.user_id where u.email <> 'admin@legacy.test'");

        flyway(null).migrate();

        Map<String, Set<String>> after = effectivePermissionsByUser();
        for (String email : new String[] {"owner@kaknnea.local", "manager@kaknnea.local", "cashier@kaknnea.local",
                "accountant@kaknnea.local", "multi@legacy.test"}) {
            Set<String> expected = new java.util.HashSet<>(before.get(email));
            if (email.equals("manager@kaknnea.local")) {
                // V202, deliberate: payroll is Top Management's (a payroll run is company-wide), so the seeded MANAGER role no longer holds it
                expected.removeAll(Set.of("PAYROLL_VIEW", "PAYROLL_MANAGE"));
            }
            // V205 / V206, deliberate: the retired legacy names are gone, and whoever held one now holds every granular permission it stood for
            for (String retired : RolesPermissionsMigrationsIntegrationTest.RETIRED) {
                if (expected.remove(retired) && RolesPermissionsMigrationsIntegrationTest.V205_PARITY.containsKey(retired)) {
                    expected.addAll(RolesPermissionsMigrationsIntegrationTest.V205_PARITY.get(retired));
                }
            }
            // V207, deliberate: stores, registers and devices are SYSTEM_ADMIN's; a manager keeps to the branch and an accountant to finance and reports
            expected.removeIf(com.kaknnea.pos.security.InfrastructurePermissions::contains);
            if (email.equals("manager@kaknnea.local")) {
                expected.removeAll(Set.of("SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_COMPANY_MANAGE", "SETTINGS_GENERAL_MANAGE", "SETTINGS_TAX_MANAGE",
                        "SETTINGS_PRINTERS_MANAGE", "SETTINGS_PAYMENT_METHODS_MANAGE", "SETTINGS_CURRENCIES_MANAGE", "SETTINGS_CURRENCIES_RATE_MANAGE"));
            }
            if (email.equals("accountant@kaknnea.local")) {
                expected.removeAll(Set.of("CUSTOMERS_LOYALTY_VIEW", "CUSTOMERS_REWARDS_VIEW", "EMPLOYEE_VIEW", "HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_SALARY_VIEW"));
            }
            if (email.equals("multi@legacy.test")) {
                // CASHIER + ACCOUNTANT: the employee records came from ACCOUNTANT alone; CASHIER still gives the loyalty views
                expected.removeAll(Set.of("EMPLOYEE_VIEW", "HR_EMPLOYEES_VIEW", "HR_EMPLOYEES_SALARY_VIEW"));
            }
            assertTrue(after.get(email).containsAll(expected), email + " lost: " + diff(expected, after.get(email)));
            for (String retired : RolesPermissionsMigrationsIntegrationTest.RETIRED) {
                assertFalse(after.get(email).contains(retired), email + " still holds the retired " + retired);
            }
        }
        // the narrowing is deliberate and limited to SYSTEM_ADMIN
        String sa = singleSystemAdminEmail();
        assertEquals(Set.of("USERS_MANAGE", "ROLE_MANAGE", "STORE_MANAGE", "SETTINGS_MANAGE", "DEVICE_TERMINATE", "DEVICE_TERMINATE_ALL",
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
                "SETTINGS_COMPANY_DEFAULTS_MANAGE", "SETTINGS_LIMITS_MANAGE",
                // V198: USERS_MANAGE and ROLE_MANAGE became the user and role rights (never the employee ones, never ROLES_GRANT_ALL)
                "USERS_VIEW", "USERS_CREATE", "USERS_STATUS_MANAGE", "USERS_ROLE_ASSIGN", "USERS_PERMISSIONS_MANAGE", "USERS_STORES_MANAGE",
                "HR_POSITIONS_MANAGE", "HR_DEPARTMENTS_MANAGE", "ROLES_VIEW", "ROLES_PERMISSIONS_EDIT", "ROLES_AUDIT_VIEW", "ROLES_CATALOG_VIEW",
                // V199: the Top Management scope
                "SYSTEM_GLOBAL_ACCESS",
                // V207
                "ROLES_CREATE", "ROLES_GRANT_ALL"), after.get(sa));
        // nothing but the ADMIN holder's role changed in user_roles
        assertEquals(userRolesBefore, count("select count(*) from user_roles ur join users u on u.id = ur.user_id where u.email <> 'admin@legacy.test'"));
        assertEquals(List.of("CASHIER", "ACCOUNTANT").stream().sorted().toList(), rolesOf("multi@legacy.test"));
        // the seeded system administrator still on the documented password is disabled (V171) and its sessions are ended
        assertEquals(0, count("select active from users where email = 'system.admin@kaknnea.local'"));
        assertTrue(count("select token_version from users where email = 'system.admin@kaknnea.local'") >= 1);
        // other accounts are untouched by V171
        assertEquals(1, count("select active from users where email = 'owner@kaknnea.local'"));
        // the hand-made ADMIN role is gone and its holder keeps an account with an administrative role instead of none
        assertEquals(0, count("select count(*) from roles where name = 'ADMIN'"));
        assertEquals(List.of("SYSTEM_ADMIN"), rolesOf("admin@legacy.test"));
        // no user was lost
        assertEquals(count("select count(*) from users"), count("select count(distinct user_id) from user_roles") + usersWithoutRole());
    }

    private int usersWithoutRole() throws SQLException {
        return count("select count(*) from users u where not exists (select 1 from user_roles ur where ur.user_id = u.id)");
    }

    private String singleSystemAdminEmail() throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement();
                ResultSet rs = s.executeQuery("select u.email from users u join user_roles ur on ur.user_id = u.id join roles r on r.id = ur.role_id "
                        + "where r.name = 'SYSTEM_ADMIN' and u.email <> 'admin@legacy.test' limit 1")) {
            rs.next();
            return rs.getString(1);
        }
    }

    private static Set<String> diff(Set<String> a, Set<String> b) {
        Set<String> d = new TreeSet<>(a);
        d.removeAll(b);
        return d;
    }

    @Test
    void aSeededSystemAdminWhosePasswordWasChangedStaysActive() throws Exception {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement st = c.createStatement()) {
            st.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            st.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("170").migrate();
        exec("UPDATE users SET password_hash = '$2a$10$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ0123' WHERE email = 'system.admin@kaknnea.local'");
        flyway(null).migrate();
        assertEquals(1, count("select active from users where email = 'system.admin@kaknnea.local'"));
        assertEquals(0, count("select token_version from users where email = 'system.admin@kaknnea.local'"));
    }

    /** V172 seeds cash_out_limit (KHR 400000, USD 100, other 100) and V174 refund_approval_limit (KHR 200000, USD 50, other 50) from the store's currency; the discount limit stays 10. */
    @Test
    void theCashOutLimitIsSeededFromTheStoreCurrency() throws Exception {
        // currency, cash-out limit (V172), refund limit (V174)
        String[][] cases = {{"KHR", "400000.00", "200000.00"}, {"khr ", "400000.00", "200000.00"}, {"USD", "100.00", "50.00"},
                {"EUR", "100.00", "50.00"}, {"THB", "100.00", "50.00"}};
        for (String[] c : cases) {
            try (Connection conn = DriverManager.getConnection(adminUrl, user, password); Statement st = conn.createStatement()) {
                st.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
                st.execute("CREATE DATABASE " + FIXTURE_DB);
            } catch (SQLException e) {
                Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
            }
            flyway("171").migrate();
            assertTrue(count("select count(*) from business_settings") >= 1, "the migrations seed a settings row");
            exec("UPDATE business_settings SET currency = '" + c[0] + "'");
            flyway(null).migrate();
            try (Connection conn = fixture(); Statement st = conn.createStatement();
                    ResultSet rs = st.executeQuery("select cash_out_limit, discount_limit_percent, refund_approval_limit from business_settings")) {
                int rows = 0;
                while (rs.next()) {
                    rows++;
                    assertEquals(0, new java.math.BigDecimal(c[1]).compareTo(rs.getBigDecimal(1)), "cash_out_limit for currency '" + c[0] + "'");
                    assertEquals(0, new java.math.BigDecimal("10").compareTo(rs.getBigDecimal(2)));
                    assertEquals(0, new java.math.BigDecimal(c[2]).compareTo(rs.getBigDecimal(3)), "refund_approval_limit (V174) for currency '" + c[0] + "'");
                }
                assertTrue(rows >= 1);
            }
        }
    }

    @Test
    void theSeedScriptsAreIdempotent() throws Exception {
        legacyUsersKeepEquivalentAccessAfterTheRolesRelease();
        int perms = count("select count(*) from permissions");
        int grants = count("select count(*) from role_permissions");
        Path dir = Path.of("src/main/resources/db/migration");
        // V207 and V208 last: V165 and V187 grant what they took back or narrowed, so the seeds' end state is only stable with them
        for (String f : new String[] {"V164__roles_permission_catalog.sql", "V165__roles_permission_matrix.sql",
                "V187__seed_device_terminate_perms.sql", "V207__infrastructure_permissions_system_admin_only.sql", "V208__restore_device_terminate.sql"}) {
            exec(Files.readString(dir.resolve(f)));
        }
        assertEquals(perms, count("select count(*) from permissions"));
        assertEquals(grants, count("select count(*) from role_permissions"));
    }
}
