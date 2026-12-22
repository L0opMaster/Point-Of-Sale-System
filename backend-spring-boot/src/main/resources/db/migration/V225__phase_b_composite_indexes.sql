-- Flyway V225: Phase B composite indexes for multi-store reporting & KDS polling (MySQL 8 compatible, idempotent DDL)

-- 1. sales(store_id, status, completed_at) for multi-store daily Z / sales reports
SET @idx_sales_ssc := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'sales'
      AND INDEX_NAME = 'idx_sales_store_status_completed'
);
SET @sql := IF(
    @idx_sales_ssc = 0,
    'CREATE INDEX idx_sales_store_status_completed ON sales(store_id, status, completed_at)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- 2. kitchen_tickets(status, created_at) for rush-hour KDS board queries
SET @idx_kt_sc := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'kitchen_tickets'
      AND INDEX_NAME = 'idx_kitchen_tickets_status_created'
);
SET @sql := IF(
    @idx_kt_sc = 0,
    'CREATE INDEX idx_kitchen_tickets_status_created ON kitchen_tickets(status, created_at)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
