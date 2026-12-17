-- Master switch for sending orders to the kitchen display
-- (frontend_flutter_displayscreen_kitchen). OFF: KitchenTicketService's
-- automatic caller (SaleService#accept) silently skips creating a ticket, and
-- its manual callers (the per-order and per-table "Send to Kitchen" actions)
-- refuse with a clear error instead of silently doing nothing. An order with
-- no kitchen ticket yet already IS the queue — no new table needed; those
-- same "Send to Kitchen" actions catch it up once this is back on.
ALTER TABLE business_settings ADD COLUMN kitchen_send_enabled TINYINT(1) NOT NULL DEFAULT 1;
