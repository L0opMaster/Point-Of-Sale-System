-- V227: Allow nullable Product.cost and add BusinessSettings.profit_calculation_mode ('COGS' or 'PURCHASES').

ALTER TABLE products
    MODIFY COLUMN cost DECIMAL(18,2) NULL;

SET @pcm_exists := (
    SELECT COUNT(*)
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'business_settings'
      AND COLUMN_NAME = 'profit_calculation_mode'
);
SET @sql := IF(
    @pcm_exists = 0,
    'ALTER TABLE business_settings ADD COLUMN profit_calculation_mode VARCHAR(20) NOT NULL DEFAULT ''COGS''',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
