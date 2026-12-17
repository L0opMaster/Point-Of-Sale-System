-- V200: policy violations (cross-store access included) are refused with 403, not just logged.
-- V169 seeded security.enforcement_mode as AUDIT, so changing only the code fallback in SecurityPolicyService would leave every
-- database that already ran V169 in AUDIT. V169 itself stays untouched (Flyway checksum). Rollback switch if ever needed:
--   update system_settings set setting_value = 'AUDIT' where setting_key = 'security.enforcement_mode';
INSERT INTO system_settings (setting_key, setting_value) VALUES ('security.enforcement_mode', 'ENFORCE')
ON DUPLICATE KEY UPDATE setting_value = 'ENFORCE';
