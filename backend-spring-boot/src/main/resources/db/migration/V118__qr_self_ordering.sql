-- QR customer self-ordering: table QR identity, order source, public menu base URL.

SET @qr_token_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'tables'
    AND COLUMN_NAME = 'qr_token'
);
SET @qr_token_sql := IF(@qr_token_exists = 0,
  'ALTER TABLE tables ADD COLUMN qr_token VARCHAR(64) NULL',
  'SELECT 1'
);
PREPARE stmt FROM @qr_token_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @qr_token_idx_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'tables'
    AND INDEX_NAME = 'idx_tables_qr_token'
);
SET @qr_token_idx_sql := IF(@qr_token_idx_exists = 0,
  'CREATE UNIQUE INDEX idx_tables_qr_token ON tables (qr_token)',
  'SELECT 1'
);
PREPARE stmt FROM @qr_token_idx_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @order_source_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'sales'
    AND COLUMN_NAME = 'order_source'
);
SET @order_source_sql := IF(@order_source_exists = 0,
  'ALTER TABLE sales ADD COLUMN order_source VARCHAR(20) NOT NULL DEFAULT ''POS''',
  'SELECT 1'
);
PREPARE stmt FROM @order_source_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

UPDATE sales SET order_source = 'POS' WHERE order_source IS NULL OR order_source = '';

-- QR self-orders have no staff cashier at creation time; relax the NOT NULL
-- constraint from V1__init.sql (a POS-created sale still always sets it).
ALTER TABLE sales MODIFY COLUMN cashier_id BIGINT NULL;

SET @menu_base_url_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'business_settings'
    AND COLUMN_NAME = 'menu_base_url'
);
SET @menu_base_url_sql := IF(@menu_base_url_exists = 0,
  'ALTER TABLE business_settings ADD COLUMN menu_base_url VARCHAR(255) NULL',
  'SELECT 1'
);
PREPARE stmt FROM @menu_base_url_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
