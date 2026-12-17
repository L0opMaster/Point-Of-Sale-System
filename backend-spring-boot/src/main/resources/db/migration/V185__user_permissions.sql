-- V185: extra permissions granted to ONE user on top of their role (permission delegation).
-- A user still has exactly one role; the permissions they hold are the role's permissions plus the rows here. A row can only be
-- written by an OWNER / SYSTEM_ADMIN, or by a manager who holds that permission themselves (checked in the service, audited in
-- role_permission_audit with action GRANT_USER / REVOKE_USER). Deleting a user's row never touches the role.
CREATE TABLE user_permissions (
    user_id       BIGINT     NOT NULL,
    permission_id BIGINT     NOT NULL,
    granted_by    BIGINT     NULL,
    created_at    TIMESTAMP  NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, permission_id),
    CONSTRAINT fk_user_permissions_user       FOREIGN KEY (user_id)       REFERENCES users (id) ON DELETE CASCADE,
    CONSTRAINT fk_user_permissions_permission FOREIGN KEY (permission_id) REFERENCES permissions (id) ON DELETE CASCADE,
    CONSTRAINT fk_user_permissions_granted_by FOREIGN KEY (granted_by)    REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
