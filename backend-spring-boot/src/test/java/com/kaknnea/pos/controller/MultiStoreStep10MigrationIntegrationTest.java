package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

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
 * V180 against a LEGACY database at V179: the delivery note counter starts at the highest number in use; every finance table that cannot
 * derive a store gets a nullable store tag; a ONE-store database tags every existing row with that store (totals do not change), several
 * stores leave the rows company-wide (NULL). Needs the disposable server; skipped otherwise.
 */
class MultiStoreStep10MigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_step10";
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

    private void freshDatabaseAt179() throws SQLException {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("cannot create the scratch database: " + e.getErrorCode());
        }
        flyway("179").migrate();
    }

    /** Runs an INSERT and returns its generated id (each call has its own connection, so no session variables). */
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

    private long table(String number) throws SQLException {
        return insert("INSERT INTO tables (table_number, status, capacity, is_active, created_at, updated_at) VALUES ('" + number + "', 'AVAILABLE', 4, 1, NOW(), NOW())");
    }

    private long reservation(long tableId) throws SQLException {
        return insert("INSERT INTO reservations (table_id, customer_name, customer_phone, reservation_date, reservation_time, guest_count, status, created_at) "
                + "VALUES (" + tableId + ", 'G', '012', CURDATE() + INTERVAL 2 DAY, '18:00:00', 2, 'CONFIRMED', NOW())");
    }

    private boolean fails(String sql) throws SQLException {
        try {
            exec(sql);
            return false;
        } catch (SQLException e) {
            return true;
        }
    }

    private long count(String sql) throws SQLException {
        Long v = one(sql);
        return v == null ? 0 : v;
    }

    private static final String[] TAGGED = {"expenses", "other_incomes", "daily_purchases", "payroll_runs", "employee_expenses", "employee_advances", "customer_adjustments"};

    private long sale() throws SQLException {
        return insert("INSERT INTO sales (status, subtotal, discount_amount, tax_rate, tax_amount, grand_total, total_amount, paid_amount, change_amount, created_at) "
                + "VALUES ('PAID', 1, 0, 0, 0, 1, 1, 1, 0, NOW())");
    }

    private void note(long saleId, String number) throws SQLException {
        exec("INSERT INTO delivery_notes (note_number, sale_id, status, delivery_date, created_at) VALUES ('" + number + "', " + saleId + ", 'DRAFT', CURDATE(), NOW())");
    }

    private long expense() throws SQLException {
        long cat = insert("INSERT INTO expense_categories (name_en, name_km, active, created_at) VALUES ('c', 'c', 1, NOW())");
        return insert("INSERT INTO expenses (expense_date, category_id, description, amount, active, created_at) VALUES (CURDATE(), " + cat + ", 'rent', 50, 1, NOW())");
    }

    @Test
    void theDeliveryNoteCounterStartsAtTheHighestNumberInUse() throws Exception {
        freshDatabaseAt179();
        long s = sale();
        note(s, "DN-00007");
        note(sale(), "DN-00003");
        note(sale(), "legacy-note");
        flyway(null).migrate();
        assertEquals(7, count("SELECT last_number FROM document_counters WHERE prefix = 'DN-' AND doc_type = 'DELIVERY_NOTE'"));
    }

    @Test
    void whenTheHighestIdIsAheadOfTheHighestNumber_theCounterContinuesAfterTheLarger() throws Exception {
        freshDatabaseAt179();
        for (int i = 0; i < 4; i++) {
            note(sale(), "X-" + i); // ids 1..4, no DN- number
        }
        flyway(null).migrate();
        assertEquals(4, count("SELECT last_number FROM document_counters WHERE prefix = 'DN-' AND doc_type = 'DELIVERY_NOTE'"), "the old rule was highest id + 1: nothing may repeat");
    }

    @Test
    void noDeliveryNotesYet_theCounterStartsAtZero() throws Exception {
        freshDatabaseAt179();
        flyway(null).migrate();
        assertEquals(0, count("SELECT last_number FROM document_counters WHERE prefix = 'DN-' AND doc_type = 'DELIVERY_NOTE'"));
    }

    @Test
    void everyFinanceTableThatCannotDeriveAStoreGetsANullableStoreTag() throws Exception {
        freshDatabaseAt179();
        flyway(null).migrate();
        for (String table : TAGGED) {
            assertEquals(1, count("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = '" + table
                    + "' AND column_name = 'store_id' AND is_nullable = 'YES'"), table);
            assertEquals(1, count("SELECT COUNT(*) FROM information_schema.key_column_usage WHERE table_schema = DATABASE() AND table_name = '" + table
                    + "' AND column_name = 'store_id' AND referenced_table_name = 'stores'"), table + " has a foreign key");
        }
    }

    @Test
    void aOneStoreShop_tagsEveryExistingRowWithTheOnlyStore() throws Exception {
        freshDatabaseAt179();
        long main = one("SELECT MIN(id) FROM stores");
        long e = expense();
        flyway(null).migrate();
        assertEquals(main, one("SELECT store_id FROM expenses WHERE id = " + e).longValue());
    }

    @Test
    void severalStores_leaveEveryExistingRowCompanyWide() throws Exception {
        freshDatabaseAt179();
        exec("INSERT INTO stores (name, created_at, updated_at) VALUES ('Branch', NOW(), NOW())");
        long e = expense();
        flyway(null).migrate();
        assertNull(one("SELECT store_id FROM expenses WHERE id = " + e));
    }

    @Test
    void runningTheMigrationsAgainChangesNothing() throws Exception {
        freshDatabaseAt179();
        long e = expense();
        flyway(null).migrate();
        long before = one("SELECT store_id FROM expenses WHERE id = " + e);
        flyway(null).migrate();
        assertEquals(before, one("SELECT store_id FROM expenses WHERE id = " + e).longValue());
    }
}
