# Multi-store Step 9 — document numbers per store (and the printer fields cleanup)

Decisions 29 and 30 were added to `MULTISTORE_DECISIONS.md` first. No git command, no production, no existing database; the tests ran on a disposable MySQL container (now removed). Migration **V179** is new; no existing migration was touched.

## 1. Verdict
Done and verified. A store with an invoice prefix numbers its sales, refunds and dining bills from its own counter (`A-00007`, `A-R00002`, `A-B00031`, `A-C00004`); a store without a prefix — and every one-store shop — keeps today's formats and sequence unchanged. Numbers already issued never change. The unused company printer fields are hidden from both apps. Purchasing, delivery-note, Z-report and the other numbers were listed and left alone (§2).

## 2. Investigation: every document number the system generates today
**Key finding:** apart from the Z-report, **none of these numbers comes from a counter.** They are *derived from the row's own database id* and formatted `PREFIX-<year>-<id padded to 5>` by `DocumentNumberUtil`. "The current global counter" is therefore the auto-increment id of `sales` (shared by tickets, receipts, invoices and estimates). Because the id is global, every derived number is unique across stores. The year in a derived number is the **current year at display time** (`normalizeGeneratedNumber` re-formats a matching number with `Year.now()`), so a derived number changes its year label on 1 January; a stored number that does not match a legacy pattern (like a prefixed one) is shown as stored.

| Document | Counter today | Format | Unique globally? | Changed in this step? |
|---|---|---|---|---|
| Sale ticket / order (held ticket, QR, waiter) — also the receipt number of a ticket-origin sale | sale id | `TKT-<yyyy>-<id>` (stored in `sales.sale_number`) | yes (unique column) | **Yes**: a store with a prefix takes `<prefix><n>` from its counter |
| Sale receipt (paid, direct) / invoice (credit) | sale id | `SR-<yyyy>-<id>` / `INV-<yyyy>-<id>`; assigned when the sale is finalized with no number | yes | **Yes** (same counter as the ticket) |
| Refund | none: refund payment row gets `PAY-<yyyy>-<payment id>` | `PAY-...` | yes | **Yes**: prefixed store → `<prefix>R<n>` stored as the payment's reference |
| Credit note (customer credit adjustment) | adjustment id | `ADJ-<yyyy>-<id>` | yes | No (a customer account document, not a sale document) |
| Dining bill | dining-session id | `BILL-<yyyy>-<session id>` (stamped on the sales) | yes | **Yes**: prefixed store → `<prefix>B<n>` |
| Combined bill | lowest session id | `CBILL-<yyyy>-<anchor session id>` | yes | **Yes**: `<prefix>C<n>`, from the store of the lowest-id table it covers |
| Dining-session ticket | session id | `TK-<yyyy>-<id>` | yes | No (an internal grouping label) |
| Payment reference | payment id | `PAY-<yyyy>-<id>` | yes | No (only refunds, above) |
| Estimate | sale id | `EST-<yyyy>-<id>` | yes | No |
| Purchase order | order id | `PO-<yyyy>-<id>` | yes | No — **proposal:** per-store prefix + counter on the same mechanism (type `PO`), size S |
| Goods receipt | receipt id | `GRN-<yyyy>-<id>` | yes | No — proposal as above (`GRN`), size S |
| Supplier invoice | typed by the user (the supplier's number) | free text, unique per supplier | per supplier | No (not ours to number) |
| Delivery note | highest note id + 1 (**read-then-write, not locked**) | `DN-<5 digits>` | by id | No — proposal: the same counter (`DN`), which also removes the race, size S |
| Z-report | `z_report_counters` per **year**, locked row (gapless) | `Z-<yyyy>-<6 digits>` | yes, company-wide | No — proposal: counter per store and year (prefix `<prefix>Z-...`), size M (the table is keyed by year only; the Daily Report reads it) |
| Customer credit-collection / loyalty / stock / shift numbers | ids | not customer-facing documents | — | No |

## 3. Per-store numbering
**Data (V179).**
* `store_settings.invoice_prefix VARCHAR(20) NULL`, **UNIQUE** (MySQL allows many NULLs): the same prefix cannot belong to two stores. NULL = the store keeps the current format.
* `document_counters (prefix, doc_type, last_number)`, PK (prefix, doc_type); types `SALE`, `REFUND`, `BILL`, `COMBINED_BILL`. The counter is **keyed by the prefix text, not by the store** (the spec allowed "an equivalent"). Reason: if a prefix moves from one store to another, or is changed back later, it continues its own sequence, so a number can never be issued twice (`sales.sale_number` is unique). The counter is the number of the last document issued, not the next one (`next_value` would be the same data; `last_value` is a reserved word in MySQL).
* Nothing is renumbered; the migration touches no document.

**Migration choice for several stores.** Every store gets a `store_settings` row (stores created after V178 had none). Then:
* **one store in the database:** nothing else changes — no prefix, no counter, every number keeps its format and sequence;
* **several stores:** the store that has **issued the most documents so far** (sales counted by the sale's store, else its shift's store; lowest id on a tie, and when no sale exists yet) **keeps the current numbering with no prefix**; every other store gets the **default prefix `S<store id>-`**.
Why a generated default instead of "must set a prefix first": a store that cannot issue a number cannot sell, so a missing prefix would stop a till on the day V179 deploys. `S<id>-` is unique by construction and can be edited at any time in Company & store settings. A store created later in a shop that already has a store gets `S<id>-` the same way (`StoreService.create`); the first store of an empty shop keeps the current format.

**Number generation (`DocumentNumberService`).**
* Uses the **document's store** (the sale's store → table's → shift's); a document whose store is unknown, or whose store has no prefix, gets `null` and the caller uses today's number. **A store never takes another store's counter.**
* Concurrency: `INSERT ... ON DUPLICATE KEY UPDATE last_number = last_number + 1` then `SELECT ... FOR UPDATE`, inside the document's own transaction (the pattern the Z-report already uses). Parallel documents of one store queue on the row; a rollback returns the number. **Proved by `MultiStoreStep9ParallelNumberingIntegrationTest`** (real commits, real lock waits): 12 threads × 10 numbers in one store → 120 numbers, no duplicate, exactly `00001..00120` with no gap; two stores in parallel (6 threads × 8 each) → each exactly `1..48` on its own prefix; a rolled-back transaction returns its number (the next one is not skipped); the four kinds count separately; no prefix or no store → no number and no counter row.
* Hooks: held ticket / QR order / waiter order (sale number at creation), invoice / receipt finalization, refund payment (`SaleService.refund`, the credit-return refund, and the cart refund in `PaymentService`), dining bill (single and combined; also the credit versions).
* The 80 mm server slip used to print the sale **id** as "Invoice #"; it still does for every store on the current format, and prints the full number for a prefixed store.

