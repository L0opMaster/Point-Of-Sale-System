-- Each store has its own theme colour (the app's primary colour on that store's terminals). Hex "#RRGGBB". Every existing store row gets the
-- default teal; a store with no row at all uses the same default in the app.
ALTER TABLE store_settings ADD COLUMN primary_color VARCHAR(20) DEFAULT '#00897B';
