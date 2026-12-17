-- V174: a user who holds POS_REFUND refunds CASH without a second person up to this amount (store currency, business_settings.currency);
-- above it another user holding POS_REFUND must approve, and a NON-CASH refund always needs that second person whatever the amount.
-- The OWNER never needs approval. Seeded by currency like the cash-out limit: KHR 200000, USD 50, any other currency 50 (the owner
-- should set a real limit for other currencies).
ALTER TABLE business_settings
  ADD COLUMN refund_approval_limit DECIMAL(18,2) NOT NULL DEFAULT 50.00;

UPDATE business_settings
   SET refund_approval_limit = CASE UPPER(TRIM(currency)) WHEN 'KHR' THEN 200000.00 WHEN 'USD' THEN 50.00 ELSE 50.00 END;
