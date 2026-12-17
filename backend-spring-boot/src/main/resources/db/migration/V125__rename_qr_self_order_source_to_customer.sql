-- Order source vocabulary is now POS / CUSTOMER / WAITER (see
-- Sale.orderSource's doc comment). "QR_SELF_ORDER" (the value V118 first
-- introduced) is renamed to "CUSTOMER" so every row — old and new — uses
-- the same literal; nothing else about the sale/held-ticket pipeline reads
-- or writes this field differently. "WAITER" is reserved for the future
-- waiter-order app; nothing sets it yet, no backfill needed for it.
UPDATE sales
SET order_source = 'CUSTOMER'
WHERE order_source = 'QR_SELF_ORDER';
