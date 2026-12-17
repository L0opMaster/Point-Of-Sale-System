-- The Z Report figures of a shift that is waiting for manager approval, frozen at the cashier's count.
--
-- NULL while the shift is OPEN and for a direct close (count and close happen together, so the Z is built then).
-- Written in the SAME transaction that sets PENDING_APPROVAL; cleared when the count is rejected; consumed (and
-- cleared) when the approval creates the final Z Report in shift_z_reports. Never exposed through an API: it is the
-- cashier's submitted state, kept so that activity in other shifts between the count and the approval cannot change
-- the final report. LONGTEXT (not JSON) so the stored bytes come back exactly as written.
ALTER TABLE shifts ADD COLUMN pending_z_figures LONGTEXT NULL;
