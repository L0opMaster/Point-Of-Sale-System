-- ============================================================================================================================
-- KAKNNEA POS - read-only PRE-FLIGHT for the V152..V162 migration block.
--
-- WHO RUNS THIS: a person with access to the production database (or, better, to a restored COPY of it). Nobody and nothing
-- in the repository runs it against production.
--
-- WHAT IT IS: SELECT statements only. No INSERT, UPDATE, DELETE, DDL, SET or session change, no temporary table, no
-- procedure. It reads information_schema, flyway_schema_history and the business tables, and it changes nothing. (A test in
-- the repository, PreflightReadonlySqlIntegrationTest, refuses any statement of this file that is not a SELECT.)
--
-- HOW TO RUN (mysql client, one connection, results are printed one block per statement):
--     mysql --table -u <read-only user> -p <database> < preflight_readonly.sql > preflight_result.txt
-- Use a read-only account. The statements on the big tables (sales, audit_logs, stock_movements...) scan them: on a busy
-- production server run it in a quiet hour, or on a restored copy.
--
-- HOW TO READ THE RESULT: every check prints a row (or a few) with these columns:
--     check_id   | what is checked | found | verdict | safe_when | blocks_when
--   verdict = OK       -> nothing to do.
--             BLOCKER  -> do NOT release until it is resolved (the migration would stop, or the release would break).
--             REVIEW   -> not a stop, but a person must look at it and decide (business impact or a measurement to record).
--             INFO     -> a number to copy into RELEASE_PLAN.md (sizes, counts); it has no pass/fail.
-- DETAIL checks (check_id ends in "-detail") list the offending rows; ZERO ROWS means nothing offends.
-- If a statement fails with an error (for example "Table ... doesn't exist"), the schema is not what this release expects:
-- treat that as a BLOCKER and report the error text.
--
-- Before V152 the database is expected to be at Flyway version 151. This script says so in P01.
-- ============================================================================================================================


-- ---------------------------------------------------------------------------------------------------------------------------
-- P00  Server. V159 needs MySQL 8.0.16+ (older servers parse CHECK constraints but silently ignore them) and refuses MariaDB.
--      safe_when: MySQL, version >= 8.0.16.      blocks_when: MariaDB, or MySQL < 8.0.16.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P00' AS check_id,
       'server version (SELECT VERSION())' AS what,
       VERSION() AS found,
       CASE
         WHEN VERSION() LIKE '%MariaDB%' OR @@version_comment LIKE '%MariaDB%' THEN 'BLOCKER'
         WHEN CAST(SUBSTRING_INDEX(VERSION(), '.', 1) AS UNSIGNED) * 10000
              + CAST(SUBSTRING_INDEX(SUBSTRING_INDEX(VERSION(), '.', 2), '.', -1) AS UNSIGNED) * 100
              + CAST(SUBSTRING_INDEX(SUBSTRING_INDEX(VERSION(), '-', 1), '.', -1) AS UNSIGNED) < 80016 THEN 'BLOCKER'
         ELSE 'OK'
       END AS verdict,
       'MySQL 8.0.16 or newer' AS safe_when,
       'MariaDB, or MySQL older than 8.0.16' AS blocks_when;

-- P00b  Session/server settings that decide how the migration behaves. Information for the release plan.
SELECT 'P00b' AS check_id,
       'sql_mode / lock_wait_timeout (s) / innodb_buffer_pool_size (MB) / character set of the database' AS what,
       CONCAT('sql_mode=', @@sql_mode, ' | lock_wait_timeout=', @@lock_wait_timeout,
              ' | buffer_pool_mb=', ROUND(@@innodb_buffer_pool_size / 1048576),
              ' | db_charset=', (SELECT DEFAULT_CHARACTER_SET_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = DATABASE()),
              ' | db_collation=', (SELECT DEFAULT_COLLATION_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = DATABASE())) AS found,
       'INFO' AS verdict,
       'lock_wait_timeout should be bounded for the migration session (the default is one year)' AS safe_when,
       '(no pass/fail)' AS blocks_when;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P01  Flyway state. Current version, and any FAILED migration row.
--      safe_when: no failed row, highest successful version is 151 (nothing from V152 on applied yet).
--      blocks_when: a failed row exists (run `flyway repair` only after understanding it), or V152+ is partly applied
--                   (then the RELEASE_PLAN "partial state" section applies, not the normal path).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P01' AS check_id,
       'Flyway: failed rows / highest successful version / rows at V152 or later' AS what,
       CONCAT('failed=', (SELECT COUNT(*) FROM flyway_schema_history WHERE success = 0),
              ' | highest_success_version=',
              IFNULL((SELECT version FROM flyway_schema_history WHERE success = 1 AND version IS NOT NULL ORDER BY installed_rank DESC LIMIT 1), 'none'),
              ' | rows_at_or_after_V152=',
              (SELECT COUNT(*) FROM flyway_schema_history WHERE version IS NOT NULL AND CAST(version AS UNSIGNED) >= 152)) AS found,
       CASE
         WHEN (SELECT COUNT(*) FROM flyway_schema_history WHERE success = 0) > 0 THEN 'BLOCKER'
         WHEN (SELECT COUNT(*) FROM flyway_schema_history WHERE version IS NOT NULL AND CAST(version AS UNSIGNED) >= 152) > 0 THEN 'REVIEW'
         WHEN IFNULL((SELECT CAST(version AS UNSIGNED) FROM flyway_schema_history WHERE success = 1 AND version IS NOT NULL ORDER BY installed_rank DESC LIMIT 1), 0) <> 151 THEN 'REVIEW'
         ELSE 'OK'
       END AS verdict,
       'no failed row; highest successful version = 151; no row at V152 or later' AS safe_when,
       'any failed row (BLOCKER); version other than 151 or any V152+ row (REVIEW: partial or different state)' AS blocks_when;

