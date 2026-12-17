-- V186: completes the default role matrix so each template works out of the box with permission delegation. ADDITIVE and idempotent
-- (NOT EXISTS on every insert): no existing grant is removed, a second run changes nothing.
--  * OWNER holds every permission explicitly, including any added after V165 (the application also treats OWNER as holding all of them).
--  * MANAGER (the "general") gets USERS_MANAGE - without it a branch manager cannot reach the per-user permission endpoints, the staff list
--    or account status - and SETTINGS_MANAGE for their own store's settings (company-wide settings writes stay Top Management only,
--    see SettingsController#requireTopManagement). ROLE_MANAGE and OWNER_REPORT_VIEW stay with Top Management.
-- SYSTEM_ADMIN is deliberately NOT widened: V166 limits it to administration (USERS/ROLE/STORE/SETTINGS_MANAGE).
-- CASHIER and ACCOUNTANT already hold their full default sets from V2/V75/V165; nothing is added or removed for them.

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'MANAGER' AND p.name IN ('USERS_MANAGE', 'SETTINGS_MANAGE')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
