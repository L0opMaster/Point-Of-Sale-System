-- V149: goods returned against a CREDIT sale.
--
-- Returning goods from a sale the customer still owes for cancels part of the debt
-- (no cash moves for that part), so sales.grand_total / total_amount / tax_amount are
-- reduced by the returned value and every "grand_total - paid_amount" balance in the
-- app (customer balance, AR, credit ledger) stays correct without change.
-- The original figures are kept here so the financial reports can still tell what the
-- sale was worth before the return:
--   credit_return_amount  returned value, tax included  (original grand_total = grand_total + this)
--   credit_return_tax     the tax part of it            (original tax_amount   = tax_amount + this)
--   credit_return_cash    cash handed back because the customer had already paid more than
--                         the reduced total (it is also a REFUNDED payment row)
-- Existing rows have never had a credit return, so 0 is exact for them.

SET @c1 := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'credit_return_amount');
SET @s1 := IF(@c1 = 0, 'ALTER TABLE sales ADD COLUMN credit_return_amount DECIMAL(18,2) NOT NULL DEFAULT 0.00', 'SELECT 1');
PREPARE stmt FROM @s1; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c2 := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'credit_return_tax');
SET @s2 := IF(@c2 = 0, 'ALTER TABLE sales ADD COLUMN credit_return_tax DECIMAL(18,2) NOT NULL DEFAULT 0.00', 'SELECT 1');
PREPARE stmt FROM @s2; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @c3 := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'credit_return_cash');
SET @s3 := IF(@c3 = 0, 'ALTER TABLE sales ADD COLUMN credit_return_cash DECIMAL(18,2) NOT NULL DEFAULT 0.00', 'SELECT 1');
PREPARE stmt FROM @s3; EXECUTE stmt; DEALLOCATE PREPARE stmt;
