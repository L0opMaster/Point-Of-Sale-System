-- V221: Super Admin toggleable Multi-Store Device Assignment Policy
-- NULL (default): Inherit environment config (app.security.require-device-placement: true in prod, false in dev).
-- 0 (explicit OFF): Flexible mode — new tablets auto-assign to one of the user's permitted stores (or primary store for global roles).
-- 1 (explicit ON):  Strict mode — new tablets in multi-store setups wait on "Waiting for assignment" until Admin/Owner assigns their branch.

ALTER TABLE business_settings
    ADD COLUMN require_device_placement TINYINT(1) NULL DEFAULT NULL;
