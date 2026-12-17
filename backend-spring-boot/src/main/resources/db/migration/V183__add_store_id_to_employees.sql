-- The store an employee belongs to. Optional: NULL = not assigned to a single store (e.g. head office / top management), and
-- every existing employee stays NULL until someone assigns one. Nothing reads this column to filter yet.
ALTER TABLE employees ADD COLUMN store_id BIGINT NULL;

ALTER TABLE employees
    ADD CONSTRAINT fk_employees_store FOREIGN KEY (store_id) REFERENCES stores (id);

CREATE INDEX idx_employees_store ON employees (store_id);
