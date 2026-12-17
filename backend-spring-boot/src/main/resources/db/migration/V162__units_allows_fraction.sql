-- V162: a per-unit flag saying whether quantities of that unit may have a fraction.
--
-- units.allows_fraction BOOLEAN NOT NULL DEFAULT TRUE.
--
-- DEFAULTS FOR EXISTING UNITS (decided here, reviewable in the table after the migration):
--   * units whose base_unit_group is COUNT (the seeded EACH, BOX, CASE, PACK, BOTTLE, and any unit someone put in that group)
--     become whole-only (allows_fraction = FALSE): you do not sell 2.5 boxes;
--   * every other unit (WEIGHT, VOLUME, custom groups) keeps allowing fractions (TRUE), exactly as today.
-- The application then rejects a fraction for a whole-only unit wherever a user enters a quantity (sale lines, stock-in,
-- adjustments, counts, transfers, purchasing and production lines, held-ticket split). An administrator can change the flag
-- per unit afterwards; the migration only sets the initial value. New units default to TRUE unless their group is COUNT.
--
-- Guarded and re-runnable: the column is added only when missing, and the COUNT rule is applied only in the run that adds it
-- (a re-run never overwrites a value an administrator has chosen). Additive; no row is deleted and no existing column changes.
-- Joins the coupled block V152-V162: never apply it, or release the code that reads the flag, on its own.
SET @v162_has := (SELECT COUNT(*) FROM information_schema.COLUMNS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'units' AND COLUMN_NAME = 'allows_fraction');
SET @v162_sql := IF(@v162_has = 0, 'ALTER TABLE units ADD COLUMN allows_fraction BOOLEAN NOT NULL DEFAULT TRUE', 'DO 0');
PREPARE v162_stmt FROM @v162_sql; EXECUTE v162_stmt; DEALLOCATE PREPARE v162_stmt;
SET @v162_sql := IF(@v162_has = 0, 'UPDATE units SET allows_fraction = FALSE WHERE UPPER(base_unit_group) = ''COUNT''', 'DO 0');
PREPARE v162_stmt FROM @v162_sql; EXECUTE v162_stmt; DEALLOCATE PREPARE v162_stmt;
