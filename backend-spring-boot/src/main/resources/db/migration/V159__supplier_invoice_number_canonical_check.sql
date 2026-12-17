-- Canonical supplier invoice numbers, enforced by the database.
--
-- Rule (the same one the application applies with String.trim() before it stores a number): a number is not empty and
-- its first and last character is not an ASCII character with code point 0-32 (control characters, tab, LF, CR, space).
-- Whitespace INSIDE the number stays valid, and so do NBSP (U+00A0) and U+200B, which are above 32. The test is made on
-- character codes, so it does not depend on the column's collation or on trailing-space padding rules. The V158 unique
-- index (supplier_id, invoice_number) is kept unchanged and still decides case/accent duplicates under the column's
-- collation.
--
-- This migration NEVER changes, renames, deletes or voids invoice data. If any existing number breaks the rule it stops
-- BEFORE adding the constraint, reports only counts (never invoice numbers, suppliers or amounts), and leaves the schema
-- and the data exactly as they were. Resolve those bills by hand, then run "flyway repair" and migrate again.
--
-- Needs MySQL 8.0.16 or later: older servers parse CHECK constraints but silently ignore them, and MariaDB is not
-- supported. The migration refuses to run on those, and also proves that CHECK constraints are really enforced here.
--
-- The one schema change is a single ALTER TABLE (ALGORITHM = COPY, LOCK = SHARED: the table is copied while it can be
-- read but not written, which is the only mode MySQL offers for adding an enforced CHECK).
--
-- Two different situations, kept apart on purpose:
--  * The constraint is ABSENT: it is created from this file's own rule, and afterwards it is only checked to exist and
--    to be enforced. Its stored text is NOT compared with anything: the server just stored the rule written here.
--  * A constraint of that name is ALREADY THERE (a re-run after a failure, or something made by hand): the ALTER is
--    skipped only if it is enforced AND its stored definition is the one this migration knows (below). Not enforced,
--    another definition, or a definition that cannot be read: the migration stops. It never accepts, drops or
--    replaces such a constraint.
--
-- How a stored definition is compared: the text of information_schema.CHECK_CONSTRAINTS.CHECK_CLAUSE is lower-cased,
-- turned into a binary string, and only backticks, spaces, tabs and line breaks are removed (binary hex literals, so no
-- collation is involved). Parentheses are NOT removed: they decide what each AND (and the AND inside NOT BETWEEN) joins,
-- and dropping them can make a different rule look identical (for example "char_length(x) > (0 and (<edge test>))"
-- swallows the edge test). The result must equal the stored text seen for this rule on MySQL 8.0.46 (@v159_known_form,
-- with its parentheses). Other versions may store the same rule in another form: then a re-run stops with "another
-- definition" instead of guessing, and the form seen on that version has to be added after it has been observed there.
--
-- Operator query (read only) listing the rows this migration would refuse:
--   SELECT id, supplier_id,
--          CHAR_LENGTH(invoice_number) = 0 AS is_empty,
--          ORD(LEFT(invoice_number, 1)) BETWEEN 0 AND 32 AS leading_ws,
--          ORD(RIGHT(invoice_number, 1)) BETWEEN 0 AND 32 AS trailing_ws
--   FROM supplier_invoices
--   WHERE invoice_number IS NULL OR NOT (CHAR_LENGTH(invoice_number) > 0
--         AND ORD(LEFT(invoice_number, 1)) NOT BETWEEN 0 AND 32 AND ORD(RIGHT(invoice_number, 1)) NOT BETWEEN 0 AND 32);

