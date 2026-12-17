-- Flyway V220: Release C schema upgrades
-- 1. C-09: Minimart Batch / Lot / Expiry inventory tracking (FEFO + expired-item checkout blocking)
-- 2. C-10 / H-14: POS <-> HCMS external identifiers (employees.external_employee_id, stores.store_code, unique linked_user_id)
-- 3. M-08: Tax-Inclusive VAT pricing mode on business_settings

CREATE TABLE IF NOT EXISTS stock_batches (
    id BIGINT NOT NULL AUTO_INCREMENT,
    store_id BIGINT NOT NULL,
    product_id BIGINT NOT NULL,
    batch_number VARCHAR(64) NOT NULL,
    lot_number VARCHAR(64) NULL,
    expiry_date DATE NULL,
    quantity DECIMAL(18, 6) NOT NULL DEFAULT 0.000000,
    unit_cost DECIMAL(18, 4) NULL,
    received_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    CONSTRAINT fk_stock_batches_store FOREIGN KEY (store_id) REFERENCES stores (id),
    CONSTRAINT fk_stock_batches_product FOREIGN KEY (product_id) REFERENCES products (id),
    INDEX idx_stock_batches_fefo (store_id, product_id, expiry_date, id)
);

-- Disambiguate any duplicate employee linked_user_id before adding UNIQUE constraint
UPDATE employees e
JOIN (
    SELECT id,
           ROW_NUMBER() OVER (PARTITION BY linked_user_id ORDER BY id ASC) AS rn
    FROM employees
    WHERE linked_user_id IS NOT NULL
) dup ON e.id = dup.id
SET e.linked_user_id = NULL
WHERE dup.rn > 1;

ALTER TABLE employees
    ADD COLUMN external_employee_id VARCHAR(80) NULL,
    ADD CONSTRAINT uq_employees_external_id UNIQUE (external_employee_id),
    ADD CONSTRAINT uq_employees_linked_user UNIQUE (linked_user_id);

ALTER TABLE stores
    ADD COLUMN store_code VARCHAR(40) NULL,
    ADD CONSTRAINT uq_stores_store_code UNIQUE (store_code);

ALTER TABLE business_settings
    ADD COLUMN tax_inclusive TINYINT(1) NOT NULL DEFAULT 0;
