-- V169: policy settings of the roles release (system_settings, key/value). INSERT IGNORE keeps any value already set.
--  security.enforcement_mode        AUDIT = violations are allowed but logged; ENFORCE = they are refused. First release: AUDIT.
--  security.discount_limit_percent  a till user may discount up to this % of a line / invoice without approval.
--  security.cash_event_limit        a cash-out above this amount (shop currency) needs manager approval.
--  security.approval_ttl_seconds    life of a one-time approval token.
INSERT IGNORE INTO system_settings (setting_key, setting_value) VALUES
  ('security.enforcement_mode', 'AUDIT'),
  ('security.discount_limit_percent', '10'),
  ('security.cash_event_limit', '100'),
  ('security.approval_ttl_seconds', '120');
