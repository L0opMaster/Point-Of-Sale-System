-- Kitchen ticket status flow: WAITING -> COOKING -> FINISHED, or
-- WAITING/COOKING -> CANCELLED. See KitchenTicket.status's doc comment.
-- created_at (already on kitchen_tickets via BaseEntity) covers "entered
-- WAITING" — only the later transitions need their own timestamp column.

SET @status_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kitchen_tickets' AND COLUMN_NAME = 'status'
);
SET @sql := IF(@status_exists = 0,
  'ALTER TABLE kitchen_tickets ADD COLUMN status VARCHAR(20) NOT NULL DEFAULT ''WAITING''',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @cooking_started_at_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kitchen_tickets' AND COLUMN_NAME = 'cooking_started_at'
);
SET @sql := IF(@cooking_started_at_exists = 0,
  'ALTER TABLE kitchen_tickets ADD COLUMN cooking_started_at TIMESTAMP NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @finished_at_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kitchen_tickets' AND COLUMN_NAME = 'finished_at'
);
SET @sql := IF(@finished_at_exists = 0,
  'ALTER TABLE kitchen_tickets ADD COLUMN finished_at TIMESTAMP NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @cancelled_at_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kitchen_tickets' AND COLUMN_NAME = 'cancelled_at'
);
SET @sql := IF(@cancelled_at_exists = 0,
  'ALTER TABLE kitchen_tickets ADD COLUMN cancelled_at TIMESTAMP NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @idx_status_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kitchen_tickets' AND INDEX_NAME = 'idx_kitchen_tickets_status'
);
SET @sql := IF(@idx_status_exists = 0,
    'CREATE INDEX idx_kitchen_tickets_status ON kitchen_tickets(status)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- Every kitchen ticket created before this migration (V126) has no
-- status history to reconstruct — the DEFAULT 'WAITING' above is accurate
-- for them regardless, since no status concept existed until now.
