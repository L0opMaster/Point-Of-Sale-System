-- V168: fix-forward for the never-seeded ADMIN role (V92, V146 and V163 granted to it; no migration ever created it, so those
-- grants matched nothing). If someone created it by hand, its holders are moved to SYSTEM_ADMIN so they keep a working
-- administrative account (unless they already hold another role), then the role is deleted. On a database without an ADMIN
-- role every statement here matches nothing. V163 itself is NOT edited.
-- Check before release: SELECT u.email FROM users u JOIN user_roles ur ON ur.user_id = u.id JOIN roles r ON r.id = ur.role_id WHERE r.name = 'ADMIN';

INSERT IGNORE INTO user_roles (user_id, role_id)
SELECT ur.user_id, sa.id
FROM user_roles ur
JOIN roles adm ON adm.id = ur.role_id AND adm.name = 'ADMIN'
JOIN roles sa ON sa.name = 'SYSTEM_ADMIN'
WHERE NOT EXISTS (
  SELECT 1 FROM user_roles x JOIN roles xr ON xr.id = x.role_id
  WHERE x.user_id = ur.user_id AND xr.name <> 'ADMIN'
);

DELETE ur FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.name = 'ADMIN';
DELETE rp FROM role_permissions rp JOIN roles r ON r.id = rp.role_id WHERE r.name = 'ADMIN';
DELETE FROM roles WHERE name = 'ADMIN';
