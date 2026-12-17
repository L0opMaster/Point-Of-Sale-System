package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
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
            assertTrue(after.get(email).containsAll(before.get(email)), email + " lost: " + diff(before.get(email), after.get(email)));
        }
        // the narrowing is deliberate and limited to SYSTEM_ADMIN
        String sa = singleSystemAdminEmail();
        assertEquals(Set.of("USERS_MANAGE", "ROLE_MANAGE", "STORE_MANAGE", "SETTINGS_MANAGE"), after.get(sa));
        // nothing but the ADMIN holder's role changed in user_roles
        assertEquals(userRolesBefore, count("select count(*) from user_roles ur join users u on u.id = ur.user_id where u.email <> 'admin@legacy.test'"));
        assertEquals(List.of("CASHIER", "ACCOUNTANT").stream().sorted().toList(), rolesOf("multi@legacy.test"));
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
    void theSeedScriptsAreIdempotent() throws Exception {
        legacyUsersKeepEquivalentAccessAfterTheRolesRelease();
        int perms = count("select count(*) from permissions");
        int grants = count("select count(*) from role_permissions");
        Path dir = Path.of("src/main/resources/db/migration");
        for (String f : new String[] {"V164__roles_permission_catalog.sql", "V165__roles_permission_matrix.sql"}) {
            exec(Files.readString(dir.resolve(f)));
        }
        assertEquals(perms, count("select count(*) from permissions"));
        assertEquals(grants, count("select count(*) from role_permissions"));
    }
}