**Settings.** `invoicePrefix` is a store-only field of Company & store settings (store section; the company section has none). It is validated: 1–20 characters, letters / digits / `- _ . /`, starting with a letter or digit; refused when another store has it (any case) or when it would be read as one of today's formats (`INV`, `SR`, `TKT`, `BILL`, `PAY`, ...). Changing it only affects **new** documents (tested: `A-00001` stays, the next one is `AA-00001`; another store that takes `A-` continues that prefix's sequence `A-00002`). Clearing it returns new documents to the current format. It needs `SETTINGS_MANAGE` for that store (ENFORCE: 403 for another store's manager, AUDIT: logged).

**Receipts, PDF, email, reports, search.** A prefixed number is stored in `sales.sale_number` and shown as stored everywhere (the display rule only rewrites legacy-format numbers). Tested: the sale, the receipt endpoint, the A4 and 80 mm HTML, and the email contain `A-00001`. Search (`GET /api/pos/sales?query=`) matches part of the number, so `A-00001`, `a-00001` and `00001` all find it.

## 4. Single-store behaviour (proved how)
1. **Migration test** (`MultiStoreStep9MigrationIntegrationTest`): a one-store database at V178 with planted `SR-...` and `TKT-...` sales → after V179 the store has **no prefix**, no counter row exists, and every number is untouched. Several-store cases: the busiest store keeps no prefix, the others get `S<id>-`, existing numbers untouched, a duplicate prefix and a duplicate counter row are refused by the database, a store with no settings row gets one, a second run changes nothing.
2. **HTTP test** (`MultiStoreStep9SingleStoreAsTodayIntegrationTest`, one-store database, AUDIT and ENFORCE): a QR order is numbered exactly `TKT-<year>-<id padded to 5>` and a paid dining bill exactly `BILL-<year>-<session id>`. **The same class was run against the code as it was before Step 9** (scratch copy rebuilt from the Step 9 backups, V179 and the new classes removed): **1 of 1 passes there, and 1 of 1 on the new code.**

## 5. Hidden printer fields (decision 30)
Removed from both apps: POS Settings → the receipt **paper width** dropdown and the **kitchen printer name** box (even with the kitchen display on); company settings → the Printers card's **printer name, type and address** boxes (the invoice footer stays; the device's own thermal-printer section stays). Saves no longer send `receiptPaperWidth`, `kitchenPrinterName`, `printerName`, `printerType`, `printerAddress`, so the stored values are never overwritten or blanked; the columns and the API fields stay.

## 6. API_CHANGES.md
New section 5c in `release-prep/API_CHANGES.md`: (a) changing company limits via `PUT /api/settings/pos` (and require-shift on `/api/settings`, `/business`, `/general`) now needs access to every store — 403 in ENFORCE for other clients such as Angular — plus the new settings endpoints; (b) document numbers may carry a store prefix: clients must treat them as opaque text. Checklist item added.

## 7. Tests
The tests were written before the production code and **run red first** (with only an empty skeleton `DocumentNumberService` returning no number, so they failed on assertions, not on compilation):

