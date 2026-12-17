-- Decouples "is a minimum order amount enforced" from the amount itself,
-- so toggling the requirement off in the Rewards management UI doesn't
-- wipe out the number staff already typed in — it just stops being
-- enforced until switched back on. LoyaltyService#applyReward now gates
-- on min_order_required, not merely min_order_amount > 0.
ALTER TABLE rewards ADD COLUMN min_order_required TINYINT(1) NOT NULL DEFAULT 0;

-- Any reward already carrying a positive min_order_amount (set before this
-- flag existed) was already being enforced — preserve that behavior.
UPDATE rewards SET min_order_required = 1 WHERE min_order_amount > 0;
