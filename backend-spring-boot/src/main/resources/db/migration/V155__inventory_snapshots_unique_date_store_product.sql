-- One count line per (date, store, product). The application's existsBy check is only a fast path; this key is what
-- stops two concurrent "start count" requests from both inserting the whole snapshot.
-- Fails (rather than deleting or merging anything) if duplicate rows already exist: check first with
--   SELECT snapshot_date, store_id, product_id, COUNT(*) FROM inventory_snapshots
--   GROUP BY snapshot_date, store_id, product_id HAVING COUNT(*) > 1;

SET @uk_inventory_snapshots_exists := (
  SELECT COUNT(*)
  FROM INFORMATION_SCHEMA.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'inventory_snapshots'
    AND INDEX_NAME = 'uk_inventory_snapshots_date_store_product'
);
SET @uk_inventory_snapshots_sql := IF(
  @uk_inventory_snapshots_exists = 0,
  'ALTER TABLE inventory_snapshots ADD CONSTRAINT uk_inventory_snapshots_date_store_product UNIQUE (snapshot_date, store_id, product_id)',
  'SELECT 1'
);
PREPARE stmt FROM @uk_inventory_snapshots_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