-- Every stop below is a strict-mode type error on a TEMPORARY table (the technique of V158): the table exists only in
-- this session and vanishes with it, whatever happens. The message is the "value" MySQL complains about, and MySQL cuts
-- that text at about 128 characters, so every message stays short.
-- A stop leaves its two temporary tables behind until the session ends (and sql_mode as set below); Flyway's session
-- ends with the failed run, but a retry in the SAME session must not fail merely because they are still there, so they
-- are dropped first. Only the temporary tables are cleaned up on a retry: sql_mode is NOT restored after a stop.
DROP TEMPORARY TABLE IF EXISTS v159_gate, v159_probe;
SET @v159_saved_sql_mode := @@SESSION.sql_mode;
SET SESSION sql_mode = CONCAT_WS(',', @@SESSION.sql_mode, 'STRICT_ALL_TABLES');
CREATE TEMPORARY TABLE v159_gate (outcome INT NOT NULL);

-- 1. the server must be MySQL 8.0.16 or later, and not MariaDB
SET @v159_ver := SUBSTRING_INDEX(@@version, '-', 1);
SET @v159_ver_num := CAST(SUBSTRING_INDEX(@v159_ver, '.', 1) AS UNSIGNED) * 10000
                   + CAST(SUBSTRING_INDEX(SUBSTRING_INDEX(@v159_ver, '.', 2), '.', -1) AS UNSIGNED) * 100
                   + CAST(SUBSTRING_INDEX(@v159_ver, '.', -1) AS UNSIGNED);
INSERT INTO v159_gate (outcome) VALUES (IF(@@version LIKE '%MariaDB%' OR @@version_comment LIKE '%MariaDB%' OR @v159_ver_num < 80016,
  CONCAT('V159 aborted: needs MySQL 8.0.16+, found ', LEFT(@@version, 30), '. Nothing changed.'), '0'));

-- 2. CHECK constraints must be genuinely enforced here, not just parsed: an INSERT IGNORE of a violating row into a
--    TEMPORARY table leaves it empty when they are, and holds the row when they are not
CREATE TEMPORARY TABLE v159_probe (n INT NOT NULL, CONSTRAINT v159_probe_chk CHECK (n > 0)) ENGINE = InnoDB;
INSERT IGNORE INTO v159_probe (n) VALUES (0);
SET @v159_probe_rows := (SELECT COUNT(*) FROM v159_probe);
DROP TEMPORARY TABLE v159_probe;
INSERT INTO v159_gate (outcome) VALUES (IF(@v159_probe_rows <> 0,
  'V159 aborted: CHECK constraints are not enforced here. Nothing changed.', '0'));

-- 3. count the rows that break the rule - counts only
SELECT COUNT(*),
       COALESCE(SUM(CHAR_LENGTH(invoice_number) = 0), 0),
       COALESCE(SUM(ORD(LEFT(invoice_number, 1)) BETWEEN 0 AND 32), 0),
       COALESCE(SUM(ORD(RIGHT(invoice_number, 1)) BETWEEN 0 AND 32), 0)
  INTO @v159_bad, @v159_empty, @v159_leading, @v159_trailing
  FROM supplier_invoices
 WHERE invoice_number IS NULL
    OR NOT (CHAR_LENGTH(invoice_number) > 0
            AND ORD(LEFT(invoice_number, 1)) NOT BETWEEN 0 AND 32
            AND ORD(RIGHT(invoice_number, 1)) NOT BETWEEN 0 AND 32);
INSERT INTO v159_gate (outcome) VALUES (IF(@v159_bad > 0,
  CONCAT('V159 aborted: ', @v159_bad, ' bad invoice no. (empty ', @v159_empty, ', lead ws ', @v159_leading,
         ', trail ws ', @v159_trailing, '). Fix by hand.'), '0'));

