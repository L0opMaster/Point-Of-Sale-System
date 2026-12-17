-- Business-level toggle for whether a COMBINED multi-table payment can
-- attach/select a customer, earn points, or redeem a reward at all — kept
-- separate from loyalty_enabled since single-table payment should keep
-- working normally regardless of this setting. Defaults on so existing
-- combined-table loyalty behavior (just wired up) isn't silently disabled.
ALTER TABLE business_settings ADD COLUMN loyalty_combined_redeem_enabled TINYINT(1) NOT NULL DEFAULT 1;