SELECT 'P01-detail' AS check_id, installed_rank, version, description, success, installed_on
  FROM flyway_schema_history
 ORDER BY installed_rank DESC
 LIMIT 8;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P02  Objects the block CREATES must not already exist (V152 / V157 use a plain CREATE TABLE, V153 a plain ADD COLUMN).
--      safe_when: none of shift_z_reports, z_report_counters, user_stores, shifts.pending_z_figures exists.
--      blocks_when: any of them exists (the migration would fail at that file).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P02' AS check_id,
       'objects created by V152, V153, V157 that already exist' AS what,
       (SELECT COUNT(*) FROM information_schema.TABLES
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('shift_z_reports', 'z_report_counters', 'user_stores'))
       + (SELECT COUNT(*) FROM information_schema.COLUMNS
           WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'shifts' AND COLUMN_NAME = 'pending_z_figures') AS found,
       CASE WHEN (SELECT COUNT(*) FROM information_schema.TABLES
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('shift_z_reports', 'z_report_counters', 'user_stores'))
                 + (SELECT COUNT(*) FROM information_schema.COLUMNS
                     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'shifts' AND COLUMN_NAME = 'pending_z_figures') = 0
            THEN 'OK' ELSE 'BLOCKER' END AS verdict,
       '0' AS safe_when,
       'any value above 0' AS blocks_when;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P03  V155 unique key: one inventory count line per (snapshot_date, store_id, product_id).
--      safe_when: 0 groups.   blocks_when: 1 or more groups (V155 stops; it never deletes or merges rows).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P03' AS check_id,
       'V155: duplicate (snapshot_date, store_id, product_id) groups in inventory_snapshots' AS what,
       (SELECT COUNT(*) FROM (SELECT 1 FROM inventory_snapshots
                               GROUP BY snapshot_date, store_id, product_id HAVING COUNT(*) > 1) g) AS found,
       CASE WHEN (SELECT COUNT(*) FROM (SELECT 1 FROM inventory_snapshots
                                         GROUP BY snapshot_date, store_id, product_id HAVING COUNT(*) > 1) g) = 0
            THEN 'OK' ELSE 'BLOCKER' END AS verdict,
       '0 groups' AS safe_when,
       '1 or more groups' AS blocks_when;

SELECT 'P03-detail' AS check_id, snapshot_date, store_id, product_id, COUNT(*) AS dup_lines, GROUP_CONCAT(id ORDER BY id) AS snapshot_ids
  FROM inventory_snapshots
 GROUP BY snapshot_date, store_id, product_id
HAVING COUNT(*) > 1
 ORDER BY snapshot_date, store_id, product_id
 LIMIT 200;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P04  V158 unique key: one invoice number per supplier. The test is made after trimming whitespace/control characters and in the
--      column's own collation, exactly as the migration does it (so 'INV-1', ' INV-1 ' and 'inv-1' count as the same number).
--      safe_when: 0 groups.   blocks_when: 1 or more groups (V158 stops and changes nothing; resolve the bills by hand).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P04' AS check_id,
       'V158: supplier invoice numbers used more than once by the same supplier' AS what,
       (SELECT COUNT(*) FROM (SELECT 1 FROM supplier_invoices
                               GROUP BY supplier_id,
                                        REGEXP_REPLACE(invoice_number, '^[[:space:][:cntrl:]]+|[[:space:][:cntrl:]]+$', '')
                              HAVING COUNT(*) > 1) g) AS found,
       CASE WHEN (SELECT COUNT(*) FROM (SELECT 1 FROM supplier_invoices
                                         GROUP BY supplier_id,
                                                  REGEXP_REPLACE(invoice_number, '^[[:space:][:cntrl:]]+|[[:space:][:cntrl:]]+$', '')
                                        HAVING COUNT(*) > 1) g) = 0
            THEN 'OK' ELSE 'BLOCKER' END AS verdict,
       '0 groups' AS safe_when,
       '1 or more groups' AS blocks_when;

SELECT 'P04-detail' AS check_id, supplier_id,
       REGEXP_REPLACE(invoice_number, '^[[:space:][:cntrl:]]+|[[:space:][:cntrl:]]+$', '') AS normalized_number,
       COUNT(*) AS bills, GROUP_CONCAT(id ORDER BY id) AS invoice_ids, GROUP_CONCAT(status ORDER BY id) AS statuses
  FROM supplier_invoices
 GROUP BY supplier_id, normalized_number
HAVING COUNT(*) > 1
 ORDER BY supplier_id, normalized_number
 LIMIT 200;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P05  V159 CHECK constraint: an invoice number is not empty/NULL and does not start or end with a character of code 0-32
--      (space, tab, line break, control characters). Counts only (the migration, too, never prints invoice numbers).
--      safe_when: 0 rows.   blocks_when: 1 or more rows.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P05' AS check_id,
       'V159: supplier invoices whose number is empty/NULL or has leading/trailing whitespace or control characters' AS what,
       COUNT(*) AS found,
       CASE WHEN COUNT(*) = 0 THEN 'OK' ELSE 'BLOCKER' END AS verdict,
       '0 rows' AS safe_when,
       '1 or more rows' AS blocks_when
  FROM supplier_invoices
 WHERE invoice_number IS NULL
    OR NOT (CHAR_LENGTH(invoice_number) > 0
            AND ORD(LEFT(invoice_number, 1)) NOT BETWEEN 0 AND 32
            AND ORD(RIGHT(invoice_number, 1)) NOT BETWEEN 0 AND 32);

SELECT 'P05-detail' AS check_id, id AS invoice_id, supplier_id, status,
       CHAR_LENGTH(invoice_number) = 0 AS is_empty,
       ORD(LEFT(invoice_number, 1)) BETWEEN 0 AND 32 AS leading_ws,
       ORD(RIGHT(invoice_number, 1)) BETWEEN 0 AND 32 AS trailing_ws
  FROM supplier_invoices
 WHERE invoice_number IS NULL
    OR NOT (CHAR_LENGTH(invoice_number) > 0
            AND ORD(LEFT(invoice_number, 1)) NOT BETWEEN 0 AND 32
            AND ORD(RIGHT(invoice_number, 1)) NOT BETWEEN 0 AND 32)
 ORDER BY id
 LIMIT 200;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P06  V160 / V161 column definitions. Every one of the 29 quantity columns must be EXACTLY the legacy definition
