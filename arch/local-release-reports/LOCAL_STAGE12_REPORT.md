# Local Stage 12 report

Date: 2026-10-17 · Scope: single-store fallback on all store endpoints, membership preflight and plan, app version, documents, full test runs. **Nothing here implies production readiness. The release is NOT ready.** Angular was not edited, run or tested. No git command was run and `.git` was not read.

## Results

1. **Single-store fallback (A17) – done.** One shared place: `StoreAccessService.resolveStoreId` (sent id, else the caller's single permitted store, else a 400 with a clear message) and `requireStoreAccessOrDefault` (resolve, then authorize). Used by: stock adjust (both paths), stock-in (both paths), `GET` stocks / valuation / movements / counts, snapshots, count entry, count post, transfers (the **source** store), `POST /api/purchases`, production order create and availability check. A `storeId` that is sent is authorized exactly as before (403 if not permitted) and is never replaced by the caller's own store. The DTO `@NotNull` on `storeId` was removed for stock-in, count entry/post, transfer source and availability. Messages: `Store is required: send storeId (this user has no assigned store)` and `Store is required: this user has several stores, send storeId`. **Changed meaning:** a read with no `storeId` used to return all stores (counts defaulted to store 1); it now means the caller's single store, or 400.
2. **Membership preflight – done, with a timing finding.** `preflight_readonly.sql` (and the byte-identical bundled copy) has check **P14** (active users without a membership, per role, with the safe/otherwise explanation) and **P14-total** (active users and stores). `STORE_MEMBERSHIP_PLAN.md` describes option A (administrator grants by API) and option B (`release-prep/optional/backfill_single_store_memberships.sql`, never run automatically). No migration was written.
   **Finding you should know:** the request said memberships must be granted "before deploy". They cannot be: `user_stores` does not exist until V157 runs, and the preflight cannot read it, so P14 counts all active users (nobody has a row yet). The plan therefore says: read P14 and choose the option before the window; grant **right after the migration and before users resume / before the smoke test**. P14 is REVIEW, not BLOCKER, because it cannot be fixed before the migration. The release plan was changed to put the grant before the smoke checklist.
   The backfill script was exercised on a disposable database (see Tests): it grants all 5 active users the one store inside a transaction and rolls back; refuses when two stores exist (0 rows); skips a user whose membership was revoked on purpose (that row stays `active = 0`).
3. **App version – done.** Both Flutter apps are now **1.1.0+2** (`pubspec.yaml`; `core/config/app_version.dart`, which a test compares with `pubspec.yaml`). Every API call sends `X-App-Version: 1.1.0+2`, `X-App-Name` (`kaknnea-pos` / `kaknnea-mobile`) and `X-App-Platform`. Backend: `AppVersionLogFilter` (runs first, so refused requests are logged too) puts the three values in the logging context and writes one line per request on logger `com.kaknnea.pos.access` (method, path without query string, status, duration, app, version, platform). **No enforcement, no rejection.** Header values are sanitised (control characters replaced, 40 characters max). `/actuator` is not logged. Silence with `logging.level.com.kaknnea.pos.access=WARN`. The version scheme: both pubspecs were `1.0.0+1`; `1.1.0+2` was used as proposed. The other Flutter apps in the folder (kitchen display, customer screen, barcode scanner, waiter order, QR menu) were not in the request and stay `1.0.0+1`.
4. **Documents – done.** `API_CHANGES.md` (store rules and fallback table, app headers), `OPEN_ITEMS_FOR_HUMAN.md` (A13 rewritten, A16 now names 1.1.0+2 and how to find stragglers in the log, A17 marked resolved), `RELEASE_PLAN.md` (membership preflight in 4.1, grant before the smoke checklist in 4.2, new smoke item 15 "single-store user, no `storeId`", go/no-go criteria 1–15 and the membership criterion), `REHEARSAL_RUNBOOK.md` (items 1 to 15), `COMMIT_PLAN.md` and `commit-plan/*.txt`.
5. **Test runs – done**, see below.

## Tests

Disposable MySQL 8.0 started by me (`kaknnea-stage12-mysql`: loopback port, no mounts, tmpfs, random credentials in a mode-600 file, `max_connections=1500`); removed afterwards, credential file shredded. The existing `mysql` and `phpmyadmin` containers were not touched. `kaknnea_pos_test` was dropped before the full backend run.

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend, targeted (11 store-related classes) | 122 | 114 | 8 | 0 | 7 failures were existing tests that asserted "missing store → 400" for a caller with exactly one store (now the fallback), 1 was a bug in my new test (counted both products' snapshot rows). All 8 fixed (see below) and re-run |
| Backend, targeted re-run (6 classes) | 69 | 69 | 0 | 0 | |
| Backend, targeted (filter, P14/preflight, MigrateMain, fallback) | 42 | 42 | 0 | 0 | includes the bundled-copy-identical check |
| **Backend, full** (`mvn -o -B test`) | **1617** | **1617** | 0 | 0 | was 1603; +8 fallback, +5 filter, +1 P14. No pre-existing backend failures |
| **POS Flutter, full** (`render_receipt_png_test` excluded) | 1568 | 1562 | 6 | 0 | the 6 failures are the known pre-existing ones: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test`, `settings_modules_screen_test` (the failing files were checked by name). +4 passing tests since the Stage 9 baseline (2 Stage 10, 2 version) |
| **Mobile Flutter, full** | 391 | 391 | 0 | 0 | was 387 |

**Existing tests I changed (their old expectation contradicts the new rule):** `InventoryStoreAuthorizationIntegrationTest` (2 tests: now "no trusted store → 400"), `UserStoreMembershipIntegrationTest` (missing store is 400 for a user with none or several), `ProductionStoreAuthorizationIntegrationTest`, `StockTransferAuthorizationIntegrationTest`, `LegacyPurchaseReceiveStoreIntegrationTest` (2 tests): each now uses a caller with no membership where it asserted 400. The intent "never store 1 / the first store" is kept. Backups of the originals: `scratchpad/bak12/tests/`.

**New tests:** `StoreFallbackAllEndpointsIntegrationTest` (8: for every endpoint listed in item 1 — given, missing with one store, missing with several, missing with none, and named-but-not-granted = 403; plus a bound device), `AppVersionLogFilterTest` (5), P14 in `PreflightReadonlySqlIntegrationTest` (1), `app_version_header_test.dart` in each app (2 each).

**Backfill script check (disposable DB, rolled back):** guard says `stores=1 … will insert`; 5 rows inserted in the transaction; with a second store inserted, 0 rows; with one revoked membership, 4 rows and the revoked row stays `active = 0`; `user_stores` and `stores` unchanged afterwards.

## Old-client compatibility (updated)

"Breaks old devices?" assumes the build omits `storeId`; whether HEAD builds do is still **unverified** (Stage 11's verify commands still apply).

| Endpoint | Change | Breaks old devices? | Action |
|---|---|---|---|
| stock adjust, stock-in | `storeId` optional, single-store fallback | No for a user with one store; 400 for none/several | smoke item 15 |
| `GET` stocks / valuation / movements / counts | `storeId` optional, fallback (**no longer "all stores"**) | No for one store. A user with several stores that relied on "all stores" gets 400 | tell such users to pick a store |
| snapshots, count entry/post, purchases, production, transfer source | fallback | No for one store | |
| Any store call from a user without membership (unbound client) | needs an active membership (V157 grants none) | **Yes** until memberships are granted (403 named store / 400 left out) | `STORE_MEMBERSHIP_PLAN.md`, A13 |
| `PUT /api/products/{id}` | `cost` ignored | **Silent** on a build with an editable cost | install 1.1.0+2 (A16) |
| quantity limits | 3 decimals, whole-only units | visible 400, not fatal | none |

## Files changed

Backups: `/tmp/claude-1000/-home-luffy-KAKNNEA-home-pril-kaknneapos/37f309fb-5c22-404a-b85d-f4f26424d122/scratchpad/bak12/` (sources, tests in `tests/`, the two `pubspec.yaml`/`api_service.dart` per app, docs, `commit-plan/`). None contains a credential.

- Edited (backend): `security/StoreAccessService.java`, `controller/InventoryController.java`, `controller/InventorySnapshotController.java`, `service/StockTransferService.java`, `service/PurchaseService.java`, `service/ProductionService.java`, `dto/InventoryDtos.java`, `dto/TransferDtos.java`, `dto/ProductionDtos.java`, `src/main/resources/preflight/preflight_readonly.sql`; tests `InventoryStoreAuthorizationIntegrationTest`, `UserStoreMembershipIntegrationTest`, `ProductionStoreAuthorizationIntegrationTest`, `StockTransferAuthorizationIntegrationTest`, `LegacyPurchaseReceiveStoreIntegrationTest`, `PreflightReadonlySqlIntegrationTest` (all under `MenaLeabTest/backend-spring-boot/src/`).
- Edited (apps): `frontend-flutter-pos/pubspec.yaml`, `frontend-flutter-pos/lib/core/services/api_service.dart`, `frontend_flutter_mobile_app/pubspec.yaml`, `frontend_flutter_mobile_app/lib/core/services/api_service.dart`.
- Edited (docs): `release-prep/preflight_readonly.sql`, `API_CHANGES.md`, `OPEN_ITEMS_FOR_HUMAN.md`, `RELEASE_PLAN.md`, `REHEARSAL_RUNBOOK.md`, `COMMIT_PLAN.md`, `commit-plan/commit-02..06.txt`.
- Created: `backend/.../config/AppVersionLogFilter.java`, `backend/src/test/.../config/AppVersionLogFilterTest.java`, `backend/src/test/.../controller/StoreFallbackAllEndpointsIntegrationTest.java`, `frontend-flutter-pos/lib/core/config/app_version.dart`, `frontend-flutter-pos/test/app_version_header_test.dart`, the same two files in `frontend_flutter_mobile_app`, `release-prep/STORE_MEMBERSHIP_PLAN.md`, `release-prep/optional/backfill_single_store_memberships.sql`, this report.
- Deleted: none (`target/` was rebuilt by `mvn clean`).

## Safety confirmation and disclosures
- No production or VPS contact, no deploy/push/tag, no existing database, no staging, no commit, no git command, no `.git` read, stash untouched, no credential printed, no process I did not start was killed.
- I stopped one of my own shell jobs: a stray `cat >` without input hung a heredoc command; I stopped that task and rewrote the test file. No data was affected.
- The first targeted run showed 8 failures (7 outdated expectations, 1 bug in my new test); I fixed them and re-ran. Nothing was skipped.

## Decisions and open items
1. The "grant before deploy" wording could not be followed literally (see Results 2); the plan grants right after the migration.
2. A hard force-update (rejecting old versions) is still not built.
3. Stage 11's commands to verify what HEAD builds send are still outstanding; A16 stays open until then.
4. All earlier open items stand (V108/V109, `production` reviewers, rehearsal, printer, credentials history, Khmer review).
