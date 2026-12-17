# Multi-store: release plan (V176-V181)

Prepared 2026-10-20 (multi-store Step 12). A separate release from the inventory block (V152-V163) and from roles (V164-V175). **Nothing here has been run against production**; every statement below was run only on a disposable MySQL 8.0 with the real migration files (the migration tests of Steps 4, 5, 7, 9, 10, 11). Times on your data are unknown: they must be measured in the rehearsal.
Written for: the owner who deploys. Companion files: `MULTISTORE_ENFORCE_CHECKLIST.md`, `MULTISTORE_COMMIT_PLAN.md`, `API_CHANGES.md` (section 5d), `REHEARSAL_RUNBOOK.md`, `ROLLBACK_PLAN.md`, `local-release-reports/MULTISTORE_DECISIONS.md` and `MULTISTORE_STEP*_REPORT.md`.

## 0. Hard dependencies and order

1. Inventory release (V152-V163) live and verified.
2. Roles release (V164-V175) live and verified. Multi-store needs the roles tables (`permission_violations`, the AUDIT/ENFORCE policy) and `user_stores` (V157).
3. **Then this release** (V176-V181), in AUDIT mode (the default after roles). Do not switch to ENFORCE in the same deploy.
4. Work the ENFORCE checklist (`MULTISTORE_ENFORCE_CHECKLIST.md`) for 1-2 weeks; only then switch (a setting, not a deploy).

Deploy shape: the same manual-approval, out-of-band-migration workflow as the earlier releases (Stage 9). Take the database backup **immediately before** the migrations run.

## 1. What each migration does

| Migration | What it does | Touches a large table? | Data changed |
|---|---|---|---|
| V176 `held_tickets_per_store` | `sales.store_id` (nullable FK + index); backfill from the shift's / register's store, else the only store; `predefined_tickets.store_id` becomes a real FK (old text kept in `legacy_store_label`) | **YES: `sales`** (ALTER with a foreign key = table rebuild, then an UPDATE over every sale with a shift) | every sale row |
| V177 `tables_and_reservations_per_store` | `tables.store_id`, `reservations.store_id`; the globally unique table number becomes unique per store | `tables`, `reservations` (small) | tables / reservations get the only store (one-store shop) or stay NULL ("Needs a store" list) |
| V178 `store_settings` | per-store settings table, one row per store, every value NULL = inherit the company value | no | one new row per store, no behaviour change |
| V179 `document_numbers_per_store` | `store_settings.invoice_prefix` (unique), `document_counters`; a prefix `S<id>-` for stores other than the main one | reads `sales` once (a GROUP BY over sales joined to shifts, to find the store with most sales); no ALTER on `sales` | store_settings, counters; in a several-store shop every store except the one with most sales gets prefix `S<id>-` |
| V180 `finance_store_tag_and_delivery_counter` | seeds the delivery note counter at the highest number in use; nullable `store_id` on `expenses`, `other_incomes`, `daily_purchases`, `payroll_runs`, `employee_expenses`, `employee_advances`, `customer_adjustments`; a one-store database tags every existing row with its store, several stores leave them NULL (company-wide) | the finance tables are small; `customer_adjustments` can be larger | finance rows |
| V181 `z_report_per_store_and_eod_store` | `shift_z_reports.report_number` widened to 40 (a column change = rebuild of that table); `z_report_store_counters`, `z_report_legacy_owner` (the store with the most Z Reports keeps today's counter); `eod_snapshots.store_id` | `shift_z_reports` (one row per closed shift) | owner row; old end-of-day snapshots stay NULL = company-wide |

No migration deletes or rewrites an existing document number, receipt or ledger row. No existing migration was edited.

### To time in the rehearsal (restore a production copy first)
* **V176 on `sales`** is the one to fear: the ALTER that adds the foreign key and index rebuilds the table (locks writes while it runs) and the UPDATE touches every sale. Measure both on the real row count; if it runs more than a few minutes, deploy in the quietest window (shop closed) and keep the shop's POS offline for that time.
* V179: time the one GROUP BY over `sales`. V181: time the column change on `shift_z_reports`.
* After the migrations: run `release-prep/multistore_enforce_readiness_readonly.sql` (SELECT only) and `preflight_readonly.sql` and read the output (rows without a store, users without a membership).

## 2. Deploy steps (AUDIT first)

1. Rehearse on a restored copy (`REHEARSAL_RUNBOOK.md`): migrations, the readiness SQL, then the smoke list below. Write down the times.
2. Production: announce, back up the database, stop the app, run the migrations out of band, start the new app.
3. Smoke (single-store shop must look unchanged): open a shift, sell, refund, close the shift, read the Z Report (`Z-yyyy-nnnnnn`), the Daily report, a receipt. Several stores: the same in each store, plus the "Needs a store" list.
4. Leave the policy in **AUDIT**. Watch `STORE_SCOPE_VIOLATION` rows daily (the readiness SQL groups them by user and endpoint).
5. Before opening a second store: set a friendly invoice prefix for every store (checklist 4g); assign every POS device to a register (bound device); give every user a store membership.
6. After 1-2 weeks with no unexpected violations: switch to ENFORCE (checklist), keep the rollback below at hand.

## 3. Rollback

* Flyway migrations are forward-only. **The real rollback is: restore the pre-migration backup and redeploy the previous image** (`ROLLBACK_PLAN.md` section 1); it loses everything written after the backup.
* The previous image alone is **not** a rollback of the schema, but this release is additive: the new columns are nullable, nothing is dropped except the global uniqueness of `tables.table_number` (V177, replaced by uniqueness per store), the old `predefined_tickets.store_id` text column (kept as `legacy_store_label`) and the old Z number width. An older image started on the migrated schema runs on a ONE-store database; on a several-store database it would show every store's data to everyone (it has no store scope) and would write tables/tickets without a store. So: rolling the image back after a second store has real data = restore the backup.
* **Switching ENFORCE back to AUDIT** is the quick, safe step if staff are blocked (a setting; no deploy): it stops 403s and keeps logging.
* Number formats: documents issued with a store prefix or a `<prefix>Z-` Z number keep those numbers after any rollback; do not renumber by hand.

## 4. Decisions that must be made before the deploy
See the "Decisions for me" list in `local-release-reports/MULTISTORE_STEP12_FINAL_REPORT.md` (Z counter owner, prefixes per store, who may use "All stores", payroll write endpoint).

## 5. Known limits at release
Listed in section "Disclosures" of the Step 12 final report (payroll has no write endpoint; the on-screen reports are per store, not a per-store breakdown, for sales / daily / inventory valuation; the Angular admin app and the waiter / kitchen / customer-screen / barcode apps were not changed).
