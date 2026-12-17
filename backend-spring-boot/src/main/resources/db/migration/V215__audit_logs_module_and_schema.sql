-- V215: Two-Tier Unified Audit Log (SUPER_ADMIN Platform + Vendor-Gated Client AUDIT_LOGS Module)
-- Captures every HTTP trigger (GET, POST, PUT, PATCH, DELETE) across all apps in MenaLeabTest,
-- with Option C (Hybrid): always recorded for SUPER_ADMIN, while client queries filter to
-- created_at >= company_feature_modules.enabled_since (purchase/activation timestamp).

ALTER TABLE audit_logs
    ADD COLUMN scope VARCHAR(20) NOT NULL DEFAULT 'CLIENT',
    ADD COLUMN source_app VARCHAR(40) NULL,
    ADD COLUMN actor_email VARCHAR(150) NULL,
    ADD COLUMN actor_role VARCHAR(40) NULL,
    ADD COLUMN store_id BIGINT NULL,
    ADD COLUMN terminal_id VARCHAR(80) NULL,
    ADD COLUMN ip_address VARCHAR(64) NULL,
    ADD COLUMN http_method VARCHAR(10) NULL,
    ADD COLUMN request_path VARCHAR(255) NULL,
    ADD COLUMN status_code INT NULL,
    ADD COLUMN summary VARCHAR(500) NULL;

CREATE INDEX idx_audit_logs_scope_created ON audit_logs (scope, created_at);
CREATE INDEX idx_audit_logs_store_created ON audit_logs (store_id, created_at);
CREATE INDEX idx_audit_logs_app_created ON audit_logs (source_app, created_at);
CREATE INDEX idx_audit_logs_method_created ON audit_logs (http_method, created_at);

ALTER TABLE company_feature_modules
    ADD COLUMN enabled_since TIMESTAMP NULL;

UPDATE company_feature_modules
SET enabled_since = COALESCE(updated_at, NOW())
WHERE enabled = 1 AND enabled_since IS NULL;

INSERT IGNORE INTO company_feature_modules (module_key, display_name, category, enabled, enabled_since, updated_at, updated_by)
VALUES ('AUDIT_LOGS', 'Activity & Security Audit Logs', 'BUSINESS', 0, NULL, NOW(), 'SYSTEM');

INSERT IGNORE INTO permissions (name, description)
VALUES ('AUDIT_LOGS_VIEW', 'Audit Logs: view organization activity audit logs');

INSERT IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name = 'AUDIT_LOGS_VIEW'
WHERE r.name IN ('SUPER_ADMIN', 'SYSTEM_ADMIN', 'MANAGER');
