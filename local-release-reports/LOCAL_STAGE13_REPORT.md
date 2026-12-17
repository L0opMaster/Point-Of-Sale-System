# Local Stage 13 report

Date: 2026-10-17 · Scope: all-stores view audit, other Flutter apps, backfill guard, explicit release order, test runs. **Nothing here implies production readiness. The release is NOT ready.** Angular was not touched. No git command was run and `.git` was not read. No application source file was changed in this stage.

## Results

### 1. All-stores view – none found, so none built
The question: which screens or reports relied on the inventory reads (`GET /api/inventory/stocks`, `/valuation`, `/movements`, `/counts`) returning all stores when no `storeId` was sent?

Searched in both apps (`lib/`): every call to those endpoints. Result for the **current working-tree code**:
- `GET /api/inventory/stocks`: not called by either app at all.
- `/movements`, `/counts`, `/valuation` (+ `snapshots`, `counts/entry`, `counts/post`): each call is `required int storeId`, fed from the bound register's store (POS, `inventoryStoreIdProvider`) or the selected store (mobile). No screen can send them without a store, and none has an "all stores" option.
- The report screens use other endpoints: `GET /api/reports/stock-movements` (always all stores, takes no `storeId`, not touched by the fallback) and the inventory summary screen builds on it. `ReportService.inventoryValuation(int? storeId)` exists in both apps but has **no caller**.
- Scripts, Postman and other repo files: no caller of the four reads (only documentation mentions).
- The daily report's "All Stores" filter belongs to the daily-report endpoint, which the fallback does not touch.

Therefore no `storeId=all` option was added (you asked for it only if a screen needs it). **Limit:** this is the working tree, not the builds already on devices; whether a build at HEAD omitted `storeId` is still unverified (the Stage 11 commands). If one did, A16 (install 1.1.0+2 first) covers it and an explicit all-stores option would be a deliberate new feature.

**Finding (A20):** `GET /api/reports/inventory-valuation` calls the valuation with an optional, **unauthorized** `storeId` (no store check; without it, all stores). It is not affected by the fallback and no app calls it, but it is the one remaining read that still returns all stores, to any user with `PERM_REPORTS_VIEW`, OWNER or MANAGER. Left as is; decision in OPEN_ITEMS A20.

### 2. Other Flutter apps – nothing breaks; report only (no edits)
Endpoints each app calls (from their `lib/`):

| App | Endpoints |
|---|---|
| Kitchen display | `POST /api/auth/login`, `/api/auth/change-password`; `GET /api/pos/kitchen-tickets`, `GET /api/pos/kitchen-tickets/{id}`, `…/{id}/start-cooking`, `…/{id}/finish`; WebSocket `/ws/qr-orders` |
| Waiter order | `/api/auth/login`, `/api/auth/change-password`; `GET /api/tables`, `/api/categories`, `/api/settings/general`, `GET /api/products/pos-catalog` (page, size, q, categoryId), `POST /api/pos/waiter-orders`, `GET /api/pos/sales/awaiting-kitchen`, `GET /api/pos/kitchen-tickets`, `…/{id}/customer-received`, `GET /api/pos/sales/{id}/kitchen-ticket`, `GET /api/pos/dining-sessions/active`; WebSocket `/ws/qr-orders` |
| QR menu | `GET /api/public/qr/tables/{token}`, `/categories`, `/products`, `POST /orders`, `GET /orders/{saleId}`; WebSocket `/ws/catalog` |
| Customer screen | WebSocket `/ws/customer-display` only |
| Barcode scanner | WebSocket `/ws/scanner` only |

Checked against what changed in this release (store membership, `storeId`, quantity limits, cost, app-version log):
- **Store membership / `storeId`:** none of these endpoints uses `StoreAccessService` or takes a store. `pos-catalog` accepts an optional `storeId` but the apps do not send it and the endpoint does no store check. The WebSocket relays are not in the changed backend files.
- **Cost:** none of the five sends or reads a cost.
- **Quantity limits:** the apps send whole quantities; kitchen/waiter parse `quantity` as `num` → `double` (decimal values such as `2.000` are safe); the QR cart parses `(json['quantity'] as num).toInt()` (safe; a fractional value would be truncated, which cannot occur with integer menu items).
- **One behaviour change (not a break):** waiter and QR order creation call `validateStockAvailableConsideringOpenOrders`, which now skips the stock check when the sale's store cannot be determined unambiguously (no shift store yet and **more than one store**). On a single-store installation nothing changes. On a multi-store installation the order is accepted without the stock check and the strict check happens when it is paid on a shift.
- **App-version log:** these apps send no `X-App-*` headers; their requests appear as `version=-` in the access log, like unknown old builds, and they stay `1.0.0+1`.
- **Login:** they use the unchanged login contract; the JWT hardening only affects server start-up (a weak/missing secret refuses to start).

Smallest fix: none needed. Optional: add the same three headers (the 15-line `app_version.dart` + one line in their API interceptor) so their traffic is identifiable. Smoke item 17 covers them.

