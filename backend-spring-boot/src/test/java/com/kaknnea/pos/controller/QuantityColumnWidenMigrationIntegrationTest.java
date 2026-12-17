package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.FlywayException;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * V160 (widen the 13 quantity columns) against a fixture schema that holds LEGACY data. The real Flyway runs the real
 * migration files against a SEPARATE scratch database ({@value #FIXTURE_DB}) that this class creates and drops on the
 * disposable test server: V1..V159 first (the legacy {@code DECIMAL(18,2)} schema), then rows are planted (including the
 * widest legacy value, a negative movement and NULLs), then V160 runs. The tests show that
 * <ul>
 *   <li>every value survives numerically and the 13 columns get exactly the approved types, in strict and in non-strict
 *       {@code sql_mode};</li>
 *   <li>indexes and foreign keys of the six tables are unchanged;</li>
 *   <li>a half-widened schema resumes, an already-widened schema is a no-op, and a mixed table or a trigger is refused
 *       BEFORE any table is widened, with a message that names the problem, in both modes;</li>
 *   <li>a refused run can be retried after the cause is fixed and {@code flyway repair}.</li>
 * </ul>
 * Nothing here touches the main test schema, and it needs no Spring context. It refuses to run unless
 * {@link DisposableTestEndpoint#verifyEnvironment()} accepts TEST_DB_HOST / TEST_DB_PORT / TEST_DB_USER /
 * TEST_DB_PASSWORD (loopback only, never port 3306 or 3310, explicit non-placeholder credentials). The test user must be
 * allowed to create databases named like the fixture (on the throw-away container:
 * {@code GRANT ALL ON `kaknnea\_pos\_migration\_fixture%`.*}); if it is not allowed the test is SKIPPED and says why.
 */
class QuantityColumnWidenMigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_v160";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC";
    private static final String STRICT = "SET SESSION sql_mode='STRICT_ALL_TABLES,NO_ENGINE_SUBSTITUTION'";
    private static final String NON_STRICT = "SET SESSION sql_mode=''";

    /** table.column -> {legacy type, target type} for the 13 approved columns. */
    private static final Map<String, String> TARGET_TYPES = new LinkedHashMap<>();
    static {
        for (String c : new String[] {"delivery_note_lines.quantity", "kitchen_ticket_lines.quantity", "sale_lines.quantity",
                "sale_lines.refunded_quantity", "sale_lines.delivered_quantity", "sale_lines.stock_deducted_quantity"}) {
            TARGET_TYPES.put(c, "decimal(22,3)");
        }
        for (String c : new String[] {"stock_items.quantity", "stock_movements.quantity", "inventory_snapshots.quantity",
                "inventory_snapshots.counted_quantity", "inventory_snapshots.variance_quantity",
                "inventory_snapshots.expected_at_count", "inventory_snapshots.applied_variance"}) {
            TARGET_TYPES.put(c, "decimal(22,6)");
        }
    }

    private static String adminUrl;
    private static String fixtureUrl;
    private static String user;
    private static String password;

    @BeforeAll
    static void guard() {
        Assumptions.assumeTrue(System.getenv("TEST_DB_PORT") != null,
                "no disposable test server configured (TEST_DB_* not set): the V160 data test is skipped");
        String endpoint = DisposableTestEndpoint.verifyEnvironment(); // throws (fails closed) for anything but the safe setup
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

    /** A fresh scratch schema at V159: the legacy shape, exactly as a production database would be before V160. */
    @BeforeEach
    void freshLegacyFixture() throws Exception {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("the test user may not create the scratch database " + FIXTURE_DB + " (" + e.getErrorCode()
                    + "); grant it on the disposable server to run this test");
        }
        flyway(159, STRICT).migrate();
        for (String col : TARGET_TYPES.keySet()) {
            assertEquals("decimal(18,2)", columnType(col), "fixture must start with the legacy type: " + col);
        }
    }

    private Flyway flyway(int target, String initSql) {
        return Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration")
                .target(String.valueOf(target)).initSql(initSql).load();
    }

    // ── fixture helpers ─────────────────────────────────────────────────────────

    private Connection fixture() throws SQLException {
        return DriverManager.getConnection(fixtureUrl, user, password);
    }

    private String columnType(String tableDotColumn) throws SQLException {
        String[] parts = tableDotColumn.split("\\.");
        try (Connection c = fixture(); PreparedStatement ps = c.prepareStatement(
                "select column_type from information_schema.columns where table_schema = database() and table_name = ? and column_name = ?")) {
            ps.setString(1, parts[0]);
            ps.setString(2, parts[1]);
            try (ResultSet rs = ps.executeQuery()) {
                return rs.next() ? rs.getString(1) : null;
            }
        }
    }

    private void exec(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute(sql);
        }
    }

    /**
     * Plants legacy rows (ids from 9001 so they cannot collide with rows the migrations seed). Parent rows are not created, so foreign-key checks are switched off
     * for THIS seeding session only; a rebuild with COPY does not re-validate existing rows (probed on this server).
     */
    private void plantLegacyRows() throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute("SET FOREIGN_KEY_CHECKS = 0");
            s.execute("INSERT INTO stock_items (product_id, store_id, quantity) VALUES (9001, 9001, 9999999999999999.99), (9002, 9001, 0.01)");
            s.execute("INSERT INTO stock_movements (product_id, store_id, movement_type, quantity) VALUES "
                    + "(9001, 9001, 'STOCK_IN', 12.34), (9001, 9001, 'SALE', -0.01), (9002, 9001, 'STOCK_IN', 9999999999999999.99)");
            s.execute("INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity, counted_quantity, "
                    + "variance_quantity, expected_at_count, applied_variance) VALUES "
                    + "('2031-01-01', 9001, 9001, 5.50, 7.25, 1.75, 5.50, 1.75), ('2031-01-02', 9001, 9001, 0.00, NULL, NULL, NULL, NULL)");
            s.execute("INSERT INTO sale_lines (sale_id, product_id, quantity, unit_price, line_total, tax_rate, refunded_quantity, "
                    + "delivered_quantity, stock_deducted_quantity) VALUES (1, 1, 3.00, 1, 3, 0, 1.00, 2.00, 3.00), "
                    + "(1, 2, 9999999999999999.99, 1, 1, 0, 0.01, 0.02, 9999999999999999.99)");
            s.execute("INSERT INTO delivery_note_lines (delivery_note_id, sale_line_id, quantity) VALUES (1, 1, 2.50), (1, 2, 0.01)");
            s.execute("INSERT INTO kitchen_ticket_lines (kitchen_ticket_id, product_id, quantity) VALUES (1, 1, 4.00), (1, 2, 0.50)");
        }
    }

    /** Every quantity of the 13 columns, read as exact decimals in primary-key order. */
    private Map<String, List<BigDecimal>> snapshotValues() throws SQLException {
        Map<String, List<BigDecimal>> out = new LinkedHashMap<>();
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            for (String tc : TARGET_TYPES.keySet()) {
                String[] parts = tc.split("\\.");
                List<BigDecimal> values = new ArrayList<>();
                try (ResultSet rs = s.executeQuery("select " + parts[1] + " from " + parts[0] + " order by id")) {
                    while (rs.next()) {
                        values.add(rs.getBigDecimal(1));
                    }
                }
                out.put(tc, values);
            }
        }
        return out;
    }

    private static void assertSameNumbers(Map<String, List<BigDecimal>> before, Map<String, List<BigDecimal>> after) {
        assertEquals(before.keySet(), after.keySet());
        for (String key : before.keySet()) {
            List<BigDecimal> b = before.get(key);
            List<BigDecimal> a = after.get(key);
            assertEquals(b.size(), a.size(), "row count of " + key);
            for (int i = 0; i < b.size(); i++) {
                if (b.get(i) == null) {
                    assertNull(a.get(i), key + " row " + i + " stays NULL");
                } else {
                    assertNotNull(a.get(i), key + " row " + i);
                    assertEquals(0, b.get(i).compareTo(a.get(i)), key + " row " + i + ": " + b.get(i) + " became " + a.get(i));
                }
            }
        }
    }

    /** Index and foreign-key definitions of the six tables, as comparable text lines. */
    private TreeSet<String> structure() throws SQLException {
        TreeSet<String> out = new TreeSet<>();
        String tables = "('delivery_note_lines','kitchen_ticket_lines','inventory_snapshots','stock_items','sale_lines','stock_movements')";
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            try (ResultSet rs = s.executeQuery("select 'IDX', table_name, index_name, seq_in_index, column_name, non_unique, index_type "
                    + "from information_schema.statistics where table_schema = database() and table_name in " + tables)) {
                while (rs.next()) {
                    out.add(String.join("|", rs.getString(1), rs.getString(2), rs.getString(3), rs.getString(4), rs.getString(5),
                            rs.getString(6), rs.getString(7)));
                }
            }
            try (ResultSet rs = s.executeQuery("select 'FK', k.table_name, k.constraint_name, k.ordinal_position, k.column_name, "
                    + "k.referenced_table_name, k.referenced_column_name, r.update_rule, r.delete_rule "
                    + "from information_schema.key_column_usage k join information_schema.referential_constraints r "
                    + "on r.constraint_schema = k.constraint_schema and r.constraint_name = k.constraint_name "
                    + "where k.table_schema = database() and (k.table_name in " + tables + " or k.referenced_table_name in " + tables + ")")) {
                while (rs.next()) {
                    StringBuilder sb = new StringBuilder();
                    for (int i = 1; i <= 9; i++) {
                        sb.append(rs.getString(i)).append('|');
                    }
                    out.add(sb.toString());
                }
            }
        }
        return out;
    }

    private void assertAllTarget() throws SQLException {
        for (Map.Entry<String, String> e : TARGET_TYPES.entrySet()) {
            assertEquals(e.getValue(), columnType(e.getKey()), e.getKey());
        }
    }

    private void assertAllLegacy() throws SQLException {
        for (String col : TARGET_TYPES.keySet()) {
            assertEquals("decimal(18,2)", columnType(col), col + " must be untouched");
        }
    }

    private void widenByHand(String table) throws SQLException {
        // what a half-finished earlier run would have left behind
        switch (table) {
            case "stock_items" -> exec("ALTER TABLE stock_items MODIFY quantity DECIMAL(22,6) NOT NULL DEFAULT 0");
            case "kitchen_ticket_lines" -> exec("ALTER TABLE kitchen_ticket_lines MODIFY quantity DECIMAL(22,3) NOT NULL");
            default -> throw new IllegalArgumentException(table);
        }
    }

    // ── the happy path, in both sql_modes ───────────────────────────────────────

    private void legacyDataSurvives(String mode) throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        TreeSet<String> structureBefore = structure();

        flyway(160, mode).migrate();

        assertAllTarget();
        assertSameNumbers(before, snapshotValues());
        assertEquals(structureBefore, structure(), "indexes and foreign keys must be exactly as before");
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(
                "select success from flyway_schema_history where version = '160'")) {
            assertTrue(rs.next() && rs.getBoolean(1), "V160 recorded as successful");
        }
    }

    @Test
    void legacyRowsSurviveTheWidening_underStrictSqlMode() throws Exception {
        legacyDataSurvives(STRICT);
    }

    @Test
    void legacyRowsSurviveTheWidening_underNonStrictSqlMode() throws Exception {
        legacyDataSurvives(NON_STRICT);
    }

    @Test
    void theWidestLegacyValueStillFitsAfterwards_andANewSixDecimalValueIsStoredExactly() throws Exception {
        plantLegacyRows();
        flyway(160, STRICT).migrate();
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute("SET FOREIGN_KEY_CHECKS = 0"); // the parent rows are not planted (seeding session only)
            s.execute("INSERT INTO stock_items (product_id, store_id, quantity) VALUES (9003, 9001, 1234567.123456)");
        }
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(
                "select quantity from stock_items where product_id = 9003")) {
            assertTrue(rs.next());
            assertEquals(0, rs.getBigDecimal(1).compareTo(new BigDecimal("1234567.123456")));
        }
    }

    // ── resume and no-op ────────────────────────────────────────────────────────

    @Test
    void aSchemaWhereOneTableIsAlreadyWidenedResumes() throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        widenByHand("stock_items");
        assertEquals("decimal(22,6)", columnType("stock_items.quantity"));
        assertEquals("decimal(18,2)", columnType("sale_lines.quantity"));

        flyway(160, STRICT).migrate();

        assertAllTarget();
        assertSameNumbers(before, snapshotValues());
    }

    @Test
    void aSchemaWhereEveryColumnIsAlreadyWidenedIsANoOpThatSucceeds() throws Exception {
        for (Map.Entry<String, String> e : TARGET_TYPES.entrySet()) {
            String[] parts = e.getKey().split("\\.");
            boolean nullable = parts[1].equals("counted_quantity") || parts[1].equals("variance_quantity")
                    || parts[1].equals("expected_at_count") || parts[1].equals("applied_variance");
            boolean zeroDefault = parts[1].equals("refunded_quantity") || parts[1].equals("delivered_quantity")
                    || parts[1].equals("stock_deducted_quantity") || e.getKey().equals("stock_items.quantity");
            exec("ALTER TABLE " + parts[0] + " MODIFY " + parts[1] + " " + e.getValue().toUpperCase()
                    + (nullable ? " NULL" : " NOT NULL") + (zeroDefault ? " DEFAULT 0" : ""));
        }
        assertAllTarget();
        flyway(160, STRICT).migrate();
        assertAllTarget();
    }

    // ── refusals: nothing may be widened ────────────────────────────────────────

    private void mixedTableIsRefused(String mode) throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        // inventory_snapshots now has a legacy column and a target column: someone changed it by hand
        exec("ALTER TABLE inventory_snapshots MODIFY counted_quantity DECIMAL(22,6) NULL");

        FlywayException e = assertThrows(FlywayException.class, () -> flyway(160, mode).migrate());
        String message = String.valueOf(e.getMessage()) + " " + (e.getCause() == null ? "" : e.getCause().getMessage());
        assertTrue(message.contains("inventory_snapshots"), "the refusal names the table, but was: " + message);

        // nothing else was widened and no data changed
        for (String col : TARGET_TYPES.keySet()) {
            String expected = col.equals("inventory_snapshots.counted_quantity") ? "decimal(22,6)" : "decimal(18,2)";
            assertEquals(expected, columnType(col), col);
        }
        assertSameNumbers(before, snapshotValues());
    }

    @Test
    void aMixedTableIsRefusedBeforeAnythingIsWidened_underStrictSqlMode() throws Exception {
        mixedTableIsRefused(STRICT);
    }

    @Test
    void aMixedTableIsRefusedBeforeAnythingIsWidened_underNonStrictSqlMode() throws Exception {
        mixedTableIsRefused(NON_STRICT);
    }

    @Test
    void aTriggerOnOneOfTheTablesIsRefusedBeforeAnythingIsWidened() throws Exception {
        plantLegacyRows();
        try {
            exec("CREATE TRIGGER trg_sale_lines_probe BEFORE INSERT ON sale_lines FOR EACH ROW SET NEW.tax_rate = NEW.tax_rate");
        } catch (SQLException e) {
            // 1419: binary logging is on and the user has no SUPER privilege (set log_bin_trust_function_creators on the
            // throw-away server to run this case)
            Assumptions.abort("cannot create a trigger on the disposable server (" + e.getErrorCode() + "): " + e.getMessage());
        }

        FlywayException e = assertThrows(FlywayException.class, () -> flyway(160, STRICT).migrate());
        String message = String.valueOf(e.getMessage()) + " " + (e.getCause() == null ? "" : e.getCause().getMessage());
        assertTrue(message.toLowerCase().contains("trigger"), "the refusal mentions the trigger, but was: " + message);
        assertAllLegacy();
    }

    @Test
    void aRefusedRunCanBeRetriedAfterTheCauseIsFixedAndFlywayRepair() throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        exec("ALTER TABLE inventory_snapshots MODIFY counted_quantity DECIMAL(22,6) NULL");
        assertThrows(FlywayException.class, () -> flyway(160, STRICT).migrate());

        // fix the cause (put the hand-made change back), clear the failed history row, run again
        exec("ALTER TABLE inventory_snapshots MODIFY counted_quantity DECIMAL(18,2) NULL");
        Flyway retry = flyway(160, STRICT);
        retry.repair();
        retry.migrate();

        assertAllTarget();
        assertSameNumbers(before, snapshotValues());
    }
}
