-- Phase 2G-2: Daily Report financial attribution.
--
-- 1. sales.completed_at - the instant a sale became a financially recognised sale (PAID or CREDIT).
--    created_at is when the ticket was opened; completed_at is when it became a sale. The Daily Report dates
--    sales by completed_at, so a ticket that is opened on one day and paid on the next is a sale of the next day
--    and an old day never gains a sale after it has been reported.
--    Set once and never changed: a later refund, repayment or edit leaves it alone.
--
-- 2. sale_credit_returns - one dated row per return of goods against a CREDIT sale. Until now a credit return only
--    rewrote sales.grand_total in place (plus cumulative credit_return_* columns), so the date of the return was
--    lost. The return of a credit sale reduces debt and often moves no money, so it has no payment row either.
--
-- Forward-only. Nothing is deleted and no existing column is changed.

-- ---------------------------------------------------------------------------------------------------------------
-- 1. sales.completed_at
-- ---------------------------------------------------------------------------------------------------------------
SET @c1 := (SELECT COUNT(*) FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND COLUMN_NAME = 'completed_at');
SET @s1 := IF(@c1 = 0, 'ALTER TABLE sales ADD COLUMN completed_at TIMESTAMP(6) NULL', 'SELECT 1');
PREPARE st1 FROM @s1; EXECUTE st1; DEALLOCATE PREPARE st1;

-- Backfill. For every sale that has been recognised (PAID, CREDIT, or since refunded) use the best existing business
-- timestamp, in this order:
--   credit_issued_at  when credit was issued. This wins even for a credit sale that was later repaid and is PAID now:
--                     a repayment flips the status to PAID without touching paid_at, and the sale was completed when
--                     the credit was issued, not when it was cleared.
--   paid_at           when the sale was fully paid (set by SaleService on the PAID transition; a refund never changes it).
--   created_at        last resort for old rows that carry neither: the least-dangerous timestamp left. It is only
--                     wrong for a ticket that stayed open overnight before being paid, and such rows predate paid_at.
-- updated_at is deliberately NOT used: later refunds and edits move it.
-- DRAFT, HOLD, IN_PROGRESS and VOID rows stay NULL.
UPDATE sales
SET completed_at = COALESCE(credit_issued_at, paid_at, created_at)
WHERE completed_at IS NULL
  AND status IN ('PAID', 'CREDIT', 'REFUNDED', 'PARTIALLY_REFUNDED');

