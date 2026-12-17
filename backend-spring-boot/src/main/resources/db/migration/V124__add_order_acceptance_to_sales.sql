-- Order acceptance workflow (SUBMITTED -> ACCEPTED / REJECTED) for
-- customer/waiter-submitted orders. Deliberately separate from `status`
-- (HOLD/PAID/VOID/...), which keeps its existing meaning untouched — see
-- Sale.acceptanceStatus's doc comment and SaleService#accept/#reject.

SET @acceptance_status_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'acceptance_status'
);
SET @sql := IF(@acceptance_status_exists = 0,
  'ALTER TABLE sales ADD COLUMN acceptance_status VARCHAR(20) NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @accepted_at_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'accepted_at'
);
SET @sql := IF(@accepted_at_exists = 0,
  'ALTER TABLE sales ADD COLUMN accepted_at TIMESTAMP NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @accepted_by_id_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'accepted_by_id'
);
SET @sql := IF(@accepted_by_id_exists = 0,
  'ALTER TABLE sales ADD COLUMN accepted_by_id BIGINT NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @rejected_at_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'rejected_at'
);
SET @sql := IF(@rejected_at_exists = 0,
  'ALTER TABLE sales ADD COLUMN rejected_at TIMESTAMP NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @rejected_by_id_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'rejected_by_id'
);
SET @sql := IF(@rejected_by_id_exists = 0,
  'ALTER TABLE sales ADD COLUMN rejected_by_id BIGINT NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @fk_accepted_by_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND CONSTRAINT_NAME = 'fk_sales_accepted_by'
);
SET @sql := IF(@fk_accepted_by_exists = 0,
  'ALTER TABLE sales ADD CONSTRAINT fk_sales_accepted_by FOREIGN KEY (accepted_by_id) REFERENCES users(id)',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @fk_rejected_by_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND CONSTRAINT_NAME = 'fk_sales_rejected_by'
);
SET @sql := IF(@fk_rejected_by_exists = 0,
  'ALTER TABLE sales ADD CONSTRAINT fk_sales_rejected_by FOREIGN KEY (rejected_by_id) REFERENCES users(id)',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @idx_acceptance_status_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND INDEX_NAME = 'idx_sales_acceptance_status'
);
SET @sql := IF(@idx_acceptance_status_exists = 0,
    'CREATE INDEX idx_sales_acceptance_status ON sales(acceptance_status)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- Every customer QR order already created before this migration has no
-- acceptance workflow to retroactively apply — left NULL rather than
-- guessing a status, matching how V118 backfilled order_source instead of
-- inventing history for rows that predate the concept.
