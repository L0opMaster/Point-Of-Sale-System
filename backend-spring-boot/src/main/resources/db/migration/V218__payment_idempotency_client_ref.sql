-- Flyway V218: Payment idempotency key (C-06)
-- Prevents duplicate partial/split payments and duplicate SALE_CASH drawer entries on flaky Wi-Fi retries.
-- Multiple NULL client_ref rows remain allowed in MySQL UNIQUE indexes, keeping legacy payments unaffected.

ALTER TABLE payments
    ADD COLUMN client_ref VARCHAR(64) NULL,
    ADD CONSTRAINT uq_payments_sale_client_ref UNIQUE (sale_id, client_ref);
