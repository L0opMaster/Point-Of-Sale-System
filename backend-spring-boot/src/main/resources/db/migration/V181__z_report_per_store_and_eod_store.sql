-- Step 11: Z Reports per store, owner end-of-day snapshots per store.
--
-- A prefixed Z number (<store prefix>Z-2026-000001) can be longer than the old 30 characters.
ALTER TABLE shift_z_reports MODIFY report_number VARCHAR(40) NOT NULL;

-- Each store that is NOT the owner of today's counter numbers its Z Reports from its own counter (per store and year).
CREATE TABLE z_report_store_counters (
    store_id    BIGINT NOT NULL,
    report_year INT    NOT NULL,
    last_number BIGINT NOT NULL,
    PRIMARY KEY (store_id, report_year),
    CONSTRAINT fk_z_store_counters_store FOREIGN KEY (store_id) REFERENCES stores (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- The ONE store that keeps today's counter (z_report_counters, format Z-yyyy-nnnnnn): the store that has produced the most Z Reports so far
-- (lowest id on a tie). With no Z Report yet there is no row: the first store to close a shift claims it. A one-store shop never uses the
-- per-store counters.
CREATE TABLE z_report_legacy_owner (
    id       TINYINT NOT NULL,
    store_id BIGINT  NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT fk_z_legacy_owner_store FOREIGN KEY (store_id) REFERENCES stores (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO z_report_legacy_owner (id, store_id)
SELECT 1, best.store_id FROM (
    SELECT COALESCE(s.store_id, r.store_id) AS store_id, COUNT(*) AS n
    FROM shift_z_reports z
    JOIN shifts s ON s.id = z.shift_id
    LEFT JOIN registers r ON r.id = s.register_id
    WHERE COALESCE(s.store_id, r.store_id) IS NOT NULL
    GROUP BY COALESCE(s.store_id, r.store_id)
    ORDER BY n DESC, store_id ASC
    LIMIT 1
) best;

-- Owner end-of-day snapshots: one per store plus a company total. NULL = company-wide: every snapshot made before this version, and the
-- company total. They stay as they are.
ALTER TABLE eod_snapshots
    ADD COLUMN store_id BIGINT NULL,
    ADD CONSTRAINT fk_eod_snapshots_store FOREIGN KEY (store_id) REFERENCES stores (id),
    ADD INDEX idx_eod_store_date (store_id, eod_date);
