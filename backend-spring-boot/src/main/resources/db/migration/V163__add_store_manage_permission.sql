-- POST/PUT /api/stores (StoreController) is guarded by PERM_STORE_MANAGE, but no migration ever created the permission, so it
-- could not be granted from the Roles screen and nobody could create a store. Same seeding pattern as POS_REFUND (V146).
-- The controller now also accepts the OWNER and ADMIN roles directly; this makes the permission visible and assignable.
-- Safe to run where the permission was already added by hand: both statements skip what already exists.
-- Users must log in again afterwards: permissions are read from the login token.

INSERT IGNORE INTO permissions (name, description) VALUES
  ('STORE_MANAGE', 'Create and edit stores');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r, permissions p
WHERE p.name = 'STORE_MANAGE'
  AND r.name IN ('OWNER', 'ADMIN', 'SYSTEM_ADMIN')
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );
