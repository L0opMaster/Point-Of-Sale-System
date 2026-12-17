-- V177: tables and reservations belong to a store (multi-store step 5).
--
-- 1. tables.store_id (nullable FK to stores). Backfill: when the database has exactly ONE store, every table gets it; otherwise the
--    tables stay NULL (nobody can say whose table it is). They are listed by release-prep/multistore_enforce_readiness_readonly.sql and
--    assigned from the "Needs a store" list.
-- 2. The table number was globally unique (a UNIQUE index on tables.table_number). It becomes unique PER STORE: every unique index on
--    table_number alone is dropped and UNIQUE (store_id, table_number) added. Nothing can be duplicated by this - the old index was
--    stricter. (MySQL does not compare NULLs in a unique index, so tables with no store are also checked by the service.)
-- 3. reservations.store_id (nullable FK): the store of the table the reservation is for; a table with no store gives NULL.
-- 4. Dining sessions and combined bills take their store from their table, so they get no column of their own.
-- 5. business_settings.unassigned_ticket_alert_hours (default 4): after this many hours an open ticket with no store is highlighted in
--    the "Needs a store" list. Such tickets are never auto-voided.
-- Nothing is deleted and no existing migration is touched.

ALTER TABLE tables
    ADD COLUMN store_id BIGINT NULL,
    ADD CONSTRAINT fk_tables_store FOREIGN KEY (store_id) REFERENCES stores (id);

UPDATE tables
   SET store_id = (SELECT MIN(id) FROM stores)
 WHERE store_id IS NULL
   AND (SELECT COUNT(*) FROM stores) = 1;

-- drop every UNIQUE index that covers table_number alone (its name depends on how the table was created)
SET @uk1 := (SELECT s.INDEX_NAME FROM information_schema.STATISTICS s
              WHERE s.TABLE_SCHEMA = DATABASE() AND s.TABLE_NAME = 'tables' AND s.NON_UNIQUE = 0 AND s.INDEX_NAME <> 'PRIMARY'
                AND s.COLUMN_NAME = 'table_number'
                AND (SELECT COUNT(*) FROM information_schema.STATISTICS x
                      WHERE x.TABLE_SCHEMA = s.TABLE_SCHEMA AND x.TABLE_NAME = s.TABLE_NAME AND x.INDEX_NAME = s.INDEX_NAME) = 1
              ORDER BY s.INDEX_NAME LIMIT 1);
SET @sql := IF(@uk1 IS NULL, 'SELECT 1', CONCAT('ALTER TABLE tables DROP INDEX `', @uk1, '`'));
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @uk2 := (SELECT s.INDEX_NAME FROM information_schema.STATISTICS s
              WHERE s.TABLE_SCHEMA = DATABASE() AND s.TABLE_NAME = 'tables' AND s.NON_UNIQUE = 0 AND s.INDEX_NAME <> 'PRIMARY'
                AND s.COLUMN_NAME = 'table_number'
                AND (SELECT COUNT(*) FROM information_schema.STATISTICS x
                      WHERE x.TABLE_SCHEMA = s.TABLE_SCHEMA AND x.TABLE_NAME = s.TABLE_NAME AND x.INDEX_NAME = s.INDEX_NAME) = 1
              ORDER BY s.INDEX_NAME LIMIT 1);
SET @sql := IF(@uk2 IS NULL, 'SELECT 1', CONCAT('ALTER TABLE tables DROP INDEX `', @uk2, '`'));
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

ALTER TABLE tables ADD UNIQUE INDEX uk_tables_store_number (store_id, table_number);

ALTER TABLE reservations
    ADD COLUMN store_id BIGINT NULL,
    ADD CONSTRAINT fk_reservations_store FOREIGN KEY (store_id) REFERENCES stores (id),
    ADD INDEX idx_reservations_store (store_id);

UPDATE reservations r
    JOIN tables t ON t.id = r.table_id
   SET r.store_id = t.store_id
 WHERE r.store_id IS NULL;

UPDATE reservations
   SET store_id = (SELECT MIN(id) FROM stores)
 WHERE store_id IS NULL
   AND (SELECT COUNT(*) FROM stores) = 1;

ALTER TABLE business_settings
    ADD COLUMN unassigned_ticket_alert_hours INT NOT NULL DEFAULT 4;
