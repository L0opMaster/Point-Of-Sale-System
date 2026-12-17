-- Customer loyalty: points balance on Customer, a redeemable Reward
-- catalog, and an append-only PointsTransaction ledger (mirrors the
-- CustomerAdjustment/order_audit_log convention already used for credit and
-- order-attribution audit trails — one row per earn/redeem event, never
-- mutated after insert).

-- Named to match the Flutter POS's pre-existing (until now unpopulated)
-- Customer.loyaltyPoints field/JSON key (customer_models.dart) rather than
-- introducing a second, differently-named concept.
ALTER TABLE customers ADD COLUMN loyalty_points INT NOT NULL DEFAULT 0;

CREATE TABLE rewards (
    id             BIGINT PRIMARY KEY AUTO_INCREMENT,
    name_en        VARCHAR(150) NOT NULL,
    name_km        VARCHAR(150) NULL,
    points_cost    INT NOT NULL,
    -- FIXED: discount_value is a currency amount off the subtotal.
    -- PERCENT: discount_value is a percentage (e.g. 10.00 = 10%) of the
    -- subtotal, computed at redemption time in LoyaltyService so a reward's
    -- printed value always reflects that specific sale's subtotal.
    discount_type  VARCHAR(20) NOT NULL DEFAULT 'FIXED',
    discount_value DECIMAL(18,2) NOT NULL,
    active         TINYINT(1) NOT NULL DEFAULT 1,
    created_at     TIMESTAMP NULL,
    updated_at     TIMESTAMP NULL
);

-- Redemption is recorded directly on the Sale it happened on (same
-- convention as bill_number/invoice_discount) so a receipt can always show
-- what was redeemed without joining through points_transactions. Points are
-- only actually deducted/earned at payment time (SaleService#pay, guarded
-- by points_applied) — never at hold time, since a held ticket can still be
-- abandoned or edited before it's ever paid.
ALTER TABLE sales ADD COLUMN redeemed_reward_id BIGINT NULL;
ALTER TABLE sales ADD COLUMN points_redeemed INT NOT NULL DEFAULT 0;
ALTER TABLE sales ADD COLUMN points_applied TINYINT(1) NOT NULL DEFAULT 0;
ALTER TABLE sales ADD CONSTRAINT fk_sales_redeemed_reward FOREIGN KEY (redeemed_reward_id) REFERENCES rewards(id);

CREATE TABLE points_transactions (
    id            BIGINT PRIMARY KEY AUTO_INCREMENT,
    customer_id   BIGINT NOT NULL,
    -- Nullable: a manual staff adjustment (type ADJUST) has no sale behind it.
    sale_id       BIGINT NULL,
    type          VARCHAR(20) NOT NULL,
    points        INT NOT NULL,
    balance_after INT NOT NULL,
    note          VARCHAR(255) NULL,
    created_at    TIMESTAMP NULL,
    updated_at    TIMESTAMP NULL,
    CONSTRAINT fk_points_tx_customer FOREIGN KEY (customer_id) REFERENCES customers(id),
    CONSTRAINT fk_points_tx_sale FOREIGN KEY (sale_id) REFERENCES sales(id)
);
CREATE INDEX idx_points_tx_customer ON points_transactions(customer_id, created_at);
