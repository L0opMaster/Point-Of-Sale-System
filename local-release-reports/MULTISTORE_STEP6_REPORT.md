# Multi-store Step 6 — stock, kitchen, QR menu and waiter per store

No git command, no production, no existing database; the tests ran on a disposable MySQL container (now removed). No migration was needed (V178 is still free): a kitchen ticket's store is derived from its order, so nothing new is stored.

## 1. Verdict
Done and verified by tests, with **one gap that needs your decision (§10.1)**: the QR menu app does not send the table token when it loads the menu, and the brief allowed only the branch-name change there, so the menu's *availability numbers* are still the all-stores sum until that one-line app change is approved. Everything the customer can actually *do* is per store already: an order is checked against the table's store on the server.

## 2. Per-store stock
| Where | Before | After |
|---|---|---|
| QR / waiter order check (`SaleService.validateStockAvailableConsideringOpenOrders`) | in a multi-store shop the check was **silently skipped** (a shift-less order has no store, so the store "could not be determined") | the order's own store (a QR/waiter order takes its table's on arrival; a held ticket has its own) is checked; stock only in A → accepted at an A table, refused at a B table (QR and waiter) |
| Reserved count (`SaleRepository.findReservedQuantitiesByProductIds`, was line 380) | a shift-less order was counted against *whichever store was asked about* | uses the order's store (sale → table → shift → register); only an order whose store is truly unknown keeps the old behaviour |
| QR menu (`GET /api/public/qr/products`) | sum of all stores | new optional `tableToken` → that table's store (unknown token / no token / table with no store = old behaviour) |
| Waiter catalog (`GET /api/products/pos-catalog`) | sum | new optional `tableId`; with none, the caller's own store (see next row) |
| POS register grid (same endpoint) | sum | store sent → table → **caller's single store (bound device → register → store, or single membership)**; several stores or none = sum as before. The POS and waiter apps needed **no change** |

The "table with no store" case keeps today's behaviour and is logged (`TABLE_WITHOUT_STORE`, Step 5).

## 3. Kitchen tickets and WebSocket routing — server side, no kitchen app change
* **Why server-side works:** the kitchen display and the POS both connect to `/ws/qr-orders?token=<JWT>`; the JWT already carries the user and, when the app sent one at login, the device (`tid`). At connect the server now works out the connection's store with the one resolution order (decision 10): optional `?storeId=` (checked) → the device's register's store → the user's single membership → the only store in the database → unknown. The URL, payloads (one additive `storeId` field) and apps are unchanged.
* **Routing** (`QrOrderBroadcastService`): an order / kitchen event (`NEW_QR_ORDER`, `NEW_ORDER`, `ORDER_ACCEPTED/REJECTED`, `KITCHEN_TICKET_CREATED`, `KITCHEN_STATUS_CHANGED`) goes only to connections of the event's store (sale → table → shift → register). `CATALOG_UPDATED` still goes to everyone. A connection with no identifiable store, and an event with no store, get everything in AUDIT and nothing in ENFORCE — each logged (`STORE_SCOPE_VIOLATION`, detail starts `realtime feed:`). A one-store database filters nothing.
* **Kitchen ticket endpoints:** `GET /api/pos/kitchen-tickets` is scoped with `StoreScopeGuard` (AUDIT: all + excess logged; ENFORCE: caller's stores; owner / all-stores callers may pass `storeId`). The scope is part of the query, so a page is a full page of the caller's tickets (tested). Every ticket response now has `storeId` / `storeName`. Get-by-id and start / finish / cancel / customer-received check the ticket's store (AUDIT logs, ENFORCE 403).
* **POS replay** `GET /api/pos/sales/pending-review-notifications` and the waiter's `awaiting-kitchen` list use the same scope.

## 4. QR menu branch name
`TableInfo` reads `storeId` / `storeName`; the menu screen shows **"Branch: <storeName>"** (Khmer "សាខា៖ …") under the can't-order banner, nothing when the table has no store. No other change in that app. New test file `menu_branch_name_test.dart` (4 tests); red first (compile error), then green.

## 5. Step 5 gaps
* **Dining-session pay / credit / combined pay / combined credit** all go through `loadPayableSessionBill`: the session's table store must be one the caller may use (AUDIT logs `STORE_SCOPE_VIOLATION`, ENFORCE 403). The money must go to a shift of the table's store: the caller's open shift of that store is preferred; if the only shift is another store's, AUDIT logs and allows, ENFORCE refuses (403). Paying with a shift of the table's store works in ENFORCE.
* **Paged table search** now runs filters + store scope in one query (`TableRepository.searchScoped`), so `totalElements` / `totalPages` are those of the caller's rows (25 own tables of 32 → 25 / 3 pages in ENFORCE; owner with `storeId` → 7 / 2 pages). The old filter precedence (search ignores status / section) is kept; the `isActive` filter now also counts correctly.

## 6. Single-store behaviour — proved two ways
1. The shared test database holds exactly one committed store ("Main Store"); the new class `MultiStoreStep6SingleStoreIntegrationTest` (6 tests, adds no store) runs, in AUDIT **and** ENFORCE, a user with no membership and no device: catalogs (QR with/without token, POS with/without `tableId`) = the shop's stock; orders over the stock refused, reservations counted; a table with no store still orderable; kitchen tickets and the live feed unfiltered (also for a store-less table); table search counts every table; a cashier pays a table bill.
2. **The same 6 tests were run against the original code** (a scratch copy rebuilt from the Step 6 backups) — **6 of 6 pass there too**, and 6 of 6 on the new code. So the observable behaviour is identical.

## 7. Tests
Written first: of the 28 new `MultiStoreStep6IntegrationTest` tests, **24 failed** on the unchanged code (21 failures + 3 errors); the 4 that passed are regression guards (unknown QR token, a sent store still wins, paying with the right shift, AUDIT search).

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 5) | 1870 | 1870 | 0 | 0 | |
| New `MultiStoreStep6IntegrationTest` | 28 | 28 | 0 | 0 | stock per store (QR, waiter, catalogs, register grid, reserved), kitchen list / paging / store field / transitions, WS routing (kitchen, POS, unknown connection, store-less event), pending replay, dining pay / credit / combined, paged search |
| New `MultiStoreStep6SingleStoreIntegrationTest` | 6 | 6 | 0 | 0 | also 6/6 on the original code |
| Backend full, after Step 6 | **1904** | **1904** | 0 | 0 | = 1870 + 34. First full run: 22 failures, all mine (below) — fixed |
| POS Flutter (all except `test/tools/`) | 1706 | 1700 | 6 | 0 | only the 6 known: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (compile error), `settings_modules_screen_test`; `render_receipt_png_test` not run (hangs headless). POS code not edited |
| Mobile Flutter | 487 | 487 | 0 | 0 | not edited |
| QR menu Flutter (edited app) | 87 | 87 | 0 | 0 | 83 existing + 4 new |

