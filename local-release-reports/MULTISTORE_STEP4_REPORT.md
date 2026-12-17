# Multi-store Step 4 — held tickets per store (+ Step 3 leftovers, ENFORCE readiness)

Decisions 12-16 were added to `MULTISTORE_DECISIONS.md` first. No git command, no production, no existing database; the tests ran on a disposable MySQL container, now removed.

## 1. Verdict
Held tickets now belong to a store, are scoped by `StoreScopeGuard` (AUDIT: allow + log; ENFORCE: 403 / filter), and the apps show the store name. V176 backfills existing data. Single-store shops behave as before. The two Step 3 leftovers are done. Verified by tests (§5).

## 2. Held tickets
**Data (migration `V176__held_tickets_per_store.sql`, next free after V175, no existing migration touched)**
* Held tickets are `sales` rows (HOLD / IN_PROGRESS / DRAFT, voided ones included), so the column is `sales.store_id` (nullable FK to `stores`, indexed). Backfill: shift's store, else the shift's register's store; else, if the database has exactly one store, that store; else NULL. This runs over **all** sales (paid and voided too), so voided held-ticket records keep their store.
* `predefined_tickets.store_id` (free text, NOT NULL) becomes a real FK: the old text is kept in `legacy_store_label`; a text that is a store id ("2", " 2 ") becomes that store; in a one-store database every slot gets it; anything else stays NULL (listed by the read-only query).
* Entities: `Sale.store`, `PredefinedTicket.store` (+`legacyStoreLabel`); the slot repository queries use the store id; the held-ticket DTO `storeId` is now a number (it was text).

**Recording the store** — `SaleService.create`, held-ticket create (`POST /api/pos/open-tickets`) and QR-order accept: the store sent (authorized), else the resolution order (bound device -> register -> store first, then the single permitted store, then the only store of a one-store shop), else the shift's store, else none (the ticket is still held; nothing is guessed). A ticket with no store gets one the next time someone who can say saves it. Split copies the source ticket's store.

**Scoping** (`GET /api/pos/open-tickets` [+`?storeId=`], get, update/resume `PATCH`, `DELETE`, `POST /{id}/void`, `/release`, `/split`, `/merge`, `/move`, `/assign`): the ticket's store must be one the caller may use (device store first); AUDIT logs `STORE_SCOPE_VIOLATION` and allows, ENFORCE answers 403. The list defaults to the caller's store (AUDIT: everything + the excess logged); OWNER / all-stores callers see all and may filter. **Tickets with no store** are for owners and managers (`REPORTS_VIEW`) in ENFORCE (anyone, in a one-store shop); AUDIT logs them.
**Predefined slots** (`/api/pos/predefined-tickets`, `/occupancy`): per store the same way; create/update need a store the caller may use; `storeId` on the lists is now optional.

