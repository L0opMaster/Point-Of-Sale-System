# KAKNNEA — Stage 1: Release-Baseline and Regression Audit

Date: 2026-10-14 · Repository: `/home/luffy/KAKNNEA/home_pril/kaknneapos` · Scope: `MenaLeabTest` (Spring Boot backend, Flutter apps); Angular excluded.

## 0. Starting inventory (recorded before any change)

| Item | Value |
|---|---|
| Branch / HEAD | `fix-free-product-branch` / `3d8dc76d264f87fa2330c5c0dceab4ef27262dc5` (2026-10-07) |
| Git status | 309 entries: 158 modified, 151 untracked, 0 staged (list saved outside the repo: `scratchpad/work/status_at_start.txt`) |
| Tracked diff snapshot | `scratchpad/work/prework_tracked.patch` (16,333 lines), taken before any edit |
| Earlier deployment / security edits | Present (deploy workflow, helper scripts, JWT hardening, docs) |
| Toolchain | JDK 17.0.20, Maven 3.8.7 (offline `~/.m2`), Flutter 3.41.4 / Dart 3.11.1, Docker (local) |
| Safe-without-database checks | `mvn compile`, unit tests with mocks, `flutter analyze`, YAML/shell syntax |
| Own-edit rollback strategy | Before editing any file its pre-edit bytes are copied to `scratchpad/work/backups/<path>`; each edit is recorded as a diff against that copy. No Git restore/stash/reset is used; edits are hunk-level so unrelated user changes stay in place. |

### Database isolation (needed for every DB-backed test)
- A MySQL already listens on `127.0.0.1:3306` (container `mysql`, plus `phpmyadmin` on 8080) and an exited container `kaknnea-paging-test-mysql` exists. **None of them was used or touched.**
- The test suite's own guard (`DisposableTestEndpoint`) refuses ports 3306 and 3310 and requires explicit `TEST_DB_*` variables.
- A **new** container `kaknnea-stage-disposable-033134b8` (local image `mysql:8.0`, no pull) was created: published only on `127.0.0.1:33911`, data on `tmpfs` (nothing persisted), random credentials generated locally into files in the session scratchpad (mode 600, never printed), database `kaknnea_pos_test`, user `stage_test_user`. Port 33911 was verified free first; MySQL reports 8.0.46. All test runs below used these variables only. Cleanup scope: this one container.

## 1. Executive verdict

**Not release-ready as a working tree. Committed HEAD is a reasonable baseline candidate for the deployment-safety layer, but is not itself green.**

- No P0 (data-loss / outage-class) defect was confirmed.
- Committed HEAD compiles stand-alone (verified from a `git archive` export, exit 0) and does not reference any untracked class.
- The working tree adds V152–V160 and large uncommitted feature groups. Its backend suite ran **1,446 tests: 8 failures, 12 errors, 10 skipped** (6 classes). The committed-HEAD suite ran **737 tests: 16 failures, 10 errors, 1 skipped** (7 classes). Of the 6 failing classes in the working tree, 5 are *pre-existing at HEAD* (stale tests / environment); 1 is new (a contradiction inside the uncommitted work).
- Flutter `analyze` has **0 errors** in both the POS app and the mobile app (27 / 20 warnings).
- Real defects/risks found: test code that opens a real SMTP connection, a cost-averaging inconsistency across stores, V160 never run against data, credentials in a tracked tool-settings file (details below).

## 2. Findings (ranked)

Legend — **Confirmed** = observed in code and/or a run in this task; **Risk** = needs runtime proof or a product decision.

### P0
None confirmed.

