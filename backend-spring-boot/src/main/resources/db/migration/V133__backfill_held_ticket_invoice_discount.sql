-- Backfills the bug fixed alongside this migration in
-- HeldTicketService#recalculateTotals: a whole-ticket "invoice" discount
-- applied to a table/held ticket (POST /api/pos/open-tickets, i.e. any
-- order that went through "combine tickets" rather than a single walk-in
-- create/update) was durably stored in sales.invoice_discount (see
-- V131__add_invoice_discount_to_sales.sql), but sales.discount_amount —
-- the field every report (Sales Summary, Discount, Profit & Loss, Tax
-- Range) actually reads — was instead overwritten with just the sum of
-- per-line discounts, silently dropping the whole-ticket discount from
-- every report. No sale_discounts ("INVOICE" type) audit row was ever
-- created for these tickets either, so the Discount report shows them not
-- merely under-counted but entirely absent.
--
-- Scope: only sales where invoice_discount > 0 and discount_amount doesn't
-- already match it. A sale created/updated through the normal walk-in
-- create/update path (SaleService#create/update) always has
-- invoice_discount = 0 (that path never sets it — it writes the discount
-- straight into discount_amount instead, and already creates its own
-- sale_discounts row), so this WHERE clause naturally excludes every sale
-- that was never affected by the bug.

UPDATE sales
SET discount_amount = invoice_discount
WHERE invoice_discount > 0
  AND discount_amount <> invoice_discount;

INSERT INTO sale_discounts (sale_id, discount_type, amount)
SELECT s.id, 'INVOICE', s.invoice_discount
FROM sales s
WHERE s.invoice_discount > 0
  AND NOT EXISTS (
    SELECT 1 FROM sale_discounts sd
    WHERE sd.sale_id = s.id AND sd.discount_type = 'INVOICE'
  );