--      (state L: DECIMAL(18,2), the approved NULL-ability and default, no comment, no extra), or already the target (G), as the
--      migrations compare them. Anything else (X) stops the migration before any change.
--      Two columns do not exist yet: inventory_snapshots.expected_at_count and applied_variance are ADDED by V156 as legacy
--      columns and then widened by V160, so "absent" is the expected state for those two (shown as L*).
--      WIDENING NEVER LOSES OR ROUNDS DATA: legacy DECIMAL(18,2) -> (22,3) or (22,6) adds integer room and decimals, never
--      removes either. So there is nothing that "will not fit" and nothing that "will round" as long as every column is L.
--      safe_when: 0 columns in state X, no table with a mix of legacy and widened columns, nothing widened yet.
--      blocks_when: any X, or a table that mixes L and G (BLOCKER). Some column already G (REVIEW: part of the block was applied).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P06' AS check_id,
       'V160/V161: quantity columns by state (L legacy, L* absent until V156, G already target, X anything else)' AS what,
       CONCAT('L=', SUM(l_cols), ' | G=', SUM(g_cols), ' | X=', SUM(x_cols), ' | tables_mixing_L_and_G=', SUM(l_cols + l_absent > 0 AND g_cols > 0)) AS found,
       CASE WHEN SUM(x_cols) > 0 OR SUM(l_cols + l_absent > 0 AND g_cols > 0) > 0 THEN 'BLOCKER'
            WHEN SUM(g_cols) > 0 THEN 'REVIEW'
            ELSE 'OK' END AS verdict,
       'X=0, no mixed table, G=0 (everything is still the legacy definition)' AS safe_when,
       'any X (someone changed a column by hand: the migration refuses it) or a table that mixes L and G' AS blocks_when
  FROM (
    SELECT tbl, SUM(st = 'L') AS l_cols, SUM(st = 'L*') AS l_absent, SUM(st = 'G') AS g_cols, SUM(st LIKE 'X%') AS x_cols
      FROM (
        SELECT s.tbl,
             CASE
               WHEN c.COLUMN_NAME IS NULL AND s.added_by = 'V156' THEN 'L*'
               WHEN c.COLUMN_NAME IS NULL THEN 'X-missing'
               WHEN c.COLUMN_TYPE = s.legacy AND c.IS_NULLABLE = s.nullable
                    AND ((s.dkind = 'NONE' AND c.COLUMN_DEFAULT IS NULL) OR (s.dkind = 'ZERO' AND c.COLUMN_DEFAULT IS NOT NULL AND CAST(c.COLUMN_DEFAULT AS DECIMAL(22,6)) = 0))
                    AND IFNULL(c.COLUMN_COMMENT, '') = '' AND IFNULL(c.EXTRA, '') = '' THEN 'L'
               WHEN c.COLUMN_TYPE = s.target AND c.IS_NULLABLE = s.nullable
                    AND ((s.dkind = 'NONE' AND c.COLUMN_DEFAULT IS NULL) OR (s.dkind = 'ZERO' AND c.COLUMN_DEFAULT IS NOT NULL AND CAST(c.COLUMN_DEFAULT AS DECIMAL(22,6)) = 0))
                    AND IFNULL(c.COLUMN_COMMENT, '') = '' AND IFNULL(c.EXTRA, '') = '' THEN 'G'
               ELSE 'X' END AS st
          FROM (
        SELECT 'sale_lines' tbl, 'quantity' col, 'decimal(18,2)' legacy, 'decimal(22,3)' target, 'NO' nullable, 'NONE' dkind, '' added_by
        UNION ALL SELECT 'sale_lines', 'refunded_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'sale_lines', 'delivered_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'sale_lines', 'stock_deducted_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'delivery_note_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'kitchen_ticket_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'stock_items', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'stock_movements', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'counted_quantity', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'variance_quantity', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'expected_at_count', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', 'V156'
        UNION ALL SELECT 'inventory_snapshots', 'applied_variance', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', 'V156'
        UNION ALL SELECT 'production_recipes', 'output_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_recipe_lines', 'component_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'product_bundle_components', 'component_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_rfq_lines', 'requested_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_orders', 'planned_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_orders', 'produced_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_orders', 'waste_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'production_order_lines', 'planned_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_order_lines', 'consumed_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'supplier_invoice_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_return_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'goods_receipt_lines', 'received_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_order_lines', 'ordered_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_order_lines', 'received_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'stock_transfer_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
          ) s
          LEFT JOIN information_schema.COLUMNS c
                 ON c.TABLE_SCHEMA = DATABASE() AND c.TABLE_NAME = s.tbl AND c.COLUMN_NAME = s.col
      ) states
     GROUP BY tbl
  ) per_table;

