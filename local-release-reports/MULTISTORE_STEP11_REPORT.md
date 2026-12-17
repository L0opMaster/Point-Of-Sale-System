# Multi-store Step 11 — finance leftovers and the Z Report per store

No git command, no production, no existing database; tests ran on a disposable MySQL container (isolation proved: only database `kaknnea_pos_test` plus migration fixtures, loopback random port, no mounts; container removed, credentials shredded; the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched). Migration added: **V181**. Decisions 34–36 are in `MULTISTORE_DECISIONS.md`; checklist item 4h is in `release-prep/MULTISTORE_ENFORCE_CHECKLIST.md`.

## 1. Verdict
Done and verified. Gaps are listed in §8 (disclosures) and §9 (decisions).

## 2. Finance leftovers
| Area | Before | After |
|---|---|---|
| `GET /api/finance/ap-summary`, `ap-ledger` | all bills | `storeId` (authorized: AUDIT logs, ENFORCE 403); default = caller's store; all-stores callers get the combined view plus `byStore` and a separate `companyWide` (bills with no store). A bill's store is `supplier_invoices.store_id`; payments follow their bill, returns their own store |
| `GET /api/finance/ar-summary` | all credit sales | customer credit stays shared (decision 7: one balance, one limit — `totalCreditLimit` is identical in every view). A store sees its own credit sales; `storeActivity` / `byStore` show per store: credit sales total, collected, outstanding, invoice count; `unassigned` = credit sales with no known store. Combined total = sum of the stores + unassigned (tested) |
| Owner end-of-day (`/api/owner/eod`, `eod/run`, `aging-summary`, `customer-credit`) | one snapshot per day, company-wide | V181 adds `eod_snapshots.store_id` (NULL = company-wide). One-store DB: the run makes the one snapshot it always made. Several stores: one snapshot per store **plus** a company total (the total decides "already exists"; a store whose snapshot is complete is left alone). Reading: store sent / caller's store → that store's snapshot (no snapshot of the day → live report of that store, never the company one); all-stores caller → company total. Old snapshots stay as they are, shown with `companyWide: true` |
| Month totals (`/api/expenses/summary`, `/api/other-incomes/summary`, `/api/daily-purchases/summary`) | company-wide | follow the selected store (decision 35); the company-wide rows are given apart (`companyWide`); all-stores callers see combined |
| Re-tag (decision 34) | edit already accepted a store (Step 10), not logged | every change of a row's store is audit-logged (`EXPENSE_STORE_RETAG`, `OTHER_INCOME_STORE_RETAG`, `DAILY_PURCHASE_STORE_RETAG`: who, which row, from → to, company-wide shown as such); an edit that leaves the store alone is not logged; a store-limited user cannot move a row to company-wide or another store |
| POS / mobile | — | `StoreScopedReads` now adds the store to the Z list, `ap-summary`, `ar-summary`, `ap-ledger`, the three month-total summaries (POS and mobile). The edit dialog (Step 10) already lets an all-stores user move a row to / from company-wide |

Payroll: still no write endpoint, so there is nothing to re-tag from a form (the store column and default exist since Step 10).

## 3. Z Report — how it worked, how it works now
**Before (investigated):** a Z Report is created once, inside the transaction that closes a shift (`ZReportService.finalizeShift`), as a frozen copy of the X-report figures of **that one shift** (sales by `Sale.shift`, payments by `Payment.shift`, cash drawer from the shift ledger). So its data range is one shift = one register = one store already; the snapshot already carried store and register names. What was *not* per store: the number — one company-wide counter `z_report_counters (year)`, `Z-<yyyy>-<6 digits>`, a single locked row for every store — and nobody checked the reader's store (`read` / `history` accepted the cashier's own shift, or any shift for a manager / `REPORTS_VIEW`).

