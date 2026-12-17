# KAKNNEA — Stage 5: Implement and Verify Inventory Fixes

Date: 2026-10-14 · Follows `LOCAL_INVENTORY_STAGE4_AUDIT_REPORT.md`. Nothing was staged, committed, pushed or deployed.

## 1. Final local readiness verdict

**Locally verified for the fixes made here (PASS WITH CONCERNS overall).**
- Backend full suite after Stage 5: **1,475 tests, 0 failures, 0 errors, 6 skipped** (Stage 3 baseline: 1,449 / 0 / 0 / 10 skipped; +26 new tests; 4 previously skipped migration-fixture tests now run).
- The 6 skips are the five intentionally `@Disabled` "future fractional requirement" tests and one in `ApplicationIntegrationTest` (skip condition inside the test).
- No new failure against the Stage 3 results. Flutter code was not changed in this stage, so the Stage 3 Flutter results stand (mobile 327 pass; POS 1,493 pass with the pre-existing failures listed there).
- **Not production readiness**: see §7 and the earlier reports.

## 2. Fixes implemented (priority order)

### Fix 1 (P1, I-1): silent rounding on non-sale quantity entry
**Problem (Stage 4, demonstrated red):** stock-in, adjust, transfer and purchasing lines accepted any number of decimals; MySQL rounded them silently, so a document and the stock ledger could disagree.
**Change:** an exact-or-reject rule, reusing the existing sale-path conventions:
- New `QuantityMath.requireDocumentQuantity(value, label)` — at most 2 decimals, at most 16 integer digits (the `DECIMAL(18,2)` document line), complexity-bounded like its siblings, never rounds, message names the quantity.
- Stock rows/movements (`DECIMAL(22,6)`): `QuantityMath.requireExactStockQuantity` (already in the class) now guards `InventoryService.stockIn`, `adjust` and the physical-count entry.
- Document lines: `StockTransferService.create`; `PurchasingWorkflowService` purchase-order, RFQ, goods-receipt, purchase-return, direct supplier bill and bill-from-PO lines; `PurchaseService.create`.
**Compatibility:** values that were already exact are accepted unchanged (controls: `2.123456` stock-in, `1.25` transfer, `2.25` PO line, `2.5` purchase, `1.234567` count). Only requests with more decimals than the column holds, which were previously stored rounded, now get HTTP 400 with a clear message. No endpoint, DTO or response shape changed.

### Fix 2 (P1, found while implementing): legacy `POST /api/purchases` accepted zero/negative quantities and negative unit cost
**Evidence (red before the fix):** `PurchaseDtos.PurchaseLineRequest` only has `@NotNull`, and `PurchaseService.create` did no positivity check; the other purchasing paths all do. A negative quantity line is later *received* with `newQty = oldQty + line.getQuantity()` (`PurchaseService.java:123-124`) — a stock-out that skips the "insufficient stock" guard and can drive stock negative; a negative unit cost corrupts the weighted-average cost. Four tests returned 200 before the fix (zero qty, negative qty, 3-decimal qty, negative unit cost).
**Change:** the same checks every other purchasing line already has (quantity > 0, ≤2 decimals, unit cost ≥ 0).

### Fix 3 (verification gap I-4): V160 against legacy data
New test `QuantityColumnWidenMigrationIntegrationTest` (§4) — it changes no migration file; V160 was **not edited**.

### Deliberately not changed (decisions required)
| Item | Why deferred | Decision needed |
|---|---|---|
| I-3 weighted-average cost uses the receiving store's on-hand quantity with a global `Product.cost` | changes established costing semantics | global cost weighted by total on-hand across stores, or per-store cost |
| I-6 `Product.cost` `(18,2)` and 2-decimal weighted average | needs a column widening migration and an accounting decision | accepted precision of cost per stock unit |
| I-5 document columns stay `(18,2)` | widening needs a new, separately gated migration (V161+) | whether purchasing/transfer quantities must exceed 2 decimals |
| I-7 Flutter display (`countFmt` shows ≤2 decimals) and client-side scale checks | the fractional-quantity switch is off; UI and API contract should be designed together | UX for fractional units |
| I-8 five `@Disabled` fractional tests (held-ticket split/merge, recurring invoices, cart limit) | unimplemented future requirements | product scope |
| I-9 production-order ratio rounding | needs accounting rules for waste/yield | owner decision |

## 3. Exact files changed in Stage 5

| File | Type | Change |
|---|---|---|
| `backend-spring-boot/src/main/java/com/kaknnea/pos/service/QuantityMath.java` (untracked file) | main | +28 lines: constants + `requireDocumentQuantity` |
| `…/service/InventoryService.java` (modified file) | main | +4 lines (3 calls + comment) in `stockIn`, `adjust`, count entry |
| `…/service/StockTransferService.java` (modified file) | main | +2 lines in `create` |
| `…/service/PurchaseService.java` (modified file) | main | +10 lines in `create` |
| `…/service/PurchasingWorkflowService.java` (modified file) | main | +6 single-line calls at the six document-line sites |
| `…/service/QuantityMathTest.java` (untracked file) | test | +3 test methods |
| `…/controller/InventoryQuantityScaleIntegrationTest.java` | test, **new** | 14 tests |
| `…/controller/QuantityColumnWidenMigrationIntegrationTest.java` | test, **new** | 9 tests |

