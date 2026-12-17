-- V178: per-store settings (multi-store step 7).
--
-- Settings have three levels: company (business_settings), store (this table) and device. One row per store; EVERY value is nullable and
-- NULL means "use the company value" (an empty text is stored as NULL too). So creating the rows changes no behaviour: every store starts by
-- inheriting exactly what the company columns say today. The company columns are not touched or removed.
--
-- Per store: the policy limits (discount percent, cash-out, refund approval), how long an unassigned ticket may wait before it is
-- highlighted, how long an IN_PROGRESS held ticket may sit untouched, whether a shift is required, and the receipt header / footer
-- (display name, address, phone, a tax-id line, footer text). Currency, tax rules, company name / logo, invoice defaults, modules and
-- roles stay company-level.
--
-- Every existing store gets a row of NULLs. A store created later gets its row the first time its settings are saved (a store with no
-- row inherits everything, exactly like a row of NULLs).

CREATE TABLE store_settings (
    store_id                          BIGINT       NOT NULL,
    discount_limit_percent            DECIMAL(5,2)  NULL,
    cash_out_limit                    DECIMAL(18,2) NULL,
    refund_approval_limit             DECIMAL(18,2) NULL,
    unassigned_ticket_alert_hours     INT           NULL,
    held_ticket_stale_timeout_minutes INT           NULL,
    require_shift_for_sales           TINYINT(1)    NULL,
    display_name                      VARCHAR(255)  NULL,
    address                           VARCHAR(255)  NULL,
    phone                             VARCHAR(50)   NULL,
    tax_id_line                       VARCHAR(255)  NULL,
    receipt_footer                    VARCHAR(255)  NULL,
    updated_at                        TIMESTAMP     NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (store_id),
    CONSTRAINT fk_store_settings_store FOREIGN KEY (store_id) REFERENCES stores (id) ON DELETE CASCADE
);

INSERT INTO store_settings (store_id) SELECT id FROM stores;
