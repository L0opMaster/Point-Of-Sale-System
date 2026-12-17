-- The held-ticket Hold/re-hold path (HeldTicketService#upsert, POST
-- /api/pos/open-tickets) had no way to persist a cart-level "invoice"
-- discount at all — only per-line discounts survived. A cashier applying a
-- whole-cart discount (e.g. "10% off"), then holding the ticket and
-- resuming it later, lost the discount entirely, since nothing about it was
-- ever sent to or stored by that endpoint. The regular sale-creation path
-- (SaleService#create/update) already supports this via its own
-- invoiceDiscount request field; this column gives the held-ticket path the
-- same durable field to round-trip through a hold/resume cycle.
ALTER TABLE sales ADD COLUMN invoice_discount DECIMAL(18,2) NOT NULL DEFAULT 0;
