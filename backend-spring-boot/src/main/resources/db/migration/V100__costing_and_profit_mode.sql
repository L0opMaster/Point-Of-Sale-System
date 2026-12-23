ALTER TABLE products
    ALTER COLUMN cost DROP NOT NULL;

ALTER TABLE business_settings
    ADD COLUMN IF NOT EXISTS profit_calculation_mode VARCHAR(20) NOT NULL DEFAULT 'COGS';