### P1
| ID | Finding | Evidence | Status |
|---|---|---|---|
| P1-1 | **A test run contacts an external SMTP server.** `PurchasingWorkflowIntegrationTest.purchaseOrder_sendMarksSentAt` calls the real `EmailService`; the mail host defaults to `smtp.gmail.com:587` when `SMTP_HOST` is unset. In this task's own baseline run the suite attempted that connection (`MailAuthenticationException … failed to connect, no password specified?`); no credentials were configured, so nothing was delivered. With real SMTP credentials in the environment the same test would send an email. | `src/main/resources/application.yml:13`; `service/EmailService.java:68-73`; `service/PurchasingWorkflowService.java:355`; test `controller/PurchasingWorkflowIntegrationTest.java:339-369` (no mail mock); baseline log (1 mail exception). | Confirmed. Existing (also fails identically at HEAD). |
| P1-2 | **Tracked tool-settings file contains a plaintext remote-login credential** in 13 allow-rule lines (and it is in Git history). No value is reproduced here. | `.claude/settings.json` lines 28, 31, 33, 34, 36, 37, 40–44, 46 (pattern scan: file:line only). | Confirmed, existing. Rotation/removal is a separate, unauthorised security action. |
| P1-3 | **Release boundary is not separable by file.** 11 untracked classes are referenced by tracked-modified files (e.g. `StoreAccessService` ← InventoryController, InventorySnapshotController, PurchaseService, PurchasingWorkflowService, ShiftService, StockTransferService, ProductionService, ProductConversionService; `QuantityMath`, `InventoryStoreResolver`, `SaleCreditReturn` ← `SaleService`; `DailyFinancialReportService` ← ReportController/ReportService/ReportDtos; `ZReportService` ← `ShiftService`; `UserStoreService` ← `UserController`; `PurchaseOrderLineRepository` ← `PurchasingWorkflowService`). `MAINTENANCE.md` / `CI-CD.md` mix deployment and JWT hunks. | grep of untracked class names in tracked-modified files (this task). | Confirmed. A release layer needs hunk-level splitting. |
| P1-4 | **V160 has never run against data.** The file's own header says "AUTHORED, NEVER EXECUTED". In this task all of V145–V160 applied successfully to an **empty** MySQL 8.0.46 schema (all 16 `flyway_schema_history` rows `success=1`), but no test populates legacy `DECIMAL(18,2)` rows before V160, and no V160 test exists. | `db/migration/V160__widen_fractional_quantity_columns.sql:1-25`; `flyway_schema_history` in the disposable DB; `grep V160 src/test` = none. | Confirmed (gap). |
| P1-5 | **Weighted-average product cost uses the receiving store's on-hand quantity, but `Product.cost` is one global value.** Receiving into a store that holds 0 units discards the cost basis of stock held elsewhere (`(oldCost×0 + newCost×q)/q`). COGS snapshots read `Product.cost`, so P&L can shift when a second store receives goods. | `service/PurchaseService.java:130-134`; `service/PurchasingWorkflowService.java:1389-1391`; `SaleService.snapshotLineCost` comment (global weighted average). | Confirmed by code reading, not run. Needs a product decision (global vs per-store cost) — see Stage 4. |

### P2
| ID | Finding | Evidence | Status |
|---|---|---|---|
| P2-1 | **Stale tests (4 classes, 17 failing tests), pre-existing at HEAD.** `SaleServiceAcceptanceTest` (4): the kitchen-ticket send moved behind a business setting, default off (`SaleService.java:321-327`, commit e64cccb 2026-09-26); the tests expect an unconditional `kitchenTicketService.create`. `CartServiceTest` (1 failure + 10 errors): the service reads carts with `findWithDetailsById` (`CartService.java:68`) while the test stubs `findById`; one test expects `IllegalStateException` but gets `ApiException`. `CreditCollectionServiceTest` (1): payment references are now `PAY-<year>-<id>` (`DocumentNumberUtil.format`), test expects `PAY-00099`. | Baseline logs (working tree and HEAD export) show identical failures. | Confirmed. |
| P2-2 | **New contradiction inside the uncommitted work.** `InventoryP1SafetyIntegrationTest.aSaleWhoseStoreCannotBeResolvedIsRejected_withSeveralStores…` (untracked) expects `POST /api/pos/sales` to return 400 when no store can be resolved; the (also uncommitted) implementation deliberately skips the draft availability check in that case (`SaleService.java:2422, 2465, 3853-3860`), returns 200 and moves no stock. Paying such a sale is still rejected ("Cannot determine which store…", `SaleServiceGuardTest.java:543, 598`). | Working-tree baseline only (the test does not exist at HEAD). | Confirmed. Test and implementation disagree; the implementation is the documented intent (QR/waiter orders have no shift). |
| P2-3 | **Three committed test classes fail at HEAD but pass in the working tree** (`ProductCatalogIntegrationTest` 4, `SettingsControllerIntegrationTest` 2, `CustomerCreditCollectionIntegrationTest` 3 — validation 400 / access-denied). The working tree carries their fixes as uncommitted edits. A "HEAD + deployment layer" release would still fail them. | HEAD-export baseline. | Confirmed. |
| P2-4 | **DB test prerequisite is undocumented**: `SupplierInvoiceNumberConstraintIntegrationTest` (2 errors) queries `performance_schema.data_locks`; the test user needs `SELECT` on `performance_schema`. | Baseline log `BadSqlGrammarException`. Environmental, not a code defect. | Confirmed. |
| P2-5 | **Entity/DB precision mismatch if V160 is excluded.** Six entities already declare `DECIMAL(22,3)/(22,6)` (`DeliveryNoteLine`, `KitchenTicketLine`, `SaleLine`, `StockItem`, `StockMovement`, `InventorySnapshot`) while the committed schema is `(18,2)` until V160. `ddl-auto: none` hides it; fractional entry is switched off, so impact is latent. | `git diff` of the domain classes; `application.yml:30`. | Risk. |
| P2-6 | **Release-day environment dependency.** The JWT hardening makes the backend refuse to start without a valid `JWT_SECRET` (≥32 bytes, not a known placeholder) — deployment environments must already hold one. | `JwtUtil.requireValidSecret`; `application.yml` (`${JWT_SECRET:}`). | Confirmed behavior; production state unknown. |

