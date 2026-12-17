-- V201: the store a device belongs to when it is not bound to a register.
--
-- A POS device belongs to a store through its register (devices.register_id -> registers.store_id). A waiter phone or a kitchen screen
-- is never bound to a register, so it belonged to no store and only top management could manage it. devices.store_id is set by top
-- management (PUT /api/devices/{id}/store) for such a device, and is remembered when a device is terminated (its register is freed),
-- so a branch manager keeps seeing the terminated devices of their own store.
-- While a device holds a register the register's store wins and this column is cleared (see DeviceService#bind). NULL = no store.
ALTER TABLE devices
    ADD COLUMN store_id BIGINT NULL AFTER register_id,
    ADD CONSTRAINT fk_devices_store FOREIGN KEY (store_id) REFERENCES stores (id),
    ADD INDEX idx_devices_store (store_id);
