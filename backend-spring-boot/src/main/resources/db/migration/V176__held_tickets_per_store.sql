-- V176: every held ticket belongs to a store (multi-store step 4).
--
-- 1. sales.store_id (nullable FK to stores). Held tickets are sales rows (HOLD / IN_PROGRESS / DRAFT), voided ones included, so the column
--    is on sales. Backfill, in this order:
--      a. a sale with a shift -> the shift's store, else the store of the shift's register;
--      b. otherwise, when the database has exactly ONE store -> that store;
--      c. otherwise it stays NULL (a ticket nobody can place; owners and managers see it until it is assigned). The read-only query
--         release-prep/multistore_enforce_readiness_readonly.sql lists them.
-- 2. predefined_tickets.store_id was free text (VARCHAR 80); it becomes a real foreign key. The old text is kept in
--    legacy_store_label. A text that is a store id ("2", " 2 ") becomes that store; when the database has exactly ONE store every slot
--    gets it; anything else stays NULL for a person to assign.
-- Nothing is deleted and no existing migration is touched.

ALTER TABLE sales
    ADD COLUMN store_id BIGINT NULL,
    ADD CONSTRAINT fk_sales_store FOREIGN KEY (store_id) REFERENCES stores (id),
    ADD INDEX idx_sales_store (store_id);

UPDATE sales s
    JOIN shifts sh ON sh.id = s.shift_id
    LEFT JOIN registers r ON r.id = sh.register_id
   SET s.store_id = COALESCE(sh.store_id, r.store_id)
 WHERE s.store_id IS NULL;

UPDATE sales
   SET store_id = (SELECT MIN(id) FROM stores)
 WHERE store_id IS NULL
   AND (SELECT COUNT(*) FROM stores) = 1;

ALTER TABLE predefined_tickets
    CHANGE COLUMN store_id legacy_store_label VARCHAR(80) NULL,
    ADD COLUMN store_id BIGINT NULL;

UPDATE predefined_tickets p
    JOIN stores s ON s.id = CAST(TRIM(p.legacy_store_label) AS UNSIGNED)
   SET p.store_id = s.id
 WHERE TRIM(p.legacy_store_label) REGEXP '^[0-9]+$';

UPDATE predefined_tickets
   SET store_id = (SELECT MIN(id) FROM stores)
 WHERE store_id IS NULL
   AND (SELECT COUNT(*) FROM stores) = 1;

ALTER TABLE predefined_tickets
    ADD CONSTRAINT fk_predefined_tickets_store FOREIGN KEY (store_id) REFERENCES stores (id),
    ADD INDEX idx_predefined_store_scope (store_id, terminal_id, active, sort_order);
