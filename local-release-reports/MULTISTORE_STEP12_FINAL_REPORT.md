# Multi-store Step 12 — owner view, leftovers, final review, release documents

No git command, no production, no existing database. Tests ran on a disposable MySQL container (only `kaknnea_pos_test` plus fixture databases, loopback random port, no mounts; removed afterwards, credentials shredded; the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers untouched). **No migration was needed (V182 not used).** Decisions 37-39 are in `MULTISTORE_DECISIONS.md`.
Written for: the owner.

## 1. Verdict — is multi-store complete?
**Functionally complete for the 13 drawer features, in AUDIT mode, with the limits in §9.** Every store-scoped read and write is scoped and logged/refused through one guard; the final review found and fixed two small leaks (§5). It is **not release-ready until**: the rehearsal times V176 on real data, the ENFORCE checklist is worked, and you decide §10. Nothing was run on production.

## 2. Owner view
* **Mobile store switcher** (`StoreSwitcher`): in the More header and the More app bar, and on every report screen's filter bar. Users with more than one store pick the current store; it is the store of every screen (the existing store context), remembered per user (`last_used_store_id_<user>`); single-store users see nothing. The mobile app has no global app bar, so "app bar" = the More page's.
* **"All stores"** for all-stores users, on the report screens only (decision 39): the report reads then carry no `storeId`, and the server answers the combined view; every non-report screen stays on the selected store; choosing a store again leaves it. Not offered to anyone who may not use every store. POS is unchanged (fixed to its register's store).
* **Store daily close** (`GET /api/shifts/daily-close?date=&storeId=`): one store's day = the sum of the stored Z Reports of all its shifts/registers finalized that business day: sales, discounts, payments by method, refunds, repayments, cash (opening/expected/counted/variance), voids (count+value), the Z numbers, the store header. All-stores caller with no store gets `byStore` + total. Scoped (AUDIT logs, ENFORCE 403). POS: screen (Z Report list → calendar icon) with 80 mm and A4 printing under the store's header.
* **End-of-day for one store:** `POST /api/owner/eod/run?storeId=` runs only that store (needs that store; AUDIT/ENFORCE); no `storeId` still runs every store + the company total (needs every store); a complete store snapshot is left alone. **There is no end-of-day screen in the POS or mobile app (it is used from the Angular admin, out of scope), so no app UI was added.**
* **On-screen Z Report** now shows the store's address and phone (frozen `storeHeader`), like the print.

## 3. Leftovers
* **Customer credit split in SQL:** `SaleRepository.summarizeOpenReceivablesByStore` (one grouped query) and `findOpenReceivablesInStore` replace the 20 000-row load; the 20 000 cap is gone. Tested with a **planted dataset of 25 000 open credit sales** (20 000 in store A, 5 000 in B): the per-store totals, the combined count (≥ 25 000) and the store view (20 000) are exact and the detail list stays ≤ 200. (No query-plan check was done; the dataset test is the evidence.)
* **Month totals by category:** implemented from real data (grouped queries, following the selected store) for expenses and other income; they were zeros before. Neither app shows this breakdown today, so no app change.

## 4. Final feature table (13 drawer features, against `MULTISTORE_DECISIONS.md`)
| Feature | Scope | Enforced via | Status |
|---|---|---|---|
| 1 Register | POS fixed to its register's store (D2); shifts, cash, Z, daily close per store; catalog stock per store | device binding → register → store; `StoreScopeGuard`; AUDIT/ENFORCE | Done |
| 2 Held tickets | `sales.store_id` (V176); lists/actions per store; "Needs a store" list for unplaced ones | guard on every action; stock check against the ticket's store | Done |
| 3 Inventory management | stock, transfers, adjustments, counts per store; purchasing documents (PO, RFQ, receipt, invoice, return) per store; no "store 1" fallback | `StoreAccessService`, `StoreScopeGuard`; valuation by `resolveReadScope` | Done |
| 4 Receipts | the sale's store; store header on every receipt type; per-store numbers (V179) | guard on read; `DocumentNumberService` | Done |
| 5 Reports | every store-data report takes `storeId` (default: caller's store); P&L/AP/AR/EOD/daily close split by store; "All stores" combined for all-stores users | `ReportStoreScopeConfig` interceptor + `resolveReportStore` | Done; per-store breakdown only on those (§9) |
| 6 Items | shared catalogue (D1); stock figure per store | read scope on stock | Done (shared by design) |
| 7 Employees | shared (D3); payroll has an optional store tag | `FinanceStoreService` (default store by membership) | Done; payroll has no write endpoint |
| 8 Customers | shared customers and credit (D7); credit activity per store | `FinanceService` split | Done |
| 9 Tables | `tables.store_id`, number unique per store (V177) | guard; QR token → table → store | Done |
| 10 Reservations | `reservations.store_id` from the table | guard | Done |
| 11 Shifts | open/close/approve per store; Z Report and daily close per store, own Z counters (V181) | guard on read and list | Done |
| 12 Settings | company / store / device levels (V178); company limits need every store | `SettingsResolver`, guard | Done |
| 13 My account & device | memberships (`/api/users/me/stores`), device binding; mobile switcher | resolution order; `StoreContext` | Done |

## 5. Grep results (read-only review of the backend)
* **Store-1 / "first store" fallbacks:** none (`findById(1L)`, `getReferenceById(1L)`, `findAll().get(0)`, `resolvePrimaryStore`, "Main Store" creation: no matches). The only "first/only store" uses are the guarded ones (exactly one store exists).
* **Unscoped lists found and FIXED (small, with red tests):** `GET /api/delivery-notes` returned every store's notes (now scoped through the sale's store, optional `storeId`); `GET /api/reports/daily-z-report.pdf` was the company's data with no store at all (now store-scoped through the report interceptor).
* **Remaining `findAll()` on store tables, judged harmless:** `TableService` (re-pointing the reservations of the one table being moved), `NeedsStoreService` (filters to rows with no store), `PurchasingWorkflowService` (internal "last purchase cost" lookup; costs are company-wide), and the already-filtered `filterRows(...)` ones (shifts, purchases, POs, receipts, invoices, returns).
* **Reports without store authorization:** `audit-trail`, `audit-category`, `login-history` (not store data), the three CSV exports (use the caller's own store, ignore `storeId`); `shift-summary` is authorized by the shift's store; `inventory-valuation` by `resolveReadScope`. Everything else is in `ReportStoreScopeConfig` or takes `storeId` through the guard.
* **Not reviewed:** the Angular admin app; waiter, kitchen display, customer screen and barcode apps (read-only here).

## 6. Single-store full day (old vs new)
`MultiStoreStep12FullDayIntegrationTest.aWholeDayInAOneStoreShop` runs, through HTTP in a one-store database (asserts that only one store exists): open shift, cash sale (change given), card sale, hold a ticket, void a sale, QR order from a table, a manager-approved cash refund, X report (drawer 120), close the shift exactly, Z Report (`Z-yyyy-nnnnnn`, net 50, cash 30, non-cash 20, refund −10, expected 120, variance 0, listed in history), then daily, sales, sales-summary, payment-mix, profit-loss, supplier/customer summaries, expense summary and end-of-day. It uses only pre-step-12 APIs with fixed figures. **Passes on the new code and on a scratch copy of the pre-Step-12 code** (rebuilt from the Step 12 backups, new classes removed): 1 of 1 both. A second method (`theDailyCloseOfAOneStoreShop_isItsDay`) is new-only: the daily close of a one-store shop is its day, with no per-store part.

## 7. Release and commit documents
`release-prep/MULTISTORE_RELEASE_PLAN.md` (V176-V181 one by one, which touch big tables — **V176 on `sales`** must be timed —, order after roles, AUDIT first, ENFORCE checklist link, rollback), `release-prep/MULTISTORE_COMMIT_PLAN.md` + exact lists in `release-prep/multistore-commit-plan/` + a holding copy `/home/luffy/KAKNNEA/multistore-holding/` with sha256 manifest, and section 5d of `release-prep/API_CHANGES.md`.

## 8. Tests
| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 11) | 2026 | 2026 | 0 | 0 | |
| `MultiStoreStep12IntegrationTest` | 10 | 10 | 0 | 0 | red first: 7 of 8 failed (daily close ×4, one-store EOD, credit cap, categories), then +2 for the leaks (both red, delivery notes and the PDF) before the fixes; fixture slips fixed along the way (cash event for the drawer, field name) |
| `MultiStoreStep12FullDayIntegrationTest` | 2 | 2 | 0 | 0 | method 1 also 1/1 on pre-Step-12 code |
| **Backend full, final (after every change)** | **2038** | **2038** | 0 | 0 | = 2026 + 12 |
| POS Flutter (all except `test/tools/`) | 1750 | 1744 | 6 | 0 | only the 6 known failures (`daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `pos_screen_test` compile error, `kitchen_ticket_status_live_test`, `settings_modules_screen_test`); new `daily_close_test` (7, red first: compile errors) |
| Mobile Flutter | 521 | 521 | 0 | 0 | new `store_switcher_test` (4, red first: compile errors) |
| QR menu | 90 | 90 | 0 | 0 | not edited |
| Waiter | 74 | 74 | 0 | 0 | not edited |
Kitchen display, customer screen, barcode scanner suites were not run (not touched, not requested).

## 9. Disclosures
* **"All stores" gives the combined view for every scoped report, but a per-store breakdown only for profit and loss, supplier balances, customer credit, end-of-day and the daily close.** Sales, daily, sales-by-item, expenses/income lists, inventory valuation give the combined figures only; to compare stores the user switches store.
* The end-of-day single-store run exists only as an API (no screen in the apps).
* The daily-close icon on the POS Z list is visible to cashiers; the server answers 403 for them and the screen shows "could not load".
* The daily close uses the Z Reports finalized (not shift-opened) on the business day; a shift closed after midnight belongs to the next day.
* Payroll still has no write endpoint; category totals are not shown in either app.
* The full-day test leaves the QR order untouched (created, not accepted/paid) and uses one shift.
* Credit split: tested with a 25 000-row dataset, no query plan was inspected.
* `/tmp/.../scratchpad/pre12` (the pre-Step-12 scratch copy) could not be deleted by me (the safety check blocked the removal); it is inside the session scratchpad and can be deleted by hand.
* The Khmer wording of the new strings (daily close, "All stores") is mine and unreviewed.
* Mobile "app bar" = the More page (the app has no shared app bar).

## 10. Decisions for me
1. Deploy window for V176 (table rebuild of `sales`): after the rehearsal timing, is a shop-closed window acceptable?
2. Add a per-store breakdown to the sales / daily / valuation reports, or is switching store enough?
3. Should the owner end-of-day get a screen (POS or mobile) for "this store" / "all stores"?
4. Payroll write endpoint: add now (then payroll gets its store default) or leave?
5. Hide the daily-close icon for users without `REPORTS_VIEW` / `SHIFT_MANAGE`?
6. Keep or drop the sales-by-credit "collected" definition (paid on the store's open credit sales)?

## 11. What's left before release (your steps)
1. Restore a production copy; run V176-V181 and the readiness SQL; write down the times (esp. V176).
2. Set a friendly invoice prefix per store; bind every POS device to a register; give every user a store membership (checklist 4g, 4h, 3, 4).
3. Commit with `MULTISTORE_COMMIT_PLAN.md` after inventory and roles.
4. Deploy in AUDIT; watch `STORE_SCOPE_VIOLATION` for 1-2 weeks; switch to ENFORCE only when clean.
5. Answer §10.
