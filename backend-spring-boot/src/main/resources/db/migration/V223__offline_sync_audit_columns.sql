-- Flyway V223: Offline-first POS sync audit columns and shift idempotency key
-- Preserves original offline checkout time, offline receipt number, sync origin, and variance warnings.

ALTER TABLE sales
    ADD COLUMN offline_receipt_ref VARCHAR(64) NULL,
    ADD COLUMN client_created_at DATETIME(6) NULL,
    ADD COLUMN synced_from_offline TINYINT(1) NOT NULL DEFAULT 0,
    ADD COLUMN offline_sync_warning VARCHAR(500) NULL;

ALTER TABLE shifts
    ADD COLUMN client_ref VARCHAR(64) NULL,
    ADD CONSTRAINT uq_shifts_client_ref UNIQUE (client_ref);
