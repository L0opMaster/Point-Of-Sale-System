-- Hybrid inventory count: a physical count is a frozen event (counted_at / counted_by / expected_at_count /
-- variance_quantity), and posting adds the frozen variance to the CURRENT stock (applied_variance / posted_by) instead of
-- overwriting stock with the counted quantity. COUNT movements point back at the count line that produced them.
--
-- Existing rows keep NULL in every new column: counts made before this model have no counted_at / expected_at_count /
-- counted_by / posted_by that could be reconstructed, and none are invented here.

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'inventory_snapshots' AND COLUMN_NAME = 'counted_at');
SET @s := IF(@c = 0, 'ALTER TABLE inventory_snapshots ADD COLUMN counted_at TIMESTAMP(6) NULL', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'inventory_snapshots' AND COLUMN_NAME = 'counted_by_id');
SET @s := IF(@c = 0, 'ALTER TABLE inventory_snapshots ADD COLUMN counted_by_id BIGINT NULL', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'inventory_snapshots' AND COLUMN_NAME = 'expected_at_count');
SET @s := IF(@c = 0, 'ALTER TABLE inventory_snapshots ADD COLUMN expected_at_count DECIMAL(18,2) NULL', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'inventory_snapshots' AND COLUMN_NAME = 'applied_variance');
SET @s := IF(@c = 0, 'ALTER TABLE inventory_snapshots ADD COLUMN applied_variance DECIMAL(18,2) NULL', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'inventory_snapshots' AND COLUMN_NAME = 'posted_by_id');
SET @s := IF(@c = 0, 'ALTER TABLE inventory_snapshots ADD COLUMN posted_by_id BIGINT NULL', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'inventory_snapshots' AND CONSTRAINT_NAME = 'fk_inventory_snapshots_counted_by');
SET @s := IF(@c = 0, 'ALTER TABLE inventory_snapshots ADD CONSTRAINT fk_inventory_snapshots_counted_by FOREIGN KEY (counted_by_id) REFERENCES users(id)', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'inventory_snapshots' AND CONSTRAINT_NAME = 'fk_inventory_snapshots_posted_by');
SET @s := IF(@c = 0, 'ALTER TABLE inventory_snapshots ADD CONSTRAINT fk_inventory_snapshots_posted_by FOREIGN KEY (posted_by_id) REFERENCES users(id)', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'stock_movements' AND COLUMN_NAME = 'inventory_snapshot_id');
SET @s := IF(@c = 0, 'ALTER TABLE stock_movements ADD COLUMN inventory_snapshot_id BIGINT NULL', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'stock_movements' AND CONSTRAINT_NAME = 'fk_stock_movements_inventory_snapshot');
SET @s := IF(@c = 0, 'ALTER TABLE stock_movements ADD CONSTRAINT fk_stock_movements_inventory_snapshot FOREIGN KEY (inventory_snapshot_id) REFERENCES inventory_snapshots(id)', 'SELECT 1');
PREPARE stmt FROM @s; EXECUTE stmt; DEALLOCATE PREPARE stmt;
