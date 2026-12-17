-- V204: creating a role (POST /api/roles) is its own permission, ROLES_CREATE - the V198 naming (ROLES_VIEW / _PERMISSIONS_EDIT / _GRANT_ALL /
-- _AUDIT_VIEW / _CATALOG_VIEW), not the legacy ROLE_MANAGE the RBAC purge took out of every guard.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on the grant): nothing is renamed, removed or narrowed.
--  * Only OWNER is given it, as ROLES_GRANT_ALL was in V198: any other role gets it by hand. The endpoint also requires the all-stores scope (role
--    templates are shared by every store) and the delegation rule (a new role starts with permissions the creator holds).
INSERT IGNORE INTO permissions (name, description) VALUES
  ('ROLES_CREATE', 'Roles: create a new role');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER' AND p.name = 'ROLES_CREATE'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