-- The Daily Report selects sales by completed_at range. The existing sales indexes lead with status or created_at
-- and cannot serve that range.
SET @i1 := (SELECT COUNT(*) FROM information_schema.STATISTICS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sales' AND INDEX_NAME = 'idx_sales_completed_at');
SET @si1 := IF(@i1 = 0, 'CREATE INDEX idx_sales_completed_at ON sales (completed_at)', 'SELECT 1');
PREPARE sti1 FROM @si1; EXECUTE sti1; DEALLOCATE PREPARE sti1;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. sale_credit_returns
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS sale_credit_returns (
    id              BIGINT AUTO_INCREMENT PRIMARY KEY,
    sale_id         BIGINT        NOT NULL,
    customer_id     BIGINT        NULL,
    -- the shift that processed the return; NULL only for rows backfilled from before this table existed
    shift_id        BIGINT        NULL,
    -- the returned value, tax included; it is what lowered the customer's debt
    returned_amount DECIMAL(18,2) NOT NULL,
    -- the tax part of returned_amount
    returned_tax    DECIMAL(18,2) NOT NULL DEFAULT 0.00,
    -- money handed back because the customer had already paid more than the reduced total (0 when none)
    cash_refunded   DECIMAL(18,2) NOT NULL DEFAULT 0.00,
    created_by      BIGINT        NULL,
    created_at      TIMESTAMP(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    -- LIVE (written by the return itself), BACKFILL_AUDIT (dated from the audit log), BACKFILL_UNDATED (see below)
    source          VARCHAR(20)   NOT NULL DEFAULT 'LIVE',
    CONSTRAINT fk_scr_sale  FOREIGN KEY (sale_id)  REFERENCES sales (id),
    CONSTRAINT fk_scr_shift FOREIGN KEY (shift_id) REFERENCES shifts (id),
    -- the Daily Report reads this table by date range
    INDEX idx_scr_created_at (created_at),
    INDEX idx_scr_sale (sale_id)
);

-- Backfill 1: every historical return that left an audit row. SaleService wrote "Returned=<amount>, cashRefund=<cash>,
-- status=<status>" to audit_logs (action SALE_CREDIT_REFUND), so the date, the amount and the cash are real; the shift
-- was not recorded (stays NULL = unassigned) and the tax part is the sale's cumulative return tax pro-rated.
INSERT INTO sale_credit_returns (sale_id, customer_id, shift_id, returned_amount, returned_tax, cash_refunded,
                                 created_by, created_at, source)
SELECT s.id, s.customer_id, NULL,
       parsed.returned,
       CASE WHEN s.credit_return_amount > 0
            THEN ROUND(parsed.returned * s.credit_return_tax / s.credit_return_amount, 2) ELSE 0 END,
       COALESCE(parsed.cash, 0),
       a.actor_id,
       a.created_at,
       'BACKFILL_AUDIT'
FROM audit_logs a
-- entity_id is text: compared as a number so that no string collation is involved (audit_logs and sales differ)
JOIN sales s ON a.entity_id = s.id
JOIN (
    SELECT a2.id AS audit_id,
           CAST(SUBSTRING_INDEX(REGEXP_SUBSTR(JSON_UNQUOTE(a2.after_json), 'Returned=[0-9.]+'), '=', -1) AS DECIMAL(18,2)) AS returned,
           CAST(SUBSTRING_INDEX(REGEXP_SUBSTR(JSON_UNQUOTE(a2.after_json), 'cashRefund=[0-9.]+'), '=', -1) AS DECIMAL(18,2)) AS cash
    FROM audit_logs a2
    WHERE a2.action = 'SALE_CREDIT_REFUND' AND a2.entity = 'Sale'
) parsed ON parsed.audit_id = a.id
WHERE a.action = 'SALE_CREDIT_REFUND' AND a.entity = 'Sale'
  AND parsed.returned IS NOT NULL AND parsed.returned > 0
  AND s.credit_return_amount > 0
  AND NOT EXISTS (SELECT 1 FROM sale_credit_returns x WHERE x.sale_id = s.id AND x.source = 'BACKFILL_AUDIT' AND x.created_at = a.created_at);

-- Backfill 2: whatever part of a sale's cumulative credit_return_amount the audit rows do not explain (no audit row
-- survived, or it could not be parsed). The date of those returns is unknown, so one BACKFILL_UNDATED row per sale is
-- written at the sale's own completed_at: the return then sits on the day of the sale, which is exactly where the old
-- in-place rewrite of grand_total had put it. It is flagged so nobody mistakes it for a real return date.
INSERT INTO sale_credit_returns (sale_id, customer_id, shift_id, returned_amount, returned_tax, cash_refunded,
                                 created_by, created_at, source)
SELECT s.id, s.customer_id, NULL,
       s.credit_return_amount - COALESCE(e.amount, 0),
       GREATEST(s.credit_return_tax - COALESCE(e.tax, 0), 0),
       GREATEST(s.credit_return_cash - COALESCE(e.cash, 0), 0),
       NULL,
       COALESCE(s.completed_at, s.credit_issued_at, s.created_at),
       'BACKFILL_UNDATED'
FROM sales s
LEFT JOIN (SELECT sale_id, SUM(returned_amount) AS amount, SUM(returned_tax) AS tax, SUM(cash_refunded) AS cash
           FROM sale_credit_returns GROUP BY sale_id) e ON e.sale_id = s.id
WHERE s.credit_return_amount > 0
  AND s.credit_return_amount - COALESCE(e.amount, 0) > 0.004;
