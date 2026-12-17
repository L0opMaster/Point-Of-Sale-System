-- V160: widen the 13 quantity columns that fractional inventory quantities need.
--
-- STATUS: AUTHORED, NEVER EXECUTED. This file has not been run against any database, by anyone. Every technique in it that
-- is marked UNVERIFIED below is an unproven assumption until the separately authorized Gate C disposable-database tests
-- pass. It is not production-ready and must not be applied to any real database before that.
--
-- WHAT IT DOES. Sale-unit quantities become DECIMAL(22,3); stock-unit quantities become DECIMAL(22,6). Only the type of the
-- 13 columns changes. No row is read for its data, rewritten or deleted, and nothing here enables fractional quantities: the
-- application keeps its own switch, and it stays off.
--
--   sale-unit  (22,3): sale_lines.quantity, sale_lines.refunded_quantity, sale_lines.delivered_quantity,
--                      sale_lines.stock_deducted_quantity, delivery_note_lines.quantity, kitchen_ticket_lines.quantity
--   stock-unit (22,6): stock_items.quantity, stock_movements.quantity, inventory_snapshots.quantity,
--                      inventory_snapshots.counted_quantity, inventory_snapshots.variance_quantity,
--                      inventory_snapshots.expected_at_count, inventory_snapshots.applied_variance
--
-- APPROVED DEFINITIONS (compared EXACTLY; anything else is refused, never coerced).
--   legacy: DECIMAL(18,2); target: see above. NOT NULL for all except the four nullable inventory_snapshots columns
--   (NULL, default NULL). Default: 0 for sale_lines.refunded_quantity, delivered_quantity, stock_deducted_quantity and
--   stock_items.quantity (compared numerically, so 0.00 equals 0.000); no default for every other column. In all 13 the
--   column comment, EXTRA, generation expression, unsigned and zerofill must be empty or absent.
--   Every column is classified L (exactly legacy), G (exactly target) or X (missing, or anything else).
--
-- PER-TABLE STATE. L: all scoped columns of the table are L. G: all are G. M: a mix of L and G inside ONE table. X: any
-- column is X.
--   all tables L                      -> widen all six
--   all tables G                      -> alter nothing, verify, succeed
--   some tables L and some G, no M/X  -> RESUME: alter the L tables, skip the G tables
--   any M or any X                    -> stop before any DDL
-- A table with both legacy and target columns is NOT a normal retry state: one ALTER TABLE per table changes all of its
-- scoped columns together, so a mixed table means someone changed it by hand. It is refused, not repaired.
--
-- ORDER OF WORK. (1) server check, (2) classify all 13 columns, (3) dependent-object check, (4) snapshot index and foreign
-- key definitions, (5) for each of six tables in a FIXED order: classify all 13 again, stop on M/X, ALTER only if L,
-- (6) classify again and require all 13 = G, (7) compare index and foreign key definitions with the snapshot.
-- No ALTER runs before steps 1-4 have passed. The fixed order is PROVISIONAL: it lists smaller or colder tables first and
-- is not final until an authorized operator has measured table sizes, row counts, dependencies and the maintenance window.
-- Re-reading each table immediately before its ALTER narrows, but cannot remove, the time-of-check/time-of-use gap: another
-- session can still change the schema between that read and the ALTER.
--
-- DDL IS NOT TRANSACTIONAL. MySQL commits each ALTER TABLE implicitly, and Flyway cannot wrap this file in a transaction.
-- A single ALTER TABLE is atomic on MySQL 8.0 (documentation, not tested here). The migration as a whole is NOT: if a later
-- table fails, the earlier tables stay widened and Flyway records a failed run. Nothing here rolls anything back.
--
-- ABORT MECHANISM (UNVERIFIED, requires Gate C). SIGNAL cannot be run through PREPARE, so a check fails by inserting two
-- identical messages into a TEMPORARY table whose only column is its primary key: the second insert raises a duplicate-key
-- error that carries the message. A passing check inserts two different values and deletes them again. This was chosen so
-- that sql_mode is NOT changed. It has NOT been proven that: it fails in strict AND non-strict sql_mode; the message
-- survives intact through Flyway; the message length is adequate (MySQL may cut long text); and a retry after flyway repair
-- starts cleanly. If any of that fails, the technique must be replaced under a new owner decision; it must not be patched
-- silently. The V159 strict-type-error technique was deliberately NOT used because it changes sql_mode.
--
-- SESSION STATE. This file changes NO session setting: not sql_mode, not lock_wait_timeout. It only creates TEMPORARY
-- tables and user variables (names starting v160_), which belong to the session and are dropped or left to the session end.
-- A failed run leaves the temporary tables and variables behind until that session closes; a failed migration session must
-- be closed, never reused. Cleanup is not guaranteed after an SQL error or a killed connection.
--
-- LOCK WAIT (OPEN, deferred to Gate C). ALTER TABLE waits for a metadata lock held by any open transaction on the table.
-- MySQL documents the default lock_wait_timeout as 31536000 seconds (one year), so without a bound this migration can wait
-- for a very long time behind a long-running transaction. The bound is a required operational setting, NOT set here because
-- its value has not been chosen: it must come from operator measurements and be verified in disposable-database tests.
-- Until then, run the migration only in a window with the application stopped, and be ready to kill the session.
--
-- ALGORITHM = COPY, LOCK = SHARED (UNVERIFIED). The clauses ask for a table rebuild that allows reads and blocks writes,
-- which is what the MySQL documentation describes for changing a column type. It has NOT been verified for each supported
-- server version, for foreign-key parent/child locking (delivery_note_lines references sale_lines, and
-- stock_movements.inventory_snapshot_id references inventory_snapshots, from the uncommitted V152-V159 work) or at realistic table
-- sizes. The duration and impact of the rebuilds are unknown. Stated explicitly so the server refuses rather than silently
-- choosing another mode.
--
-- DEPENDENT OBJECTS. The migration stops if, in the current schema, it finds: a trigger attached to one of the six tables;
-- a view that directly uses one of them; a view that reaches one of them through other views (recursive search); or another
-- trigger whose body text mentions one of the six table names (conservative text search using INSTR, a plain substring
-- match on the lower-cased body; it can match comments or strings).
-- LIMITS: the checks read INFORMATION_SCHEMA, which only shows objects the migration account may see, so a restricted
-- account can see an incomplete list. They do not look at stored routines, events, triggers in other schemas, dynamic SQL or
-- application code. A stop here is only a best-effort check: the privileged operator preflight stays authoritative and
-- must also cover stored routines, events, privileges and live definitions BEFORE this file is run.
--
-- INDEXES AND FOREIGN KEYS. Before any ALTER the migration records, row by row, every index column and every foreign key
-- column that involves the six tables (names, positions, columns, uniqueness, types, referenced table and column, rules).
-- After the ALTERs it records the same again and requires an exact match in both directions. Counts alone are not compared.
--
-- MYSQL VERSION. MySQL 8.0.16 or later is required and MariaDB is refused (approved decision). The tag mysql:8.0 in the
-- compose files does not pin a patch level, so the check is made at run time.
--
-- FLYWAY FAILURE AND RECOVERY (do not skip steps; nothing below has been exercised).
--   1. Stop every application instance that could run migrations or use the affected schema.
--   2. Look at the migration history read-only (flyway info / validate) and at the live schema independently.
--   3. Confirm the failed V160 row is the ONLY history problem. V152-V159 were uncommitted when this was written; an
--      environment that applied an earlier draft of one of them shows a checksum mismatch, and repair would silently
--      overwrite it.
--   4. Find out which tables were already widened (the message of the failed run names the step).
--   5. Fix the real cause (lock, disk, drift, dependent object) before any retry.
--   6. Only then, and only when separately authorized, run flyway repair. It removes the failed history row. It does NOT
--      undo DDL and does not look at the schema.
--   7. Run migrate again. The classification above makes a partly widened schema a safe starting point.
--   8. Verify all 13 columns against the target definitions and the dependent objects again.
--   9. Start the application only after that. Keep fractional quantities switched off until the separate schema-gate and
--      application-safety work has been approved and verified.
--   Never use flyway clean, never delete history rows by hand, never edit this file after any environment applied it
--   (fix forward with a new version). Repair cannot repair a damaged schema: the backup is the recovery for that.
--
-- Diagnostics: a stop message names the phase and the first offending table.column with the definition seen
-- (type, NULL/NOT NULL, default, EXTRA, comment) and says it is neither legacy nor target. The approved legacy and target
-- definitions are in this header. MySQL may shorten long messages.
--
-- Operator query (read only) showing the 13 live definitions:
--   SELECT TABLE_NAME, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_DEFAULT, EXTRA, COLUMN_COMMENT, GENERATION_EXPRESSION
--   FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')
--   AND COLUMN_NAME IN ('quantity','refunded_quantity','delivered_quantity','stock_deducted_quantity','counted_quantity',
--   'variance_quantity','expected_at_count','applied_variance') ORDER BY TABLE_NAME, ORDINAL_POSITION;
-- 0. clean session objects (a retry in the same session must not trip over leftovers)
DROP TEMPORARY TABLE IF EXISTS v160_gate, v160_spec, v160_colstate, v160_snap_before, v160_snap_after;
CREATE TEMPORARY TABLE v160_gate (msg VARCHAR(255) NOT NULL, PRIMARY KEY (msg)) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v160_spec (tbl VARCHAR(64) NOT NULL, col VARCHAR(64) NOT NULL, legacy_type VARCHAR(20) NOT NULL,
  target_type VARCHAR(20) NOT NULL, nullable VARCHAR(3) NOT NULL, dkind VARCHAR(4) NOT NULL, PRIMARY KEY (tbl, col))
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v160_colstate (tbl VARCHAR(64) NOT NULL, col VARCHAR(64) NOT NULL, st CHAR(1) NOT NULL, found VARCHAR(80) NOT NULL)
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v160_snap_before (k CHAR(1) NOT NULL, t VARCHAR(64) NULL, n VARCHAR(64) NULL, pos INT NULL, c VARCHAR(64) NULL,
  a1 VARCHAR(64) NULL, a2 VARCHAR(64) NULL, a3 VARCHAR(64) NULL, a4 VARCHAR(64) NULL, a5 VARCHAR(64) NULL)
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v160_snap_after (k CHAR(1) NOT NULL, t VARCHAR(64) NULL, n VARCHAR(64) NULL, pos INT NULL, c VARCHAR(64) NULL,
  a1 VARCHAR(64) NULL, a2 VARCHAR(64) NULL, a3 VARCHAR(64) NULL, a4 VARCHAR(64) NULL, a5 VARCHAR(64) NULL)
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;

