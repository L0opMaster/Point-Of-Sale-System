-- V173: an approval used for a large cash-out now records WHICH cash event it approved (approval_tokens.cash_event_id), so the
-- approvals report joins on the id instead of matching shift and time within 5 seconds. Old rows keep NULL (the report no longer
-- guesses for them). Nothing else changes; the column is only written by CashEventService after the event is saved.
ALTER TABLE approval_tokens
  ADD COLUMN cash_event_id BIGINT NULL,
  ADD INDEX idx_approval_cash_event (cash_event_id);