**Now:**
* **Per store and per register:** the data supports both, because the report is per shift: it covers one store's shift, on one register. (There is no "daily Z for a period": the daily/period views are the Daily Report, which is unchanged.) Test: store A's Z has A's sale only; B's has B's.
* **Number format chosen:** the store that owns today's counter keeps `Z-2026-000001` (unchanged counter and format). Any other store: **`<its invoice prefix>Z-2026-000001`** (for example `KB-Z-2026-000001`; a prefix that does not end in `- _ . /` gets a `-`), from its own counter `z_report_store_counters (store_id, year)`; with no prefix it falls back to `S<id>-Z-…` (the same fallback new stores get). Why: it reuses the prefix the owner already sets for invoices (decision 32), cannot collide with the legacy `Z-…` numbers or with another store's, needs no change to the existing numbers, and reads clearly on paper. Column `report_number` widened to 40 so a 20-character prefix fits. The counter is still per year, because the year is part of the format (the invoice-number "no yearly reset" rule applies to prefixed invoice numbers, not to this Z format).
* **Which store keeps the old counter:** the only store of a one-store shop always (any prefix is ignored for Z numbers); in a several-store shop the store with the most Z Reports at V181 time (lowest id on a tie), recorded in `z_report_legacy_owner`; with no Z Report yet, the first store to close a shift claims it. Only one store can own it.
* **Header:** the Z snapshot now freezes the store's header (`storeHeader`: business name, address, phone, tax-id line, footer) from `SettingsResolver.receiptHeader(store)`; the POS 80 mm and A4 prints use the store's business name as title and print its address / phone / tax-id lines, plus the store name row (already there). A report made before this step has no header: it prints under the name the caller passes, as before.
* **Scoped:** `GET /api/shifts/{id}/z-report` checks the shift's store (AUDIT logs `STORE_SCOPE_VIOLATION` and allows, ENFORCE 403; all-stores users read any store). `GET /api/shifts/z-report/history` takes `storeId` and, with none, shows the caller's stores (ENFORCE) in the query itself, so a page is a full page.
* **Counters independent:** a store's reports never move another store's counter (tested). Concurrency: the existing `ZReportConcurrencyIntegrationTest` still passes (8/8).

## 4. Single-store behaviour — proved
`MultiStoreStep11SingleStoreAsTodayIntegrationTest` (4 tests, adds no store, uses only what existed before): Z numbers keep `Z-yyyy-nnnnnn` and the one counter (even with a prefix set), the Z content and list are as before, `ap-summary` total = the shop's open-bill sum, `ar-summary` / `ap-ledger` answer, expense month total = the repository sum, the end-of-day run makes exactly one snapshot. **4 of 4 pass on the new code and 4 of 4 on a scratch copy of the pre-Step-11 code** (rebuilt from the Step 11 backups, V181 and the new tests removed, fresh test DB; scratch deleted; test DB dropped again afterwards).

