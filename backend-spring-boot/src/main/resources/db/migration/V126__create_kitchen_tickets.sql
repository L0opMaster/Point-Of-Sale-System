-- Kitchen ticket foundation: the kitchen's copy of one ACCEPTED order.
-- Exactly one ticket per sale (uq_kitchen_tickets_sale) — this is the
-- duplicate-prevention mechanism, paired with the application-level check
-- in KitchenTicketService#create (same "app check + DB constraint" pattern
-- as sales.sale_number / sales.client_ref). kitchen_ticket_lines is a
-- point-in-time snapshot of sale_lines at ticket-creation time, not a live
-- reference — see KitchenTicket's doc comment.

CREATE TABLE IF NOT EXISTS kitchen_tickets (
    id BIGINT PRIMARY KEY AUTO_INCREMENT,
    sale_id BIGINT NOT NULL,
    created_by BIGINT NULL,
    version BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMP NULL,
    updated_at TIMESTAMP NULL,
    CONSTRAINT fk_kitchen_tickets_sale FOREIGN KEY (sale_id) REFERENCES sales(id),
    CONSTRAINT fk_kitchen_tickets_created_by FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT uq_kitchen_tickets_sale UNIQUE (sale_id)
);

CREATE TABLE IF NOT EXISTS kitchen_ticket_lines (
    id BIGINT PRIMARY KEY AUTO_INCREMENT,
    kitchen_ticket_id BIGINT NOT NULL,
    product_id BIGINT NOT NULL,
    quantity DECIMAL(18,2) NOT NULL,
    modifier_summary VARCHAR(512) NULL,
    modifier_data LONGTEXT NULL,
    note VARCHAR(500) NULL,
    round_id VARCHAR(64) NULL,
    CONSTRAINT fk_kitchen_ticket_lines_ticket FOREIGN KEY (kitchen_ticket_id) REFERENCES kitchen_tickets(id),
    CONSTRAINT fk_kitchen_ticket_lines_product FOREIGN KEY (product_id) REFERENCES products(id)
);

SET @idx_ktl_ticket_exists := (
    SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kitchen_ticket_lines' AND INDEX_NAME = 'idx_kitchen_ticket_lines_ticket'
);
SET @sql := IF(@idx_ktl_ticket_exists = 0,
    'CREATE INDEX idx_kitchen_ticket_lines_ticket ON kitchen_ticket_lines(kitchen_ticket_id)',
    'SELECT 1'
);
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- No new permission: SaleController's kitchen-ticket endpoints reuse the
-- existing PERM_POS_SALE, matching every other sale-lifecycle action on
-- that controller (hold/void/pay/accept/reject/...).