### P3
- `QuantityMath` Javadoc says "not yet used by any service" but `SaleService` uses it (7 call sites).
- `scripts/e2e-tests.sh:86` posts a literal login payload (contents not reproduced; verify it is demo data).
- Flutter warnings: 27 (POS) / 20 (mobile); no errors.
- Five `@Disabled` tests document future fractional-quantity requirements (HeldTicketSplitMerge, RecurringInvoice, CartQuantityLimit).

## 3. Area-by-area results

| Area | Evidence | Verdict |
|---|---|---|
| **A. Baseline / history** | `323f857` (parent `2ea9fcb`, 150 files, +27,028/−507: financial reporting, COGS, V147–V149) and `3d8dc76` (parent `323f857`, 153 files, +17,152/−578: registers/shifts/X-report, V150–V151; deletes 13 legacy `frontend_flutter_mobile` files). Both are on one linear first-parent chain. HEAD compiles alone (`mvn -o test-compile` on `git archive HEAD`, exit 0). Production's version is not inferred. | HEAD is a reasonable candidate **base**, not a green release. |
| **B. Financial / sales** | Design reviewed: `Sale.completedAt` is set once (`Sale.markCompleted`, `@PrePersist/@PreUpdate stampCompletedAt`, `Sale.java:342-368`); the Daily Report dates sales by `completedAt`, money by `Payment.createdAt`, repayments as a separate ledger (`DailyFinancialReportService` class comment), credit returns in `SaleCreditReturn`. Historical COGS is snapshotted per sale line (`snapshotLineCost`). Passing tests (this run): Daily 74, Financial 85, Refund 34, Payment 67, Netting 9, Credit 72/73 (1 stale). No double-count or repayment-as-income defect was found; **runtime proof beyond those tests was not attempted**. | PASS WITH CONCERNS (P1-5). |
| **C. Shifts** | Tests passing: Shift 106 (11 classes), Register 44, XReport 22, ZReport 39, Concurrency 56 (12 classes). Z reports are written in the same transaction that closes the shift (V152 header). | PASS (evidence = tests). |
| **D. Security / configuration** | JWT startup validation and example-file tests pass (14 tests). Password-reset endpoint no longer returns tokens or reveals accounts (`AuthService`; `AuthServiceResetRequestTest` 4 tests pass). Pattern scan of tracked + untracked files: the only live-looking credentials are in `.claude/settings.json` (P1-2). `.env.prod` / `.env.uat` are not git-ignored (only `.env` is) — existing gap. | PASS WITH CONCERNS. |
| **E. Deployment consistency** | Static review: workflow builds `MenaLeabTest/backend-spring-boot` and `admin-panel-angular`, pushes SHA-tagged GHCR images, deploys exactly `backend admin` with variables; helper has a GHCR guard; `deploy-from-local.sh` passes local references explicitly; docs match. VPS file delivery, GHCR visibility/authentication, rollback, installed helper versions remain unverified. | Consistent in source; not deployable. |
| **F. Tests** | Counts above. Missing: no test for V160 with data; no mail isolation; entity-precision/DB-width test absent. | See Stage 2. |

