-- Table reservations: staff enter these when a customer calls in.
-- See ReservationService for status lifecycle / conflict-detection logic.

CREATE TABLE IF NOT EXISTS reservations (
    id BIGINT PRIMARY KEY AUTO_INCREMENT,
    table_id BIGINT NOT NULL,
    customer_id BIGINT NULL,
    customer_name VARCHAR(150) NOT NULL,
    customer_phone VARCHAR(30) NOT NULL,
    reservation_date DATE NOT NULL,
    reservation_time TIME NOT NULL,
    guest_count INT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'CONFIRMED',
    notes VARCHAR(500) NULL,
    created_by BIGINT NULL,
    confirmed_at TIMESTAMP NULL,
    arrived_at TIMESTAMP NULL,
    seated_at TIMESTAMP NULL,
    completed_at TIMESTAMP NULL,
    cancelled_at TIMESTAMP NULL,
    no_show_at TIMESTAMP NULL,
    version BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMP NULL,
    updated_at TIMESTAMP NULL,
    CONSTRAINT fk_reservations_table FOREIGN KEY (table_id) REFERENCES tables(id),
    CONSTRAINT fk_reservations_customer FOREIGN KEY (customer_id) REFERENCES customers(id),
    CONSTRAINT fk_reservations_created_by FOREIGN KEY (created_by) REFERENCES users(id)
);

SET @idx_reservations_table_date_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'reservations'
      AND INDEX_NAME = 'idx_reservations_table_date'
);
SET @sql := IF(
    @idx_reservations_table_date_exists = 0,
    'CREATE INDEX idx_reservations_table_date ON reservations(table_id, reservation_date, status)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @idx_reservations_search_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'reservations'
      AND INDEX_NAME = 'idx_reservations_date_status'
);
SET @sql := IF(
    @idx_reservations_search_exists = 0,
    'CREATE INDEX idx_reservations_date_status ON reservations(reservation_date, status)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

INSERT IGNORE INTO permissions (name, description) VALUES
    ('RESERVATION_VIEW', 'View table reservations'),
    ('RESERVATION_MANAGE', 'Create, confirm, and cancel table reservations');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r, permissions p
WHERE p.name IN ('RESERVATION_VIEW', 'RESERVATION_MANAGE')
  AND r.name IN ('CASHIER', 'MANAGER', 'OWNER')
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );
