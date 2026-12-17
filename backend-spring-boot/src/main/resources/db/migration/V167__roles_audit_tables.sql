-- V167: audit tables of the roles release.
--  role_permission_audit : every grant/revoke on a role and every role assignment to a user (who, what, why).
--  permission_violations : a rule that was broken while the policy ran in AUDIT mode (allowed but logged), or refused in ENFORCE.
--  approval_tokens       : short-lived ONE-TIME manager approvals. Only a SHA-256 of the token is stored. A used row is kept:
--                          it records which approver (approver_id) approved which action, for whom and for what amount.

CREATE TABLE role_permission_audit (
    id              BIGINT       NOT NULL AUTO_INCREMENT,
    role_id         BIGINT       NULL,
    role_name       VARCHAR(50)  NULL,
    user_id         BIGINT       NULL,
    permission_name VARCHAR(80)  NULL,
    action          VARCHAR(20)  NOT NULL,
    actor_id        BIGINT       NULL,
    reason          VARCHAR(255) NULL,
    created_at      TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    PRIMARY KEY (id),
    CONSTRAINT fk_rpa_actor FOREIGN KEY (actor_id) REFERENCES users (id) ON DELETE SET NULL,
    INDEX idx_rpa_role (role_name, created_at),
    INDEX idx_rpa_user (user_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE permission_violations (
    id         BIGINT        NOT NULL AUTO_INCREMENT,
    `rule`     VARCHAR(60)   NOT NULL,
    mode       VARCHAR(10)   NOT NULL,
    user_id    BIGINT        NULL,
    user_email VARCHAR(150)  NULL,
    store_id   BIGINT        NULL,
    sale_id    BIGINT        NULL,
    amount     DECIMAL(18,2) NULL,
    detail     VARCHAR(255)  NULL,
    created_at TIMESTAMP(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    PRIMARY KEY (id),
    INDEX idx_pv_rule (`rule`, created_at),
    INDEX idx_pv_user (user_id, created_at),
    INDEX idx_pv_sale (sale_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE approval_tokens (
    id           BIGINT        NOT NULL AUTO_INCREMENT,
    token_hash   CHAR(64)      NOT NULL,
    action_type  VARCHAR(40)   NOT NULL,
    target_id    BIGINT        NULL,
    amount       DECIMAL(18,2) NULL,
    requester_id BIGINT        NULL,
    approver_id  BIGINT        NOT NULL,
    reason       VARCHAR(255)  NULL,
    expires_at   TIMESTAMP(3)  NOT NULL,
    used_at      TIMESTAMP(3)  NULL,
    used_ref     VARCHAR(80)   NULL,
    created_at   TIMESTAMP(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    PRIMARY KEY (id),
    CONSTRAINT uk_approval_tokens_hash UNIQUE (token_hash),
    CONSTRAINT fk_approval_tokens_approver  FOREIGN KEY (approver_id)  REFERENCES users (id),
    CONSTRAINT fk_approval_tokens_requester FOREIGN KEY (requester_id) REFERENCES users (id) ON DELETE SET NULL,
    INDEX idx_approval_tokens_expires (expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
