package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.ResultSetMetaData;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.FlywayException;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * {@code release-prep/preflight_readonly.sql}, the read-only check an operator runs on a production copy before the
 * V152..V162 block, against a fixture schema at the LEGACY state (Flyway V1..V151, the real migration files, a SEPARATE scratch
 * database on the disposable test server). It shows that
 * <ul>
 *   <li>the file is SELECT-only (no write, no DDL, no SET) and leaves every table byte-for-byte unchanged;</li>
 *   <li>on a clean legacy database it reports no BLOCKER, and the real migration then succeeds;</li>
 *   <li>each condition it calls a BLOCKER is one the real migration really refuses: duplicate inventory snapshots (V155),
 *       duplicate and untrimmed supplier invoice numbers (V158, V159), a hand-changed quantity column (V160), a trigger or a
 *       view over a widened table (V160), a failed Flyway row and objects the block creates already existing;</li>
 *   <li>the V162 impact (fractional quantities in COUNT-group units, open documents) is counted and reported as REVIEW.</li>
 * </ul>
 * Same guards as the other migration tests: loopback disposable server only, explicit credentials, the user may create
 * databases named like the fixture; otherwise the class is skipped, not failed.
 */
class PreflightReadonlySqlIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_preflight_fixture";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC";
    private static final String STRICT = "SET SESSION sql_mode='STRICT_ALL_TABLES,NO_ENGINE_SUBSTITUTION'";
    private static final Path SCRIPT = Path.of("..", "release-prep", "preflight_readonly.sql");

    private static String adminUrl;
    private static String fixtureUrl;
    private static String user;
    private static String password;

    @BeforeAll
    static void guard() {
        Assumptions.assumeTrue(System.getenv("TEST_DB_PORT") != null,
                "no disposable test server configured (TEST_DB_* not set): the preflight test is skipped");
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

    /** A fresh scratch schema at V151: what production is expected to look like before the block. */
    @BeforeEach
    void freshLegacyFixture() throws Exception {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("the test user may not create the scratch database " + FIXTURE_DB + " (" + e.getErrorCode()
                    + "); grant it on the disposable server to run this test");
        }
        flyway(151).migrate();
    }

    private Flyway flyway(int target) {
        return Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration")
                .target(String.valueOf(target)).initSql(STRICT).load();
    }

    private Connection fixture() throws SQLException {
        return DriverManager.getConnection(fixtureUrl, user, password);
    }

    /** Runs statements with foreign keys off, so a legacy row can be planted without building its whole object graph. */
    private void seed(String... statements) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute("SET FOREIGN_KEY_CHECKS = 0");
            for (String sql : statements) {
                s.execute(sql);
            }
        }
    }

    // ── the script ──────────────────────────────────────────────────────────────

    /** The file's statements: comments dropped, split at the statement-ending semicolon. */
    private static List<String> statements() throws Exception {
        StringBuilder sb = new StringBuilder();
        for (String line : Files.readAllLines(SCRIPT)) {
            if (!line.trim().startsWith("--")) {
                sb.append(line).append('\n');
            }
        }
        List<String> out = new ArrayList<>();
        for (String part : sb.toString().split(";\\s*\\n")) {
            String t = part.trim();
            if (t.endsWith(";")) {
                t = t.substring(0, t.length() - 1).trim();
            }
            if (!t.isEmpty()) {
                out.add(t);
            }
        }
        return out;
    }

    private static final class Row extends LinkedHashMap<String, String> {
        String verdict() {
            return get("verdict");
        }
    }

    /** Every result row of the script, grouped by check_id (the first column of each statement). */
    private Map<String, List<Row>> runScript() throws Exception {
        Map<String, List<Row>> byCheck = new LinkedHashMap<>();
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            for (String sql : statements()) {
                try (ResultSet rs = s.executeQuery(sql)) {
                    ResultSetMetaData md = rs.getMetaData();
                    assertEquals("check_id", md.getColumnLabel(1).toLowerCase(), "every statement starts with check_id: " + sql.substring(0, Math.min(60, sql.length())));
                    while (rs.next()) {
                        Row row = new Row();
                        for (int i = 1; i <= md.getColumnCount(); i++) {
                            row.put(md.getColumnLabel(i), rs.getString(i));
                        }
                        byCheck.computeIfAbsent(row.get("check_id"), k -> new ArrayList<>()).add(row);
                    }
                }
            }
        }
        return byCheck;
    }

    private static String verdict(Map<String, List<Row>> r, String checkId) {
        List<Row> rows = r.get(checkId);
        assertNotNull(rows, "no result for " + checkId + " in " + r.keySet());
        assertEquals(1, rows.size(), checkId);
        return rows.get(0).verdict();
    }

    private static String found(Map<String, List<Row>> r, String checkId) {
        return r.get(checkId).get(0).get("found");
    }

    private static List<String> blockers(Map<String, List<Row>> r) {
        List<String> out = new ArrayList<>();
        r.forEach((id, rows) -> rows.forEach(row -> {
            if ("BLOCKER".equals(row.verdict())) {
                out.add(id);
            }
        }));
        return out;
    }

    // ── the file is read-only ───────────────────────────────────────────────────

    @Test
    void theFileHoldsOnlySelectStatements() throws Exception {
        Pattern forbidden = Pattern.compile(
                "\\b(INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|TRUNCATE|GRANT|REVOKE|CALL|LOCK|RENAME|LOAD|PREPARE|EXECUTE|SET|REPLACE\\s+INTO)\\b",
                Pattern.CASE_INSENSITIVE);
        List<String> all = statements();
        assertTrue(all.size() > 20, "the script has its checks: " + all.size());
        for (String sql : all) {
            assertTrue(sql.toUpperCase().startsWith("SELECT"), "not a SELECT: " + sql.substring(0, Math.min(80, sql.length())));
            String withoutLiterals = sql.replaceAll("'(?:[^']|'')*'", "''");
            assertFalse(forbidden.matcher(withoutLiterals).find(), "write/DDL keyword in: " + sql.substring(0, Math.min(80, sql.length())));
        }
    }

    @Test
    void runningItChangesNothing() throws Exception {
        seed("INSERT INTO units (code, name, name_en, name_km, symbol, base_unit_group) VALUES ('PFX', 'Pf', 'Pf', 'Pf', 'pf', 'COUNT')");
        String before = checksums();
        runScript();
        assertEquals(before, checksums(), "a table changed while the read-only script ran");
    }

    private String checksums() throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            List<String> tables = new ArrayList<>();
            try (ResultSet rs = s.executeQuery("select table_name from information_schema.tables where table_schema = database() and table_type = 'BASE TABLE' order by table_name")) {
                while (rs.next()) {
                    tables.add(rs.getString(1));
                }
            }
            StringBuilder out = new StringBuilder();
            try (ResultSet rs = s.executeQuery("CHECKSUM TABLE " + String.join(", ", tables))) {
                while (rs.next()) {
                    out.append(rs.getString(1)).append('=').append(rs.getString(2)).append('\n');
                }
            }
            return out.toString();
        }
    }

    // ── a clean legacy database ─────────────────────────────────────────────────

    @Test
    void cleanLegacyDatabase_noBlocker_andTheRealMigrationThenSucceeds() throws Exception {
        Map<String, List<Row>> r = runScript();
        assertEquals(List.of(), blockers(r), "a clean V151 database must show no BLOCKER: " + r);
        assertEquals("OK", verdict(r, "P00"));
        assertEquals("OK", verdict(r, "P01"), found(r, "P01"));
        assertTrue(found(r, "P01").contains("highest_success_version=151"), found(r, "P01"));
        assertEquals("OK", verdict(r, "P02"));
        assertEquals("OK", verdict(r, "P03"));
        assertEquals("OK", verdict(r, "P04"));
        assertEquals("OK", verdict(r, "P05"));
        assertEquals("OK", verdict(r, "P06"), found(r, "P06"));
        assertTrue(found(r, "P06").startsWith("L=27 | G=0 | X=0"), "27 columns exist at V151 and 2 are added by V156: " + found(r, "P06"));
        assertEquals("OK", verdict(r, "P07"), found(r, "P07"));
        assertEquals("REVIEW", verdict(r, "P08"), "the seeded COUNT units (EACH, BOX, ...) will flip: " + found(r, "P08"));
        assertEquals(29, r.get("P06-columns").size());
        assertEquals(0, r.getOrDefault("P03-detail", List.of()).size());
        assertEquals(0, r.getOrDefault("P04-detail", List.of()).size());
        assertEquals(0, r.getOrDefault("P05-detail", List.of()).size());
        assertTrue(r.get("P09b") == null || r.get("P09b").isEmpty(), "no fractional rows on a clean database: P09b prints nothing");
        assertTrue(List.of("OK", "REVIEW").contains(verdict(r, "P13")), "P13 names accounts only and is never a blocker: " + found(r, "P13"));
        assertTrue(found(r, "P13").startsWith("current="), found(r, "P13"));
        assertEquals("INFO", verdict(r, "P10"));
        assertEquals("INFO", verdict(r, "P11b"));
        assertTrue(r.get("P11").size() >= 20, "the sizes of the altered tables are listed");

        // what the preflight promised is true: the real migration goes through
        flyway(162).migrate();

        // after the block is applied the same script says so: it is a PRE-flight, not a post-check
        Map<String, List<Row>> after = runScript();
        assertEquals("REVIEW", verdict(after, "P01"), found(after, "P01"));
        assertEquals("BLOCKER", verdict(after, "P02"), "the block's own tables exist now: " + found(after, "P02"));
    }

    @Test
    void failedFlywayRow_isABlocker() throws Exception {
        seed("UPDATE flyway_schema_history SET success = 0 ORDER BY installed_rank DESC LIMIT 1");
        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P01"), found(r, "P01"));
        assertTrue(found(r, "P01").contains("failed=1"), found(r, "P01"));
    }

    @Test
    void objectsTheBlockCreatesAlreadyExisting_areABlocker_andV152RefusesThem() throws Exception {
        seed("CREATE TABLE user_stores (id BIGINT PRIMARY KEY)");
        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P02"), found(r, "P02"));
        assertThrows(FlywayException.class, () -> flyway(157).migrate(), "V157 does a plain CREATE TABLE user_stores");
    }

    // ── V155 / V158 / V159 ──────────────────────────────────────────────────────

    @Test
    void duplicateInventorySnapshots_areABlocker_andV155Refuses() throws Exception {
        seed("INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity) VALUES ('2026-10-01', 7, 3, 5)",
                "INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity) VALUES ('2026-10-01', 7, 3, 6)",
                "INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity) VALUES ('2026-10-02', 7, 3, 6)");
        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P03"));
        assertEquals("1", found(r, "P03"));
        assertEquals(1, r.get("P03-detail").size(), "exactly the one duplicated (date, store, product)");
        assertEquals("2", r.get("P03-detail").get(0).get("dup_lines"));
        assertEquals(List.of("P03"), blockers(r), "nothing else is flagged");
        assertThrows(FlywayException.class, () -> flyway(155).migrate());
    }

    @Test
    void duplicateAndUntrimmedSupplierInvoiceNumbers_areBlockers_andV158V159Refuse() throws Exception {
        String insert = "INSERT INTO supplier_invoices (supplier_id, status, invoice_number, invoice_date, subtotal, tax_amount, total_amount, outstanding_amount, created_at) "
                + "VALUES (%d, 'OPEN', %s, '2026-10-01', 1, 0, 1, 1, NOW())";
        // the same supplier, 'INV-1' and ' INV-1 ' (a NO PAD collation would treat them as different): one duplicate group,
        // and the padded one also breaks the V159 rule
        seed(insert.formatted(5, "'INV-1'"), insert.formatted(5, "' INV-1 '"), insert.formatted(6, "'INV-1'"));
        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P04"));
        assertEquals("1", found(r, "P04"), "supplier 5 only: supplier 6 may reuse INV-1");
        assertEquals("BLOCKER", verdict(r, "P05"));
        assertEquals("1", found(r, "P05"));
        assertEquals(1, r.get("P04-detail").size());
        assertEquals(1, r.get("P05-detail").size());
        assertThrows(FlywayException.class, () -> flyway(158).migrate());
    }

    @Test
    void untrimmedInvoiceNumberAlone_isAV159Blocker_notAV158One() throws Exception {
        seed("INSERT INTO supplier_invoices (supplier_id, status, invoice_number, invoice_date, subtotal, tax_amount, total_amount, outstanding_amount, created_at) "
                + "VALUES (5, 'OPEN', CONCAT(CHAR(9), 'INV-9'), '2026-10-01', 1, 0, 1, 1, NOW())");
        Map<String, List<Row>> r = runScript();
        assertEquals("OK", verdict(r, "P04"));
        assertEquals("BLOCKER", verdict(r, "P05"));
        assertEquals(List.of("P05"), blockers(r));
        flyway(158).migrate(); // V158 passes: nothing is duplicated
        assertThrows(FlywayException.class, () -> flyway(159).migrate(), "V159 refuses the leading tab");
    }

    /**
     * What a migration that stops halfway leaves behind, and the way out (this is the ROLLBACK_PLAN "failed halfway" path):
     * V152-V157 stay applied and recorded, the failing file is recorded as FAILED, nothing after it ran, the data is
     * untouched. After the operator fixes the cause by hand, {@code flyway repair} clears the failed row and the next run
     * finishes the block.
     */
    @Test
    void aV158StopLeavesV152ToV157InPlace_andRepairThenMigrateFinishesTheBlock() throws Exception {
        String insert = "INSERT INTO supplier_invoices (supplier_id, status, invoice_number, invoice_date, subtotal, tax_amount, total_amount, outstanding_amount, created_at) "
                + "VALUES (5, 'OPEN', 'INV-1', '2026-10-01', 1, 0, 1, 1, NOW())";
        seed(insert, insert);

        FlywayException stop = assertThrows(FlywayException.class, () -> flyway(162).migrate());
        assertTrue(String.valueOf(stop.getMessage()).contains("V158") || (stop.getCause() != null && String.valueOf(stop.getCause().getMessage()).contains("V158 aborted")),
                "the failure names V158: " + stop.getMessage());

        assertEquals("157", scalar("select version from flyway_schema_history where success = 1 order by installed_rank desc limit 1"),
                "V152-V157 are applied and recorded");
        assertEquals("1", scalar("select count(*) from flyway_schema_history where success = 0 and version = '158'"), "V158 is recorded as FAILED");
        assertEquals("0", scalar("select count(*) from flyway_schema_history where version in ('159','160','161','162')"), "nothing after the failure ran");
        assertEquals("0", scalar("select count(*) from information_schema.statistics where table_schema = database() and index_name = 'uk_supplier_invoices_supplier_number'"),
                "the unique index was not created");
        assertEquals("2", scalar("select count(*) from supplier_invoices"), "no invoice row was changed or removed");

        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P01"), "the preflight sees the failed row: " + found(r, "P01"));

        // the operator resolves the duplicate BY HAND (here: renumbers one bill), then repairs and migrates again
        seed("UPDATE supplier_invoices SET invoice_number = 'INV-1B' ORDER BY id DESC LIMIT 1");
        Flyway retry = flyway(162);
        retry.repair();
        retry.migrate();
        assertEquals("162", scalar("select version from flyway_schema_history where success = 1 order by installed_rank desc limit 1"));
        assertEquals("0", scalar("select count(*) from flyway_schema_history where success = 0"));
        assertEquals("2", scalar("select count(*) from supplier_invoices"));
    }

    // ── P14: users without a store membership ───────────────────────────────────

    @Test
    void p14CountsActiveUsersByRole_andTheStores_andIsNeverABlocker() throws Exception {
        seed("INSERT INTO users (email, password_hash, full_name, active, created_at) VALUES ('p14-active-norole@test.local', 'x', 'No role', 1, NOW())",
                "INSERT INTO users (email, password_hash, full_name, active, created_at) VALUES ('p14-inactive@test.local', 'x', 'Inactive', 0, NOW())");
        Map<String, List<Row>> r = runScript();
        assertEquals(List.of(), blockers(r), "P14 is a REVIEW, never a blocker: " + r.get("P14"));
        String active = scalar("select count(*) from users where active = 1");
        assertEquals(1, r.get("P14-total").size());
        assertEquals("active_users_without_membership=" + active + " | stores=" + scalar("select count(*) from stores"), found(r, "P14-total"));
        assertEquals("REVIEW", verdict(r, "P14-total"), "there are active users and V157 grants none");
        // grouped by role: the user with no role is counted under '(no role)', the inactive one nowhere
        Row noRole = r.get("P14").stream().filter(x -> x.get("what").endsWith("role (no role)")).findFirst().orElseThrow();
        assertEquals("users=1", noRole.get("found"));
        assertEquals("REVIEW", noRole.verdict());
        assertTrue(r.get("P14").stream().allMatch(x -> List.of("OK", "REVIEW").contains(x.verdict())));
    }

    private String scalar(String sql) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            assertTrue(rs.next());
            return rs.getString(1);
        }
    }

    // ── V160 / V161 ─────────────────────────────────────────────────────────────

    @Test
    void aHandChangedQuantityColumn_isABlocker_andV160Refuses() throws Exception {
        seed("ALTER TABLE stock_items MODIFY quantity DECIMAL(18,3) NOT NULL DEFAULT 0");
        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P06"), found(r, "P06"));
        assertTrue(found(r, "P06").contains("X=1"), found(r, "P06"));
        assertEquals(List.of("P06"), blockers(r));
        assertThrows(FlywayException.class, () -> flyway(160).migrate());
    }

    @Test
    void aTriggerOnAWidenedTable_isABlocker_andV160Refuses() throws Exception {
        try {
            seed("CREATE TRIGGER pf_stock_items_bi BEFORE INSERT ON stock_items FOR EACH ROW SET NEW.quantity = NEW.quantity");
        } catch (SQLException e) {
            Assumptions.abort("the test user may not create a trigger on the disposable server (" + e.getErrorCode()
                    + "); set log_bin_trust_function_creators on the throw-away server to run this case");
        }
        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P07"), found(r, "P07"));
        assertTrue(found(r, "P07").startsWith("triggers=1"), found(r, "P07"));
        assertThrows(FlywayException.class, () -> flyway(160).migrate());
    }

    @Test
    void aViewOverAWidenedTable_isABlocker_andV160Refuses() throws Exception {
        seed("CREATE VIEW pf_open_lines AS SELECT id, quantity FROM sale_lines");
        Map<String, List<Row>> r = runScript();
        assertEquals("BLOCKER", verdict(r, "P07"), found(r, "P07"));
        assertTrue(found(r, "P07").contains("views=1"), found(r, "P07"));
        assertThrows(FlywayException.class, () -> flyway(160).migrate());
    }

    // ── V162 ────────────────────────────────────────────────────────────────────

    @Test
    void fractionalQuantitiesInCountUnits_areCounted_asReview_andTheRealMigrationKeepsThem() throws Exception {
        // EACH is seeded in the COUNT group; KG in WEIGHT. A product per unit; stock 2.5 of each, an open PO line with a
        // fractional remainder and an open transfer line for the EACH product.
        seed("INSERT INTO products (category_id, sku, name_km, name_en, price, cost, tax_rate, sale_unit_id, stock_unit_id) "
                        + "SELECT 1, 'PF-EACH', 'e', 'Each product', 1, 1, 0, u.id, u.id FROM units u WHERE u.code = 'EACH'",
                "INSERT INTO products (category_id, sku, name_km, name_en, price, cost, tax_rate, sale_unit_id, stock_unit_id) "
                        + "SELECT 1, 'PF-KG', 'k', 'Kg product', 1, 1, 0, u.id, u.id FROM units u WHERE u.code = 'KG'",
                "INSERT INTO stock_items (product_id, store_id, quantity) SELECT p.id, 1, 2.5 FROM products p WHERE p.sku IN ('PF-EACH', 'PF-KG')",
                "INSERT INTO purchase_orders (supplier_id, store_id, status, subtotal, tax_amount, total_amount, created_at) VALUES (1, 1, 'APPROVED', 0, 0, 0, NOW())",
                "INSERT INTO purchase_order_lines (purchase_order_id, product_id, ordered_quantity, received_quantity, unit_cost, line_total, created_at) "
                        + "SELECT LAST_INSERT_ID(), p.id, 3.5, 1, 1, 0, NOW() FROM products p WHERE p.sku IN ('PF-EACH', 'PF-KG')",
                "INSERT INTO stock_transfers (transfer_number, from_store_id, to_store_id, status, created_at) VALUES ('TR-PF', 1, 2, 'DRAFT', NOW())",
                "INSERT INTO stock_transfer_lines (transfer_id, product_id, quantity) SELECT LAST_INSERT_ID(), p.id, 1.5 FROM products p WHERE p.sku = 'PF-EACH'");
        Map<String, List<Row>> r = runScript();
        assertEquals(List.of(), blockers(r), "fractional rows are never a technical stop");

        Map<String, String> counts = new LinkedHashMap<>();
        for (Row row : r.get("P09")) {
            counts.put(row.get("what"), row.get("found"));
            assertEquals(row.get("found").equals("0") ? "OK" : "REVIEW", row.verdict(), row.get("what"));
        }
        assertEquals("1", counts.get("stock_items rows with a fractional quantity (stock unit is COUNT)"), "only the EACH product, not the KG one: " + counts);
        assertEquals("1", counts.get("OPEN purchase order lines with a fractional remaining quantity (stock unit is COUNT; PO status not RECEIVED/CANCELLED/CLOSED)"), counts.toString());
        assertEquals("1", counts.get("OPEN stock transfer lines with a fractional quantity (stock unit is COUNT; transfer status not COMPLETED/CANCELLED)"), counts.toString());

        // P09b: the same rows, per unit and source; only the COUNT-group unit appears (the KG product holds 2.5 too, and is not listed)
        Map<String, String> perUnit = new LinkedHashMap<>();
        for (Row row : r.get("P09b")) {
            assertEquals("REVIEW", row.verdict());
            perUnit.put(row.get("what"), row.get("found"));
        }
        assertEquals(3, perUnit.size(), perUnit.toString());
        for (String what : perUnit.keySet()) {
            assertTrue(what.startsWith("unit EACH "), "only the COUNT unit is listed: " + what);
        }
        assertTrue(perUnit.keySet().stream().anyMatch(w -> w.endsWith(": stock_items") && "1".equals(perUnit.get(w))), perUnit.toString());
        assertTrue(perUnit.keySet().stream().anyMatch(w -> w.endsWith(": purchase_order_lines (open)") && "1".equals(perUnit.get(w))), perUnit.toString());
        assertTrue(perUnit.keySet().stream().anyMatch(w -> w.endsWith(": stock_transfer_lines (open)") && "1".equals(perUnit.get(w))), perUnit.toString());

        // the real migration keeps every such row: V162 changes a flag, never data
        flyway(162).migrate();
        try (Connection c = fixture(); Statement s = c.createStatement();
                ResultSet rs = s.executeQuery("select count(*) from stock_items si join products p on p.id = si.product_id where p.sku in ('PF-EACH','PF-KG') and si.quantity = 2.5")) {
            assertTrue(rs.next());
            assertEquals(2, rs.getInt(1), "both fractional stock rows survive V160-V162");
        }
        try (Connection c = fixture(); Statement s = c.createStatement();
                ResultSet rs = s.executeQuery("select allows_fraction from units where code = 'EACH'")) {
            assertTrue(rs.next());
            assertEquals(0, rs.getInt(1), "EACH became whole-only, as P08 said it would");
        }
    }
}
