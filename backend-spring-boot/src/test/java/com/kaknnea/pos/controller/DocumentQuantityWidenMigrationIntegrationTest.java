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
 * V161 (widen the 16 document quantity columns to DECIMAL(22,3)) against a fixture schema that holds LEGACY data. The real
 * Flyway runs the real migration files against a SEPARATE scratch database ({@value #FIXTURE_DB}) that this class creates and
 * drops on the disposable test server: V1..V160 first (the legacy {@code DECIMAL(18,2)} document schema), then rows are
 * planted (including the widest legacy value and a default-zero column), then V161 runs. The tests show that
 * <ul>
 *   <li>every value survives numerically and the 16 columns get exactly the approved type, in strict and non-strict
 *       {@code sql_mode}, and a 3-decimal value is stored exactly afterwards;</li>
 *   <li>indexes and foreign keys of the twelve tables are unchanged;</li>
 *   <li>a half-widened schema resumes, an already-widened schema is a no-op, and a mixed table or a trigger is refused
 *       BEFORE any table is widened, with a message that names the problem;</li>
 *   <li>a refused run can be retried after the cause is fixed and {@code flyway repair}.</li>
 * </ul>
 * Same guards and prerequisites as {@code QuantityColumnWidenMigrationIntegrationTest}: loopback disposable server only,
 * explicit non-placeholder credentials, the user may create databases named like the fixture, and the case that creates a
 * trigger needs {@code log_bin_trust_function_creators} on the throw-away server (otherwise it is skipped, not failed).
 */
class DocumentQuantityWidenMigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_v161";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC";
    private static final String STRICT = "SET SESSION sql_mode='STRICT_ALL_TABLES,NO_ENGINE_SUBSTITUTION'";
    private static final String NON_STRICT = "SET SESSION sql_mode=''";

    /** table.column -> target type for the 16 approved columns (legacy is decimal(18,2) for all of them). */
    private static final Map<String, String> TARGET_TYPES = new LinkedHashMap<>();
    static {
        for (String c : new String[] {"production_recipes.output_quantity", "production_recipe_lines.component_quantity",
                "product_bundle_components.component_quantity", "purchase_rfq_lines.requested_quantity",
                "production_orders.planned_quantity", "production_orders.produced_quantity", "production_orders.waste_quantity",
                "production_order_lines.planned_quantity", "production_order_lines.consumed_quantity",
                "supplier_invoice_lines.quantity", "purchase_return_lines.quantity", "goods_receipt_lines.received_quantity",
                "purchase_order_lines.ordered_quantity", "purchase_order_lines.received_quantity", "stock_transfer_lines.quantity",
                "purchase_lines.quantity"}) {
            TARGET_TYPES.put(c, "decimal(22,3)");
        }
    }

    private static String adminUrl;
    private static String fixtureUrl;
    private static String user;
    private static String password;

    @BeforeAll
    static void guard() {
        Assumptions.assumeTrue(System.getenv("TEST_DB_PORT") != null,
                "no disposable test server configured (TEST_DB_* not set): the V161 data test is skipped");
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

    /** A fresh scratch schema at V160: the legacy shape, exactly as a production database would be before V161. */
    @BeforeEach
    void freshLegacyFixture() throws Exception {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("the test user may not create the scratch database " + FIXTURE_DB + " (" + e.getErrorCode()
                    + "); grant it on the disposable server to run this test");
        }
        flyway(160, STRICT).migrate();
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
        try (Connection c = fixture(); Statement st = c.createStatement()) {
            st.execute("SET FOREIGN_KEY_CHECKS = 0");
            st.execute("INSERT INTO production_recipes (name, output_product_id, output_quantity) VALUES ('R1', 9001, 10.00), ('R2', 9002, 9999999999999999.99)");
            st.execute("INSERT INTO production_recipe_lines (recipe_id, component_product_id, component_quantity) VALUES (9001, 9001, 5.00), (9001, 9002, 0.01)");
            st.execute("INSERT INTO product_bundle_components (bundle_product_id, component_product_id, component_quantity, created_at) VALUES (9001, 9002, 2.50, NOW())");
            st.execute("INSERT INTO purchase_rfq_lines (purchase_rfq_id, product_id, requested_quantity) VALUES (9001, 9001, 12.34)");
            st.execute("INSERT INTO production_orders (recipe_id, store_id, status, planned_quantity, produced_quantity, waste_quantity) VALUES "
                    + "(9001, 9001, 'COMPLETED', 10.00, 9.50, 0.50), (9001, 9001, 'DRAFT', 9999999999999999.99, 0.00, 0.00)");
            st.execute("INSERT INTO production_order_lines (production_order_id, component_product_id, planned_quantity, consumed_quantity) VALUES (9001, 9001, 5.00, 4.75)");
            st.execute("INSERT INTO supplier_invoice_lines (supplier_invoice_id, product_id, quantity, unit_cost, line_total, created_at) VALUES (9001, 9001, 7.25, 1, 7.25, NOW())");
            st.execute("INSERT INTO purchase_return_lines (purchase_return_id, product_id, quantity, unit_cost, line_total, created_at) VALUES (9001, 9001, 1.50, 1, 1.50, NOW())");
            st.execute("INSERT INTO goods_receipt_lines (goods_receipt_id, purchase_order_line_id, product_id, received_quantity, unit_cost, line_total, created_at) VALUES (9001, 9001, 9001, 3.33, 1, 3.33, NOW())");
            st.execute("INSERT INTO purchase_order_lines (purchase_order_id, product_id, ordered_quantity, received_quantity, unit_cost, line_total, created_at) VALUES "
                    + "(9001, 9001, 20.00, 3.33, 1, 20, NOW()), (9001, 9002, 9999999999999999.99, 0.01, 1, 1, NOW())");
            st.execute("INSERT INTO stock_transfer_lines (transfer_id, product_id, quantity) VALUES (9001, 9001, 40.00), (9001, 9002, 0.01)");
            st.execute("INSERT INTO purchase_lines (purchase_id, product_id, quantity, unit_cost, line_total) VALUES (9001, 9001, 10.00, 4, 40), (9001, 9002, 9999999999999999.99, 1, 1)");
        }
    }

    /** Every quantity of the 16 columns, read as exact decimals in primary-key order. */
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
        String tables = "('production_recipes','production_recipe_lines','product_bundle_components','purchase_rfq_lines','production_orders','production_order_lines','supplier_invoice_lines','purchase_return_lines','goods_receipt_lines','purchase_order_lines','stock_transfer_lines','purchase_lines')";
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
            case "stock_transfer_lines" -> exec("ALTER TABLE stock_transfer_lines MODIFY quantity DECIMAL(22,3) NOT NULL");
            case "purchase_lines" -> exec("ALTER TABLE purchase_lines MODIFY quantity DECIMAL(22,3) NOT NULL");
            default -> throw new IllegalArgumentException(table);
        }
    }

    // ── the happy path, in both sql_modes ───────────────────────────────────────

    private void legacyDataSurvives(String mode) throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        TreeSet<String> structureBefore = structure();

        flyway(161, mode).migrate();

        assertAllTarget();
        assertSameNumbers(before, snapshotValues());
        assertEquals(structureBefore, structure(), "indexes and foreign keys must be exactly as before");
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(
                "select success from flyway_schema_history where version = '161'")) {
            assertTrue(rs.next() && rs.getBoolean(1), "V161 recorded as successful");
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
    void theWidestLegacyValueStillFitsAfterwards_andANewThreeDecimalValueIsStoredExactly() throws Exception {
        plantLegacyRows();
        flyway(161, STRICT).migrate();
        try (Connection c = fixture(); Statement st = c.createStatement()) {
            st.execute("SET FOREIGN_KEY_CHECKS = 0");
            st.execute("INSERT INTO stock_transfer_lines (transfer_id, product_id, quantity) VALUES (9002, 9003, 1234567.125)");
        }
        try (Connection c = fixture(); Statement st = c.createStatement(); ResultSet rs = st.executeQuery(
                "select quantity from stock_transfer_lines where product_id = 9003")) {
            assertTrue(rs.next());
            assertEquals(0, rs.getBigDecimal(1).compareTo(new BigDecimal("1234567.125")));
        }
    }

    @Test
    void theDefaultsOfTheZeroDefaultColumnsAreKept() throws Exception {
        plantLegacyRows();
        flyway(161, STRICT).migrate();
        try (Connection c = fixture(); Statement st = c.createStatement()) {
            st.execute("SET FOREIGN_KEY_CHECKS = 0");
            st.execute("INSERT INTO purchase_order_lines (purchase_order_id, product_id, ordered_quantity, unit_cost, line_total, created_at) VALUES (9003, 9003, 1.250, 1, 1, NOW())");
            st.execute("INSERT INTO production_orders (recipe_id, store_id, status, planned_quantity, produced_quantity) VALUES (9003, 9003, 'DRAFT', 1.250, 0)");
        }
        try (Connection c = fixture(); Statement st = c.createStatement()) {
            try (ResultSet rs = st.executeQuery("select received_quantity from purchase_order_lines where purchase_order_id = 9003")) {
                assertTrue(rs.next());
                assertEquals(0, rs.getBigDecimal(1).signum(), "received_quantity still defaults to 0");
            }
            try (ResultSet rs = st.executeQuery("select waste_quantity from production_orders where recipe_id = 9003")) {
                assertTrue(rs.next());
                assertEquals(0, rs.getBigDecimal(1).signum(), "waste_quantity still defaults to 0");
            }
        }
    }

    // ── resume and no-op ────────────────────────────────────────────────────────

    @Test
    void aSchemaWhereOneTableIsAlreadyWidenedResumes() throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        widenByHand("stock_transfer_lines");
        assertEquals("decimal(22,3)", columnType("stock_transfer_lines.quantity"));
        assertEquals("decimal(18,2)", columnType("purchase_lines.quantity"));

        flyway(161, STRICT).migrate();

        assertAllTarget();
        assertSameNumbers(before, snapshotValues());
    }

    @Test
    void aSchemaWhereEveryColumnIsAlreadyWidenedIsANoOpThatSucceeds() throws Exception {
        for (Map.Entry<String, String> e : TARGET_TYPES.entrySet()) {
            String[] parts = e.getKey().split("\\.");
            boolean zeroDefault = e.getKey().equals("production_orders.waste_quantity") || e.getKey().equals("purchase_order_lines.received_quantity");
            exec("ALTER TABLE " + parts[0] + " MODIFY " + parts[1] + " DECIMAL(22,3) NOT NULL" + (zeroDefault ? " DEFAULT 0" : ""));
        }
        assertAllTarget();
        flyway(161, STRICT).migrate();
        assertAllTarget();
    }

    // ── refusals: nothing may be widened ────────────────────────────────────────

    private void mixedTableIsRefused(String mode) throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        // production_orders now has a legacy column and a target column: someone changed it by hand
        exec("ALTER TABLE production_orders MODIFY planned_quantity DECIMAL(22,3) NOT NULL");

        FlywayException e = assertThrows(FlywayException.class, () -> flyway(161, mode).migrate());
        String message = String.valueOf(e.getMessage()) + " " + (e.getCause() == null ? "" : e.getCause().getMessage());
        assertTrue(message.contains("production_orders"), "the refusal names the table, but was: " + message);

        // nothing else was widened and no data changed
        for (String col : TARGET_TYPES.keySet()) {
            String expected = col.equals("production_orders.planned_quantity") ? "decimal(22,3)" : "decimal(18,2)";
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
            exec("CREATE TRIGGER trg_purchase_lines_probe BEFORE INSERT ON purchase_lines FOR EACH ROW SET NEW.line_total = NEW.line_total");
        } catch (SQLException e) {
            // 1419: binary logging is on and the user has no SUPER privilege (set log_bin_trust_function_creators on the
            // throw-away server to run this case)
            Assumptions.abort("cannot create a trigger on the disposable server (" + e.getErrorCode() + "): " + e.getMessage());
        }

        FlywayException e = assertThrows(FlywayException.class, () -> flyway(161, STRICT).migrate());
        String message = String.valueOf(e.getMessage()) + " " + (e.getCause() == null ? "" : e.getCause().getMessage());
        assertTrue(message.toLowerCase().contains("trigger"), "the refusal mentions the trigger, but was: " + message);
        assertAllLegacy();
    }

    @Test
    void aRefusedRunCanBeRetriedAfterTheCauseIsFixedAndFlywayRepair() throws Exception {
        plantLegacyRows();
        Map<String, List<BigDecimal>> before = snapshotValues();
        exec("ALTER TABLE production_orders MODIFY planned_quantity DECIMAL(22,3) NOT NULL");
        assertThrows(FlywayException.class, () -> flyway(161, STRICT).migrate());

        // fix the cause (put the hand-made change back), clear the failed history row, run again
        exec("ALTER TABLE production_orders MODIFY planned_quantity DECIMAL(18,2) NOT NULL");
        Flyway retry = flyway(161, STRICT);
        retry.repair();
        retry.migrate();

        assertAllTarget();
        assertSameNumbers(before, snapshotValues());
    }
}
