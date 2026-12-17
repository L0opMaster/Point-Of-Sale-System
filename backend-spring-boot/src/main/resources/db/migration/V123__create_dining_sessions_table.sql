-- Dining session: groups multiple orders/rounds placed for the same table
-- into one open tab before a single final payment (Table 5 -> Order #101,
-- #102, #103 all belonging to one active session). See DiningSessionService
-- for the open/associate/close lifecycle. Mirrors reservations' table shape
-- and permission-seeding pattern (see V120__create_reservations_table.sql).

CREATE TABLE IF NOT EXISTS dining_sessions (
    id BIGINT PRIMARY KEY AUTO_INCREMENT,
    table_id BIGINT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'OPEN',
    opened_at TIMESTAMP NULL,
    closed_at TIMESTAMP NULL,
    opened_by BIGINT NULL,
    version BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMP NULL,
    updated_at TIMESTAMP NULL,
    CONSTRAINT fk_dining_sessions_table FOREIGN KEY (table_id) REFERENCES tables(id),
    CONSTRAINT fk_dining_sessions_opened_by FOREIGN KEY (opened_by) REFERENCES users(id)
);

SET @idx_dining_sessions_table_status_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'dining_sessions'
      AND INDEX_NAME = 'idx_dining_sessions_table_status'
);
SET @sql := IF(
    @idx_dining_sessions_table_status_exists = 0,
    'CREATE INDEX idx_dining_sessions_table_status ON dining_sessions(table_id, status)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- Link a Sale (order) to the dining session it was placed under. Nullable —
-- existing sales and non-table sales (retail/delivery/takeaway) never set
-- this. Multiple sales may share one dining_session_id.
SET @dining_session_id_exists := (
  SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'sales'
    AND COLUMN_NAME = 'dining_session_id'
);
SET @dining_session_id_sql := IF(@dining_session_id_exists = 0,
  'ALTER TABLE sales ADD COLUMN dining_session_id BIGINT NULL',
  'SELECT 1'
);
PREPARE stmt FROM @dining_session_id_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @idx_sales_dining_session_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'sales'
      AND INDEX_NAME = 'idx_sales_dining_session'
);
SET @sql := IF(
    @idx_sales_dining_session_exists = 0,
    'CREATE INDEX idx_sales_dining_session ON sales(dining_session_id)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @fk_sales_dining_session_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'sales'
      AND CONSTRAINT_NAME = 'fk_sales_dining_session'
);
SET @fk_sql := IF(@fk_sales_dining_session_exists = 0,
  'ALTER TABLE sales ADD CONSTRAINT fk_sales_dining_session FOREIGN KEY (dining_session_id) REFERENCES dining_sessions(id)',
  'SELECT 1'
);
PREPARE stmt FROM @fk_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

INSERT IGNORE INTO permissions (name, description) VALUES
    ('DINING_SESSION_VIEW', 'View a table''s active dining session and its orders'),
    ('DINING_SESSION_MANAGE', 'Close a table''s dining session');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r, permissions p
WHERE p.name IN ('DINING_SESSION_VIEW', 'DINING_SESSION_MANAGE')
  AND r.name IN ('CASHIER', 'MANAGER', 'OWNER')
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );
