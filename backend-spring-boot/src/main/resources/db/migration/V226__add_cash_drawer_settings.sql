-- Flyway V226: Cash drawer enable/disable toggle and open trigger mode (ON_PAYMENT vs ON_PRINT)

SET @cd_enabled_exists := (
    SELECT COUNT(*)
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'business_settings'
      AND COLUMN_NAME = 'cash_drawer_enabled'
);
SET @sql := IF(
    @cd_enabled_exists = 0,
    'ALTER TABLE business_settings ADD COLUMN cash_drawer_enabled TINYINT(1) NOT NULL DEFAULT 0 AFTER auto_print_receipt',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @cd_mode_exists := (
    SELECT COUNT(*)
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'business_settings'
      AND COLUMN_NAME = 'cash_drawer_open_mode'
);
SET @sql := IF(
    @cd_mode_exists = 0,
    'ALTER TABLE business_settings ADD COLUMN cash_drawer_open_mode VARCHAR(20) NOT NULL DEFAULT ''ON_PAYMENT'' AFTER cash_drawer_enabled',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
