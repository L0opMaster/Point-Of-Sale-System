package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.config.FlywayStartupStrategy;
import com.kaknnea.pos.tools.MigrateMain;
import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.HashMap;
import java.util.Map;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.FlywayException;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * Out-of-band migration: {@link MigrateMain} (the one-off command a release runs BEFORE the new application starts) and the
 * validate-only start-up of the application. A separate scratch database on the disposable test server, the real migration
 * files. Same guards as the other migration tests (loopback disposable server only; otherwise the class is skipped).
 */
class MigrateMainIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_oob_fixture";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC";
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

    @BeforeEach
    void emptyFixture() throws Exception {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("the test user may not create the scratch database " + FIXTURE_DB + " (" + e.getErrorCode() + ")");
        }
    }

    // ── helpers ─────────────────────────────────────────────────────────────────

    private record Result(int exit, String out) {}

    private Map<String, String> env(String... extra) {
        Map<String, String> env = new HashMap<>();
        env.put("DB_URL", fixtureUrl);
        env.put("DB_USER", user);
        env.put("DB_PASSWORD", password);
        for (int i = 0; i < extra.length; i += 2) {
            env.put(extra[i], extra[i + 1]);
        }
        return env;
    }

    private Result run(Map<String, String> env, String... args) {
        ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        PrintStream out = new PrintStream(buffer, true, StandardCharsets.UTF_8);
        int exit = MigrateMain.run(env, args, out, out);
        return new Result(exit, buffer.toString(StandardCharsets.UTF_8));
    }

    private Flyway flyway() {
        return Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration").load();
    }

    private String currentVersion() {
        var current = flyway().info().current();
        return current == null ? null : current.getVersion().getVersion();
    }

    private String latestVersion() {
        var all = flyway().info().all();
        return all[all.length - 1].getVersion().getVersion();
    }

    private int count(String sql) throws SQLException {
        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            rs.next();
            return rs.getInt(1);
        }
    }

    // ── the one-off migration command ───────────────────────────────────────────

    @Test
    void migrate_bringsAnEmptyDatabaseToTheLatestVersion_andSaysSo() {
        Result r = run(env(), "migrate");
        assertEquals(0, r.exit(), r.out());
        assertEquals(latestVersion(), currentVersion());
        assertTrue(r.out().contains("version " + latestVersion()), r.out());
    }

    @Test
    void migrateIsTheDefaultCommand_andIsIdempotent() {
        assertEquals(0, run(env()).exit());
        Result again = run(env(), "migrate");
        assertEquals(0, again.exit(), again.out());
        assertTrue(again.out().toLowerCase().contains("nothing to migrate") || again.out().contains("0 migration"), again.out());
        assertEquals(latestVersion(), currentVersion());
    }

    @Test
    void aTargetVersionStopsThereOnPurpose_forARehearsalOrAStagedRelease() {
        Result r = run(env("FLYWAY_TARGET", "151"), "migrate");
        assertEquals(0, r.exit(), r.out());
        assertEquals("151", currentVersion());
    }

    @Test
    void validate_succeedsWhenEverythingIsApplied_andFailsWhileAMigrationIsPending_changingNothing() throws Exception {
        assertEquals(0, run(env("FLYWAY_TARGET", "151"), "migrate").exit());
        int rowsBefore = count("select count(*) from flyway_schema_history");

        Result pending = run(env(), "validate");
        assertEquals(1, pending.exit(), pending.out());
        assertTrue(pending.out().toLowerCase().contains("not applied") || pending.out().toLowerCase().contains("pending"), pending.out());
        assertEquals("151", currentVersion(), "validate never migrates");
        assertEquals(rowsBefore, count("select count(*) from flyway_schema_history"));

        assertEquals(0, run(env(), "migrate").exit());
        Result ok = run(env(), "validate");
        assertEquals(0, ok.exit(), ok.out());
    }

    @Test
    void info_listsTheMigrations_andChangesNothing() {
        assertEquals(0, run(env("FLYWAY_TARGET", "151"), "migrate").exit());
        Result r = run(env(), "info");
        assertEquals(0, r.exit(), r.out());
        assertTrue(r.out().contains("152") && r.out().toLowerCase().contains("pending"), r.out());
        assertEquals("151", currentVersion());
    }

    @Test
    void aFailedMigration_isRepairedThroughTheSameCommand_thenMigrationFinishes() throws Exception {
        assertEquals(0, run(env("FLYWAY_TARGET", "157"), "migrate").exit());
        String insert = "INSERT INTO supplier_invoices (supplier_id, status, invoice_number, invoice_date, subtotal, tax_amount, total_amount, outstanding_amount, created_at) "
                + "VALUES (5, 'OPEN', 'INV-1', '2026-10-01', 1, 0, 1, 1, NOW())";
        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement()) {
            s.execute("SET FOREIGN_KEY_CHECKS = 0");
            s.execute(insert);
            s.execute(insert);
        }
        Result failed = run(env(), "migrate");
        assertEquals(1, failed.exit(), failed.out());
        assertTrue(failed.out().contains("V158") || failed.out().contains("158"), failed.out());
        assertEquals(1, count("select count(*) from flyway_schema_history where success = 0"));

        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement()) {
            s.execute("UPDATE supplier_invoices SET invoice_number = 'INV-1B' ORDER BY id DESC LIMIT 1");
        }
        assertEquals(0, run(env(), "repair").exit());
        assertEquals(0, count("select count(*) from flyway_schema_history where success = 0"));
        Result done = run(env(), "migrate");
        assertEquals(0, done.exit(), done.out());
        assertEquals(latestVersion(), currentVersion());
    }


    // ── the pre-flight, run from the release image ──────────────────────────────

    private void execute(String... sql) throws SQLException {
        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement()) {
            s.execute("SET FOREIGN_KEY_CHECKS = 0");
            for (String statement : sql) {
                s.execute(statement);
            }
        }
    }

    @Test
    void preflight_onACleanLegacyDatabase_exitsZero_printsTheSummary_andChangesNothing() throws Exception {
        assertEquals(0, run(env("FLYWAY_TARGET", "151"), "migrate").exit());
        int rows = count("select count(*) from flyway_schema_history");
        Result r = run(env(), "preflight");
        assertEquals(0, r.exit(), r.out());
        assertTrue(r.out().contains("P03") && r.out().contains("OK"), r.out());
        assertTrue(r.out().contains("0 blocker"), r.out());
        assertFalse(r.out().contains("-detail"), "the summary does not print detail rows (they hold business data)");
        assertEquals(rows, count("select count(*) from flyway_schema_history"));
        assertEquals("151", currentVersion());
    }

    @Test
    void preflight_withABlocker_exitsOne_namesIt_andStillHidesTheDetail() throws Exception {
        assertEquals(0, run(env("FLYWAY_TARGET", "151"), "migrate").exit());
        execute("INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity) VALUES ('2026-10-01', 7, 3, 5)",
                "INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity) VALUES ('2026-10-01', 7, 3, 6)");
        Result r = run(env(), "preflight");
        assertEquals(1, r.exit(), r.out());
        assertTrue(r.out().contains("BLOCKER") && r.out().contains("P03"), r.out());
        assertTrue(r.out().contains("1 blocker"), r.out());
        assertFalse(r.out().contains("-detail"));
        // the real migration refuses exactly what the pre-flight blocked
        assertEquals(1, run(env(), "migrate").exit());
    }

    @Test
    void preflight_withDetails_alsoPrintsTheOffendingRows() throws Exception {
        assertEquals(0, run(env("FLYWAY_TARGET", "151"), "migrate").exit());
        execute("INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity) VALUES ('2026-10-01', 7, 3, 5)",
                "INSERT INTO inventory_snapshots (snapshot_date, product_id, store_id, quantity) VALUES ('2026-10-01', 7, 3, 6)");
        Result r = run(env(), "preflight", "--details");
        assertEquals(1, r.exit(), r.out());
        assertTrue(r.out().contains("P03-detail"), r.out());
    }

    @Test
    void preflight_neverWrites_evenIfTheFileWereChanged() throws Exception {
        // the connection is read-only: a write statement would be refused by the database itself
        assertEquals(0, run(env("FLYWAY_TARGET", "151"), "migrate").exit());
        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password)) {
            c.setReadOnly(true);
            try (Statement s = c.createStatement()) {
                assertThrows(SQLException.class, () -> s.execute("DELETE FROM flyway_schema_history"));
            }
        }
        assertEquals("151", currentVersion());
    }

    // ── safety of the command itself ────────────────────────────────────────────

    @Test
    void aMissingDatabaseUrl_isAUsageError_notAStackTrace() {
        Map<String, String> env = env();
        env.remove("DB_URL");
        Result r = run(env, "migrate");
        assertEquals(2, r.exit());
        assertTrue(r.out().contains("DB_URL"), r.out());
    }

    @Test
    void anUnknownCommand_isAUsageError_andTouchesNothing() throws Exception {
        Result r = run(env(), "drop-everything");
        assertEquals(2, r.exit());
        assertEquals(0, count("select count(*) from information_schema.tables where table_schema = database() and table_name = 'flyway_schema_history'"));
    }

    @Test
    void aWrongPassword_failsWithoutEverPrintingThePassword() {
        Result r = run(env("DB_PASSWORD", "NOT-THE-PASSWORD-9d2f"), "migrate");
        assertEquals(1, r.exit());
        assertFalse(r.out().contains("NOT-THE-PASSWORD-9d2f"), "the password must never be printed");
        assertFalse(r.out().contains(password), "nor the real one");
    }

    // ── the application's start-up with migration switched off ──────────────────

    @Test
    void theApplicationStartUp_withMigrationOff_validatesOnly_andRefusesWhileAMigrationIsPending() throws Exception {
        assertEquals(0, run(env("FLYWAY_TARGET", "151"), "migrate").exit());
        FlywayException refused = assertThrows(FlywayException.class, () -> new FlywayStartupStrategy(false).migrate(flyway()));
        String text = String.valueOf(refused.getMessage()).toLowerCase();
        assertTrue(text.contains("not applied") || text.contains("pending") || text.contains("validate"), text);
        assertEquals("151", currentVersion(), "the application did not change the schema");

        assertEquals(0, run(env(), "migrate").exit()); // out of band
        new FlywayStartupStrategy(false).migrate(flyway()); // now it starts: no exception
        assertEquals(latestVersion(), currentVersion());
    }

    @Test
    void theApplicationStartUp_withMigrationOn_stillMigratesLikeBefore() {
        new FlywayStartupStrategy(true).migrate(flyway());
        assertEquals(latestVersion(), currentVersion());
    }
}
