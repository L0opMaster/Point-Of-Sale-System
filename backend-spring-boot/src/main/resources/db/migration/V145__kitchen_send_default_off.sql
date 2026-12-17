-- Send-to-kitchen is now opt-in. Only the column default changes; rows a store
-- already saved keep their value.
ALTER TABLE business_settings ALTER COLUMN kitchen_send_enabled SET DEFAULT 0;
