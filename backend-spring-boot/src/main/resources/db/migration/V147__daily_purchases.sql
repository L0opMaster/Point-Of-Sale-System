-- Daily purchases: things bought day to day (market, shop) with no supplier and
-- no purchase order. Just what was bought, how much, and what it cost.
CREATE TABLE daily_purchases (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    purchase_date DATE NOT NULL,
    item_name VARCHAR(200) NOT NULL,
    quantity DECIMAL(15,3) NOT NULL,
    unit VARCHAR(30),
    unit_price DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    total_price DECIMAL(15,2) NOT NULL DEFAULT 0.00,
    note VARCHAR(500),
    created_by_id BIGINT,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at DATETIME(6) NOT NULL,
    updated_at DATETIME(6),
    CONSTRAINT fk_daily_purchase_created_by FOREIGN KEY (created_by_id) REFERENCES users(id)
);

CREATE INDEX idx_daily_purchase_date ON daily_purchases(purchase_date);
