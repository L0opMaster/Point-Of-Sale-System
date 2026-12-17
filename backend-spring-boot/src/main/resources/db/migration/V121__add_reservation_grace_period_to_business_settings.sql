SET @col_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'business_settings'
      AND COLUMN_NAME = 'reservation_grace_period_minutes'
);
SET @sql := IF(
    @col_exists = 0,
    'ALTER TABLE business_settings ADD COLUMN reservation_grace_period_minutes INT NOT NULL DEFAULT 15',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
