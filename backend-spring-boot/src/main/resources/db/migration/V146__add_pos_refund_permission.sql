-- POST /api/pos/sales/{id}/refund is guarded by hasAuthority('PERM_POS_REFUND')
-- (SaleController), and the docs say MANAGER holds it, but no migration ever
-- created the permission, so on a database built from migrations nobody could
-- refund (the app showed "Access forbidden"). Same seeding pattern as
-- HELD_TICKET_RELEASE (V139). Safe to run on a database where the permission
-- was already added by hand: both statements skip what already exists.
-- Users must log in again afterwards: permissions are read from the login token.

INSERT IGNORE INTO permissions (name, description) VALUES
  ('POS_REFUND', 'Refund a sale');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r, permissions p
WHERE p.name = 'POS_REFUND'
  AND r.name IN ('OWNER', 'MANAGER', 'ADMIN')
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );
