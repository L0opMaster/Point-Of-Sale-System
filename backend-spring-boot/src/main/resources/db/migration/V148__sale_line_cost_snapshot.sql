-- V148: Historical cost snapshot on sale lines.
--
-- cost_price_at_sale is the cost of ONE SALE UNIT of the line's product at the
-- moment stock was deducted for the sale (see SaleService#applyStockForSale).
-- It is a snapshot of the weighted-average products.cost then in force; it never
-- changes when products.cost changes later.
--
-- Existing rows are deliberately left NULL: their cost at the time of sale was
-- never recorded and cannot be reconstructed, and using today's products.cost
-- would pass off a current figure as history. Reports treat NULL as "cost
-- unknown" and say so.

SET @sale_lines_cost_price_at_sale_exists := (
  SELECT COUNT(*)
  FROM INFORMATION_SCHEMA.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'sale_lines'
    AND COLUMN_NAME = 'cost_price_at_sale'
);
SET @sale_lines_cost_price_at_sale_sql := IF(
  @sale_lines_cost_price_at_sale_exists = 0,
  'ALTER TABLE sale_lines ADD COLUMN cost_price_at_sale DECIMAL(18,4) NULL',
  'SELECT 1'
);
PREPARE stmt FROM @sale_lines_cost_price_at_sale_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
