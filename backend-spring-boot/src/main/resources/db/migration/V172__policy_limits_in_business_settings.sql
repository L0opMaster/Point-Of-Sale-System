-- V172: the two policy limits become store settings (business_settings, edited from POS settings, in the store's currency),
-- instead of the system_settings keys of V169 (those stay as the fallback when the settings row is missing).
--   discount_limit_percent : a till user may discount up to this % without approval (default 10)
--   cash_out_limit         : a cash-out above this amount, in business_settings.currency, needs approval
--                            seeded by currency: KHR 400000 (about 100 USD), USD 100, any other currency 100
--                            (a number in the currency's own units; the owner should set a real limit for any other currency)
ALTER TABLE business_settings
  ADD COLUMN discount_limit_percent DECIMAL(5,2)  NOT NULL DEFAULT 10.00,
  ADD COLUMN cash_out_limit         DECIMAL(18,2) NOT NULL DEFAULT 100.00;

UPDATE business_settings
   SET cash_out_limit = CASE UPPER(TRIM(currency)) WHEN 'KHR' THEN 400000.00 WHEN 'USD' THEN 100.00 ELSE 100.00 END;
