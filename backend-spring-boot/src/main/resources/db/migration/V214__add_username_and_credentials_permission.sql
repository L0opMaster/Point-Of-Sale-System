-- V214: Add unique `username` column to `users` (so staff can sign in with either username or email)
-- and add granular `USERS_CREDENTIALS_MANAGE` permission so SUPER_ADMIN, OWNER, SYSTEM_ADMIN, and
-- authorized MANAGERs can change another user's username or password within their role hierarchy & store scope.

ALTER TABLE users ADD COLUMN username VARCHAR(60) NULL;

UPDATE users u
LEFT JOIN (
    SELECT LOWER(SUBSTRING_INDEX(email, '@', 1)) AS base_name, COUNT(*) AS cnt
    FROM users
    GROUP BY LOWER(SUBSTRING_INDEX(email, '@', 1))
) dup ON dup.base_name = LOWER(SUBSTRING_INDEX(u.email, '@', 1))
SET u.username = CASE
    WHEN dup.cnt > 1 THEN CONCAT(LOWER(SUBSTRING_INDEX(u.email, '@', 1)), '_', u.id)
    ELSE LOWER(SUBSTRING_INDEX(u.email, '@', 1))
END
WHERE u.username IS NULL;

CREATE UNIQUE INDEX uk_users_username ON users (username);

INSERT IGNORE INTO permissions (name, description)
VALUES ('USERS_CREDENTIALS_MANAGE', 'User accounts: change another user''s username or password');

INSERT IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name = 'USERS_CREDENTIALS_MANAGE'
WHERE r.name IN ('SUPER_ADMIN', 'SYSTEM_ADMIN', 'MANAGER');
