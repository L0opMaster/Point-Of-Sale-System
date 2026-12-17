package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;

/**
 * A TEXT-LEVEL mirror, not a MySQL test. No database, no Flyway, no MySQL runs here. {@link #normalize} re-implements, in
 * Java, what V159 does to a stored CHECK clause before comparing it: lower-case, then remove backtick, space, tab, line
 * feed and carriage return - and NOTHING ELSE; parentheses are kept. The tests prove that, as TEXT:
 * <ul>
 *   <li>the form V159 recognises is exactly the clause MySQL 8.0.46 was observed to store (Phase 2B-3b.6);</li>
 *   <li>the two counterexamples of Phase 2B-3b.9 (a grouping that swallows an edge test) do NOT normalize to it;</li>
 *   <li>only case, backticks and whitespace are tolerated.</li>
 * </ul>
 * They do NOT prove that the SQL runs, that its binary/collation handling is accepted by any MySQL, that Flyway parses
 * it, or how any other MySQL version stores the clause. Those need a disposable MySQL.
 */
class SupplierInvoiceNumberCheckDefinitionTest {

    /** The clause as {@code information_schema.CHECK_CONSTRAINTS} returned it for the V159 constraint on MySQL 8.0.46. */
    private static final String OBSERVED_MYSQL_8_0_46_CLAUSE = "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) "
            + "and (ord(left(`invoice_number`,1)) not between 0 and 32) and (ord(right(`invoice_number`,1)) not between 0 and 32))";

    /** Mirror of the SQL: lower-case, then remove 0x60, 0x20, 0x09, 0x0A, 0x0D. Parentheses are deliberately kept. */
    static String normalize(String clause) {
        String text = clause.toLowerCase(Locale.ROOT);
        for (String remove : new String[] {"`", " ", "\t", "\n", "\r"}) {
            text = text.replace(remove, "");
        }
        return text;
    }

    private static String migrationText() throws IOException {
        try (InputStream in = SupplierInvoiceNumberCheckDefinitionTest.class.getResourceAsStream(
                "/db/migration/V159__supplier_invoice_number_canonical_check.sql")) {
            assertTrue(in != null, "V159 is on the classpath");
            return new String(in.readAllBytes(), StandardCharsets.UTF_8);
        }
    }

    /** The single-quoted literal assigned to {@code @name} in the migration; it must be assigned exactly once. */
    private static String literal(String variable) throws IOException {
        Matcher matcher = Pattern.compile("SET @" + Pattern.quote(variable) + " := '([^']*)';").matcher(migrationText());
        assertTrue(matcher.find(), variable + " is assigned in the migration");
        String value = matcher.group(1);
        assertFalse(matcher.find(), variable + " is assigned only once");
        return value;
    }

    private static String stripParentheses(String text) {
        return text.replace("(", "").replace(")", "");
    }

    @Test
    void theFormV159Recognises_isExactlyTheClauseMySql8_0_46StoredForTheRule() throws IOException {
        String known = literal("v159_known_form");
        assertEquals(OBSERVED_MYSQL_8_0_46_CLAUSE, known);
        assertEquals(normalize(OBSERVED_MYSQL_8_0_46_CLAUSE), normalize(known));
    }

    @Test
    void theParenthesesAreNotTolerated_theAlterTextAndTheStoredFormAreDifferentTexts() throws IOException {
        String expected = normalize(literal("v159_known_form"));
        assertTrue(expected.contains("(") && expected.contains(")"), "the recognised form keeps its parentheses");
        // the rule as written for the ALTER has fewer parentheses than the stored form: as TEXT they differ, on purpose.
        assertNotEquals(expected, normalize(literal("v159_predicate")));
        assertNotEquals(expected, normalize("(" + OBSERVED_MYSQL_8_0_46_CLAUSE + ")"), "an extra pair of parentheses is not tolerated");
        assertNotEquals(expected, normalize(OBSERVED_MYSQL_8_0_46_CLAUSE.substring(1, OBSERVED_MYSQL_8_0_46_CLAUSE.length() - 1)),
                "a missing outer pair is not tolerated");
    }

    @Test
    void driftGuard_theAlterRuleAndTheKnownFormHaveTheSameTokens() throws IOException {
        // NOT a proof that two texts are the same rule (grouping is exactly what this test ignores, see the next tests): it
        // only catches a one-sided edit of the two literals that makes their words and numbers differ.
        assertEquals(stripParentheses(normalize(literal("v159_known_form"))), stripParentheses(normalize(literal("v159_predicate"))));
    }

    @Test
    void counterexample1_aGroupingThatSwallowsTheLeadingEdgeTest_isRejected() throws IOException {
        // char_length(x) > (0 AND <leading edge test>): "0 AND ..." is 0, so the leading test never applies. Stripping the
        // parentheses would make this text equal the intended rule; keeping them does not.
        String cx1 = "((`invoice_number` is not null) and (char_length(`invoice_number`) > (0 and (ord(left(`invoice_number`,1)) not between 0 and 32))) "
                + "and (ord(right(`invoice_number`,1)) not between 0 and 32))";
        String expected = normalize(literal("v159_known_form"));
        assertEquals(stripParentheses(expected), stripParentheses(normalize(cx1)), "the parenthesis-free texts WOULD be equal: that is the trap");
        assertNotEquals(expected, normalize(cx1));
    }