### 3. Backfill guard – done and proved
`release-prep/optional/backfill_single_store_memberships.sql` now stores the store count in a variable and prints a plain `guard_message`: `OK: exactly one store`, `REFUSED: no store exists. Nothing was changed.`, or `REFUSED: N stores exist, so this script will not guess a store for anyone. Nothing was changed. Assign memberships by hand (STORE_MEMBERSHIP_PLAN.md, option A).` The INSERT is conditioned on the same variable, so it adds no row when refused, even if someone switches the final `ROLLBACK` to `COMMIT`. Note: `stores` has no "active" column, so every row counts as an active store.

Proved on a disposable MySQL 8.0.46 started by me. **Isolation proof first:** fresh container `kaknnea-stage13-mysql`, `127.0.0.1:<random port>` only, 0 mounts, tmpfs data directory, only the four system databases before the run, random credentials in a mode-600 file, no other container touched. Results (counts read before and after each run):

| Case | Schema | Stores | Result |
|---|---|---|---|
| none | scratch copy of the real V157 table | 0 | `REFUSED: no store exists`, 0 rows, tables unchanged |
| two | scratch | 2 | `REFUSED: 2 stores exist…`, 0 rows; the COMMIT variant also changes nothing (memberships stay 0) |
| one, dry run | scratch | 1 | `OK`, 4 rows in the transaction, rolled back: memberships stay 0 |
| one, COMMIT variant | scratch | 1 | 4 memberships created; a second run inserts 0 |
| one, revoked user | scratch | 1 | the revoked row stays `active = 0` (3 active of 4) |
| one, real schema | `kaknnea_pos_test` (Flyway V1..V162) | 1 | `OK`, 8 rows in the transaction, rolled back: memberships stay 0 |

The container was removed afterwards, the credential file and the COMMIT-variant copy shredded, and the scratch schema dropped first.

### 4. RELEASE_PLAN.md – explicit order
New section 4.2a: **stop → backup → migrate → grant memberships → start the app → smoke test**, with the workflow step each maps to and which routes can keep it. **Finding:** `deploy-prod.yml` has no pause between its migration step and its deploy step, so on the workflow route the new backend starts before the grant (clients stay away until the smoke test). Option B (database script) can precede the start only on the manual route; option A needs the running API and so always follows the start. The plan states this and lists the hold-step question as OPEN_ITEMS A18; the workflow itself was not changed. The old tail of 4.2 was rewritten (it had two items numbered 7). Smoke checklist: item 16 (no screen relies on an all-stores read; inventory screens as a one-store and a two-store user) and item 17 (the five other apps, with the multi-store stock-check note); no-go and go criteria now cover 1–17. `REHEARSAL_RUNBOOK.md` got step 7b (grant between migrate and start) and items 1–17. `STORE_MEMBERSHIP_PLAN.md` and OPEN_ITEMS (A18, A19, A20) were updated.

### 5. Tests
No application or test code changed in this stage (the changes are one SQL script, documents and lists), so no Flutter suite was run ("for any app you changed": none) and there is no new targeted test; the full backend suite was run once.

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend, full (`mvn -o -B test`), fresh disposable DB | 1617 | 1617 | 0 | 0 | same count as Stage 12; no pre-existing backend failures |
| POS Flutter | not run | | | | no POS file changed (last run, Stage 12: 1562 pass, 6 pre-existing failures) |
| Mobile Flutter | not run | | | | no mobile file changed (last run, Stage 12: 391 pass) |

## Files changed

Backups: `/tmp/claude-1000/-home-luffy-KAKNNEA-home-pril-kaknneapos/37f309fb-5c22-404a-b85d-f4f26424d122/scratchpad/bak13/` (the SQL script, RELEASE_PLAN, STORE_MEMBERSHIP_PLAN, OPEN_ITEMS, COMMIT_PLAN, `commit-plan/`). `REHEARSAL_RUNBOOK.md` was edited without a separate backup copy this stage (its Stage 12 content is in this report's description of the edit: step 7b added, items 1 to 17).

- Edited: `MenaLeabTest/release-prep/optional/backfill_single_store_memberships.sql`, `MenaLeabTest/release-prep/RELEASE_PLAN.md`, `MenaLeabTest/release-prep/STORE_MEMBERSHIP_PLAN.md`, `MenaLeabTest/release-prep/OPEN_ITEMS_FOR_HUMAN.md`, `MenaLeabTest/release-prep/REHEARSAL_RUNBOOK.md`, `MenaLeabTest/release-prep/COMMIT_PLAN.md`, `MenaLeabTest/release-prep/commit-plan/commit-06.txt`
- Created: `MenaLeabTest/local-release-reports/LOCAL_STAGE13_REPORT.md`
- Deleted: none

## Safety confirmation and disclosures
- No production or VPS contact, no deploy/push/tag, no existing database, no staging, commit or git command, no `.git` read, stash untouched, no credential printed, no process I did not start was killed. The disposable MySQL is gone and its credentials shredded.
- The explicit order you asked for cannot be met by the current workflow (see 4); I documented it instead of changing the workflow.
- `REHEARSAL_RUNBOOK.md` had no backup taken before this stage's small edit (disclosed above).

## Decisions and open items
1. A18: hold step in the workflow, or accept the grant after the start, or use the manual route.
2. A20: restrict `GET /api/reports/inventory-valuation` (and decide whether owners need an explicit all-stores option).
3. A19: should the five other apps send the version header?
4. Still outstanding: the Stage 11 commands to see what builds at HEAD send (A16), V108/V109, `production` reviewers, rehearsal, printer test, credentials history, Khmer review.
