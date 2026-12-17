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
import java.util.List;
import java.util.regex.Pattern;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/**
 * {@code release-prep/multistore_enforce_readiness_readonly.sql}: SELECT only, runs against the real schema, and reports the users with
 * no store, the 14-day violation counts and the rows with no store. A scratch database on the disposable server; skipped otherwise.
 */
class MultiStoreEnforceReadinessSqlIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_enforce_readiness_fixture";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC&allowMultiQueries=true";
    private static final Path SCRIPT = Path.of("..", "release-prep", "multistore_enforce_readiness_readonly.sql");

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
        adminUrl = "jdbc:mysql://" + endpoint + "/" + PARAMS;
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

    private static List<String> statements() throws Exception {
        StringBuilder sql = new StringBuilder();
        for (String line : Files.readAllLines(SCRIPT)) {
            if (!line.trim().startsWith("--")) {
                sql.append(line).append('\n');
            }
        }
        List<String> out = new ArrayList<>();
        for (String part : sql.toString().split(";")) {
            if (!part.isBlank()) {
                out.add(part.trim());
            }
        }
        return out;
    }

    private long count(Connection c, String sql) throws SQLException {
        try (Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            rs.next();
            return rs.getLong(1);
        }
    }

    @Test
    void theScriptIsSelectOnly_runsOnTheRealSchema_andReportsWhatItShould() throws Exception {
        List<String> statements = statements();
        assertTrue(statements.size() >= 8);
        Pattern write = Pattern.compile("(?is)\\b(insert|update|delete|drop|alter|create|truncate|replace|grant|set)\\b\\s");
        for (String st : statements) {
            assertTrue(st.toLowerCase().startsWith("select"), "not a SELECT: " + st);
            assertFalse(write.matcher(st.replaceAll("(?s)'[^']*'", "''")).find(), "looks like a write: " + st);
        }

        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration").load().migrate();

        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement()) {
            s.execute("INSERT INTO stores (name, created_at, updated_at) VALUES ('Branch', NOW(), NOW())");
            s.execute("INSERT INTO users (email, password_hash, full_name, active, created_at) VALUES ('nostore@t.test', 'x', 'No Store', 1, NOW())");
            s.execute("INSERT INTO user_roles (user_id, role_id) SELECT u.id, r.id FROM users u, roles r WHERE u.email = 'nostore@t.test' AND r.name = 'CASHIER'");
            s.execute("INSERT INTO sales (status, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount, created_at) "
                    + "VALUES ('HOLD', 1, 0, 0, 0, 1, 1, 0, 0, NOW())");
            s.execute("INSERT INTO permission_violations (`rule`, mode, user_email, detail, created_at) VALUES "
                    + "('STORE_SCOPE_VIOLATION', 'AUDIT', 'nostore@t.test', '/api/reports/sales: x', NOW()), "
                    + "('STORE_SCOPE_VIOLATION', 'AUDIT', 'nostore@t.test', '/api/reports/sales: x', NOW()), "
                    + "('STORE_SCOPE_VIOLATION', 'AUDIT', 'old@t.test', 'old', NOW() - INTERVAL 30 DAY), "
                    + "('STORE_FALLBACK_ONLY_STORE', 'NOTICE', 'nostore@t.test', 'one store', NOW())");

            long before = count(c, "SELECT (SELECT COUNT(*) FROM sales) + (SELECT COUNT(*) FROM users) + (SELECT COUNT(*) FROM permission_violations)");
            for (String st : statements) {
                try (ResultSet rs = s.executeQuery(st)) {
                    assertTrue(rs.getMetaData().getColumnCount() >= 1);
                }
            }
            assertEquals(before, count(c, "SELECT (SELECT COUNT(*) FROM sales) + (SELECT COUNT(*) FROM users) + (SELECT COUNT(*) FROM permission_violations)"),
                    "the script changed nothing");

            // 1: the cashier without a store is counted under CASHIER
            try (ResultSet rs = s.executeQuery(statements.get(0))) {
                boolean found = false;
                while (rs.next()) {
                    if ("CASHIER".equals(rs.getString("role"))) {
                        assertTrue(rs.getLong("active_users_without_store") >= 1);
                        found = true;
                    }
                }
                assertTrue(found);
            }
            // 2b: two scope violations and one notice today; the 30-day-old one is outside the window
            try (ResultSet rs = s.executeQuery(statements.get(3))) {
                long scope = 0;
                long notice = 0;
                while (rs.next()) {
                    if ("STORE_SCOPE_VIOLATION".equals(rs.getString("rule"))) {
                        scope += rs.getLong("records");
                    } else {
                        notice += rs.getLong("records");
                    }
                }
                assertEquals(2, scope);
                assertEquals(1, notice);
            }
            // 3: the held ticket with no store
            try (ResultSet rs = s.executeQuery(statements.get(4))) {
                boolean heldCounted = false;
                while (rs.next()) {
                    if (rs.getString(1).startsWith("open held tickets") && rs.getLong(2) >= 1) {
                        heldCounted = true;
                    }
                }
                assertTrue(heldCounted);
            }
        }
    }
}
