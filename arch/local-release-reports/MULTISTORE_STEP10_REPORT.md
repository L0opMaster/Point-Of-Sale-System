# Multi-store Step 10 — document numbers that never change, and finance per store

No git command, no production, no existing database; tests ran on a disposable MySQL container (now removed, credentials shredded). Migration added: **V180**.

## 1. Verdict
Done and verified, with the gaps in §4 (listed, not hidden). Decisions 31–33 are in `MULTISTORE_DECISIONS.md`; checklist item 4g ("set a friendly invoice prefix per store before opening a second store") is in `release-prep/MULTISTORE_ENFORCE_CHECKLIST.md`.

## 2. Numbering bugs
**Year label.** `DocumentNumberUtil` rebuilt every derived `<PREFIX>-<yyyy>-<id>` number with `Year.now()` at display time, so a sale made in 2026 would read `…-2027-…` once the clock rolled over (receipts, PDFs, search, exports).
* Before: year = the clock at display time. After: year = the document's creation timestamp (Asia/Phnom_Penh), in `DocumentNumberUtil.format(prefix, id, createdAt)`, used for sales, payments, combined bills, credit adjustments (ADJ), etc. Stored numbers whose year differs (e.g. a ticket issued last year, `TKT-2025-…`) are no longer rewritten.
* Search (`SaleService.matchesQuery`) also matches the displayed number, so the creation-year number finds the document.
* Test: sale created 2026 renders 2026 with the test clock set to 2027.

**Delivery notes.** Before: "highest id + 1" (two parallel requests could take the same number). After: locked counter `document_counters ('DN-','DELIVERY_NOTE')` via `DocumentNumberService.nextDeliveryNoteNumber()`, format `DN-<5 digits>` unchanged. V180 seeds it with the greater of the highest numeric `DN-nnnnn` and the highest id, so numbering continues. Parallel test: no duplicates; rollback test included.

## 3. Finance tables
| Table | Store today | After this step |
|---|---|---|
| expenses | none | nullable `store_id`; NULL = company-wide |
| other_incomes | none | nullable `store_id` |
| daily_purchases | none | nullable `store_id` |
| payroll_runs | none | nullable `store_id` |
| employee_expenses | none | nullable `store_id` |
| employee_advances | none | nullable `store_id` |
| customer_adjustments | none | nullable `store_id` (set from the current store when created) |
| payments | derived via shift | no column; derived (shift → register → store) |
| supplier invoices / purchases | derived via purchase store | no column; derived |
| customer_credit_opening_balances | none | unchanged: company-wide |

V180 backfill: a one-store database gets its only store on every existing row; a multi-store database gets NULL (company-wide) — nothing is guessed.

