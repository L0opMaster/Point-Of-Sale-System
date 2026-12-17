-- V180 part 1 (delivery notes): the delivery note counter starts at the highest number in use.
-- (The finance store tag is added below in the same migration.)
INSERT INTO document_counters (prefix, doc_type, last_number)
SELECT 'DN-', 'DELIVERY_NOTE',
       GREATEST(
           COALESCE((SELECT MAX(CAST(SUBSTRING(note_number, 4) AS UNSIGNED)) FROM delivery_notes
                      WHERE note_number REGEXP '^DN-[0-9]+$'), 0),
           COALESCE((SELECT MAX(id) FROM delivery_notes), 0))
ON DUPLICATE KEY UPDATE last_number = GREATEST(last_number, VALUES(last_number));

-- V180 part 2 (finance per store, decision 33): a nullable store tag on every finance table whose store cannot be derived.
-- NULL = company-wide (never allocated automatically). ONE store in the database: every existing row gets that store, so a one-store
-- shop's totals do not change. SEVERAL stores: existing rows stay NULL (company-wide) until someone tags them.
-- Not given a column (the store is derived): payments (shift / store of the payment), supplier invoices (already have a nullable store),
-- supplier payments (through their invoice), employee advance payments (through their advance), purchase orders and goods receipts (store).
-- customer_credit_opening_balances and the EOD snapshot tables stay company-wide (see the Step 10 report).

ALTER TABLE expenses            ADD COLUMN store_id BIGINT NULL, ADD CONSTRAINT fk_expenses_store            FOREIGN KEY (store_id) REFERENCES stores (id), ADD INDEX idx_expenses_store (store_id);
ALTER TABLE other_incomes       ADD COLUMN store_id BIGINT NULL, ADD CONSTRAINT fk_other_incomes_store       FOREIGN KEY (store_id) REFERENCES stores (id), ADD INDEX idx_other_incomes_store (store_id);
ALTER TABLE daily_purchases     ADD COLUMN store_id BIGINT NULL, ADD CONSTRAINT fk_daily_purchases_store     FOREIGN KEY (store_id) REFERENCES stores (id), ADD INDEX idx_daily_purchases_store (store_id);
ALTER TABLE payroll_runs        ADD COLUMN store_id BIGINT NULL, ADD CONSTRAINT fk_payroll_runs_store        FOREIGN KEY (store_id) REFERENCES stores (id), ADD INDEX idx_payroll_runs_store (store_id);
ALTER TABLE employee_expenses   ADD COLUMN store_id BIGINT NULL, ADD CONSTRAINT fk_employee_expenses_store   FOREIGN KEY (store_id) REFERENCES stores (id), ADD INDEX idx_employee_expenses_store (store_id);
ALTER TABLE employee_advances   ADD COLUMN store_id BIGINT NULL, ADD CONSTRAINT fk_employee_advances_store   FOREIGN KEY (store_id) REFERENCES stores (id), ADD INDEX idx_employee_advances_store (store_id);
ALTER TABLE customer_adjustments ADD COLUMN store_id BIGINT NULL, ADD CONSTRAINT fk_customer_adjustments_store FOREIGN KEY (store_id) REFERENCES stores (id), ADD INDEX idx_customer_adjustments_store (store_id);

UPDATE expenses             SET store_id = (SELECT MIN(id) FROM stores) WHERE (SELECT COUNT(*) FROM stores) = 1;
UPDATE other_incomes        SET store_id = (SELECT MIN(id) FROM stores) WHERE (SELECT COUNT(*) FROM stores) = 1;
UPDATE daily_purchases      SET store_id = (SELECT MIN(id) FROM stores) WHERE (SELECT COUNT(*) FROM stores) = 1;
UPDATE payroll_runs         SET store_id = (SELECT MIN(id) FROM stores) WHERE (SELECT COUNT(*) FROM stores) = 1;
UPDATE employee_expenses    SET store_id = (SELECT MIN(id) FROM stores) WHERE (SELECT COUNT(*) FROM stores) = 1;
UPDATE employee_advances    SET store_id = (SELECT MIN(id) FROM stores) WHERE (SELECT COUNT(*) FROM stores) = 1;
UPDATE customer_adjustments SET store_id = (SELECT MIN(id) FROM stores) WHERE (SELECT COUNT(*) FROM stores) = 1;
