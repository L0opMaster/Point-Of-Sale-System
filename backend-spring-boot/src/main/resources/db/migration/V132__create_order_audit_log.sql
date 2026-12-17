-- "Who placed this order" tracking. Sale.created_by is reused as "the
-- cashier who currently owns/settles this ticket" (HeldTicketService
-- overwrites it on hold/edit), so a waiter's identity was lost the moment
-- POS staff touched their ticket. This table is an append-only record,
-- written once at order-creation time (WaiterOrderService#submitOrder and
-- SaleService#create — see OrderAuditLogService#record), independent of
-- created_by. actor_full_name/actor_email are snapshots taken at write
-- time so the log stays accurate even if the employee's account details
-- change later.

CREATE TABLE IF NOT EXISTS order_audit_log (
    id                 BIGINT PRIMARY KEY AUTO_INCREMENT,
    sale_id            BIGINT NOT NULL,
    dining_session_id  BIGINT NULL,
    ticket_number      VARCHAR(50) NULL,
    actor_user_id      BIGINT NOT NULL,
    actor_full_name    VARCHAR(255) NOT NULL,
    actor_email        VARCHAR(255) NOT NULL,
    source             VARCHAR(20) NOT NULL,
    created_at         TIMESTAMP NULL,
    updated_at         TIMESTAMP NULL,
    CONSTRAINT fk_order_audit_log_sale FOREIGN KEY (sale_id) REFERENCES sales(id),
    CONSTRAINT fk_order_audit_log_session FOREIGN KEY (dining_session_id) REFERENCES dining_sessions(id),
    CONSTRAINT fk_order_audit_log_actor FOREIGN KEY (actor_user_id) REFERENCES users(id)
);

SET @idx_oal_actor_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'order_audit_log' AND INDEX_NAME = 'idx_order_audit_log_actor'
);
SET @sql := IF(@idx_oal_actor_exists = 0,
    'CREATE INDEX idx_order_audit_log_actor ON order_audit_log(actor_user_id, created_at)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @idx_oal_created_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'order_audit_log' AND INDEX_NAME = 'idx_order_audit_log_created_at'
);
SET @sql := IF(@idx_oal_created_exists = 0,
    'CREATE INDEX idx_order_audit_log_created_at ON order_audit_log(created_at)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- No new permission: the read endpoint (GET /api/pos/order-audit-log) is
-- guarded by hasRole('OWNER') or hasRole('MANAGER') directly, same as
-- other owner/manager-only report endpoints.