## 4. Commit-by-commit assessment

| Commit | Assessment |
|---|---|
| `323f857` financial reporting / COGS | Large, well-tested domain addition (migrations V147–V149). Suite shows the related tests passing. The cost-averaging inconsistency (P1-5) lives in code this commit touched (`PurchasingWorkflowService`). |
| `3d8dc76` shift management | Adds registers/devices/X-report and V150–V151. Shift/Register/XReport tests pass. Stale tests it left behind (Cart, SaleServiceAcceptance) predate it. |
| `fix-free-product-branch` HEAD | Self-contained for compile; 737-test suite has 26 failing/error tests, all attributable to stale or environment-dependent tests (see P2-1/2/3, P1-1). |

## 5. Dependency and migration findings (V152–V160)

Applied cleanly to an empty schema in order; none executed against existing databases.

| Migration | Entity/service/test dependents | Prerequisite / risk |
|---|---|---|
| V152 `shift_z_reports`, `z_report_counters` | `ShiftZReport`, `ZReportService/Controller`, `ShiftService` | additive |
| V153 `shifts.pending_z_figures` | `Shift` (+8 lines), `ZReportService` | additive; plain ALTER, no existence guard |
| V154 `sales.completed_at`, `sale_credit_returns` | `Sale`, `SaleCreditReturn`, `SaleRepository`, `DailyFinancialReportService` | backfills all recognised sales (data-touching, long on large tables) |
| V155 unique (date, store, product) on `inventory_snapshots` | `InventorySnapshot*`, `InventoryService` | **fails if duplicates exist** (documented, data-dependent) |
| V156 hybrid count columns | `InventorySnapshot`, `InventoryService` (+270), `StockMovement` | existing rows keep NULLs |
| V157 `user_stores` | `UserStore*`, `StoreAccessService`, controllers, mobile store gate | additive |
| V158 unique (supplier, invoice number) | `SupplierInvoice*` | **stops on existing duplicates** |
| V159 CHECK on invoice number | `SupplierInvoice*`, definition test | MySQL ≥ 8.0.16; table copy with `LOCK=SHARED`; stored-definition compared against the 8.0.46 form |
| V160 widen 13 quantity columns | 6 entities, `QuantityMath`, `SaleService` | **no data test; heavy ALTERs on hot tables** |

## 6. Recommended release inclusions and exclusions (proposal, nothing staged)

**Candidate "deployment-safety layer" on committed HEAD:** workflow (`deploy-prod.yml`, `ci.yml`), `deploy-from-local.sh`, `scripts/deploy-kaknnea-pos`, `docker-compose.prod.yml`, bootstrap/health scripts, the JWT hardening group (`JwtUtil`, `application.yml`, `application-test.properties`, example env files, two JWT tests) and the matching doc hunks. Treat the auth reset containment (`AuthService`) as an optional separate commit.
**Exclude until reviewed:** shift/Z report (V152–V153), daily financial attribution (V154), inventory/purchasing hybrid counts and fractional quantities (V155–V160), store membership (V157), `Purchase`'s legacy-store behavior change, the Flutter feature groups, and all Angular changes.

## 7. Existing versus new risk

- **Existing at HEAD:** P1-1, P1-2, P1-5, P2-1, P2-3, P2-4.
- **New in the working tree:** P1-3 (separation), P1-4 (V160), P2-2, P2-5, P2-6.

## 8. Stage 2 exit criteria (what must be true to leave Stage 2)

1. No test in the suite can open a connection to an external mail server.
2. The five stale/contradictory test classes assert the verified current behavior (no production behavior changed to satisfy a test).
3. Regression guard for (1) exists.
4. All edits recorded with before/after, unrelated dirty hunks preserved.
5. Items needing a product or security decision (P1-2, P1-5, P2-2 acceptance, P2-6) are listed, not guessed.

Files created by this stage: this report only (directory `MenaLeabTest/local-release-reports/`). No source file was modified in Stage 1.
