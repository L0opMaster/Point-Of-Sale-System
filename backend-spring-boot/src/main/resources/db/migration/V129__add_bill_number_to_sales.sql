-- A dining-session "Pay Bill" settles every held ticket on the table as its
-- own Sale (unchanged — kitchen tracking/audit/reporting all still key off
-- one Sale per order), but the combined bill number printed for the guest
-- was only ever computed on the fly for that one response and never saved
-- anywhere. Staff searching Receipts for that printed number later found
-- nothing. This column lets every Sale a combined bill covered share the
-- same bill_number, so searching for it surfaces all of them together.
ALTER TABLE sales ADD COLUMN bill_number VARCHAR(50) NULL;
CREATE INDEX idx_sales_bill_number ON sales (bill_number);