-- P06-columns  the state of each of the 29 columns (an inventory, always printed): any row not L or L* needs an explanation.
SELECT 'P06-columns' AS check_id, s.tbl AS table_name, s.col AS column_name, c.COLUMN_TYPE AS live_type,
       CASE
               WHEN c.COLUMN_NAME IS NULL AND s.added_by = 'V156' THEN 'L*'
               WHEN c.COLUMN_NAME IS NULL THEN 'X-missing'
               WHEN c.COLUMN_TYPE = s.legacy AND c.IS_NULLABLE = s.nullable
                    AND ((s.dkind = 'NONE' AND c.COLUMN_DEFAULT IS NULL) OR (s.dkind = 'ZERO' AND c.COLUMN_DEFAULT IS NOT NULL AND CAST(c.COLUMN_DEFAULT AS DECIMAL(22,6)) = 0))
                    AND IFNULL(c.COLUMN_COMMENT, '') = '' AND IFNULL(c.EXTRA, '') = '' THEN 'L'
               WHEN c.COLUMN_TYPE = s.target AND c.IS_NULLABLE = s.nullable
                    AND ((s.dkind = 'NONE' AND c.COLUMN_DEFAULT IS NULL) OR (s.dkind = 'ZERO' AND c.COLUMN_DEFAULT IS NOT NULL AND CAST(c.COLUMN_DEFAULT AS DECIMAL(22,6)) = 0))
                    AND IFNULL(c.COLUMN_COMMENT, '') = '' AND IFNULL(c.EXTRA, '') = '' THEN 'G'
               ELSE 'X' END AS state
  FROM (
        SELECT 'sale_lines' tbl, 'quantity' col, 'decimal(18,2)' legacy, 'decimal(22,3)' target, 'NO' nullable, 'NONE' dkind, '' added_by
        UNION ALL SELECT 'sale_lines', 'refunded_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'sale_lines', 'delivered_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'sale_lines', 'stock_deducted_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'delivery_note_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'kitchen_ticket_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'stock_items', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'stock_movements', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'counted_quantity', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'variance_quantity', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', ''
        UNION ALL SELECT 'inventory_snapshots', 'expected_at_count', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', 'V156'
        UNION ALL SELECT 'inventory_snapshots', 'applied_variance', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE', 'V156'
        UNION ALL SELECT 'production_recipes', 'output_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_recipe_lines', 'component_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'product_bundle_components', 'component_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_rfq_lines', 'requested_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_orders', 'planned_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_orders', 'produced_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_orders', 'waste_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'production_order_lines', 'planned_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'production_order_lines', 'consumed_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'supplier_invoice_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_return_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'goods_receipt_lines', 'received_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_order_lines', 'ordered_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_order_lines', 'received_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO', ''
        UNION ALL SELECT 'stock_transfer_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
        UNION ALL SELECT 'purchase_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE', ''
  ) s
  LEFT JOIN information_schema.COLUMNS c
         ON c.TABLE_SCHEMA = DATABASE() AND c.TABLE_NAME = s.tbl AND c.COLUMN_NAME = s.col
 ORDER BY s.tbl, s.col;

-- P06-detail  the live definition of every column the block widens (an inventory, always printed). Compare with the legacy
--             decimal(18,2); a column that is anything else is the reason for an X.
SELECT 'P06-detail' AS check_id, c.TABLE_NAME, c.COLUMN_NAME, c.COLUMN_TYPE, c.IS_NULLABLE, c.COLUMN_DEFAULT,
       IFNULL(c.COLUMN_COMMENT, '') AS column_comment, IFNULL(c.EXTRA, '') AS extra
  FROM information_schema.COLUMNS c
 WHERE c.TABLE_SCHEMA = DATABASE()
   AND ((c.TABLE_NAME = 'sale_lines' AND c.COLUMN_NAME IN ('quantity', 'refunded_quantity', 'delivered_quantity', 'stock_deducted_quantity'))
     OR (c.TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'stock_movements', 'stock_items', 'supplier_invoice_lines',
                          'purchase_return_lines', 'stock_transfer_lines', 'purchase_lines') AND c.COLUMN_NAME = 'quantity')
     OR (c.TABLE_NAME = 'inventory_snapshots' AND c.COLUMN_NAME IN ('quantity', 'counted_quantity', 'variance_quantity', 'expected_at_count', 'applied_variance'))
     OR (c.TABLE_NAME = 'production_recipes' AND c.COLUMN_NAME = 'output_quantity')
     OR (c.TABLE_NAME IN ('production_recipe_lines', 'product_bundle_components') AND c.COLUMN_NAME = 'component_quantity')
     OR (c.TABLE_NAME = 'purchase_rfq_lines' AND c.COLUMN_NAME = 'requested_quantity')
     OR (c.TABLE_NAME = 'production_orders' AND c.COLUMN_NAME IN ('planned_quantity', 'produced_quantity', 'waste_quantity'))
     OR (c.TABLE_NAME = 'production_order_lines' AND c.COLUMN_NAME IN ('planned_quantity', 'consumed_quantity'))
     OR (c.TABLE_NAME = 'goods_receipt_lines' AND c.COLUMN_NAME = 'received_quantity')
     OR (c.TABLE_NAME = 'purchase_order_lines' AND c.COLUMN_NAME IN ('ordered_quantity', 'received_quantity')))
 ORDER BY c.TABLE_NAME, c.ORDINAL_POSITION;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P07  Dependent objects. V160/V161 stop (before any change) if a trigger sits on one of the 18 tables, a view uses one of them
