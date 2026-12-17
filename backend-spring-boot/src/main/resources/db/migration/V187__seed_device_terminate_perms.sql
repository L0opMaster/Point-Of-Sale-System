-- V187: force-unbind of a POS device from its register.
--  * DEVICE_TERMINATE      - release the register a device holds (POST /api/registers/{id}/unbind), within the caller's stores.
--  * DEVICE_TERMINATE_ALL  - release every device of a store at once (POST /api/stores/{storeId}/unbind-all-devices).
-- (Authorities are PERM_DEVICE_TERMINATE / PERM_DEVICE_TERMINATE_ALL; the table stores the name without the PERM_ prefix.)
-- ADDITIVE and idempotent: INSERT IGNORE on the unique name, NOT EXISTS on every grant. MANAGER gets the single-device permission only;
-- OWNER and SYSTEM_ADMIN get both. SYSTEM_ADMIN is otherwise administration-only (V166); these two are device administration.

INSERT IGNORE INTO permissions (name, description) VALUES
  ('DEVICE_TERMINATE',     'Force-unbind a POS device from its register (frees the register for another device)'),
  ('DEVICE_TERMINATE_ALL', 'Force-unbind every POS device of a store at once');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'MANAGER' AND p.name = 'DEVICE_TERMINATE'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name IN ('OWNER', 'SYSTEM_ADMIN') AND p.name IN ('DEVICE_TERMINATE', 'DEVICE_TERMINATE_ALL')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
