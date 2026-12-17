-- V150: Register (cash drawer / POS station) and its link to shifts.
--
-- * registers: belongs to exactly one store; the code is unique within a store (same code may exist in other stores).
-- * shifts.register_id: NULL for every historical shift (no register is guessed for old data); new shifts require one.
-- * shifts.active_register_id: generated column = register_id while the shift is OPEN or PENDING_APPROVAL, else NULL.
--   Its UNIQUE index is the database-level "one active shift per register" rule (MySQL has no partial indexes;
--   NULLs are never equal, so CLOSED and legacy shifts are unconstrained).

CREATE TABLE registers (
    id         BIGINT       NOT NULL AUTO_INCREMENT,
    store_id   BIGINT       NOT NULL,
    code       VARCHAR(40)  NOT NULL,
    name       VARCHAR(120) NOT NULL,
    active     TINYINT(1)   NOT NULL DEFAULT 1,
    created_at TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    CONSTRAINT fk_registers_store FOREIGN KEY (store_id) REFERENCES stores (id),
    CONSTRAINT uk_registers_store_code UNIQUE (store_id, code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE shifts
    ADD COLUMN register_id BIGINT NULL AFTER store_id,
    ADD CONSTRAINT fk_shifts_register FOREIGN KEY (register_id) REFERENCES registers (id),
    ADD INDEX idx_shifts_register (register_id);

ALTER TABLE shifts
    ADD COLUMN active_register_id BIGINT
        GENERATED ALWAYS AS (CASE WHEN status IN ('OPEN', 'PENDING_APPROVAL') THEN register_id ELSE NULL END) STORED,
    ADD UNIQUE INDEX uk_shifts_active_register (active_register_id);