--      (directly or through other views), or another trigger's text mentions one of them. This is a conservative text match.
--      safe_when: 0 triggers and 0 views match.   blocks_when: any match (the migration would stop; review each one).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P07' AS check_id,
       'triggers on / mentioning, and views mentioning, any of the 18 widened tables' AS what,
       CONCAT('triggers=', (SELECT COUNT(*) FROM information_schema.TRIGGERS t
                             WHERE t.TRIGGER_SCHEMA = DATABASE()
                               AND (t.EVENT_OBJECT_TABLE IN ('sale_lines', 'delivery_note_lines', 'kitchen_ticket_lines', 'stock_items', 'stock_movements',
                                      'inventory_snapshots', 'production_recipes', 'production_recipe_lines', 'product_bundle_components',
                                      'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines',
                                      'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')
                                    OR LOWER(t.ACTION_STATEMENT) REGEXP 'sale_lines|delivery_note_lines|kitchen_ticket_lines|stock_items|stock_movements|inventory_snapshots|production_recipes|production_recipe_lines|product_bundle_components|purchase_rfq_lines|production_orders|production_order_lines|supplier_invoice_lines|purchase_return_lines|goods_receipt_lines|purchase_order_lines|stock_transfer_lines|purchase_lines')),
              ' | views=', (SELECT COUNT(*) FROM information_schema.VIEWS v
                             WHERE v.TABLE_SCHEMA = DATABASE()
                               AND LOWER(v.VIEW_DEFINITION) REGEXP 'sale_lines|delivery_note_lines|kitchen_ticket_lines|stock_items|stock_movements|inventory_snapshots|production_recipes|production_recipe_lines|product_bundle_components|purchase_rfq_lines|production_orders|production_order_lines|supplier_invoice_lines|purchase_return_lines|goods_receipt_lines|purchase_order_lines|stock_transfer_lines|purchase_lines')) AS found,
       CASE WHEN (SELECT COUNT(*) FROM information_schema.TRIGGERS t
                   WHERE t.TRIGGER_SCHEMA = DATABASE()
                     AND (t.EVENT_OBJECT_TABLE IN ('sale_lines', 'delivery_note_lines', 'kitchen_ticket_lines', 'stock_items', 'stock_movements',
                            'inventory_snapshots', 'production_recipes', 'production_recipe_lines', 'product_bundle_components',
                            'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines',
                            'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')
                          OR LOWER(t.ACTION_STATEMENT) REGEXP 'sale_lines|delivery_note_lines|kitchen_ticket_lines|stock_items|stock_movements|inventory_snapshots|production_recipes|production_recipe_lines|product_bundle_components|purchase_rfq_lines|production_orders|production_order_lines|supplier_invoice_lines|purchase_return_lines|goods_receipt_lines|purchase_order_lines|stock_transfer_lines|purchase_lines'))
                 + (SELECT COUNT(*) FROM information_schema.VIEWS v
                     WHERE v.TABLE_SCHEMA = DATABASE()
                       AND LOWER(v.VIEW_DEFINITION) REGEXP 'sale_lines|delivery_note_lines|kitchen_ticket_lines|stock_items|stock_movements|inventory_snapshots|production_recipes|production_recipe_lines|product_bundle_components|purchase_rfq_lines|production_orders|production_order_lines|supplier_invoice_lines|purchase_return_lines|goods_receipt_lines|purchase_order_lines|stock_transfer_lines|purchase_lines') = 0
            THEN 'OK' ELSE 'BLOCKER' END AS verdict,
       'triggers=0 and views=0' AS safe_when,
       'any trigger or view that mentions one of the tables' AS blocks_when;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P08  V162 flag: the migration adds units.allows_fraction and sets it to FALSE for every unit whose base_unit_group is COUNT
--      (any case). Which units flip, and how many products use them, is a business decision (see RELEASE_PLAN.md).
--      REVIEW whenever a COUNT-group unit is used by a product. The column must not exist yet.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P08' AS check_id,
       'V162: units that will become whole-only (base_unit_group = COUNT), and whether units.allows_fraction already exists' AS what,
       CONCAT('count_units=', (SELECT COUNT(*) FROM units WHERE UPPER(base_unit_group) = 'COUNT'),
              ' | products_using_them=', (SELECT COUNT(*) FROM products p JOIN units u ON u.id IN (p.sale_unit_id, p.stock_unit_id, p.purchase_unit_id)
                                           WHERE UPPER(u.base_unit_group) = 'COUNT'),
              ' | allows_fraction_column_exists=', (SELECT COUNT(*) FROM information_schema.COLUMNS
                                                     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'units' AND COLUMN_NAME = 'allows_fraction')) AS found,
       CASE WHEN (SELECT COUNT(*) FROM information_schema.COLUMNS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'units' AND COLUMN_NAME = 'allows_fraction') > 0 THEN 'REVIEW'
            WHEN (SELECT COUNT(*) FROM units WHERE UPPER(base_unit_group) = 'COUNT') > 0 THEN 'REVIEW'
            ELSE 'OK' END AS verdict,
       'no COUNT-group unit is used for something that is sold or stocked in fractions, and the column is absent' AS safe_when,
       'the column already exists (V162 partly applied), or a COUNT-group unit is really sold in fractions: exempt it AFTER the migration by setting allows_fraction = 1' AS blocks_when;

SELECT 'P08-detail' AS check_id, u.id AS unit_id, u.code, u.name_en, u.base_unit_group,
       (SELECT COUNT(*) FROM products p WHERE p.sale_unit_id = u.id) AS products_sale_unit,
       (SELECT COUNT(*) FROM products p WHERE p.stock_unit_id = u.id) AS products_stock_unit,
       (SELECT COUNT(*) FROM products p WHERE p.purchase_unit_id = u.id) AS products_purchase_unit
  FROM units u
 WHERE UPPER(u.base_unit_group) = 'COUNT'
 ORDER BY u.code;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P09  V162: EXISTING FRACTIONAL QUANTITIES in products whose unit will become whole-only. Existing rows still load, display and
