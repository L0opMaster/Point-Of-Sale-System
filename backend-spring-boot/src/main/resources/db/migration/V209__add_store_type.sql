-- Add business type (RESTAURANT, CAFE, MINIMART) to stores so one deployment
-- can serve restaurants, cafes, and minimarts with tailored features per branch.
ALTER TABLE stores
    ADD COLUMN store_type VARCHAR(20) NOT NULL DEFAULT 'RESTAURANT';
