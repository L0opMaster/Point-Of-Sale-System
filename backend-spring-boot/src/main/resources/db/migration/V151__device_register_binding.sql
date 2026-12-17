-- V151: bind a device (POS terminal) to the register it operates.
--
-- devices.register_id is NULL for every existing device: no register is guessed for legacy rows, and
-- unbound devices keep working under the Phase 1 rules (X-Register-Id header / the caller's only open shift).
-- The UNIQUE index means one device per register (a register has one drawer); several NULLs are fine.
-- A device holds a single register_id, so it can never mean two registers at once.

ALTER TABLE devices
    ADD COLUMN register_id BIGINT NULL AFTER user_id,
    ADD CONSTRAINT fk_devices_register FOREIGN KEY (register_id) REFERENCES registers (id),
    ADD UNIQUE INDEX uk_devices_register (register_id);