--      report after the release; only NEW input that is a fraction is refused. This counts what exists today so the owner can
--      decide, and it finds the OPEN documents (a purchase order still to receive, a draft transfer or production order) whose
--      remaining fractional quantity can no longer be completed through the app once the unit is whole-only.
--      Stock rows follow the product's STOCK unit, sale lines its SALE unit, purchasing documents its STOCK unit.
--      A product with no unit is NOT flipped (the rule treats "no unit" as fractions allowed).
--      safe_when: every count is 0.   REVIEW when any is above 0 (never a technical stop).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P09' AS check_id, src AS what, n AS found,
       CASE WHEN n = 0 THEN 'OK' ELSE 'REVIEW' END AS verdict,
       '0' AS safe_when,
       'above 0: decide whether those units should stay fractional (set allows_fraction = 1 after V162) or the rows are corrected' AS blocks_when
  FROM (
    SELECT 'stock_items rows with a fractional quantity (stock unit is COUNT)' AS src, COUNT(*) AS n
      FROM stock_items si JOIN products p ON p.id = si.product_id JOIN units u ON u.id = p.stock_unit_id
     WHERE UPPER(u.base_unit_group) = 'COUNT' AND si.quantity <> FLOOR(si.quantity)
    UNION ALL
    SELECT 'stock_movements rows with a fractional quantity (stock unit is COUNT)', COUNT(*)
      FROM stock_movements m JOIN products p ON p.id = m.product_id JOIN units u ON u.id = p.stock_unit_id
     WHERE UPPER(u.base_unit_group) = 'COUNT' AND m.quantity <> FLOOR(m.quantity)
    UNION ALL
    SELECT 'sale_lines rows with a fractional quantity (sale unit is COUNT)', COUNT(*)
      FROM sale_lines l JOIN products p ON p.id = l.product_id JOIN units u ON u.id = p.sale_unit_id
     WHERE UPPER(u.base_unit_group) = 'COUNT' AND l.quantity <> FLOOR(l.quantity)
    UNION ALL
    SELECT 'inventory_snapshots rows with a fractional quantity or count (stock unit is COUNT)', COUNT(*)
      FROM inventory_snapshots s JOIN products p ON p.id = s.product_id JOIN units u ON u.id = p.stock_unit_id
     WHERE UPPER(u.base_unit_group) = 'COUNT'
       AND (s.quantity <> FLOOR(s.quantity) OR s.counted_quantity <> FLOOR(s.counted_quantity))
    UNION ALL
    SELECT 'OPEN purchase order lines with a fractional remaining quantity (stock unit is COUNT; PO status not RECEIVED/CANCELLED/CLOSED)', COUNT(*)
      FROM purchase_order_lines l JOIN purchase_orders o ON o.id = l.purchase_order_id
           JOIN products p ON p.id = l.product_id JOIN units u ON u.id = p.stock_unit_id
     WHERE UPPER(u.base_unit_group) = 'COUNT'
       AND UPPER(o.status) NOT IN ('RECEIVED', 'CANCELLED', 'CLOSED')
       AND (l.ordered_quantity - l.received_quantity) <> FLOOR(l.ordered_quantity - l.received_quantity)
    UNION ALL
    SELECT 'OPEN stock transfer lines with a fractional quantity (stock unit is COUNT; transfer status not COMPLETED/CANCELLED)', COUNT(*)
      FROM stock_transfer_lines l JOIN stock_transfers t ON t.id = l.transfer_id
           JOIN products p ON p.id = l.product_id JOIN units u ON u.id = p.stock_unit_id
     WHERE UPPER(u.base_unit_group) = 'COUNT'
       AND UPPER(t.status) NOT IN ('COMPLETED', 'CANCELLED')
       AND l.quantity <> FLOOR(l.quantity)
    UNION ALL
    SELECT 'OPEN production orders with a fractional planned quantity (output stock unit is COUNT; status not COMPLETED/CANCELLED)', COUNT(*)
      FROM production_orders o JOIN production_recipes r ON r.id = o.recipe_id
           JOIN products p ON p.id = r.output_product_id JOIN units u ON u.id = p.stock_unit_id
     WHERE UPPER(u.base_unit_group) = 'COUNT'
       AND UPPER(o.status) NOT IN ('COMPLETED', 'CANCELLED')
       AND o.planned_quantity <> FLOOR(o.planned_quantity)
  ) counts;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P09b  The same fractional quantities as P09, but PER UNIT (one row per COUNT-group unit and source, only where there is at least
--       one fractional row). Use it to decide, unit by unit, whether a unit really is whole-only (nothing to do) or is sold/stocked in
--       fractions (then set allows_fraction = 1 for that unit AFTER V162; the decision for now is to make no exemption).
--       The sources and their unit follow the application's rule: stock rows, movements, counts and open purchase/transfer
--       documents use the product's STOCK unit, sale lines its SALE unit. ZERO ROWS means no COUNT-group unit holds a fraction.
--       Rows are REVIEW, never a blocker.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P09b' AS check_id,
       CONCAT('unit ', u.code, ' (', u.name_en, '): ', t.source) AS what,
       COUNT(*) AS found,
       'REVIEW' AS verdict,
       'no fractional rows in a unit that is meant to be whole-only' AS safe_when,
       'fractional rows exist: keep the unit whole-only (old rows stay readable) or exempt it after V162' AS blocks_when
  FROM (
    SELECT p.stock_unit_id AS unit_id, 'stock_items' AS source
      FROM stock_items si JOIN products p ON p.id = si.product_id WHERE si.quantity <> FLOOR(si.quantity)
    UNION ALL
    SELECT p.stock_unit_id, 'stock_movements'
      FROM stock_movements m JOIN products p ON p.id = m.product_id WHERE m.quantity <> FLOOR(m.quantity)
    UNION ALL
    SELECT p.sale_unit_id, 'sale_lines'
      FROM sale_lines l JOIN products p ON p.id = l.product_id WHERE l.quantity <> FLOOR(l.quantity)
    UNION ALL
    SELECT p.stock_unit_id, 'inventory_snapshots'
      FROM inventory_snapshots s JOIN products p ON p.id = s.product_id
     WHERE s.quantity <> FLOOR(s.quantity) OR s.counted_quantity <> FLOOR(s.counted_quantity)
    UNION ALL
    SELECT p.stock_unit_id, 'purchase_order_lines (open)'
      FROM purchase_order_lines l JOIN purchase_orders o ON o.id = l.purchase_order_id JOIN products p ON p.id = l.product_id
     WHERE UPPER(o.status) NOT IN ('RECEIVED', 'CANCELLED', 'CLOSED')
       AND (l.ordered_quantity - l.received_quantity) <> FLOOR(l.ordered_quantity - l.received_quantity)
    UNION ALL
    SELECT p.stock_unit_id, 'stock_transfer_lines (open)'
      FROM stock_transfer_lines l JOIN stock_transfers x ON x.id = l.transfer_id JOIN products p ON p.id = l.product_id
     WHERE UPPER(x.status) NOT IN ('COMPLETED', 'CANCELLED') AND l.quantity <> FLOOR(l.quantity)
  ) t
  JOIN units u ON u.id = t.unit_id
 WHERE UPPER(u.base_unit_group) = 'COUNT'
 GROUP BY u.id, u.code, u.name_en, t.source
 ORDER BY u.code, t.source;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P10  V154 inputs. V154 runs an UPDATE over every completed sale (completed_at), builds an index on sales, and parses
