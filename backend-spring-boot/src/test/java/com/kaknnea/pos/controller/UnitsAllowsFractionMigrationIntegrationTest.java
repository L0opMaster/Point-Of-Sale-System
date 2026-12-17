package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.LinkedHashMap;
import java.util.Map;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * V162 ({@code units.allows_fraction}) against legacy unit rows in a scratch database on the disposable server: COUNT-group
 * units become whole-only, every other unit keeps allowing fractions, existing rows are preserved, and a re-run neither fails
 * nor overwrites a value an administrator chose afterwards.
 */
class UnitsAllowsFractionMigrationIntegrationTest {

    static final String FIXTURE_DB = "kaknnea_pos_migration_fixture_v162";
    private static final String PARAMS = "?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC";

    private static String adminUrl;
    private static String fixtureUrl;
    private static String user;
    private static String password;

    @BeforeAll
    static void guard() {
        Assumptions.assumeTrue(System.getenv("TEST_DB_PORT") != null,
                "no disposable test server configured (TEST_DB_* not set): the V162 data test is skipped");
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
    void freshLegacyFixture() throws Exception {
        try (Connection c = DriverManager.getConnection(adminUrl, user, password); Statement s = c.createStatement()) {
            s.execute("DROP DATABASE IF EXISTS " + FIXTURE_DB);
            s.execute("CREATE DATABASE " + FIXTURE_DB);
        } catch (SQLException e) {
            Assumptions.abort("the test user may not create the scratch database " + FIXTURE_DB + " (" + e.getErrorCode() + ")");
        }
        flyway(161).migrate();
    }

    private Flyway flyway(int target) {
        return Flyway.configure().dataSource(fixtureUrl, user, password).locations("classpath:db/migration")
                .target(String.valueOf(target)).load();
    }

    private Map<String, Boolean> flags() throws SQLException {
        Map<String, Boolean> out = new LinkedHashMap<>();
        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement();
                ResultSet rs = s.executeQuery("select code, allows_fraction from units order by code")) {
            while (rs.next()) {
                out.put(rs.getString(1), rs.getBoolean(2));
            }
        }
        return out;
    }

    private void exec(String sql) throws SQLException {
        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement()) {
            s.execute(sql);
        }
    }

    @Test
    void legacyUnitsGetTheCountRule_andARerunKeepsAnAdministratorsChoice() throws Exception {
        exec("INSERT INTO units (code, name, name_en, name_km, symbol, base_unit_group, active) VALUES "
                + "('LEG_CNT','Legacy count','Legacy count','Legacy count','lc','count',1), "
                + "('LEG_WGT','Legacy weight','Legacy weight','Legacy weight','lw','WEIGHT',1), "
                + "('LEG_CUS','Legacy custom','Legacy custom','Legacy custom','lx','SERVING',1)");
        long before;
        try (Connection c = DriverManager.getConnection(fixtureUrl, user, password); Statement s = c.createStatement();
                ResultSet rs = s.executeQuery("select count(*) from units")) {
            rs.next();
            before = rs.getLong(1);
        }

        flyway(162).migrate();

        Map<String, Boolean> after = flags();
        assertEquals(before, after.size(), "no unit row is lost");
        assertEquals(false, after.get("LEG_CNT"), "COUNT group (any case) is whole-only");
        assertEquals(true, after.get("LEG_WGT"));
        assertEquals(true, after.get("LEG_CUS"));
        assertTrue(after.containsKey("EACH") && !after.get("EACH"), "seeded EACH is whole-only");

        // an administrator re-enables fractions, then the guarded script is run again by hand
        exec("UPDATE units SET allows_fraction = TRUE WHERE code = 'LEG_CNT'");
        String script;
        try (var in = getClass().getResourceAsStream("/db/migration/V162__units_allows_fraction.sql")) {
            script = new String(in.readAllBytes(), java.nio.charset.StandardCharsets.UTF_8);
        }
        try (Connection c = DriverManager.getConnection(fixtureUrl + "&allowMultiQueries=true", user, password);
                Statement s = c.createStatement()) {
            s.execute(script);
        }
        assertEquals(true, flags().get("LEG_CNT"), "a re-run does not overwrite the administrator's choice");
    }
}
