-- CartItem entity has a `note` field (@Column(name = "note", length = 500)) that
-- was never migrated into cart_items — same class of bug as V108/V109: any
-- SELECT/INSERT against cart_items fails with "Unknown column 'ci1_0.note'",
-- which surfaces as a 500 / "JDBC exception" when adding an item to a cart.
-- This fix adds the missing column idempotently.

SET @col_exists := (SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'cart_items' AND COLUMN_NAME = 'note');
SET @sql := IF(@col_exists = 0,
    'ALTER TABLE cart_items ADD COLUMN note VARCHAR(500) NULL AFTER discount_amount',
    'SELECT 1');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