-- the 13 approved columns: legacy and target types, nullability, and default kind (ZERO = numeric zero, NONE = no default)
INSERT INTO v160_spec (tbl, col, legacy_type, target_type, nullable, dkind) VALUES
('delivery_note_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('kitchen_ticket_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('inventory_snapshots', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'NONE'),
('inventory_snapshots', 'counted_quantity', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE'),
('inventory_snapshots', 'variance_quantity', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE'),
('inventory_snapshots', 'expected_at_count', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE'),
('inventory_snapshots', 'applied_variance', 'decimal(18,2)', 'decimal(22,6)', 'YES', 'NONE'),
('stock_items', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'ZERO'),
('sale_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('sale_lines', 'refunded_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO'),
('sale_lines', 'delivered_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO'),
('sale_lines', 'stock_deducted_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO'),
('stock_movements', 'quantity', 'decimal(18,2)', 'decimal(22,6)', 'NO', 'NONE');

-- 1. the server must be MySQL 8.0.16 or later, and not MariaDB
SET @v160_phase := 'server';
SET @v160_ver := SUBSTRING_INDEX(@@version, '-', 1);
SET @v160_ver_num := CAST(SUBSTRING_INDEX(@v160_ver, '.', 1) AS UNSIGNED) * 10000
                   + CAST(SUBSTRING_INDEX(SUBSTRING_INDEX(@v160_ver, '.', 2), '.', -1) AS UNSIGNED) * 100
                   + CAST(SUBSTRING_INDEX(@v160_ver, '.', -1) AS UNSIGNED);
SET @v160_ok := IFNULL(NOT (@@version LIKE '%MariaDB%' OR @@version_comment LIKE '%MariaDB%' OR @v160_ver_num < 80016), 0);
SET @v160_msg := CONCAT('V160 stop (server): needs MySQL 8.0.16+, found ', LEFT(@@version, 40), '. No DDL.');
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;

-- 2. classify all 13 columns; stop on any X or any mixed table, before any DDL
SET @v160_phase := 'preflight';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v160_mixed := (SELECT tbl FROM v160_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_bad IS NULL AND @v160_mixed IS NULL AND @v160_rows = 13, 0);
SET @v160_msg := CONCAT('V160 stop (', @v160_phase, '): ',
  IF(@v160_rows <> 13, 'the column list is incomplete',
     IF(@v160_bad IS NOT NULL, CONCAT(@v160_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v160_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;

-- 3. dependent objects (best effort; see the header for the limits). Still before any DDL.
SET @v160_trg_on := (SELECT COUNT(*) FROM information_schema.TRIGGERS
  WHERE EVENT_OBJECT_SCHEMA = DATABASE() AND EVENT_OBJECT_TABLE IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements'));
SET @v160_trg_txt := (SELECT COUNT(*) FROM information_schema.TRIGGERS
  WHERE TRIGGER_SCHEMA = DATABASE() AND (INSTR(LOWER(ACTION_STATEMENT), 'delivery_note_lines') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'kitchen_ticket_lines') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'inventory_snapshots') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'stock_items') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'sale_lines') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'stock_movements') > 0));
SET @v160_views := (WITH RECURSIVE dep (vschema, vname) AS (
    SELECT CONVERT(VIEW_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin, CONVERT(VIEW_NAME USING utf8mb4) COLLATE utf8mb4_bin
      FROM information_schema.VIEW_TABLE_USAGE
     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')
    UNION
    SELECT CONVERT(u.VIEW_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin, CONVERT(u.VIEW_NAME USING utf8mb4) COLLATE utf8mb4_bin
      FROM information_schema.VIEW_TABLE_USAGE u
      JOIN dep ON CONVERT(u.TABLE_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin = dep.vschema
              AND CONVERT(u.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin = dep.vname)
  SELECT COUNT(*) FROM dep);
SET @v160_ok := IFNULL(@v160_trg_on = 0 AND @v160_trg_txt = 0 AND @v160_views = 0, 0);
SET @v160_msg := CONCAT('V160 stop (dependents): triggers on the tables=', IFNULL(@v160_trg_on, '?'),
  ', trigger text matches=', IFNULL(@v160_trg_txt, '?'), ', views=', IFNULL(@v160_views, '?'), '. Review first. No DDL.');
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;

-- 4. record index and foreign key definitions of the six tables (and foreign keys that point at them) before any DDL
INSERT INTO v160_snap_before (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'I', TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX, COLUMN_NAME, NON_UNIQUE, INDEX_TYPE, SUB_PART, COLLATION, IS_VISIBLE
  FROM information_schema.STATISTICS
 WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements');
INSERT INTO v160_snap_before (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'F', kcu.TABLE_NAME, kcu.CONSTRAINT_NAME, kcu.ORDINAL_POSITION, kcu.COLUMN_NAME, kcu.REFERENCED_TABLE_NAME,
       kcu.REFERENCED_COLUMN_NAME, rc.UPDATE_RULE, rc.DELETE_RULE, NULL
  FROM information_schema.KEY_COLUMN_USAGE kcu
  JOIN information_schema.REFERENTIAL_CONSTRAINTS rc
    ON CONVERT(rc.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin
 WHERE kcu.TABLE_SCHEMA = DATABASE() AND kcu.REFERENCED_TABLE_NAME IS NOT NULL
   AND (kcu.TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements') OR kcu.REFERENCED_TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements'));
SET @v160_snap_rows := (SELECT COUNT(*) FROM v160_snap_before WHERE k = 'I');
SET @v160_ok := IFNULL(@v160_snap_rows > 0, 0);
SET @v160_msg := 'V160 stop (snapshot): no index metadata could be read for the six tables. No DDL.';
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;

-- 5. one ALTER TABLE per table, in a fixed PROVISIONAL order. Each table is classified again immediately before its ALTER;
--    an L table is widened, a G table is skipped, anything else stops the migration (earlier tables may already be widened).
-- 5.1 delivery_note_lines
SET @v160_phase := 'before delivery_note_lines';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v160_mixed := (SELECT tbl FROM v160_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_bad IS NULL AND @v160_mixed IS NULL AND @v160_rows = 13, 0);
SET @v160_msg := CONCAT('V160 stop (', @v160_phase, '): ',
  IF(@v160_rows <> 13, 'the column list is incomplete',
     IF(@v160_bad IS NOT NULL, CONCAT(@v160_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v160_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;
SET @v160_sql := IF((SELECT SUM(st = 'L') FROM v160_colstate WHERE tbl = 'delivery_note_lines') = 1,
  'ALTER TABLE delivery_note_lines MODIFY COLUMN quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v160_stmt FROM @v160_sql; EXECUTE v160_stmt; DEALLOCATE PREPARE v160_stmt;

-- 5.2 kitchen_ticket_lines
SET @v160_phase := 'before kitchen_ticket_lines';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v160_mixed := (SELECT tbl FROM v160_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_bad IS NULL AND @v160_mixed IS NULL AND @v160_rows = 13, 0);
SET @v160_msg := CONCAT('V160 stop (', @v160_phase, '): ',
  IF(@v160_rows <> 13, 'the column list is incomplete',
     IF(@v160_bad IS NOT NULL, CONCAT(@v160_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v160_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;
SET @v160_sql := IF((SELECT SUM(st = 'L') FROM v160_colstate WHERE tbl = 'kitchen_ticket_lines') = 1,
  'ALTER TABLE kitchen_ticket_lines MODIFY COLUMN quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v160_stmt FROM @v160_sql; EXECUTE v160_stmt; DEALLOCATE PREPARE v160_stmt;

-- 5.3 inventory_snapshots
SET @v160_phase := 'before inventory_snapshots';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v160_mixed := (SELECT tbl FROM v160_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_bad IS NULL AND @v160_mixed IS NULL AND @v160_rows = 13, 0);
SET @v160_msg := CONCAT('V160 stop (', @v160_phase, '): ',
  IF(@v160_rows <> 13, 'the column list is incomplete',
     IF(@v160_bad IS NOT NULL, CONCAT(@v160_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v160_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;
SET @v160_sql := IF((SELECT SUM(st = 'L') FROM v160_colstate WHERE tbl = 'inventory_snapshots') = 5,
  'ALTER TABLE inventory_snapshots MODIFY COLUMN quantity DECIMAL(22,6) NOT NULL, MODIFY COLUMN counted_quantity DECIMAL(22,6) NULL DEFAULT NULL, MODIFY COLUMN variance_quantity DECIMAL(22,6) NULL DEFAULT NULL, MODIFY COLUMN expected_at_count DECIMAL(22,6) NULL DEFAULT NULL, MODIFY COLUMN applied_variance DECIMAL(22,6) NULL DEFAULT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v160_stmt FROM @v160_sql; EXECUTE v160_stmt; DEALLOCATE PREPARE v160_stmt;

-- 5.4 stock_items
SET @v160_phase := 'before stock_items';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v160_mixed := (SELECT tbl FROM v160_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_bad IS NULL AND @v160_mixed IS NULL AND @v160_rows = 13, 0);
SET @v160_msg := CONCAT('V160 stop (', @v160_phase, '): ',
  IF(@v160_rows <> 13, 'the column list is incomplete',
     IF(@v160_bad IS NOT NULL, CONCAT(@v160_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v160_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;
SET @v160_sql := IF((SELECT SUM(st = 'L') FROM v160_colstate WHERE tbl = 'stock_items') = 1,
  'ALTER TABLE stock_items MODIFY COLUMN quantity DECIMAL(22,6) NOT NULL DEFAULT 0.000000, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v160_stmt FROM @v160_sql; EXECUTE v160_stmt; DEALLOCATE PREPARE v160_stmt;

-- 5.5 sale_lines
SET @v160_phase := 'before sale_lines';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v160_mixed := (SELECT tbl FROM v160_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_bad IS NULL AND @v160_mixed IS NULL AND @v160_rows = 13, 0);
SET @v160_msg := CONCAT('V160 stop (', @v160_phase, '): ',
  IF(@v160_rows <> 13, 'the column list is incomplete',
     IF(@v160_bad IS NOT NULL, CONCAT(@v160_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v160_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;
SET @v160_sql := IF((SELECT SUM(st = 'L') FROM v160_colstate WHERE tbl = 'sale_lines') = 4,
  'ALTER TABLE sale_lines MODIFY COLUMN quantity DECIMAL(22,3) NOT NULL, MODIFY COLUMN refunded_quantity DECIMAL(22,3) NOT NULL DEFAULT 0.000, MODIFY COLUMN delivered_quantity DECIMAL(22,3) NOT NULL DEFAULT 0.000, MODIFY COLUMN stock_deducted_quantity DECIMAL(22,3) NOT NULL DEFAULT 0.000, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v160_stmt FROM @v160_sql; EXECUTE v160_stmt; DEALLOCATE PREPARE v160_stmt;

-- 5.6 stock_movements
SET @v160_phase := 'before stock_movements';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v160_mixed := (SELECT tbl FROM v160_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_bad IS NULL AND @v160_mixed IS NULL AND @v160_rows = 13, 0);
SET @v160_msg := CONCAT('V160 stop (', @v160_phase, '): ',
  IF(@v160_rows <> 13, 'the column list is incomplete',
     IF(@v160_bad IS NOT NULL, CONCAT(@v160_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v160_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;
SET @v160_sql := IF((SELECT SUM(st = 'L') FROM v160_colstate WHERE tbl = 'stock_movements') = 1,
  'ALTER TABLE stock_movements MODIFY COLUMN quantity DECIMAL(22,6) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v160_stmt FROM @v160_sql; EXECUTE v160_stmt; DEALLOCATE PREPARE v160_stmt;

-- 6. after all ALTERs: every one of the 13 columns must be exactly at its target definition
SET @v160_phase := 'after ALTER';
DELETE FROM v160_colstate;
INSERT INTO v160_colstate (tbl, col, st, found)
SELECT s.tbl, s.col,
       CASE
         WHEN c.col IS NULL THEN 'X'
         WHEN c.dtype = 'decimal' AND c.nullable = s.nullable AND c.extra = '' AND c.cmt = '' AND c.genexpr = ''
              AND ((s.dkind = 'ZERO' AND c.dflt IS NOT NULL AND CAST(c.dflt AS DECIMAL(30,10)) = 0)
                OR (s.dkind = 'NONE' AND c.dflt IS NULL))
           THEN CASE WHEN c.ctype = s.legacy_type THEN 'L' WHEN c.ctype = s.target_type THEN 'G' ELSE 'X' END
         ELSE 'X'
       END,
       LEFT(CONCAT(IFNULL(c.ctype, 'MISSING'), ' ', IFNULL(c.nullable, '?'), ' dflt=', IFNULL(c.dflt, 'NULL'),
                   IF(c.extra <> '', CONCAT(' ', c.extra), ''), IF(c.cmt <> '', ' +comment', '')), 60)
FROM v160_spec s
LEFT JOIN (SELECT CONVERT(TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin AS tbl,
                  CONVERT(COLUMN_NAME USING utf8mb4) COLLATE utf8mb4_bin AS col,
                  CONVERT(COLUMN_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS ctype,
                  CONVERT(DATA_TYPE USING utf8mb4) COLLATE utf8mb4_bin AS dtype,
                  CONVERT(IS_NULLABLE USING utf8mb4) COLLATE utf8mb4_bin AS nullable,
                  CONVERT(COLUMN_DEFAULT USING utf8mb4) COLLATE utf8mb4_bin AS dflt,
                  CONVERT(EXTRA USING utf8mb4) COLLATE utf8mb4_bin AS extra,
                  CONVERT(COLUMN_COMMENT USING utf8mb4) COLLATE utf8mb4_bin AS cmt,
                  CONVERT(IFNULL(GENERATION_EXPRESSION, '') USING utf8mb4) COLLATE utf8mb4_bin AS genexpr
             FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v160_notg := (SELECT COUNT(*) FROM v160_colstate WHERE st <> 'G');
SET @v160_first := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v160_colstate WHERE st <> 'G' ORDER BY tbl, col LIMIT 1);
SET @v160_rows := (SELECT COUNT(*) FROM v160_colstate);
SET @v160_ok := IFNULL(@v160_rows = 13 AND @v160_notg = 0, 0);
SET @v160_msg := CONCAT('V160 stop (after ALTER): ', IFNULL(@v160_first, 'the column list is incomplete'), ' - not at target');
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;

-- 7. index and foreign key definitions must be exactly what they were before, compared row by row in both directions
INSERT INTO v160_snap_after (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'I', TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX, COLUMN_NAME, NON_UNIQUE, INDEX_TYPE, SUB_PART, COLLATION, IS_VISIBLE
  FROM information_schema.STATISTICS
 WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements');
INSERT INTO v160_snap_after (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'F', kcu.TABLE_NAME, kcu.CONSTRAINT_NAME, kcu.ORDINAL_POSITION, kcu.COLUMN_NAME, kcu.REFERENCED_TABLE_NAME,
       kcu.REFERENCED_COLUMN_NAME, rc.UPDATE_RULE, rc.DELETE_RULE, NULL
  FROM information_schema.KEY_COLUMN_USAGE kcu
  JOIN information_schema.REFERENTIAL_CONSTRAINTS rc
    ON CONVERT(rc.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin
 WHERE kcu.TABLE_SCHEMA = DATABASE() AND kcu.REFERENCED_TABLE_NAME IS NOT NULL
   AND (kcu.TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements') OR kcu.REFERENCED_TABLE_NAME IN ('delivery_note_lines', 'kitchen_ticket_lines', 'inventory_snapshots', 'stock_items', 'sale_lines', 'stock_movements'));
SET @v160_lost := (SELECT COUNT(*) FROM v160_snap_before b WHERE NOT EXISTS (SELECT 1 FROM v160_snap_after a WHERE a.k <=> b.k AND a.t <=> b.t AND a.n <=> b.n AND a.pos <=> b.pos AND a.c <=> b.c AND a.a1 <=> b.a1 AND a.a2 <=> b.a2 AND a.a3 <=> b.a3 AND a.a4 <=> b.a4 AND a.a5 <=> b.a5));
SET @v160_gained := (SELECT COUNT(*) FROM v160_snap_after a WHERE NOT EXISTS (SELECT 1 FROM v160_snap_before b WHERE b.k <=> a.k AND b.t <=> a.t AND b.n <=> a.n AND b.pos <=> a.pos AND b.c <=> a.c AND b.a1 <=> a.a1 AND b.a2 <=> a.a2 AND b.a3 <=> a.a3 AND b.a4 <=> a.a4 AND b.a5 <=> a.a5));
SET @v160_ok := IFNULL(@v160_lost = 0 AND @v160_gained = 0, 0);
SET @v160_msg := CONCAT('V160 stop (after ALTER): index or foreign key definitions changed, missing=', IFNULL(@v160_lost, '?'),
  ', new=', IFNULL(@v160_gained, '?'));
INSERT INTO v160_gate (msg) VALUES (IF(@v160_ok, 'a', @v160_msg)), (IF(@v160_ok, 'b', @v160_msg));
DELETE FROM v160_gate;

-- 8. success path only: drop the temporary tables. An SQL error skips this; the session end drops them.
DROP TEMPORARY TABLE v160_gate, v160_spec, v160_colstate, v160_snap_before, v160_snap_after;
