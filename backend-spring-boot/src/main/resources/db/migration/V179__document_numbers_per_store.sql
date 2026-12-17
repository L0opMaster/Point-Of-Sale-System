-- V179: document numbers per store (multi-store step 9).
--
-- Today a sale's number is derived from its id ("INV-<year>-<id>", "SR-...", "TKT-...", "BILL-<year>-<session id>", payment "PAY-...").
-- A store with an invoice prefix numbers its documents from its own counter instead: "<prefix><value>" (value zero-padded to 5), with a
-- letter after the prefix for the other kinds: R = refund, B = bill, C = combined bill (e.g. A-00007, A-R00002, A-B00031).
--
-- 1. store_settings.invoice_prefix (nullable, UNIQUE - MySQL allows many NULLs). NULL = the store keeps TODAY's format and sequence.
-- 2. document_counters (prefix, doc_type, last_number): one counter per prefix and kind, taken with a row lock inside the sale's own
--    transaction (no duplicate, no gap). It is keyed by the prefix text, not by the store, so a prefix that moves from one store to another
--    continues its own sequence and can never produce a number that already exists.
-- 3. Backfill:
--    * every store gets a store_settings row (a store created after V178 has none);
--    * ONE store in the database: nothing else changes - no prefix, no counter, every number keeps its format and sequence;
--    * SEVERAL stores: the store that has issued the most documents so far (sales counted by the sale's store, else its shift's store;
--      lowest id on a tie, which includes "no sale yet") keeps the current numbering with NO prefix; every other store gets the default
--      prefix "S<store id>-" so it can issue numbers at once (unique because ids are). Edit it in Company & store settings.
-- Existing numbers are never touched. No existing migration is edited.

ALTER TABLE store_settings
    ADD COLUMN invoice_prefix VARCHAR(20) NULL,
    ADD UNIQUE INDEX uk_store_settings_invoice_prefix (invoice_prefix);

CREATE TABLE document_counters (
    prefix     VARCHAR(20) NOT NULL,
    doc_type   VARCHAR(20) NOT NULL,
    last_number BIGINT      NOT NULL DEFAULT 0,
    PRIMARY KEY (prefix, doc_type)
);

INSERT INTO store_settings (store_id)
SELECT st.id FROM stores st WHERE NOT EXISTS (SELECT 1 FROM store_settings ss WHERE ss.store_id = st.id);

SET @primary_store = (
    SELECT st.id
      FROM stores st
      LEFT JOIN (SELECT COALESCE(s.store_id, sh.store_id) AS sid, COUNT(*) AS n
                   FROM sales s LEFT JOIN shifts sh ON sh.id = s.shift_id
                  GROUP BY COALESCE(s.store_id, sh.store_id)) c ON c.sid = st.id
     ORDER BY COALESCE(c.n, 0) DESC, st.id ASC
     LIMIT 1);

UPDATE store_settings ss
   SET ss.invoice_prefix = CONCAT('S', ss.store_id, '-')
 WHERE (SELECT COUNT(*) FROM stores) > 1
   AND ss.store_id <> @primary_store
   AND ss.invoice_prefix IS NULL;