-- 4. a constraint of this name must either be absent, or be enforced AND have the definition this migration knows.
--    @v159_predicate is the rule the ALTER below adds. @v159_known_form is the text MySQL 8.0.46 was seen to store
--    for exactly that rule (parentheses included): it is only used to recognise an EXISTING constraint.
--    Normalization of both stored texts: lower-case, cast to a BINARY string, then remove backtick (0x60), space (0x20),
--    tab (0x09), line feed (0x0A) and carriage return (0x0D) with binary hex literals. Parentheses stay. Both sides are
--    binary strings, so no collation or coercion rule applies, and they are compared byte for byte. NULL (no readable
--    definition) is never "the same".
SET @v159_predicate := 'invoice_number IS NOT NULL AND CHAR_LENGTH(invoice_number) > 0 AND ORD(LEFT(invoice_number, 1)) NOT BETWEEN 0 AND 32 AND ORD(RIGHT(invoice_number, 1)) NOT BETWEEN 0 AND 32';
SET @v159_known_form := '((`invoice_number` is not null) and (char_length(`invoice_number`) > 0) and (ord(left(`invoice_number`,1)) not between 0 and 32) and (ord(right(`invoice_number`,1)) not between 0 and 32))';
SET @v159_expected := REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(CAST(LOWER(@v159_known_form) AS BINARY),
    X'60', X''), X'20', X''), X'09', X''), X'0A', X''), X'0D', X'');
SET @v159_existing := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'supplier_invoices' AND CONSTRAINT_TYPE = 'CHECK'
    AND CONSTRAINT_NAME = 'chk_supplier_invoices_number_canonical');
SET @v159_existing_enforced := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'supplier_invoices' AND CONSTRAINT_TYPE = 'CHECK'
    AND CONSTRAINT_NAME = 'chk_supplier_invoices_number_canonical' AND ENFORCED = 'YES');
SET @v159_actual := (SELECT REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(CAST(LOWER(cc.CHECK_CLAUSE) AS BINARY),
    X'60', X''), X'20', X''), X'09', X''), X'0A', X''), X'0D', X'')
  FROM information_schema.CHECK_CONSTRAINTS cc
  WHERE cc.CONSTRAINT_SCHEMA = DATABASE() AND cc.CONSTRAINT_NAME = 'chk_supplier_invoices_number_canonical');
SET @v159_same_definition := IFNULL(@v159_actual = @v159_expected, 0);
INSERT INTO v159_gate (outcome) VALUES (IF(@v159_existing > 0 AND @v159_existing_enforced = 0,
  'V159 aborted: chk_supplier_invoices_number_canonical exists but is NOT ENFORCED. Inspect.', '0'));
INSERT INTO v159_gate (outcome) VALUES (IF(@v159_existing > 0 AND @v159_same_definition = 0,
  'V159 aborted: chk_supplier_invoices_number_canonical exists with another definition. Inspect.', '0'));

-- 5. the only schema change: one ALTER, only when the constraint is ABSENT. It is built from @v159_predicate, the rule
--    written in this file. An existing constraint was either accepted by the checks above or has already stopped the
--    migration; it is never dropped or replaced here.
SET @v159_sql := IF(@v159_existing = 0,
  CONCAT('ALTER TABLE supplier_invoices ADD CONSTRAINT chk_supplier_invoices_number_canonical CHECK (', @v159_predicate,
         ') ENFORCED, ALGORITHM = COPY, LOCK = SHARED'),
  'DO 0');
PREPARE v159_stmt FROM @v159_sql; EXECUTE v159_stmt; DEALLOCATE PREPARE v159_stmt;

-- 6. verify that the constraint exists and is enforced. A constraint that was just created is NOT compared with
--    @v159_known_form: the server stored the rule this file wrote, in whatever form that server uses. (On a server that
--    uses another form, a later re-run will stop at step 4 with "another definition", see the header.) An existing one
--    was already compared at step 4.
SET @v159_after := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'supplier_invoices' AND CONSTRAINT_TYPE = 'CHECK'
    AND CONSTRAINT_NAME = 'chk_supplier_invoices_number_canonical' AND ENFORCED = 'YES');
INSERT INTO v159_gate (outcome) VALUES (IF(@v159_after <> 1,
  'V159 aborted after ALTER: constraint missing or not enforced. Inspect before repair.', '0'));

DROP TEMPORARY TABLE v159_gate;
SET SESSION sql_mode = @v159_saved_sql_mode;
