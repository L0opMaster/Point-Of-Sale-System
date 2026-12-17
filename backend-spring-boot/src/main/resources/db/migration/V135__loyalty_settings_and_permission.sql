-- Loyalty follow-up: moves the earn rate out of application.yml into the
-- existing DB-backed BusinessSettings table (same "Loyverse-inspired
-- settings" convention as cash_rounding_mode/auto_print_receipt/etc. — see
-- V109), adds a master enable switch and a minimum-balance-to-redeem floor,
-- and seeds a dedicated LOYALTY_MANAGE permission for reward CRUD/manual
-- point adjustments (same seeding pattern as V110's TRANSFER_MANAGE).

ALTER TABLE business_settings ADD COLUMN loyalty_enabled TINYINT(1) NOT NULL DEFAULT 1;
-- 1000 matches the application.yml app.loyalty.earn-rate default this replaces.
ALTER TABLE business_settings ADD COLUMN loyalty_earn_rate INT NOT NULL DEFAULT 1000;
ALTER TABLE business_settings ADD COLUMN loyalty_min_redeem_points INT NOT NULL DEFAULT 0;

-- Who triggered each ledger row (cashier for EARN/REDEEM via the sale,
-- manager for a manual ADJUST) — mirrors customer_adjustments.created_by.
ALTER TABLE points_transactions ADD COLUMN created_by VARCHAR(150) NULL;

INSERT IGNORE INTO permissions (name, description) VALUES
  ('LOYALTY_MANAGE', 'Manage the loyalty reward catalog and make manual customer points adjustments');

-- Grant LOYALTY_MANAGE to OWNER and MANAGER, same as TRANSFER_MANAGE (V110)
-- — reward CRUD/manual adjustments already fall back to hasAnyRole('OWNER',
-- 'MANAGER') in code, so this only matters for a custom role someone wants
-- to grant loyalty-management rights to without making it OWNER/MANAGER.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r, permissions p
WHERE p.name = 'LOYALTY_MANAGE'
  AND r.name IN ('OWNER', 'MANAGER')
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );
