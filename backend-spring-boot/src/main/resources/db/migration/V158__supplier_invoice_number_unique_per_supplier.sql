-- One invoice number per supplier, enforced by the database.
--
-- Policy: unique per supplier (not globally, not per store). The status is NOT part of the key, so a VOID bill keeps
-- reserving its number. A deleted bill releases it. Numbers are trimmed by the application before they are stored.
--
-- This migration NEVER changes, renames, deletes or voids invoice data. Before it creates the index it looks for
-- numbers that are already used more than once by the same supplier, and if there are any it stops with an error and
-- leaves the schema and the data exactly as they were. Resolve those bills by hand, then run "flyway repair" and
-- migrate again.
--
-- The duplicate test is made in the column's own collation (GROUP BY compares with it), so it finds exact duplicates,
-- case-insensitive duplicates and, for an accent-insensitive collation, accent-insensitive duplicates. On top of that
-- the number is compared AFTER stripping leading and trailing whitespace and control characters, so rows such as
-- 'INV-1' and ' INV-1 ' - which a NO PAD collation would let a plain unique index treat as different - are reported too.
--
-- To list what this check would report, run on a copy or on the live data (read only):
--   SELECT supplier_id,
--          REGEXP_REPLACE(invoice_number, '^[[:space:][:cntrl:]]+|[[:space:][:cntrl:]]+$', '') AS normalized_number,
--          COUNT(*) AS bills, GROUP_CONCAT(id ORDER BY id) AS invoice_ids
--   FROM supplier_invoices
--   GROUP BY supplier_id, normalized_number
--   HAVING COUNT(*) > 1;

SET @supplier_invoice_duplicate_groups := (
  SELECT COUNT(*) FROM (
    SELECT 1
    FROM supplier_invoices
    GROUP BY supplier_id,
             REGEXP_REPLACE(invoice_number, '^[[:space:][:cntrl:]]+|[[:space:][:cntrl:]]+$', '')
    HAVING COUNT(*) > 1
  ) duplicate_groups
);

-- Stop with a readable error if there are duplicates. SIGNAL cannot be run through PREPARE, and a stored procedure
-- would be left behind by the very failure it reports, so the error is raised by a strict-mode type error on a
-- TEMPORARY table: it exists only in this session and vanishes with it, whatever happens. The message is the "value"
-- MySQL complains about. When there are no duplicates the value is '0' and nothing happens.
SET @v158_saved_sql_mode := @@SESSION.sql_mode;
SET SESSION sql_mode = CONCAT_WS(',', @@SESSION.sql_mode, 'STRICT_ALL_TABLES');
CREATE TEMPORARY TABLE v158_duplicate_check (outcome INT NOT NULL);
INSERT INTO v158_duplicate_check (outcome)
VALUES (IF(@supplier_invoice_duplicate_groups > 0,
           CONCAT('V158 aborted: ', @supplier_invoice_duplicate_groups,
                  ' supplier invoice number(s) are used more than once by one supplier. Review manually. No data was changed.'),
           '0'));
DROP TEMPORARY TABLE v158_duplicate_check;
SET SESSION sql_mode = @v158_saved_sql_mode;

SET @uk_supplier_invoices_number_exists := (
  SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'supplier_invoices'
    AND INDEX_NAME = 'uk_supplier_invoices_supplier_number'
);
SET @uk_supplier_invoices_number_sql := IF(
  @uk_supplier_invoices_number_exists = 0,
  'CREATE UNIQUE INDEX uk_supplier_invoices_supplier_number ON supplier_invoices (supplier_id, invoice_number)',
  'DO 0'
);
PREPARE stmt FROM @uk_supplier_invoices_number_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
