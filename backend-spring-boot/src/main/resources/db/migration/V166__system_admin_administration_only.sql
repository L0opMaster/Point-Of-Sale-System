-- V166: SYSTEM_ADMIN administers; it does not sell. Until now V95 gave it every permission that existed (and the application
-- gave it every permission at login), including POS_SALE and POS_REFUND. This is the only migration of the release that
-- REMOVES access. It leaves exactly USERS_MANAGE, ROLE_MANAGE, STORE_MANAGE and SETTINGS_MANAGE.
-- To undo: re-insert the removed (role, permission) pairs from V95 for the role SYSTEM_ADMIN.
-- Check before release: the preflight query "sales made by SYSTEM_ADMIN accounts in the last 30 days" must be 0.

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'SYSTEM_ADMIN' AND p.name IN ('USERS_MANAGE', 'ROLE_MANAGE', 'STORE_MANAGE', 'SETTINGS_MANAGE')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

DELETE rp FROM role_permissions rp
JOIN roles r ON r.id = rp.role_id
JOIN permissions p ON p.id = rp.permission_id
WHERE r.name = 'SYSTEM_ADMIN'
  AND p.name NOT IN ('USERS_MANAGE', 'ROLE_MANAGE', 'STORE_MANAGE', 'SETTINGS_MANAGE');