    @Test
    void counterexample2_aGroupingInsideTheBetweenUpperBound_isRejected() throws IOException {
        String cx2 = "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) "
                + "and (ord(left(`invoice_number`,1)) not between 0 and ((32 and ord(right(`invoice_number`,1))) not between 0 and 32)))";
        String expected = normalize(literal("v159_known_form"));
        assertEquals(stripParentheses(expected), stripParentheses(normalize(cx2)), "the parenthesis-free texts WOULD be equal: that is the trap");
        assertNotEquals(expected, normalize(cx2));
    }

    @Test
    void anyOtherRule_isRejected() throws IOException {
        String expected = normalize(literal("v159_known_form"));
        String[] others = {
            // the earlier draft: space and tab only
            "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) not in (32,9)) and (ord(right(`invoice_number`,1)) not in (32,9)))",
            // no NULL clause
            "((char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) not between 0 and 32) and (ord(right(`invoice_number`,1)) not between 0 and 32))",
            // a narrower range at either end
            "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) not between 0 and 31) and (ord(right(`invoice_number`,1)) not between 0 and 32))",
            "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) not between 0 and 32) and (ord(right(`invoice_number`,1)) not between 1 and 32))",
            // OR instead of AND
            "((`invoice_number` is not null) or (char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) not between 0 and 32) and (ord(right(`invoice_number`,1)) not between 0 and 32))",
            // one end missing, one end twice
            "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) not between 0 and 32))",
            "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) and (ord(right(`invoice_number`,1)) not between 0 and 32) and (ord(right(`invoice_number`,1)) not between 0 and 32))",
            // another column, and a test that is not negated
            "((`notes` is not null) and (char_length(`notes`) > 0) and (ord(left(`notes`,1)) not between 0 and 32) and (ord(right(`notes`,1)) not between 0 and 32))",
            "((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) between 0 and 32) and (ord(right(`invoice_number`,1)) not between 0 and 32))",
            "",
        };
        for (String other : others) {
            assertNotEquals(expected, normalize(other), other);
        }
    }

    @Test
    void onlyCaseBackticksAndWhitespace_areTolerated() throws IOException {
        String expected = normalize(literal("v159_known_form"));
        // upper case, no backticks, tabs, line breaks and extra spaces - but every parenthesis where it was
        String formatted = "((INVOICE_NUMBER IS NOT NULL)\n  AND (CHAR_LENGTH(INVOICE_NUMBER) > 0)\r\n\tAND (ORD(LEFT(INVOICE_NUMBER, 1)) NOT BETWEEN 0 AND 32)  "
                + "AND (ORD(RIGHT(`invoice_number`, 1)) NOT BETWEEN 0 AND 32))";
        assertEquals(expected, normalize(formatted));
    }

    @Test
    void theSqlNormalization_isBinaryAndKeepsParentheses_asTextOfTheMigration() throws IOException {
        String migration = migrationText();
        assertTrue(migration.contains("CAST(LOWER(@v159_known_form) AS BINARY)"));
        assertTrue(migration.contains("CAST(LOWER(cc.CHECK_CLAUSE) AS BINARY)"));
        for (String hex : new String[] {"X'60'", "X'20'", "X'09'", "X'0A'", "X'0D'"}) {
            assertTrue(migration.contains(hex), hex + " is removed");
        }
        assertFalse(migration.contains("X'28'") || migration.contains("X'29'"), "parentheses are never removed");
        assertFalse(migration.contains("'('") || migration.contains("')'"), "parentheses are never removed");
        assertFalse(migration.contains("CONVERT(CHAR("), "no character-set conversions that could mix collations");
        assertFalse(migration.contains("BINARY @"), "no deprecated BINARY operator");
    }

    @Test
    void theAlterIsBuiltFromTheMigrationsOwnRule_andOnlyWhenTheConstraintIsAbsent() throws IOException {
        String migration = migrationText();
        assertTrue(migration.contains("CONCAT('ALTER TABLE supplier_invoices ADD CONSTRAINT chk_supplier_invoices_number_canonical CHECK (', @v159_predicate,"));
        assertTrue(migration.contains("SET @v159_sql := IF(@v159_existing = 0,"));
        assertTrue(migration.contains("ALGORITHM = COPY, LOCK = SHARED"));
    }

    @Test
    void aJustCreatedConstraint_isOnlyCheckedForExistenceAndEnforcement_notComparedWithTheKnownForm() throws IOException {
        String migration = migrationText();
        String afterTheAlter = migration.substring(migration.indexOf("-- 6. verify"));
        String statements = afterTheAlter.lines().filter(line -> !line.trim().startsWith("--")).reduce("", (a, b) -> a + b + "\n");
        assertTrue(statements.contains("@v159_after"));
        assertFalse(statements.contains("@v159_expected") || statements.contains("CHECK_CLAUSE"),
                "no text comparison after the ALTER: the server stored the rule this file wrote");
    }
}
