-- Replaces the Global Tax master switch (a layer on top of each item's own
-- Taxable switch, from V142) with a strict either/or MODE:
--
--   NONE      -> nothing is taxed
--   PER_ITEM  -> each item is taxed at its own rate (products.tax_enabled/
--                tax_rate) — today's per-item behaviour
--   GLOBAL    -> everything is taxed at ONE flat rate (business_settings.
--                tax_rate — the field that used to be a vestigial legacy
--                value now becomes the live Global rate), ignoring each
--                item's own switch/rate entirely
--
-- Represented as two independent switches (matching the two toggles the UI
-- shows) rather than a single enum column, so "both off" (NONE) needs no
-- special-case value: item_tax_mode_enabled and global_tax_mode_enabled are
-- never both true (enforced in SettingsService), but can both be false.

ALTER TABLE business_settings
    ADD COLUMN item_tax_mode_enabled   TINYINT(1) NOT NULL DEFAULT 1,
    ADD COLUMN global_tax_mode_enabled TINYINT(1) NOT NULL DEFAULT 0;

-- Carries the old master switch forward exactly: it was ON (the default) ->
-- keep pricing per item, same as every sale already made. It was OFF -> no
-- tax was being charged, which is now "both switches off" rather than a
-- separate flag.
UPDATE business_settings SET
    item_tax_mode_enabled = tax_enabled,
    global_tax_mode_enabled = 0;

-- Frozen per-sale: which mode priced it, alongside sale_lines' existing
-- frozen tax_rate/tax_enabled — kept for a reader to see PER_ITEM vs GLOBAL
-- at a glance, not required to reproduce the $ amounts (those are already
-- fully captured on each line).
ALTER TABLE sales ADD COLUMN tax_mode VARCHAR(20) NOT NULL DEFAULT 'PER_ITEM';
UPDATE sales SET tax_mode = IF(global_tax_enabled = 1, 'PER_ITEM', 'NONE');
