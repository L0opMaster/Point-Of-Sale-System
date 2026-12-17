-- V161: widen the 16 document quantity columns to DECIMAL(22,3).
--
-- WHY. Quantities a user types are limited to 3 decimals everywhere (sale lines already hold DECIMAL(22,3) since V160).
-- Transfer, purchasing and production DOCUMENT lines still held DECIMAL(18,2), so a 3-decimal quantity would have been
-- rounded by the database and the document would disagree with the stock movement it caused. After this migration a document
-- line holds exactly what the application accepts. Stock rows and movements stay DECIMAL(22,6) (V160) for converted quantities.
--
-- WHAT. Only the TYPE of 16 columns in 12 tables changes (legacy DECIMAL(18,2) -> DECIMAL(22,3)); no row is read for its data,
-- rewritten or deleted:
--   production_recipes.output_quantity, production_recipe_lines.component_quantity, product_bundle_components.component_quantity,
--   purchase_rfq_lines.requested_quantity, production_orders.planned_quantity/produced_quantity/waste_quantity (default 0),
--   production_order_lines.planned_quantity/consumed_quantity, supplier_invoice_lines.quantity, purchase_return_lines.quantity,
--   goods_receipt_lines.received_quantity, purchase_order_lines.ordered_quantity/received_quantity (default 0),
--   stock_transfer_lines.quantity, purchase_lines.quantity.
-- Not widened on purpose: shifts.variance (money), supplier_catalog_items.minimum_order_quantity, price_list_items.minimum_order_qty,
-- daily_purchases.quantity (already DECIMAL(15,3)).
--
-- SAME SAFETY MODEL AS V160 (read V160's header for the reasoning). Each column is classified L (exactly the legacy definition),
-- G (exactly the target) or X (anything else). All L -> widen; all G -> alter nothing; L tables and G tables mixed with no M/X
-- -> resume; a table mixing L and G columns, or any X, stops BEFORE any DDL. Server must be MySQL 8.0.16+ (not MariaDB).
-- Triggers and views over the tables stop the migration before any DDL. Index and foreign-key definitions are recorded before
-- and compared after, in both directions. One ALTER TABLE per table, ALGORITHM = COPY, LOCK = SHARED (a table rebuild that allows
-- reads and blocks writes): run it with the application stopped. DDL is not transactional: a failed run leaves earlier tables
-- widened; fix the cause, run flyway repair, migrate again (the classification makes a half-widened schema a safe start).
-- The session settings (sql_mode, lock_wait_timeout) are not changed; lock_wait_timeout defaults to one year, so bound it
-- operationally. Tested here against legacy data on MySQL 8.0.46 in strict and non-strict sql_mode; NOT tested on large
-- tables or other server versions. V161 joins the coupled block V152-V162: never apply it, or release the code that depends
-- on it, on its own.
--
-- Operator query (read only) showing the 16 live definitions:
--   SELECT TABLE_NAME, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_DEFAULT FROM information_schema.COLUMNS
--   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')
--   AND COLUMN_NAME LIKE '%quantity%' ORDER BY TABLE_NAME, ORDINAL_POSITION;
-- 0. clean session objects (a retry in the same session must not trip over leftovers)
DROP TEMPORARY TABLE IF EXISTS v161_gate, v161_spec, v161_colstate, v161_snap_before, v161_snap_after;
CREATE TEMPORARY TABLE v161_gate (msg VARCHAR(255) NOT NULL, PRIMARY KEY (msg)) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v161_spec (tbl VARCHAR(64) NOT NULL, col VARCHAR(64) NOT NULL, legacy_type VARCHAR(20) NOT NULL,
  target_type VARCHAR(20) NOT NULL, nullable VARCHAR(3) NOT NULL, dkind VARCHAR(4) NOT NULL, PRIMARY KEY (tbl, col))
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v161_colstate (tbl VARCHAR(64) NOT NULL, col VARCHAR(64) NOT NULL, st CHAR(1) NOT NULL, found VARCHAR(80) NOT NULL)
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v161_snap_before (k CHAR(1) NOT NULL, t VARCHAR(64) NULL, n VARCHAR(64) NULL, pos INT NULL, c VARCHAR(64) NULL,
  a1 VARCHAR(64) NULL, a2 VARCHAR(64) NULL, a3 VARCHAR(64) NULL, a4 VARCHAR(64) NULL, a5 VARCHAR(64) NULL)
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;
CREATE TEMPORARY TABLE v161_snap_after (k CHAR(1) NOT NULL, t VARCHAR(64) NULL, n VARCHAR(64) NULL, pos INT NULL, c VARCHAR(64) NULL,
  a1 VARCHAR(64) NULL, a2 VARCHAR(64) NULL, a3 VARCHAR(64) NULL, a4 VARCHAR(64) NULL, a5 VARCHAR(64) NULL)
  ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_bin;

-- the 16 approved columns: legacy and target types, nullability, and default kind (ZERO = numeric zero, NONE = no default)
INSERT INTO v161_spec (tbl, col, legacy_type, target_type, nullable, dkind) VALUES
('production_recipes', 'output_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('production_recipe_lines', 'component_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('product_bundle_components', 'component_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('purchase_rfq_lines', 'requested_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('production_orders', 'planned_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('production_orders', 'produced_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('production_orders', 'waste_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO'),
('production_order_lines', 'planned_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('production_order_lines', 'consumed_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('supplier_invoice_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('purchase_return_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('goods_receipt_lines', 'received_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('purchase_order_lines', 'ordered_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('purchase_order_lines', 'received_quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'ZERO'),
('stock_transfer_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE'),
('purchase_lines', 'quantity', 'decimal(18,2)', 'decimal(22,3)', 'NO', 'NONE');

-- 1. the server must be MySQL 8.0.16 or later, and not MariaDB
SET @v161_phase := 'server';
SET @v161_ver := SUBSTRING_INDEX(@@version, '-', 1);
SET @v161_ver_num := CAST(SUBSTRING_INDEX(@v161_ver, '.', 1) AS UNSIGNED) * 10000
                   + CAST(SUBSTRING_INDEX(SUBSTRING_INDEX(@v161_ver, '.', 2), '.', -1) AS UNSIGNED) * 100
                   + CAST(SUBSTRING_INDEX(@v161_ver, '.', -1) AS UNSIGNED);
SET @v161_ok := IFNULL(NOT (@@version LIKE '%MariaDB%' OR @@version_comment LIKE '%MariaDB%' OR @v161_ver_num < 80016), 0);
SET @v161_msg := CONCAT('V161 stop (server): needs MySQL 8.0.16+, found ', LEFT(@@version, 40), '. No DDL.');
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;

-- 2. classify all 13 columns; stop on any X or any mixed table, before any DDL
SET @v161_phase := 'preflight';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;

-- 3. dependent objects (best effort; see the header for the limits). Still before any DDL.
SET @v161_trg_on := (SELECT COUNT(*) FROM information_schema.TRIGGERS
  WHERE EVENT_OBJECT_SCHEMA = DATABASE() AND EVENT_OBJECT_TABLE IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines'));
SET @v161_trg_txt := (SELECT COUNT(*) FROM information_schema.TRIGGERS
  WHERE TRIGGER_SCHEMA = DATABASE() AND (INSTR(LOWER(ACTION_STATEMENT), 'delivery_note_lines') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'kitchen_ticket_lines') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'inventory_snapshots') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'stock_items') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'sale_lines') > 0
       OR INSTR(LOWER(ACTION_STATEMENT), 'stock_movements') > 0));
SET @v161_views := (WITH RECURSIVE dep (vschema, vname) AS (
    SELECT CONVERT(VIEW_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin, CONVERT(VIEW_NAME USING utf8mb4) COLLATE utf8mb4_bin
      FROM information_schema.VIEW_TABLE_USAGE
     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')
    UNION
    SELECT CONVERT(u.VIEW_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin, CONVERT(u.VIEW_NAME USING utf8mb4) COLLATE utf8mb4_bin
      FROM information_schema.VIEW_TABLE_USAGE u
      JOIN dep ON CONVERT(u.TABLE_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin = dep.vschema
              AND CONVERT(u.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin = dep.vname)
  SELECT COUNT(*) FROM dep);
SET @v161_ok := IFNULL(@v161_trg_on = 0 AND @v161_trg_txt = 0 AND @v161_views = 0, 0);
SET @v161_msg := CONCAT('V161 stop (dependents): triggers on the tables=', IFNULL(@v161_trg_on, '?'),
  ', trigger text matches=', IFNULL(@v161_trg_txt, '?'), ', views=', IFNULL(@v161_views, '?'), '. Review first. No DDL.');
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;

-- 4. record index and foreign key definitions of the six tables (and foreign keys that point at them) before any DDL
INSERT INTO v161_snap_before (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'I', TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX, COLUMN_NAME, NON_UNIQUE, INDEX_TYPE, SUB_PART, COLLATION, IS_VISIBLE
  FROM information_schema.STATISTICS
 WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines');
INSERT INTO v161_snap_before (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'F', kcu.TABLE_NAME, kcu.CONSTRAINT_NAME, kcu.ORDINAL_POSITION, kcu.COLUMN_NAME, kcu.REFERENCED_TABLE_NAME,
       kcu.REFERENCED_COLUMN_NAME, rc.UPDATE_RULE, rc.DELETE_RULE, NULL
  FROM information_schema.KEY_COLUMN_USAGE kcu
  JOIN information_schema.REFERENTIAL_CONSTRAINTS rc
    ON CONVERT(rc.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin
 WHERE kcu.TABLE_SCHEMA = DATABASE() AND kcu.REFERENCED_TABLE_NAME IS NOT NULL
   AND (kcu.TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines') OR kcu.REFERENCED_TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines'));
SET @v161_snap_rows := (SELECT COUNT(*) FROM v161_snap_before WHERE k = 'I');
SET @v161_ok := IFNULL(@v161_snap_rows > 0, 0);
SET @v161_msg := 'V161 stop (snapshot): no index metadata could be read for the six tables. No DDL.';
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;

-- 5. one ALTER TABLE per table, in a fixed PROVISIONAL order (smaller or colder tables first). Each table is classified again
--    immediately before its ALTER; an L table is widened, a G table is skipped, anything else stops the migration.
-- 5.1 production_recipes
SET @v161_phase := 'before production_recipes';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'production_recipes') = 1,
  'ALTER TABLE production_recipes MODIFY COLUMN output_quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.2 production_recipe_lines
SET @v161_phase := 'before production_recipe_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'production_recipe_lines') = 1,
  'ALTER TABLE production_recipe_lines MODIFY COLUMN component_quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.3 product_bundle_components
SET @v161_phase := 'before product_bundle_components';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'product_bundle_components') = 1,
  'ALTER TABLE product_bundle_components MODIFY COLUMN component_quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.4 purchase_rfq_lines
SET @v161_phase := 'before purchase_rfq_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'purchase_rfq_lines') = 1,
  'ALTER TABLE purchase_rfq_lines MODIFY COLUMN requested_quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.5 production_orders
SET @v161_phase := 'before production_orders';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'production_orders') = 3,
  'ALTER TABLE production_orders MODIFY COLUMN planned_quantity DECIMAL(22,3) NOT NULL, MODIFY COLUMN produced_quantity DECIMAL(22,3) NOT NULL, MODIFY COLUMN waste_quantity DECIMAL(22,3) NOT NULL DEFAULT 0.000, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.6 production_order_lines
SET @v161_phase := 'before production_order_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'production_order_lines') = 2,
  'ALTER TABLE production_order_lines MODIFY COLUMN planned_quantity DECIMAL(22,3) NOT NULL, MODIFY COLUMN consumed_quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.7 supplier_invoice_lines
SET @v161_phase := 'before supplier_invoice_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'supplier_invoice_lines') = 1,
  'ALTER TABLE supplier_invoice_lines MODIFY COLUMN quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.8 purchase_return_lines
SET @v161_phase := 'before purchase_return_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'purchase_return_lines') = 1,
  'ALTER TABLE purchase_return_lines MODIFY COLUMN quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.9 goods_receipt_lines
SET @v161_phase := 'before goods_receipt_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'goods_receipt_lines') = 1,
  'ALTER TABLE goods_receipt_lines MODIFY COLUMN received_quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.10 purchase_order_lines
SET @v161_phase := 'before purchase_order_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'purchase_order_lines') = 2,
  'ALTER TABLE purchase_order_lines MODIFY COLUMN ordered_quantity DECIMAL(22,3) NOT NULL, MODIFY COLUMN received_quantity DECIMAL(22,3) NOT NULL DEFAULT 0.000, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.11 stock_transfer_lines
SET @v161_phase := 'before stock_transfer_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'stock_transfer_lines') = 1,
  'ALTER TABLE stock_transfer_lines MODIFY COLUMN quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 5.12 purchase_lines
SET @v161_phase := 'before purchase_lines';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_bad := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st = 'X' ORDER BY tbl, col LIMIT 1);
SET @v161_mixed := (SELECT tbl FROM v161_colstate GROUP BY tbl HAVING SUM(st = 'L') > 0 AND SUM(st = 'G') > 0 ORDER BY tbl LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_bad IS NULL AND @v161_mixed IS NULL AND @v161_rows = 16, 0);
SET @v161_msg := CONCAT('V161 stop (', @v161_phase, '): ',
  IF(@v161_rows <> 16, 'the column list is incomplete',
     IF(@v161_bad IS NOT NULL, CONCAT(@v161_bad, ' - neither legacy nor target'),
        CONCAT(IFNULL(@v161_mixed, '?'), ' mixes legacy and target columns'))));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;
SET @v161_sql := IF((SELECT SUM(st = 'L') FROM v161_colstate WHERE tbl = 'purchase_lines') = 1,
  'ALTER TABLE purchase_lines MODIFY COLUMN quantity DECIMAL(22,3) NOT NULL, ALGORITHM = COPY, LOCK = SHARED',
  'DO 0');
PREPARE v161_stmt FROM @v161_sql; EXECUTE v161_stmt; DEALLOCATE PREPARE v161_stmt;

-- 6. after all ALTERs: every one of the 13 columns must be exactly at its target definition
SET @v161_phase := 'after ALTER';
DELETE FROM v161_colstate;
INSERT INTO v161_colstate (tbl, col, st, found)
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
FROM v161_spec s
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
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines')) c
       ON c.tbl = s.tbl AND c.col = s.col;
SET @v161_notg := (SELECT COUNT(*) FROM v161_colstate WHERE st <> 'G');
SET @v161_first := (SELECT CONCAT(tbl, '.', col, ' is ', found) FROM v161_colstate WHERE st <> 'G' ORDER BY tbl, col LIMIT 1);
SET @v161_rows := (SELECT COUNT(*) FROM v161_colstate);
SET @v161_ok := IFNULL(@v161_rows = 16 AND @v161_notg = 0, 0);
SET @v161_msg := CONCAT('V161 stop (after ALTER): ', IFNULL(@v161_first, 'the column list is incomplete'), ' - not at target');
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;

-- 7. index and foreign key definitions must be exactly what they were before, compared row by row in both directions
INSERT INTO v161_snap_after (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'I', TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX, COLUMN_NAME, NON_UNIQUE, INDEX_TYPE, SUB_PART, COLLATION, IS_VISIBLE
  FROM information_schema.STATISTICS
 WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines');
INSERT INTO v161_snap_after (k, t, n, pos, c, a1, a2, a3, a4, a5)
SELECT 'F', kcu.TABLE_NAME, kcu.CONSTRAINT_NAME, kcu.ORDINAL_POSITION, kcu.COLUMN_NAME, kcu.REFERENCED_TABLE_NAME,
       kcu.REFERENCED_COLUMN_NAME, rc.UPDATE_RULE, rc.DELETE_RULE, NULL
  FROM information_schema.KEY_COLUMN_USAGE kcu
  JOIN information_schema.REFERENTIAL_CONSTRAINTS rc
    ON CONVERT(rc.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_SCHEMA USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.CONSTRAINT_NAME USING utf8mb4) COLLATE utf8mb4_bin
   AND CONVERT(rc.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin = CONVERT(kcu.TABLE_NAME USING utf8mb4) COLLATE utf8mb4_bin
 WHERE kcu.TABLE_SCHEMA = DATABASE() AND kcu.REFERENCED_TABLE_NAME IS NOT NULL
   AND (kcu.TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines') OR kcu.REFERENCED_TABLE_NAME IN ('production_recipes', 'production_recipe_lines', 'product_bundle_components', 'purchase_rfq_lines', 'production_orders', 'production_order_lines', 'supplier_invoice_lines', 'purchase_return_lines', 'goods_receipt_lines', 'purchase_order_lines', 'stock_transfer_lines', 'purchase_lines'));
SET @v161_lost := (SELECT COUNT(*) FROM v161_snap_before b WHERE NOT EXISTS (SELECT 1 FROM v161_snap_after a WHERE a.k <=> b.k AND a.t <=> b.t AND a.n <=> b.n AND a.pos <=> b.pos AND a.c <=> b.c AND a.a1 <=> b.a1 AND a.a2 <=> b.a2 AND a.a3 <=> b.a3 AND a.a4 <=> b.a4 AND a.a5 <=> b.a5));
SET @v161_gained := (SELECT COUNT(*) FROM v161_snap_after a WHERE NOT EXISTS (SELECT 1 FROM v161_snap_before b WHERE b.k <=> a.k AND b.t <=> a.t AND b.n <=> a.n AND b.pos <=> a.pos AND b.c <=> a.c AND b.a1 <=> a.a1 AND b.a2 <=> a.a2 AND b.a3 <=> a.a3 AND b.a4 <=> a.a4 AND b.a5 <=> a.a5));
SET @v161_ok := IFNULL(@v161_lost = 0 AND @v161_gained = 0, 0);
SET @v161_msg := CONCAT('V161 stop (after ALTER): index or foreign key definitions changed, missing=', IFNULL(@v161_lost, '?'),
  ', new=', IFNULL(@v161_gained, '?'));
INSERT INTO v161_gate (msg) VALUES (IF(@v161_ok, 'a', @v161_msg)), (IF(@v161_ok, 'b', @v161_msg));
DELETE FROM v161_gate;

-- 8. success path only: drop the temporary tables. An SQL error skips this; the session end drops them.
DROP TEMPORARY TABLE v161_gate, v161_spec, v161_colstate, v161_snap_before, v161_snap_after;
