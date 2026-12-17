package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;

/** release-prep/roles_preflight_readonly.sql: only SELECTs, runs on the migrated schema, and changes nothing. */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class RolesPreflightReadonlySqlIntegrationTest {

    private static final Path FILE = Path.of("../release-prep/roles_preflight_readonly.sql");
    private static final Path REPORT = Path.of("../release-prep/roles_approvals_report_readonly.sql");

    @Autowired private JdbcTemplate jdbc;

    private static List<String> statements() throws Exception {
        return statements(FILE);
    }

    private static List<String> statements(Path file) throws Exception {
        StringBuilder sql = new StringBuilder();
        for (String line : Files.readAllLines(file)) {
            if (!line.trim().startsWith("--")) {
                sql.append(line).append('\n');
            }
        }
        List<String> out = new ArrayList<>();
        for (String s : sql.toString().split(";\\s*\\n")) {
            if (!s.isBlank()) {
                out.add(s.trim().replaceAll(";$", ""));
            }
        }
        return out;
    }

    @Test
    void theFileHoldsOnlySelectStatements() throws Exception {
        List<String> all = statements();
        assertTrue(all.size() >= 10, "expected the checks, found " + all.size());
        for (String s : all) {
            assertTrue(s.regionMatches(true, 0, "SELECT", 0, 6), "not a SELECT: " + s.substring(0, Math.min(60, s.length())));
        }
        String body = String.join("\n", all).toLowerCase();
        for (String word : new String[] {"insert into", "update ", "delete from", "drop ", "alter table", "create table", "truncate"}) {
            assertFalse(body.contains(word), "forbidden: " + word);
        }
    }

    @Test
    void everyStatementRunsOnTheMigratedSchema_andChangesNothing() throws Exception {
        int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
        int users = jdbc.queryForObject("select count(*) from users", Integer.class);
        int rows = 0;
        for (String s : statements()) {
            List<Map<String, Object>> result = jdbc.queryForList(s);
            rows += result.size();
        }
        assertTrue(rows > 0);
        assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class));
        assertEquals(users, jdbc.queryForObject("select count(*) from users", Integer.class));
    }

    @Test
    void theApprovalsReportIsSelectOnlyRunsAndChangesNothing() throws Exception {
        List<String> all = statements(REPORT);
        assertEquals(8, all.size());
        int grants = jdbc.queryForObject("select count(*) from role_permissions", Integer.class);
        for (String s : all) {
            assertTrue(s.regionMatches(true, 0, "SELECT", 0, 6), s.substring(0, 40));
            jdbc.queryForList(s);
        }
        String body = String.join("\n", all).toLowerCase();
        for (String word : new String[] {"insert into", "update ", "delete from", "drop ", "alter table", "create table", "truncate"}) {
            assertFalse(body.contains(word), word);
        }
        assertEquals(grants, jdbc.queryForObject("select count(*) from role_permissions", Integer.class));
    }

    @Test
    void v163CheckPassesOnTheMigratedSchema() throws Exception {
        Map<String, Object> r01 = jdbc.queryForList(statements().get(0)).get(0);
        assertEquals("OK", r01.get("verdict"));
    }
}