Writing: new expense / income / daily purchase takes the store from the resolution order; an all-stores user may send `storeId` or `companyWide:true`; a store-limited user sending `companyWide`, or another store's id, is refused in ENFORCE and logged in AUDIT. Edit / delete / approve check the row's store. Payroll has **no write endpoint** in the backend; `FinanceStoreService.defaultStoreForEmployee` (employee's single membership, else company-wide) exists and is unit-tested only.

## 4. Reports scoped, and what is still impossible
Scoped (accept `storeId`, default to the caller's store, authorised by `StoreScopeGuard`): `/expense`, `/income`, `/profit-loss`, `/gross-profit`, `/purchase-cost`, `/payables`, `/cash-adjustments`, `/stock-adjustments-audit`, `/stock-count-variance`. P&L for a store = that store's sales, COGS, tagged expenses / income / payroll; a separate **Company-wide (not allocated)** section is shown, never split. All-stores users get the combined totals plus a `byStore` breakdown (totals = sum of parts, tested).

Not done:
* `/api/finance/*` (AP/AR summaries and ledger): native aggregate queries need store-aware variants.
* `/api/owner/*` end-of-day snapshots: aggregate tables hold no store.
* Expense / other-income **month `summary()`** totals are still company-wide.
* `customer_credit_opening_balances` stay company-wide (no store known).
* Payroll cannot be tested through the API (no write endpoint).

## 5. Single-store behaviour
Proved two ways: (1) `MultiStoreStep10MigrationIntegrationTest` — one-store DB backfills every row to the only store, response shapes carry no extra sections; (2) `MultiStoreStep10SingleStoreAsTodayIntegrationTest` (old APIs only, same totals/output) passes on the new code **and** on a scratch copy of the pre-Step-10 code rebuilt from the backups (1/1 both; scratch deleted). Also: one-store reports get no `byStore` / `companyWide` fields; Flutter shows no store chooser with one store.

## 6. Tests
| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (before Step 10) | 1957 | 1957 | 0 | 0 | |
| `DocumentNumberYearTest` | 6 | 6 | 0 | 0 | red first: 4 of 6 failed |
| `…Step10DeliveryNoteNumberIntegrationTest` | 2 | 2 | 0 | 0 | red first: 2/2 |
| `…Step10NumberingIntegrationTest` | 3 | 3 | 0 | 0 | red first: 3/3 |
| `…Step10FinanceIntegrationTest` | 18 | 18 | 0 | 0 | red first: 18/18 (skeleton service) |
| `…Step10MigrationIntegrationTest` | 7 | 7 | 0 | 0 | red first: 7/7 (V180 removed) |
| `…Step10SingleStoreAsTodayIntegrationTest` | 1 | 1 | 0 | 0 | also 1/1 on pre-Step-10 code |
| Backend full, first run | 1994 | 1993 | 1 | 0 | red: `MultiStoreStep9MigrationIntegrationTest.aOneStoreShop_…` expected 0 counters; V180 now seeds the delivery-note counter |
| Backend full, after fix | 1994 | 1994 | 0 | 0 | Step 9 test assertion narrowed to non-delivery-note counters; that class re-run 4/4 (full suite not repeated after this one-line test edit) |
| POS Flutter (all except `test/tools/`) | 1735 | 1729 | 6 | 0 | the 6 known failures only (`daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `pos_screen_test` compile error, `kitchen_ticket_status_live_test`, `settings_modules_screen_test`); includes new `finance_store_tag_test` 12/12 (red first: compile errors) |
| Mobile Flutter | 515 | 515 | 0 | 0 | includes new `finance_store_tag_test` 12/12 |

## 7. Files (backups `/home/luffy/KAKNNEA/multistore-backups/step10/`, list in `FILES.txt`; ★ = roles also changed)
New — backend: `FinanceStoreService`, `V180__finance_store_tag_and_delivery_counter.sql`; tests `DocumentNumberYearTest`, `MultiStoreStep10{Numbering,DeliveryNoteNumber,Finance,Migration,SingleStoreAsToday}IntegrationTest`. POS and mobile: `test/finance_store_tag_test.dart`. Report: this file.
Modified — backend: `DocumentNumberUtil`, `DocumentNumberService`, `DeliveryNoteService`, `CreditCollectionService`, `SaleService`★, entities Expense / OtherIncome / DailyPurchase / PayrollRun / EmployeeExpense / EmployeeAdvance / CustomerAdjustment, DTOs ExpenseDtos / OtherIncomeDtos / DailyPurchaseDtos / FinancialReportDtos / ReportDtos, services Expense / OtherIncome / DailyPurchase / FinancialReport / Report / PurchaseCostReport, controllers `ExpenseController`★ `OtherIncomeController`★ `DailyPurchaseController`★, `ReportStoreScopeConfig`, `SupplierInvoiceRepository`; test `MultiStoreStep9MigrationIntegrationTest` (one assertion). POS and mobile (same six each): `finance_models`, `finance_entry_dialog`, `finance_entries_screen`, `report_models`, `profit_loss_screen`, `income_report_screen`, plus `app_en.arb`★ `app_km.arb`★ and generated `app_localizations*.dart`★. Docs: `MULTISTORE_DECISIONS.md`, `MULTISTORE_ENFORCE_CHECKLIST.md`. Other apps and Angular: not edited.

## 8. Disclosures
* `SaleService` backup was not taken before my first edit; I reconstructed it afterwards from the current file minus my changes.
* The Step 9 test was edited (one assertion), because V180 intentionally seeds a delivery-note counter.
* The ticket-status (QR) numbering test was not run red individually; the 3 numbering tests were red together.
* `/api/finance/*` and owner EOD are unscoped (§4); the POS/mobile finance summary screens that use them show company-wide figures.
* `/gross-profit` is scoped only through its sales; its expense side is not used.
* Payroll store logic is not exercised through any endpoint.
* The full backend suite was not re-run after the one-line Step 9 test fix.

## 9. Decisions for you
1. Scope `/api/finance/*` (AP/AR) and owner end-of-day snapshots per store in a later step (needs new store-aware queries and a store column on snapshots)?
2. Should the month `summary()` totals for expenses / other income follow the selected store?
3. Should unassigned multi-store legacy finance rows (NULL after V180) be reviewed by the owner and re-tagged by a screen, or left company-wide?
4. Add a payroll write endpoint now (so the store default can be used), or leave payroll read-only?

## 10. My next steps (not started — stopped as instructed)
Before ENFORCE: checklist items 3, 4, 4b and 4g. Then the §9 decisions, and a full backend re-run.
