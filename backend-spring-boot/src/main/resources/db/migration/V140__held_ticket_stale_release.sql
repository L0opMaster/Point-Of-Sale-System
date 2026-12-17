-- Automatic recovery of abandoned IN_PROGRESS held tickets (see
-- HeldTicketService#autoReleaseIfStillStale and
-- HeldTicketStaleReleaseScheduler). A ticket resumed into a cashier's cart
-- stays IN_PROGRESS indefinitely today if that terminal disappears
-- (refresh, crash, network drop) before Hold/Pay/Clear ever runs — this
-- gives the scheduled sweep a timestamp to compare against and a
-- configurable timeout, same "Loyverse-inspired settings" convention as
-- reservation_grace_period_minutes/loyalty_earn_rate/etc.

ALTER TABLE sales ADD COLUMN last_activity_at TIMESTAMP NULL;

ALTER TABLE business_settings
  ADD COLUMN held_ticket_stale_timeout_minutes INT NOT NULL DEFAULT 30;
