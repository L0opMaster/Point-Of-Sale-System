-- V213: Add granular USERS_UNLOCK permission so OWNER, SYSTEM_ADMIN, and branch MANAGERs
-- can unlock staff accounts locked after failed sign-in attempts (within their hierarchy & store scope).

INSERT IGNORE INTO permissions (name, description)
VALUES ('USERS_UNLOCK', 'Unlock staff accounts locked after failed sign-in attempts');

INSERT IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name = 'USERS_UNLOCK'
WHERE r.name IN ('SUPER_ADMIN', 'SYSTEM_ADMIN', 'MANAGER');
