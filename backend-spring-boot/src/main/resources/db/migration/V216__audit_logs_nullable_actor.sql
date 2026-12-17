-- V216: Allow NULL actor_id in audit_logs for unauthenticated / guest HTTP events
-- (e.g. login attempts, password reset requests, public QR Menu guest requests).
ALTER TABLE audit_logs
    MODIFY COLUMN actor_id BIGINT NULL;