The 22 first-run failures: 7 `KitchenTicketServiceTest` (they stubbed the old unscoped repository methods → stubs updated), and 15 in the Step 4 / Step 5 integration tests: they held tickets / orders for a **tracked product with no stock**, which used to pass only because the stock check was skipped in a multi-store shop. Those tests now give the item stock in both stores. (Waiter and kitchen display apps were not touched; their suites were not run.)

Isolation: container `kaknnea-multistore-mysql` (`mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, only `127.0.0.1:<random>` — not 3306/3310, random credentials in a mode-600 file never printed); the only `kaknnea*` database was `kaknnea_pos_test`; the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched; container removed, credentials shredded, scratch source copy deleted.

## 8. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step6/`, list in `FILES.txt`; ★ = roles also changed it)
New — backend: `SaleStores`, `RealtimeStoreResolver`; tests `MultiStoreStep6IntegrationTest`, `MultiStoreStep6SingleStoreIntegrationTest`. QR menu: test `menu_branch_name_test.dart`. Report: this file.
Modified — backend: `SaleRepository`, `KitchenTicketRepository`, `TableRepository`, `SaleService`★, `ProductService`★, `ProductController`★, `QrOrderService`, `QrMenuController`, `KitchenTicketService`, `KitchenTicketController`, `KitchenTicketDtos`, `QrOrderBroadcastService`, `QrOrderBroadcastWebSocketHandler`, `StoreScopeGuard`, `TableService`; tests `KitchenTicketServiceTest`, `MultiStoreStep4HeldTicketsIntegrationTest`, `MultiStoreStep5TablesIntegrationTest` (stubs / stock only). **Other-app edit (QR menu, allowed):** `table_info.dart`, `menu_screen.dart`, `app_en.arb`, `app_km.arb`, regenerated `app_localizations*.dart`. Docs: `MULTISTORE_DECISIONS.md` (decisions 19-22), `release-prep/MULTISTORE_ENFORCE_CHECKLIST.md` (items 4b, 4c). POS, mobile, waiter, kitchen display, customer screen, barcode apps and Angular: **not edited**.

## 9. Disclosures
* **QR menu availability numbers are not per store yet** (§10.1); the server supports `?tableToken=`.
* **Waiter app** sends neither `tableId` nor `storeId`: its catalog is per store only for a waiter with one store membership or a bound device. A waiter with several stores and no device sees the sum (the order itself is still checked against the table's store).
* **Behaviour change beyond QR / waiter:** any order or held ticket that carries a store is now stock-checked against it. Before, in a multi-store shop a held ticket with no shift skipped the check. (One-store shops: unchanged, proved in §6.)
* **ENFORCE and unidentified screens:** a kitchen display or POS whose store cannot be identified (unbound device, several memberships, no `?storeId=`) receives **nothing** in ENFORCE, including an OWNER's unbound screen. AUDIT logs each such connection (`realtime feed:` rows) — review them before switching (checklist 4b).
* The token's `tid` is whatever the device declared at login (existing limitation of device binding, not a new one).
* An OWNER may watch any store with `?storeId=`; no UI sends it yet.
* `kitchen-tickets` get / transitions now log or refuse a ticket of another store (AUDIT / ENFORCE), which the brief did not list explicitly; ticket *creation* is not store-checked here.
* Ticket creation, the kitchen display app and the waiter app were not exercised end to end; routing was tested with fake WebSocket sessions through the real handler.

## 10. Decisions for you
1. **Let the QR menu app send `tableToken` with the product request** (a one-line change in `QrMenuApi.getProducts` + its provider, plus a test)? Without it the menu may show an item as available that the server then refuses at the table's store.
2. Should an **unidentified screen** in ENFORCE get nothing (as specified) — or should an OWNER's unbound screen get everything? Today: nothing, unless it sends `?storeId=`.
3. Held tickets that carry a store are now stock-checked against it (see disclosures). Keep that, or limit the new rule to QR / waiter orders?
4. Should the POS / waiter apps send `tableId` / `storeId` explicitly later, instead of relying on the device / single membership?

## 11. My next steps (not started — stopped as instructed)
Step 7: per-store settings and invoice numbering (per-store prefix and counter), then the finance store tag (decision 16); before ENFORCE, work through checklist items 3, 4, 4b.