## 5. Tests
| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 10) | 1994 | 1994 | 0 | 0 | |
| `MultiStoreStep11ZReportIntegrationTest` | 8 | 8 | 0 | 0 | red first: 6 failed (2 passed = regression guards); formats, independent counters, S<id> fallback, A excludes B, header, scoped read / list (AUDIT + ENFORCE) |
| `MultiStoreStep11FinanceIntegrationTest` | 13 | 13 | 0 | 0 | red first: 10 failures + 2 errors (customer fixture needed `name_km`; fixed), 1 passed; supplier balances / ledger per store, credit activity per store + combined, EOD per store + total + old snapshots + live scoped, month totals (3), re-tag logged / refused |
| `MultiStoreStep11MigrationIntegrationTest` | 7 | 7 | 0 | 0 | red first with V181 removed: 7/7 errors; legacy owner (most reports / tie / none / one-store), 40-char number, old snapshots, single owner row |
| `MultiStoreStep11SingleStoreAsTodayIntegrationTest` | 4 | 4 | 0 | 0 | also 4/4 on pre-Step-11 code |
| Existing Z tests (`ZReportIntegrationTest` 23, Pending 8, Concurrency 8) | 39 | 39 | 0 | 0 | unchanged, green |
| **Backend full, final (after every change)** | **2026** | **2026** | **0** | **0** | = 1994 + 32; one run, no failures to fix; no backend file was changed after it started |
| POS Flutter (all except `test/tools/`) | 1743 | 1737 | 6 | 0 | only the 6 known failures (`daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `pos_screen_test` compile error, `kitchen_ticket_status_live_test`, `settings_modules_screen_test`). New: `z_report_store_header_test` (5; red first: compile errors), `finance_retag_test` (3; pass without new code — they pin the Step 10 edit behaviour) |
| Mobile Flutter | 517 | 517 | 0 | 0 | new `store_scoped_finance_summaries_test` (2) |

The red run of the Z test, finance test and migration test was done before the production code (Z and finance: unchanged code; migration: V181 removed from source and `target/classes`).

## 6. Files (backups `/home/luffy/KAKNNEA/multistore-backups/step11/`, list in `FILES.txt`; ★ = roles also changed)
New — backend: `V181__z_report_per_store_and_eod_store.sql`; tests `MultiStoreStep11{ZReport,Finance,Migration,SingleStoreAsToday}IntegrationTest`. POS: tests `z_report_store_header_test.dart`, `finance_retag_test.dart`. Mobile: test `store_scoped_finance_summaries_test.dart`. Report: this file.
Modified — backend: `ZReportService`, `ShiftZReportRepository`, `ZReportController`, `ZReportDtos`, `FinanceService`, `FinanceController`★, `FinanceDtos`, `ReportService`, `OwnerReportController`★, `EodSnapshot`, `EodSnapshotRepository`, `ReportDtos`, `SupplierInvoiceRepository`, `SupplierPaymentRepository`, `PurchaseReturnRepository`, `FinanceStoreService`, `ExpenseService`, `OtherIncomeService`, `DailyPurchaseService`, `ExpenseRepository`, `OtherIncomeRepository`, `ExpenseController`★, `OtherIncomeController`★, `DailyPurchaseController`★, `ExpenseDtos`, `OtherIncomeDtos`, `DailyPurchaseDtos`. POS: `z_report_model.dart`, `z_report_print_document.dart`, `store_scoped_reads.dart`. Mobile: `store_scoped_reads.dart`. Docs: `MULTISTORE_DECISIONS.md`, `MULTISTORE_ENFORCE_CHECKLIST.md`. Other apps and Angular: not edited.

## 7. Missed backups
None. (`V181` is a new file; its entry was recorded after creation, and the Step 11 test classes were recorded as new.)

## 8. Disclosures
* **Mobile test written after the code** (the POS test was red first); it is a path-list test.
* The three re-tag Flutter tests are regression tests: the edit dialog already behaved this way since Step 10; the new work for re-tag is the backend log.
* Customer "collections" per store = what has been paid (`paidAmount`) on the store's open credit sales; payments on already fully-paid credit sales, and repayments not allocated to a sale, are not in it. The summary reads up to 20 000 open credit sales to split by store (more than that would be cut).
* A credit sale's store is `sale.store`, else table, else shift (`SaleStores`); the end-of-day report's per-store sales use the **shift's** store (the existing report rule), so a sale with no shift is only in the company total.
* `eod/run` in a several-store shop needs access to every store (AUDIT logs, ENFORCE 403) and is not repeated for stores whose snapshot is complete; the company total decides "already exists".
* The Z `read` check also applies to a cashier reading their *own* shift if its store is not one of theirs (AUDIT logs only; ENFORCE 403).
* Finance reports (`/api/reports/profit-loss`, …) still do not get the store added automatically by the POS app (they default to the caller's store on the server; the screens show the store name since Step 10). Only the endpoints listed in §2 were added to `StoreScopedReads`.
* Month totals "by category" are still a placeholder (zeros) as before; not changed.
* The A4/thermal print layouts were tested as documents and renderers, not on a physical printer.
* Payroll still cannot be re-tagged or created from a form (no endpoint).

## 9. Decisions for you
1. **Z numbers of a store that already produced Z Reports in a several-store shop:** only one store can keep `Z-yyyy-nnnnnn`; V181 gives it to the store with the most reports. If another store's staff expect to keep it, say so before the rollout (numbers already issued never change either way).
2. Should the Z counter also reset yearly for prefixed stores (as now, because the year is in the number), or run on unbroken like invoice numbers (decision 32)? Changing it means a different number format.
3. Do you want a per-store **daily Z summary** (all registers of a store for a day)? Today the Z is per shift; the Daily Report covers a day.
4. Should the owner end-of-day run be possible for a single store from the UI (it exists as one call for all stores today)?
5. Show address / phone from the store header on the on-screen Z Report too (only the print has them now)?

## 10. My next steps (not started — stopped as instructed)
Before ENFORCE: checklist items 3, 4, 4b, 4g, 4h. Then your decisions above.