| Run | Result |
|---|---|
| **Red run** (before V179 and the real service) | Numbering 12 of 12 failed (11 failures + 1 error), Parallel 5 of 5 failed, Migration 4 of 4 failed; the single-store guard passed (it must, it describes today's behaviour). **21 of 22 red.** Flutter red runs: hidden printer fields 2 of 2, store prefix field 2 of 2 (per app) before the screens changed. |

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 8) | 1935 | 1935 | 0 | 0 | |
| New `MultiStoreStep9NumberingIntegrationTest` | 12 | 12 | 0 | 0 | default prefix, validation, scope, A/B independent, A-0000x in receipt/PDF/email, no-prefix store keeps format and never borrows, prefix change, clear, held ticket, bills, refunds, search |
| New `MultiStoreStep9ParallelNumberingIntegrationTest` | 5 | 5 | 0 | 0 | real parallel commits (see §3) |
| New `MultiStoreStep9MigrationIntegrationTest` | 4 | 4 | 0 | 0 | |
| New `MultiStoreStep9SingleStoreAsTodayIntegrationTest` | 1 | 1 | 0 | 0 | also 1/1 on the pre-Step-9 code |
| Backend full, after Step 9 | **1957** | **1957** | 0 | 0 | = 1935 + 22 |
| POS Flutter (all except `test/tools/`) | 1723 | 1717 | 6 | 0 | only the 6 known: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (compile error), `settings_modules_screen_test`; `render_receipt_png_test` not run (hangs headless); +4 new |
| Mobile Flutter | 503 | 503 | 0 | 0 | +4 new |

Isolation: container `kaknnea-multistore-mysql` (`mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, only `127.0.0.1:<random>` — not 3306/3310, random credentials in a mode-600 file never printed); the only `kaknnea*` database left was `kaknnea_pos_test`; the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched; container removed, credentials shredded, scratch copy deleted.

## 8. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step9/`, list in `FILES.txt`; ★ = roles also changed it)
New — backend: `V179__document_numbers_per_store.sql`, `DocumentNumberService`; tests `MultiStoreStep9NumberingIntegrationTest`, `...ParallelNumberingIntegrationTest`, `...MigrationIntegrationTest`, `...SingleStoreAsTodayIntegrationTest`. POS and mobile: test `hidden_printer_fields_test`. Report: this file.
Modified — backend: `StoreSettings` (new `invoicePrefix`), `SettingKey`, `StoreSettingsService`, `StoreService`, `SaleService`★, `HeldTicketService`★, `QrOrderService`, `WaiterOrderService`, `PaymentService`. POS and mobile: `pos_settings_screen`★, `settings_modules_screen`★ (POS) / (mobile), `store_settings_screen`, ARB and generated l10n★, test `store_settings_screen_test`. Docs: `MULTISTORE_DECISIONS.md` (29, 30), `MULTISTORE_ENFORCE_CHECKLIST.md` (4f), `API_CHANGES.md` (5c). Other apps: not edited. (`DocumentNumberUtil` and `StoreSettings` were not behaviourally changed except as listed.)

## 9. Disclosures
* **Derived numbers change their year label each 1 January** (existing behaviour, §2); prefixed numbers do not.
* **Bill and combined-bill numbers** are taken at payment / credit time. A combined bill spanning tables of different stores takes its number from the lowest-id table's store; each table's own bill number uses that table's store.
* **Credit refunds without cash** (a credit-sale return) create no payment row and therefore no refund number — as before.
* **A document made before its store is known** (a ticket in "Needs a store") keeps the number it got (current format); assigning the store later does not renumber it.
* **Numbers consumed by tickets that are never paid** (a deleted draft) leave a gap — gaps from concurrency do not occur, gaps from abandoned tickets do (the same as today's ids).
* The migration's default prefix `S<id>-` and "busiest store keeps the current numbering" are my choices (§3); the busiest store is judged by documents issued so far.
* A failed first attempt of V179 (a reserved column name in my SQL, caught by the tests) left the disposable test database in a failed-migration state; I dropped that disposable database and re-ran. Nothing outside the container was affected.
* I did not change the delivery-note, purchase-order, goods-receipt or Z-report numbers.
* Not tested end to end: a real receipt printed with a prefixed number, and the screens against the running backend.

## 10. Decisions for you
1. Are the defaults right: the busiest store keeps today's format and every other store gets `S<id>-`? Or should every store be forced to choose a prefix before its first sale?
2. Should the prefixed format include the year (e.g. `A-2026-00007`) and restart each year, or stay one running sequence per prefix (as built)?
3. Do you want purchase orders, goods receipts and delivery notes on the same per-store counters (size S) and the Z-report per store (size M)?
4. Should derived numbers stop changing their year label on 1 January (store the number at creation for the current format too)? That would change old documents' display, so it is not done.

## 11. My next steps (not started — stopped as instructed)
Step 10: the finance store tag (decision 16) — expenses, other income, payroll and payables with a nullable store; then the ENFORCE rehearsal using checklist items 3, 4, 4b, 4d, 4e and 4f.
