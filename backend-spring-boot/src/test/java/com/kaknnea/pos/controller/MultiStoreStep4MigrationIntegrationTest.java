package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/**
 * V176 (held tickets per store) against a LEGACY database: V1..V175 are migrated into a scratch schema, tickets and predefined slots
 * are planted, then V176 runs. A ticket with a shift gets the shift's store (or its register's); with no shift it gets the only
 * store of a one-store shop, else stays NULL; voided tickets keep their store; a free-text slot store that names a store id becomes
 * that store, the rest are NULL (or the only store), and the old text is kept. Needs the disposable server; skipped otherwise.
 */
class MultiStoreStep4MigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_step4";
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
        adminUrl = "jdbc:mysql://" + endpoint + "/" + PARAMS; // (no database: it may not exist yet on a fresh server)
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

    private Long one(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            rs.next();
            long v = rs.getLong(1);
            return rs.wasNull() ? null : v;
        }
    }

    private void freshDatabaseAt175() throws SQLException {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("175").migrate();
    }

    /** Runs an INSERT and returns its generated id (each call has its own connection, so no session variables). */
    private long insert(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.executeUpdate(sql, Statement.RETURN_GENERATED_KEYS);
            try (ResultSet rs = s.getGeneratedKeys()) {
                rs.next();
                return rs.getLong(1);
            }
        }
    }

    private long shift(String storeId, String registerId) throws SQLException {
        return insert("INSERT INTO shifts (opened_by, status, opening_cash, store_id, register_id, opened_at) SELECT id, 'CLOSED', 0, " + storeId + ", "
                + registerId + ", NOW() FROM users ORDER BY id LIMIT 1");
    }

    private long sale(String status, String shiftId) throws SQLException {
        return insert("INSERT INTO sales (status, shift_id, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount, created_at) "
                + "VALUES ('" + status + "', " + shiftId + ", 1, 0, 0, 0, 1, 1, 0, 0, NOW())");
    }

    @Test
    void withTwoStores_aTicketGetsItsShiftsStore_andTheRestStayUnassigned() throws Exception {
        freshDatabaseAt175();
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Branch', NOW(), NOW())");
        Long main = one("SELECT MIN(id) FROM stores");
        Long branch = one("SELECT MAX(id) FROM stores");
        exec("INSERT INTO registers (store_id, code, name, active) VALUES (" + branch + ", 'R2', 'Branch till', 1)");
        Long register = one("SELECT MAX(id) FROM registers");
        long shMain = shift(String.valueOf(main), "NULL");
        long shBranch = shift(String.valueOf(branch), "NULL");
        long shRegisterOnly = shift("NULL", String.valueOf(register));
        long held1 = sale("HOLD", String.valueOf(shMain));
        long voided2 = sale("VOID", String.valueOf(shBranch));
        long viaRegister3 = sale("HOLD", String.valueOf(shRegisterOnly));
        long noShift4 = sale("HOLD", "NULL");
        long paid5 = sale("PAID", String.valueOf(shBranch));
        exec("INSERT INTO predefined_tickets (store_id, terminal_id, name, sort_order, active, created_at) VALUES "
                + "('" + branch + "', NULL, 'numeric', 1, 1, NOW()), ('main', NULL, 'text', 2, 1, NOW()), (' " + main + " ', 'T1', 'padded', 3, 1, NOW())");

        flyway(null).migrate();

        assertEquals(main, one("SELECT store_id FROM sales WHERE id = " + held1 + ""), "a held ticket gets its shift's store");
        assertEquals(branch, one("SELECT store_id FROM sales WHERE id = " + voided2 + ""), "a voided ticket keeps its store");
        assertEquals(branch, one("SELECT store_id FROM sales WHERE id = " + viaRegister3 + ""), "a shift with no store uses its register's store");
        assertNull(one("SELECT store_id FROM sales WHERE id = " + noShift4 + ""), "no shift and two stores: left unassigned");
        assertEquals(branch, one("SELECT store_id FROM sales WHERE id = " + paid5 + ""));
        assertEquals(branch, one("SELECT store_id FROM predefined_tickets WHERE name = 'numeric'"));
        assertNull(one("SELECT store_id FROM predefined_tickets WHERE name = 'text'"), "free text that names no store stays unassigned");
        assertEquals(main, one("SELECT store_id FROM predefined_tickets WHERE name = 'padded'"));
        assertEquals(1L, one("SELECT COUNT(*) FROM predefined_tickets WHERE name = 'text' AND legacy_store_label = 'main'"), "the old text is kept");
        // a real foreign key now
        assertEquals(1L, one("SELECT COUNT(*) FROM information_schema.KEY_COLUMN_USAGE WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'predefined_tickets' "
                + "AND COLUMN_NAME = 'store_id' AND REFERENCED_TABLE_NAME = 'stores'"));
        assertEquals(1L, one("SELECT COUNT(*) FROM information_schema.KEY_COLUMN_USAGE WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' "
                + "AND COLUMN_NAME = 'store_id' AND REFERENCED_TABLE_NAME = 'stores'"));
        // a second run has nothing left to do
        flyway(null).migrate();
    }

    @Test
    void inAOneStoreShop_everythingIsAssignedToTheOnlyStore() throws Exception {
        freshDatabaseAt175();
        Long only = one("SELECT id FROM stores");
        assertEquals(1L, one("SELECT COUNT(*) FROM stores"));
        long sh = shift(String.valueOf(only), "NULL");
        long withShift = sale("HOLD", String.valueOf(sh));
        long noShift = sale("HOLD", "NULL");
        exec("INSERT INTO predefined_tickets (store_id, terminal_id, name, sort_order, active, created_at) VALUES ('default', NULL, 'text', 1, 1, NOW())");

        flyway(null).migrate();

        assertEquals(only, one("SELECT store_id FROM sales WHERE id = " + withShift + ""));
        assertEquals(only, one("SELECT store_id FROM sales WHERE id = " + noShift + ""), "the only store, so the shop sees every ticket as before");
        assertEquals(only, one("SELECT store_id FROM predefined_tickets WHERE name = 'text'"));
        assertEquals(0L, one("SELECT COUNT(*) FROM sales WHERE store_id IS NULL"));
    }
}