--      audit_logs for credit-refund history. The number of rows it touches decides how long it takes. INFO: copy into RELEASE_PLAN.md.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P10' AS check_id,
       'V154 inputs: sales rows updated / all sales / audit_logs credit-refund rows parsed / all audit_logs / sales with a credit return' AS what,
       CONCAT('sales_updated=', (SELECT COUNT(*) FROM sales WHERE status IN ('PAID', 'CREDIT', 'REFUNDED', 'PARTIALLY_REFUNDED')),
              ' | sales_total=', (SELECT COUNT(*) FROM sales),
              ' | audit_credit_refund_rows=', (SELECT COUNT(*) FROM audit_logs WHERE action = 'SALE_CREDIT_REFUND' AND entity = 'Sale'),
              ' | audit_logs_total=', (SELECT COUNT(*) FROM audit_logs),
              ' | sales_with_credit_return=', (SELECT COUNT(*) FROM sales WHERE credit_return_amount > 0)) AS found,
       'INFO' AS verdict,
       'record these numbers in RELEASE_PLAN.md' AS safe_when,
       '(no pass/fail; very large numbers mean a long V154: rehearse on a restored copy)' AS blocks_when;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P11  Size of every table the block alters, rebuilds or reads. The ALTER of V160/V161 is a table COPY (reads allowed, writes
--      blocked): its duration grows with the data size, so these are the numbers the maintenance window is sized from.
--      TABLE_ROWS is the storage engine's ESTIMATE, not an exact count. INFO.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P11' AS check_id, t.TABLE_NAME, t.ENGINE, t.TABLE_ROWS AS approx_rows,
       ROUND(t.DATA_LENGTH / 1048576, 1) AS data_mb, ROUND(t.INDEX_LENGTH / 1048576, 1) AS index_mb,
       ROUND((t.DATA_LENGTH + t.INDEX_LENGTH) / 1048576, 1) AS total_mb,
       CASE
         WHEN t.TABLE_NAME IN ('sale_lines', 'delivery_note_lines', 'kitchen_ticket_lines', 'stock_items', 'stock_movements', 'inventory_snapshots') THEN 'V160: table COPY (ALGORITHM=COPY, LOCK=SHARED)'
         WHEN t.TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders',
                               'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines',
                               'stock_transfer_lines', 'purchase_lines') THEN 'V161: table COPY (ALGORITHM=COPY, LOCK=SHARED)'
         WHEN t.TABLE_NAME = 'supplier_invoices' THEN 'V158 unique index + V159 CHECK (table COPY, LOCK=SHARED)'
         WHEN t.TABLE_NAME = 'sales' THEN 'V154: add column, UPDATE of completed sales, new index'
         WHEN t.TABLE_NAME = 'audit_logs' THEN 'V154: read only (credit-refund history parsed)'
         WHEN t.TABLE_NAME = 'shifts' THEN 'V153: add a nullable column'
         WHEN t.TABLE_NAME = 'units' THEN 'V162: add a column, UPDATE of COUNT-group units'
         ELSE '' END AS what_the_release_does
  FROM information_schema.TABLES t
 WHERE t.TABLE_SCHEMA = DATABASE()
   AND t.TABLE_NAME IN ('sales', 'sale_lines', 'shifts', 'audit_logs', 'inventory_snapshots', 'stock_movements', 'stock_items',
                        'supplier_invoices', 'supplier_invoice_lines', 'delivery_note_lines', 'kitchen_ticket_lines', 'units',
                        'production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines',
                        'production_orders', 'production_order_lines', 'purchase_return_lines', 'goods_receipt_lines',
                        'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')
 ORDER BY (t.DATA_LENGTH + t.INDEX_LENGTH) DESC;

-- P11b  Total volume that is copied (sum of data + index of the 18 widened tables and supplier_invoices). INFO.
SELECT 'P11b' AS check_id,
       'total MB copied by V158/V159/V160/V161 (sum of data + index of the tables rebuilt)' AS what,
       ROUND(SUM(t.DATA_LENGTH + t.INDEX_LENGTH) / 1048576, 1) AS found,
       'INFO' AS verdict,
       'divide by the copy speed MEASURED on a rehearsal copy to get the duration' AS safe_when,
       '(no pass/fail)' AS blocks_when
  FROM information_schema.TABLES t
 WHERE t.TABLE_SCHEMA = DATABASE()
   AND t.TABLE_NAME IN ('sale_lines', 'delivery_note_lines', 'kitchen_ticket_lines', 'stock_items', 'stock_movements', 'inventory_snapshots',
                        'production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders',
                        'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines',
                        'stock_transfer_lines', 'purchase_lines', 'supplier_invoices');


