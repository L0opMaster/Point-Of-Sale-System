-- A combined multi-table "Pay Bill" (see SaleService#payCombinedDiningSessionBills)
-- prints one shared number (e.g. "CBILL-2026-00048") for the guest, but every
-- table's Sales were still only ever stamped with their own separate
-- bill_number (V129), so that printed number was never actually
-- searchable/re-viewable afterward, and Receipts showed two unrelated bills
-- instead of the one the guest paid. This column lets every Sale a combined
-- bill covered share the same combined_bill_number, distinct from each
-- table's own bill_number, so the Receipts screen can list/search/reprint a
-- combined bill as its own thing.
ALTER TABLE sales ADD COLUMN combined_bill_number VARCHAR(50) NULL;
CREATE INDEX idx_sales_combined_bill_number ON sales (combined_bill_number);
