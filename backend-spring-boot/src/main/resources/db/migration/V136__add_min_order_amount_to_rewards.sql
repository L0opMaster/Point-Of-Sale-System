-- Reward minimum order amount: on top of points cost, a reward can now
-- also require the CURRENT order/cart to reach a minimum subtotal before
-- it's redeemable — e.g. "$5 off" only offered once the cart already
-- totals $30+. Checked against the same subtotal a PERCENT reward's own
-- discount already resolves against (LoyaltyService#applyReward's
-- discountBasisSubtotal), so it covers a single-table or combined-table
-- dining-session bill the same way it covers a plain takeaway sale.
ALTER TABLE rewards ADD COLUMN min_order_amount DECIMAL(18,2) NOT NULL DEFAULT 0;