-- ---------------------------------------------------------------------------------------------------------------------------
-- P12  Who will lose access at the V157 membership change (information for the release day, not a migration check). Needs the
--      devices.register_id column of V151: if this statement fails, the database is below V151 (see P01).
--      V157 creates user_stores EMPTY and backfills nobody. From then on a user of an UNBOUND client (the Mobile app, a browser)
--      reaches a store only through an ACTIVE membership; roles OWNER/MANAGER/ADMIN do not imply any store. A POS device bound to a
--      register keeps working (its store is the register's store). INFO: someone must grant memberships right after the release.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P12' AS check_id,
       'active users / stores / devices / devices bound to a register (a bound device keeps working; everyone else needs a membership)' AS what,
       CONCAT('active_users=', (SELECT COUNT(*) FROM users WHERE active = 1),
              ' | stores=', (SELECT COUNT(*) FROM stores),
              ' | devices=', (SELECT COUNT(*) FROM devices),
              ' | devices_bound_to_a_register=', (SELECT COUNT(*) FROM devices WHERE register_id IS NOT NULL)) AS found,
       'INFO' AS verdict,
       'a person is named to grant store memberships immediately after the migration (OPEN_ITEMS_FOR_HUMAN.md)' AS safe_when,
       '(no pass/fail)' AS blocks_when;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P13  Development-default database login. The development setup uses the account "kaknnea" (password "kaknnea", written in the
--      repository); production must use its own account (the .env.prod example uses "kaknnea_app"), and the application must not
--      connect as MySQL root. SQL cannot prove that a password is not the default, and this file never reads password hashes or any
--      authentication column: it looks at account NAMES only.
--        found = the account running this check | the accounts currently connected (needs PROCESS to see other sessions, otherwise
--                only this one) | the accounts whose grants this session can see.
--      safe_when: none of them is named kaknnea or root (OK).
--      REVIEW: one of them is. A person must then confirm, from a trusted host, that logging in as that account with the development
--      default password FAILS. This statement never errors for lack of privilege (it reads information_schema, not mysql.user).
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P13' AS check_id,
       'database accounts named like the development default (kaknnea) or root: this check, connected sessions, visible grants (names only)' AS what,
       CONCAT('current=', CURRENT_USER(),
              ' | connected=', IFNULL((SELECT GROUP_CONCAT(DISTINCT USER ORDER BY USER SEPARATOR ',') FROM information_schema.PROCESSLIST), ''),
              ' | visible_accounts=', IFNULL((SELECT GROUP_CONCAT(DISTINCT REPLACE(SUBSTRING_INDEX(GRANTEE, '@', 1), CHAR(39), '') ORDER BY GRANTEE SEPARATOR ',') FROM information_schema.USER_PRIVILEGES), '')) AS found,
       CASE
         WHEN LOWER(SUBSTRING_INDEX(CURRENT_USER(), '@', 1)) IN ('kaknnea', 'root')
           OR EXISTS (SELECT 1 FROM information_schema.PROCESSLIST WHERE LOWER(USER) IN ('kaknnea', 'root'))
           OR EXISTS (SELECT 1 FROM information_schema.USER_PRIVILEGES WHERE LOWER(REPLACE(SUBSTRING_INDEX(GRANTEE, '@', 1), CHAR(39), '')) IN ('kaknnea', 'root'))
         THEN 'REVIEW' ELSE 'OK' END AS verdict,
       'no account named kaknnea or root is connected or visible' AS safe_when,
       'such an account exists or is in use: confirm the development default password is NOT valid for it, and that the application does not connect as root' AS blocks_when;


-- ---------------------------------------------------------------------------------------------------------------------------
-- P14  Store memberships: active users who will have NO active store membership, by role, and the number of stores.
--      SELECT only. V157 creates user_stores EMPTY and grants nobody, so BEFORE the release (this script's normal use) every
--      active user is "without membership": user_stores does not exist yet and cannot be read, so this check counts the active
--      users from users / user_roles / roles. (After the migration, count with the query in STORE_MEMBERSHIP_PLAN.md instead.)
--      A user can hold several roles and is counted under each; the row 'P14-total' counts every user once.
--      What it means for the release:
--        SAFE         = 0 active users without a membership. Nothing to do.
--        OTHERWISE    = those users get HTTP 403 ("Access Denied") on every store-scoped call from the Mobile app or a browser, and
--                       a request without a storeId fails with 400 "no assigned store", until an administrator grants memberships.
--                       The memberships can only be created AFTER V157 has run (the table does not exist before), so grant them
--                       right after the migration step and BEFORE users resume work / before the go decision, by one of the two
--                       options in STORE_MEMBERSHIP_PLAN.md. A POS device bound to a register keeps working without a membership.
--      The verdict is REVIEW, not BLOCKER: it cannot be fixed before the migration, only planned.
--      'stores' counts every row of stores (the table has no active flag). One store = the single-store backfill option applies.
-- ---------------------------------------------------------------------------------------------------------------------------
SELECT 'P14' AS check_id,
       CONCAT('active users with no store membership (V157 grants none), role ', x.role_name) AS what,
       CONCAT('users=', x.users) AS found,
       CASE WHEN x.users = 0 THEN 'OK' ELSE 'REVIEW' END AS verdict,
       '0 active users without a membership; otherwise memberships must be granted right after the migration (STORE_MEMBERSHIP_PLAN.md)' AS safe_when,
       '(no blocker: it can only be fixed after V157 has created user_stores)' AS blocks_when
FROM (SELECT COALESCE(r.name, '(no role)') AS role_name, COUNT(DISTINCT u.id) AS users
      FROM users u
      LEFT JOIN user_roles ur ON ur.user_id = u.id
      LEFT JOIN roles r ON r.id = ur.role_id
      WHERE u.active = 1
      GROUP BY COALESCE(r.name, '(no role)')) x
ORDER BY x.role_name;

SELECT 'P14-total' AS check_id,
       'active users without a store membership (each counted once) and the number of stores' AS what,
       CONCAT('active_users_without_membership=', (SELECT COUNT(*) FROM users WHERE active = 1),
              ' | stores=', (SELECT COUNT(*) FROM stores)) AS found,
       CASE WHEN (SELECT COUNT(*) FROM users WHERE active = 1) = 0 THEN 'OK' ELSE 'REVIEW' END AS verdict,
       '0 users without a membership; otherwise grant memberships right after the migration (STORE_MEMBERSHIP_PLAN.md); stores=1 allows the single-store backfill option' AS safe_when,
       '(no blocker)' AS blocks_when;