All edits to existing files are additive hunks (diff against pre-edit copies: `+N −0`), so every pre-existing uncommitted change in those files is preserved. Diffs are in `scratchpad/work/stage5_diffs/`.

## 4. Regression tests added and their results

**`InventoryQuantityScaleIntegrationTest` (14, all pass).** Red-before-fix evidence recorded in `scratchpad/work/logs/stage4_scale_red.log` and `stage5_scale_run1.log`: stock-in with 7 decimals → 200, adjust with 7 decimals → 200, transfer `1.005` → 200, PO line `0.005` → 200, legacy purchase zero / negative quantity / 3 decimals / negative cost → 200. After the fix all are 400 and nothing changes (stock row, movements, transfer/purchase/PO row counts). Controls keep returning 200. The count-entry cases were added after the fix and were **not** observed red (the change was already in place); they are green.

**`QuantityMathTest` +3** (document quantity: accepted forms incl. `1.250`, `125E-2`, widest value; rejection of 3+ decimals; null, too large, over-complex `1E+1000000000`).

**`QuantityColumnWidenMigrationIntegrationTest` (9, all pass)** on a scratch database created and dropped by the test inside the disposable container, built by the real Flyway: V1..V159, then legacy rows, then V160.

| Case | Result |
|---|---|
| Legacy rows survive, strict `sql_mode` | all 13 columns have exactly the approved types; every value identical numerically (including `9999999999999999.99`, a negative movement, NULLs); indexes and foreign keys of the six tables unchanged (row-by-row comparison); history row `success=1` |
| Same, non-strict `sql_mode` | identical result |
| A new 6-decimal value stores exactly after widening | pass |
| One table already widened (resume) | succeeds; all 13 widened; values intact |
| All 13 already widened | no-op, succeeds |
| Mixed table (one column hand-widened), strict **and** non-strict | refused before any DDL; the refusal message names `inventory_snapshots`; every other column still legacy; data unchanged |
| Trigger on `sale_lines` | refused; message mentions the trigger; nothing widened |
| Retry after cause fixed + `flyway repair` | succeeds from a clean state |

This closes several items V160's header called "UNVERIFIED": the abort technique works and its message survives Flyway in strict and non-strict mode, a retry after `repair` starts cleanly, and value/index/foreign-key preservation holds. **Still unverified:** run time and lock behavior at production table sizes, MySQL versions other than 8.0.46 (the compose tag floats), views and other dependent objects, and the `lock_wait_timeout` question the header leaves open.

## 5. Commands and verification outcomes
- Targeted: `mvn -o -B test -Dtest='InventoryQuantityScaleIntegrationTest,QuantityMathTest'` → 50/50; `…,LegacyPurchaseReceiveStoreIntegrationTest` → 55/55; `-Dtest=QuantityColumnWidenMigrationIntegrationTest` → 9/9 (run 1: 8 errors from my fixture ids colliding with seed data; run 2: 2 errors from a trigger-privilege and an FK in my fixture; both fixed in the test, never in the migration).
- Full: `mvn -o -B test` → **1,475 run, 0 failures, 0 errors, 6 skipped** (log `stage5_full_backend.log`).
- Diff review: every Stage 5 diff reviewed immediately after editing (all additive).

## 6. Migration test isolation proof
- Container `kaknnea-stage-disposable-033134b8`, local image `mysql:8.0` (no pull), MySQL 8.0.46, published only on `127.0.0.1:33911`, data on `tmpfs` (2 GB, no volumes or bind mounts), label `kaknnea.stage=disposable`, random credentials generated locally and never printed. `DisposableTestEndpoint` (the repository's own guard) was in force: loopback only, never 3306/3310, explicit non-placeholder credentials.
- The new V160 test calls the same guard, and runs only on scratch databases named `kaknnea_pos_migration_fixture_v160`, which it drops afterwards.
- **Cleanup:** only this container was removed (`docker rm -f`); afterwards `docker ps -a` shows the user's `mysql` (3306), `phpmyadmin` and the exited `kaknnea-paging-test-mysql` exactly as before; the credential files in the session scratchpad were deleted; nothing is listening on 33911.
- No existing database was connected to, and no migration was applied anywhere else.

## 7. Known pre-existing failures and open risks
- Flutter POS: 4 widget tests that fail identically on HEAD (kitchen-send default, settings modules, POS modifier sheet, dining-session bill rate), `item_management_screen_test` (hangs on HEAD too), plus the new, uncommitted `daily_report_test` (missing provider override) and two tool/E2E tests (see Stage 3).
- Product decisions: cost basis and cost precision (I-3, I-6); whether document quantities need more than 2 decimals; Flutter display/validation for fractional units.
- V160 remains inseparable from the SaleService/entity hunks that depend on it, and from V152–V159; none of that can be released piecemeal.
- Everything listed in the Stage 3 report as unverifiable locally (VPS file delivery, registry visibility/login, rollback, credentials exposure, installed script versions, production migration level) is unchanged.

## 8. Confirmation
The fixes touch only the service validation paths listed above and tests. Credit/receivables logic, sale costing, historical receipts and the fractional-quantity switch were not touched; no setting or tax recalculation of history exists in these paths.
