package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.FlywayException;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.MethodOrderer;
import org.junit.jupiter.api.Order;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestMethodOrder;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.TestPropertySource;

/**
 * Phase 2B-3b: V158 on a fixture schema that holds duplicates. The real Flyway runs the real migration files against
 * a SEPARATE scratch database ({@value #FIXTURE_DB}) that this test creates and drops on the disposable test server:
 * V1..V157 first, then duplicate rows are planted, then V158 must stop with an error, change nothing, create no index,
 * and succeed once the duplicates are gone. The fixture is pinned to V158 (V159 is deliberately not applied here).
 * Nothing here touches the main test schema.
 *
 * <p>Needs the disposable server's test user to be allowed to create that one scratch database (on the throw-away
 * container: {@code GRANT ALL ON `kaknnea_pos_migration_fixture`.* TO 'kaknnea'@'%'}); if it is not allowed the test is
 * SKIPPED, not failed, and says why. It refuses to run unless the configured datasource is the local disposable server
 * named by TEST_DB_HOST (only 127.0.0.1) and TEST_DB_PORT (default 3310, never 3306) - the same variables
 * application-test.properties reads.
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
@TestMethodOrder(MethodOrderer.OrderAnnotation.class)
class SupplierInvoiceNumberMigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture";
    /** The only host this test accepts: the literal loopback address (no "localhost", no names, no remote hosts). */
    private static final String LOOPBACK_HOST = "127.0.0.1";
    /** The port of the disposable test server when TEST_DB_PORT is not set - the same default as application-test.properties. */
    private static final int DEFAULT_PORT = 3310;
    /** Ports this test must never be pointed at (the usual development MySQL). */
    private static final Set<Integer> FORBIDDEN_PORTS = Set.of(3306);
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC";

    private static String adminUrl;
    private static String fixtureUrl;
    private static String user;
    private static String password;
    private static Flyway flyway;
    private static boolean ready;

    @Value("${spring.datasource.url}") private String datasourceUrl;
    @Value("${spring.datasource.username}") private String datasourceUser;
    @Value("${spring.datasource.password}") private String datasourcePassword;

    /**
     * The "127.0.0.1:port" of the disposable server, from TEST_DB_HOST / TEST_DB_PORT (the variables application-test.properties
     * also reads, so the Spring datasource and this test's own connections cannot disagree). Fails closed: a host other than the
     * literal 127.0.0.1, a blank or non-numeric port, a port outside 1024-65535 and a forbidden port all throw. Unset variables
     * mean 127.0.0.1 and the default test port.
     */
    static String endpoint(String host, String port) {
        if (host != null && !LOOPBACK_HOST.equals(host)) {
            throw new IllegalStateException("refusing to run: TEST_DB_HOST must be exactly " + LOOPBACK_HOST);
        }
        int number;
        if (port == null) {
            number = DEFAULT_PORT;
        } else {
            try {
                number = Integer.parseInt(port);
            } catch (NumberFormatException e) {
                throw new IllegalStateException("refusing to run: TEST_DB_PORT is not a number");
            }
        }
        if (number < 1024 || number > 65535 || FORBIDDEN_PORTS.contains(number)) {
            throw new IllegalStateException("refusing to run: TEST_DB_PORT " + number + " is not an allowed disposable-server port");
        }
        return LOOPBACK_HOST + ":" + number;
    }

    private void prepare() throws Exception {
        if (ready) {
            return;
        }
        // hard safety: only ever the local disposable test server
        String endpoint = endpoint(System.getenv("TEST_DB_HOST"), System.getenv("TEST_DB_PORT"));
        if (!datasourceUrl.startsWith("jdbc:mysql://" + endpoint + "/kaknnea_pos_test")) {
            throw new IllegalStateException("refusing to run: the test datasource is not the local disposable database");
        }
        adminUrl = "jdbc:mysql://" + endpoint + "/kaknnea_pos_test" + PARAMS;
        fixtureUrl = "jdbc:mysql://" + endpoint + "/" + FIXTURE_DB + PARAMS;
        user = datasourceUser;
        password = datasourcePassword;
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("the test user may not create the scratch database " + FIXTURE_DB + " (" + e.getErrorCode()
                    + "); grant it on the disposable server to run this test");
        }
        Flyway upTo157 = Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration")
                .target("157").load();
        upTo157.migrate(); // V1 .. V157: the schema as it is before this phase
        // the instance used for the step under test is pinned to V158: this test is about V158 on its own. Without the
        // target it would also apply V159 (the canonical-format CHECK), which this test does not cover and which would make
        // the padded-number characterisation at the end of this class fail.
        flyway = Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration")
                .target("158").load();
        ready = true;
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

    // ── fixture helpers (all on the scratch database) ───────────────────

    private Connection fixture() throws SQLException {
        return DriverManager.getConnection(fixtureUrl, user, password);
    }

    private long insert(long supplierId, String number, String status) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute("SET FOREIGN_KEY_CHECKS = 0"); // the scratch schema has no suppliers; only the invoice rows matter here
            try (var ps = c.prepareStatement("insert into supplier_invoices (supplier_id, status, invoice_number, invoice_date, subtotal, "
                    + "tax_amount, total_amount, paid_amount, outstanding_amount, created_at) values (?, ?, ?, current_date, 1, 0, 1, 0, 1, "
                    + "current_timestamp)", Statement.RETURN_GENERATED_KEYS)) {
                ps.setLong(1, supplierId);
                ps.setString(2, status);
                ps.setString(3, number);
                ps.executeUpdate();
                try (var keys = ps.getGeneratedKeys()) {
                    keys.next();
                    return keys.getLong(1);
                }
            }
        }
    }

    private void delete(long id) throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement()) {
            s.execute("delete from supplier_invoices where id = " + id);
        }
    }

    /** Every invoice row as text, in id order: what "nothing was changed" is compared against. */
    private List<String> snapshot() throws SQLException {
        List<String> rows = new ArrayList<>();
        try (Connection c = fixture(); Statement s = c.createStatement();
                var rs = s.executeQuery("select id, supplier_id, status, hex(invoice_number), paid_amount, outstanding_amount "
                        + "from supplier_invoices order by id")) {
            while (rs.next()) {
                rows.add(rs.getLong(1) + "|" + rs.getLong(2) + "|" + rs.getString(3) + "|" + rs.getString(4) + "|"
                        + rs.getBigDecimal(5) + "|" + rs.getBigDecimal(6));
            }
        }
        return rows;
    }

    private boolean indexExists() throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement();
                var rs = s.executeQuery("select count(*) from information_schema.statistics where table_schema = '" + FIXTURE_DB
                        + "' and table_name = 'supplier_invoices' and index_name = 'uk_supplier_invoices_supplier_number'")) {
            rs.next();
            return rs.getInt(1) > 0;
        }
    }

    private String collation() throws SQLException {
        try (Connection c = fixture(); Statement s = c.createStatement();
                var rs = s.executeQuery("select collation_name from information_schema.columns where table_schema = '" + FIXTURE_DB
                        + "' and table_name = 'supplier_invoices' and column_name = 'invoice_number'")) {
            rs.next();
            return rs.getString(1);
        }
    }

    /** A planted duplicate pair: the first row is the original, the second is the variant the check must find. */
    private record Pair(String label, long supplier, String original, String variant) {}

    private static final List<Pair> PAIRS = List.of(
            new Pair("exact", 1, "EX-1", "EX-1"),
            new Pair("case", 1, "CA-2", "ca-2"),
            new Pair("accent", 1, "AC-3", "ÁC-3"),
            new Pair("leading and trailing spaces", 1, "PA-4", "  PA-4 "),
            new Pair("trailing tab", 1, "TA-5", "TA-5\t"));

    // ── 1. the check, category by category ──────────────────────────────

    @Test
    @Order(1)
    void everyKindOfDuplicate_stopsTheMigration_withAClearError_andChangesNothing() throws Exception {
        prepare();
        assertFalse(indexExists(), "before V158 there is no such index");
        // rows that are NOT duplicates and must never be reported: the same number for another supplier, and a unique one
        long clean1 = insert(2, "EX-1", "OPEN");
        long clean2 = insert(1, "UNIQUE-9", "VOID");
        long originals = 0;
        for (Pair p : PAIRS) {
            insert(p.supplier(), p.original(), "OPEN");
            originals++;
        }
        assertTrue(originals > 0 && clean1 > 0 && clean2 > 0);
        System.out.println("fixture column collation: " + collation());

        for (Pair p : PAIRS) {
            long variantId = insert(p.supplier(), p.variant(), "VOID"); // a VOID bill counts too
            List<String> before = snapshot();

            FlywayException failure = assertThrows(FlywayException.class, () -> flyway.migrate(), p.label());

            String message = String.valueOf(failure.getMessage()) + " " + String.valueOf(failure.getCause());
            assertTrue(message.contains("V158 aborted"), p.label() + ": " + message);
            assertTrue(message.contains("1 supplier invoice number(s)"), p.label() + ": exactly one group is reported: " + message);
            assertEquals(before, snapshot(), p.label() + ": no row changed, renamed, deleted or voided");
            assertFalse(indexExists(), p.label() + ": no index was created");
            flyway.repair(); // clears the failed-migration record so the next attempt can run
            delete(variantId); // the TEST removes its own planted row, never the migration
        }
    }

    @Test
    @Order(2)
    void severalDuplicateGroupsAtOnce_areAllCounted() throws Exception {
        prepare();
        List<Long> planted = new ArrayList<>();
        for (Pair p : PAIRS) {
            planted.add(insert(p.supplier(), p.variant(), "OPEN"));
        }
        List<String> before = snapshot();

        FlywayException failure = assertThrows(FlywayException.class, () -> flyway.migrate());

        assertTrue((failure.getMessage() + " " + failure.getCause()).contains("5 supplier invoice number(s)"),
                String.valueOf(failure.getMessage()));
        assertEquals(before, snapshot());
        assertFalse(indexExists());
        flyway.repair();
        for (Long id : planted) {
            delete(id);
        }
    }

    // ── 2. once the data is clean ───────────────────────────────────────

    @Test
    @Order(3)
    void withoutDuplicates_theMigrationCreatesTheUniqueIndex_andChangesNoData() throws Exception {
        prepare();
        List<String> before = snapshot();
        assertFalse(indexExists());

        flyway.migrate();

        assertEquals(before, snapshot(), "the migration only adds an index");
        assertTrue(indexExists());
        try (Connection c = fixture(); Statement s = c.createStatement();
                var rs = s.executeQuery("select non_unique, seq_in_index, column_name from information_schema.statistics where table_schema = '"
                        + FIXTURE_DB + "' and table_name = 'supplier_invoices' and index_name = 'uk_supplier_invoices_supplier_number' "
                        + "order by seq_in_index")) {
            assertTrue(rs.next());
            assertEquals(0, rs.getInt(1), "unique");
            assertEquals("supplier_id", rs.getString(3));
            assertTrue(rs.next());
            assertEquals("invoice_number", rs.getString(3));
            assertFalse(rs.next(), "two columns, and status is NOT one of them");
        }
        assertTrue(flyway.info().current().getState().isApplied(), "V158 is recorded as applied");
    }

    @Test
    @Order(4)
    void theIndexItself_refusesDuplicates_whateverTheStatus_butNotAnotherSupplier() throws Exception {
        prepare();
        assertTrue(indexExists());
        assertThrows(SQLException.class, () -> insert(1, "EX-1", "OPEN"), "exact");
        assertThrows(SQLException.class, () -> insert(1, "EX-1", "VOID"), "a VOID bill reserves the number as well");
        assertThrows(SQLException.class, () -> insert(1, "ex-1", "OPEN"), "case-insensitive");
        if (collation().endsWith("_ai_ci")) {
            assertThrows(SQLException.class, () -> insert(1, "ÉX-1", "OPEN"), "accent-insensitive under this collation");
        }
        long otherSupplier = insert(3, "EX-1", "OPEN");
        delete(otherSupplier);
        // LIMITATION OF V158 ALONE, characterised on purpose (this fixture stops at V158): a NO PAD collation (the MySQL 8
        // default) treats 'EX-1' and ' EX-1 ' as different values, so the index alone does not stop padded text. The
        // application always trims what it stores, and its own check compares trimmed - so this only matters for rows
        // written outside the application. V159 closes that gap with a CHECK on the number's edge characters; it is not
        // part of this fixture, so this assertion must not be expected to hold on a database that has V159.
        if (collation().startsWith("utf8mb4_0900")) {
            long padded = insert(1, " EX-1 ", "OPEN");
            delete(padded);
        }
    }
}
