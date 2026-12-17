-- V210: Introduce the 3rd RBAC tier — Back Office General Staff (BACKOFFICE_ACCESS).
--  * Tier 1: Back Office Management (SYSTEM_GLOBAL_ACCESS) -> OWNER, SYSTEM_ADMIN.
--  * Tier 2: Back Office General Staff (BACKOFFICE_ACCESS) -> HQ staff such as ACCOUNTANT (and OWNER/SYSTEM_ADMIN)
--            who work across stores in Back Office without being bound to a physical POS register, while NOT
--            gaining Top Management powers (global security / role templates / company defaults).
--  * Tier 3: Store Staff (Store Manager, Cashier, Waiter, Kitchen) -> store-scoped and bound to a POS register/store.
-- Rollback: DELETE rp FROM role_permissions rp JOIN permissions p ON p.id = rp.permission_id WHERE p.name = 'BACKOFFICE_ACCESS';
--           DELETE FROM permissions WHERE name = 'BACKOFFICE_ACCESS';

INSERT INTO permissions (name, description)
SELECT 'BACKOFFICE_ACCESS', 'Access Back Office modules (reports, finance, purchasing, HR) without a bound POS register'
WHERE NOT EXISTS (SELECT 1 FROM permissions WHERE name = 'BACKOFFICE_ACCESS');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name = 'BACKOFFICE_ACCESS'
WHERE r.name IN ('ACCOUNTANT', 'OWNER', 'SYSTEM_ADMIN')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