**Apps** — `StoreScopedReads` now also sends the current store on `/api/pos/open-tickets`, `/held-tickets`, `/predefined-tickets`, `/occupancy` (POS: the register's store; mobile: the selected store). "Store: <name>" is shown on the POS Held Tickets popup, the POS open-tickets list, the mobile held tickets page, and (leftover 8) the POS receipt list and POS shift history.

## 3. Single-store behaviour (proved how)
* `MultiStoreStep4MigrationIntegrationTest.inAOneStoreShop_everythingIsAssignedToTheOnlyStore`: V175 data migrated to V176 — shift ticket, shift-less ticket and a free-text slot all get the only store, no sale left without one.
* `StoreScopeGuardTest` (13): in a one-store database a ticket with no store is workable by everyone and nothing is hidden or logged; lists/reports are never narrowed.
* Held-ticket, dining-session, void/refund policy and sale suites pass unchanged (full backend suite below).
* Not proved: a one-store database through HTTP (the shared test database always holds other stores).

## 4. ENFORCE readiness (leftover 9)
* `release-prep/multistore_enforce_readiness_readonly.sql` — SELECT only: active users with no membership by role (and by name); `STORE_SCOPE_VIOLATION` / `STORE_FALLBACK_ONLY_STORE` counts for 14 days by user, endpoint (first part of the record's detail) and day, plus daily totals; rows with no store (held tickets, open held tickets, slots, shifts, purchases, RFQs, supplier invoices, carts, unbound devices) with the open tickets and unplaced slots listed; stores/members/registers; the current mode.
* `release-prep/MULTISTORE_ENFORCE_CHECKLIST.md` — before switching (bound devices, memberships backfilled, rows placed, 1-2 weeks clean), the switch, watching, rollback (decisions 4, 12, 15).
* `MultiStoreEnforceReadinessSqlIntegrationTest` runs every statement on the real schema, proves they are SELECTs and change nothing, and checks the counts on planted data.

## 5. Tests
Written first: the two backend classes were run before any production change — held tickets **11 of 12 failed**, the migration tests failed at their assertions (the new column did not exist). The Flutter tests were written after the code.

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 3) | 1834 | 1834 | 0 | 0 | |
| New: `MultiStoreStep4HeldTicketsIntegrationTest` | 12 | 12 | 0 | 0 | two stores, devices, AUDIT/ENFORCE, owner, unassigned, slots |
| New: `MultiStoreStep4MigrationIntegrationTest` | 2 | 2 | 0 | 0 | V176 backfill, two-store and one-store |
| New: readiness SQL test + 4 guard tests | 5 | 5 | 0 | 0 | |
| Backend full, after Step 4 | 1853 | 1853 | 0 | 0 | = 1834 + 19. A first full run found 1 failure of mine (receipt list: a sale's store must come from its shift first, as before) — fixed and re-run |
| POS Flutter (all except `test/tools/`) | 1703 | 1697 | 6 | 0 | only the 6 known: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (test compile error), `settings_modules_screen_test`; `render_receipt_png_test` not run (hangs headless) |
| Mobile Flutter | 484 | 484 | 0 | 0 | |

Isolation: container `kaknnea-multistore-mysql` (`mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, only `127.0.0.1:38564`, random credentials in a mode-600 file never printed); tests used `127.0.0.1:38564` (not 3306/3310); the only `kaknnea*` database left in it was `kaknnea_pos_test` (scratch fixture databases are dropped by their tests); the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched; container removed, credentials file shredded.

## 6. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step4/`, list in `FILES.txt`; ★ = roles also changed it)
New: `resources/db/migration/V176__held_tickets_per_store.sql`; `release-prep/multistore_enforce_readiness_readonly.sql`, `release-prep/MULTISTORE_ENFORCE_CHECKLIST.md`; tests `MultiStoreStep4HeldTicketsIntegrationTest`, `MultiStoreStep4MigrationIntegrationTest`, `MultiStoreEnforceReadinessSqlIntegrationTest`, POS `current_store_line_test`; this report.
Modified — backend: `Sale`★, `PredefinedTicket`, `PredefinedTicketRepository`, `HeldTicketDtos`★, `HeldTicketService`★, `HeldTicketController`★, `PredefinedTicketController`★, `SaleService`★, `StoreAccessService`, `StoreScopeGuard`; test `StoreScopeGuardTest`. POS: `store_scoped_reads.dart`, `held_tickets_dialog`★, `open_ticket_page`★, `receipts_screen`★, `shift_history_screen`; test `store_scoped_reads_test`. Mobile: `store_scoped_reads.dart`, `held_tickets_page`★; test `store_scoped_reads_test`. Docs: `MULTISTORE_DECISIONS.md`.

## 7. Disclosures
* **Backup slip:** I appended decisions 12-16 to `MULTISTORE_DECISIONS.md` before copying it; the backup in `step4/` is the file minus that block (FILES.txt says so).
* `sales.store_id` is added for **all** sales (not a separate table) and the backfill updates every sales row once; on a very large `sales` table run V176 in a quiet window (it is one UPDATE joined to `shifts`).
* A receipt's store is still the shift's store first (unchanged); `sales.store_id` is used for tickets with no shift and for held tickets.
* QR/waiter orders are created without a caller, so they have no store until staff accept them (accept assigns it). In a multi-store shop, until then only owners/managers see them in ENFORCE; tables are still global (Step 5).
* The old free-text slot store is kept in `legacy_store_label`; slots whose text named no store are NULL (manager-only in ENFORCE) until assigned.
* The held-ticket JSON `storeId` changed from text to a number; neither app read it.
* No held-ticket list in either app lets a multi-store user pick a store (POS is fixed to its register, decision 13; on mobile the store chosen in the app is used).
* Neither app's tests render the held tickets screens with a store; the store line is covered by `current_store_line_test` (POS) and the Step 3 mobile test.
* Flutter tests were written after the code. The Step 4 baseline is the verified end-of-Step-3 result.

## 8. Decisions for you
1. Run V176 on the live copy only after `preflight`-style review of query 3 in the readiness SQL (tickets that would stay without a store in a multi-store database) — OK?
2. QR / waiter orders in a multi-store shop have no store until accepted. Should the QR table (Step 5) carry the store so they are placed on arrival?
3. Should an unassigned open ticket be auto-voided/escalated to a manager after some hours, or just wait for assignment?

## 9. My next steps (not started — stopped as instructed)
Step 5: tables and reservations get `store_id` (QR token -> table -> store), kitchen/QR/waiter scoping; then per-store settings and invoice numbering; finance store tag (decision 16).
