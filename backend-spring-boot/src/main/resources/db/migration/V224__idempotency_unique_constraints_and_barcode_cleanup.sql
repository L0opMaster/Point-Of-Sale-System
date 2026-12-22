-- Flyway V224: Phase A idempotency uniqueness & empty-barcode normalization (MySQL 8 compatible, idempotent DDL)
-- 1. Enforce UNIQUE on sales(client_ref) (fixes P0-6: V45 created a non-unique index while Sale.java declared unique=true).
-- 2. Enforce UNIQUE on ticket_operation_log(action, idempotency_key) (fixes P0-7: V49 created a non-unique index).
-- 3. Normalize empty-string products.barcode = '' -> NULL (prevents empty-string uniqueness collisions).

-- ---------------------------------------------------------------------------
-- 1. sales.client_ref UNIQUE constraint
-- ---------------------------------------------------------------------------
UPDATE sales SET client_ref = NULL WHERE client_ref = '';

UPDATE sales s
JOIN (
    SELECT id, client_ref,
           ROW_NUMBER() OVER (PARTITION BY client_ref ORDER BY id ASC) AS rn
    FROM sales
    WHERE client_ref IS NOT NULL
) dup ON s.id = dup.id
SET s.client_ref = CONCAT(LEFT(s.client_ref, 45), '-DUP-', s.id)
WHERE dup.rn > 1;

SET @old_idx_sales_client_ref := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'sales'
      AND INDEX_NAME = 'idx_sales_client_ref'
);
SET @sql := IF(
    @old_idx_sales_client_ref > 0,
    'DROP INDEX idx_sales_client_ref ON sales',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @uq_sales_client_ref := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'sales'
      AND INDEX_NAME = 'uq_sales_client_ref'
);
SET @sql := IF(
    @uq_sales_client_ref = 0,
    'ALTER TABLE sales ADD CONSTRAINT uq_sales_client_ref UNIQUE (client_ref)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- ---------------------------------------------------------------------------
-- 2. ticket_operation_log(action, idempotency_key) UNIQUE constraint
-- ---------------------------------------------------------------------------
UPDATE ticket_operation_log SET idempotency_key = NULL WHERE idempotency_key = '';

UPDATE ticket_operation_log t
JOIN (
    SELECT id, idempotency_key,
           ROW_NUMBER() OVER (PARTITION BY action, idempotency_key ORDER BY id ASC) AS rn
    FROM ticket_operation_log
    WHERE idempotency_key IS NOT NULL
) dup ON t.id = dup.id
SET t.idempotency_key = CONCAT(LEFT(t.idempotency_key, 95), '-DUP-', t.id)
WHERE dup.rn > 1;

SET @old_idx_ticket_op := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'ticket_operation_log'
      AND INDEX_NAME = 'idx_ticket_operation_idempotency'
);
SET @sql := IF(
    @old_idx_ticket_op > 0,
    'DROP INDEX idx_ticket_operation_idempotency ON ticket_operation_log',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @uq_ticket_op := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'ticket_operation_log'
      AND INDEX_NAME = 'uq_ticket_operation_idempotency'
);
SET @sql := IF(
    @uq_ticket_op = 0,
    'ALTER TABLE ticket_operation_log ADD CONSTRAINT uq_ticket_operation_idempotency UNIQUE (action, idempotency_key)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- ---------------------------------------------------------------------------
-- 3. Normalize empty-string product barcodes to NULL
-- ---------------------------------------------------------------------------
UPDATE products SET barcode = NULL WHERE barcode = '';
