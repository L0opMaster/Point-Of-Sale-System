-- Tax redesign: a Global Tax master switch, a per-item Taxable switch, and a
-- frozen per-line/per-sale tax snapshot.
--
--   Global switch  -> business_settings.tax_enabled   (OFF = nothing is taxed)
--   Item switch    -> products.tax_enabled            (tax_rate is kept while OFF)
--   Effective rate -> global ON AND item ON ? tax_rate : 0   (see TaxCalculator)
--
-- Every sale keeps what was true when it was priced, so later setting changes
-- can never move an old receipt, report or refund:
--   sales.global_tax_enabled                      global switch at sale time
--   sale_lines.tax_enabled                        item switch at sale time
--   sale_lines.tax_rate                           rate actually applied (V117)
--   sale_lines.taxable_amount / tax_amount        the per-line result

-- ── Global master switch ────────────────────────────────────────────────
-- Defaults ON so existing shops keep charging exactly what they charged
-- before. The old invoice_settings.show_tax flag never affected a charge and
-- is deliberately NOT used to seed this: a shop that had it switched off
-- would otherwise silently stop collecting tax on the next sale.
ALTER TABLE business_settings ADD COLUMN tax_enabled TINYINT(1) NOT NULL DEFAULT 1;

-- ── Per-item switch ─────────────────────────────────────────────────────
-- Until now a rate of 0 was the only way to say "not taxed".
ALTER TABLE products ADD COLUMN tax_enabled TINYINT(1) NOT NULL DEFAULT 1;
UPDATE products SET tax_enabled = IF(tax_rate > 0, 1, 0);

-- ── Frozen snapshot ─────────────────────────────────────────────────────
ALTER TABLE sales ADD COLUMN global_tax_enabled TINYINT(1) NOT NULL DEFAULT 1;

ALTER TABLE sale_lines
    ADD COLUMN tax_enabled    TINYINT(1)    NOT NULL DEFAULT 1,
    ADD COLUMN taxable_amount DECIMAL(18,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN tax_amount     DECIMAL(18,2) NOT NULL DEFAULT 0.00;

-- Backfill history from what those sales actually recorded: the sale's own
-- discount is spread over its lines by each line's share of the subtotal (the
-- same rule the calculator applies), then taxed at the line's stored rate.
UPDATE sale_lines sl
JOIN sales s ON s.id = sl.sale_id
SET sl.tax_enabled = IF(sl.tax_rate > 0, 1, 0),
    sl.taxable_amount = GREATEST(0, ROUND(
        sl.line_total - IF(s.subtotal > 0, s.discount_amount * sl.line_total / s.subtotal, 0), 2)),
    sl.tax_amount = GREATEST(0, ROUND(
        (sl.line_total - IF(s.subtotal > 0, s.discount_amount * sl.line_total / s.subtotal, 0)) * sl.tax_rate, 2));
