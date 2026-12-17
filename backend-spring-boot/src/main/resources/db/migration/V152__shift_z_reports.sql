-- Z Report: one immutable, final snapshot per shift, written in the same transaction that makes the shift CLOSED.
--
-- snapshot_json is LONGTEXT (not JSON) on purpose: the stored bytes are returned as written - a JSON column would
-- reorder keys and renormalise numbers. The shift keeps the authoritative opening/closing/expected/variance; this row
-- freezes the report as it was at finalization (names, currency, sales, payments, refunds, repayments, drawer).
CREATE TABLE shift_z_reports (
    id             BIGINT       NOT NULL AUTO_INCREMENT,
    shift_id       BIGINT       NOT NULL,
    report_number  VARCHAR(30)  NOT NULL,
    schema_version INT          NOT NULL,
    finalized_at   TIMESTAMP(3) NOT NULL,
    snapshot_json  LONGTEXT     NOT NULL,
    created_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    -- a shift can never have two Z Reports, and two reports can never share a number: enforced by the database
    CONSTRAINT uk_z_reports_shift  UNIQUE (shift_id),
    CONSTRAINT uk_z_reports_number UNIQUE (report_number),
    CONSTRAINT fk_z_reports_shift  FOREIGN KEY (shift_id) REFERENCES shifts (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Gapless Z numbers per year (Z-2026-000001 ...). The counter row is incremented inside the finalizing transaction,
-- so it takes that row's lock for the rest of the transaction (concurrent finalizations queue) and a rollback gives
-- the number back: there are no gaps and no duplicates.
CREATE TABLE z_report_counters (
    report_year INT    NOT NULL,
    last_number BIGINT NOT NULL,
    PRIMARY KEY (report_year)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
