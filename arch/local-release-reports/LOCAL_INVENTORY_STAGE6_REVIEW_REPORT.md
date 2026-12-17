# KAKNNEA — Stage 6: Independent Review of Stage 5

Date: 2026-10-16 · Scope: Spring Boot backend + the POS and mobile Flutter apps (Angular excluded). Stage 5 claims were treated as claims to verify. **Nothing in this report implies production readiness.**

## 1. Verdict

- **Stage 5 was real but incomplete, and it introduced one client regression.** The validators it added are correctly placed (before any mutation, inside `@Transactional` methods, six purchasing sites + stock-in/adjust/count/transfer/legacy purchase all verified). But four other stock-writing entry points were not covered (product conversion, production, product initial stock; delivery notes remain open) and the stricter backend rejects what the Flutter "Receive goods" dialog pre-fills for partial receipts (`0.3 − 0.1 → 0.19999999999999998`).
- **Fixed here, with tests that failed first:** 12 backend and 6 Dart tests added; backend suite **1,487 tests, 0 failures, 0 errors, 6 skipped**.
- **One prior statement was wrong:** Stage 4/5/summary said the fractional-quantity "application switch stays off". The code has no such switch; the sale path accepts up to 3 decimals today (`SaleServiceQuantityTest.java:259` accepts `0.375`, `0.001`). That sentence was inherited from the V160 header and never verified.
- Costing, Flutter display formatting and purchasing/transfer precision policy were **not** touched (decisions A–C below).

## 2. Confirmed defects

| ID | Defect | Evidence (file:line, after edit) | Test | Status |
|---|---|---|---|---|
| S6-1 | **Stage 5 regression (client):** the Receive-goods dialog pre-fills `_fmt(line.openQuantity)` (`frontend-flutter-pos/…/receive_goods_dialog.dart:50, 72`; mobile `:51, 73`), where `openQuantity` was a plain `double` subtraction. Probe: `0.3−0.1 → 0.19999999999999998`, `1.0−0.9 → 0.09999999999999998`. Sent untouched, the stricter backend (`QuantityMath.requireDocumentQuantity`, ≤2 decimals) answers 400; before Stage 5 it was silently rounded. | getter at `inventory_models.dart:369` (POS), `:373` (mobile) | `test/purchase_order_open_quantity_test.dart` in both apps: failed first (`Expected 0.2, Actual 0.19999999999999998`), 3 tests pass now | **Fixed** (`double.parse(open.toStringAsFixed(2))`; the exact difference of two ≤2-decimal values has ≤2 decimals). This is a value fix, not display formatting. |
| S6-2 | **Product conversion not covered:** `ProductConversionService.execute` checked only `> 0`; the target quantity `source × ratio` (any scale) was added to a `DECIMAL(22,6)` row and rounded by the database. | now `ProductConversionService.java:132` (source) and `:155` (computed target) | `InventoryEntryPointScaleIntegrationTest` (`aConversionOfMoreThanSixDecimals…`, `aConversionWhoseResult…`): both red (200) before | **Fixed** |
| S6-3 | **Production: zero/negative planned quantity accepted.** `createOrder` never checked `plannedQuantity` (DTO has only `@NotNull`). A negative plan makes `start` "consume" a negative amount, i.e. **add** ingredient stock. Recipe output/component quantities were also unchecked (zero or negative), and complete/waste quantities were not scale-checked against their `DECIMAL(18,2)` columns. | `ProductionService.java:190-192` (order), `:282` (produced), `:291` (waste), `:393-404` (new `requireValidRecipeQuantities`), called at `:74` (create) and `:409` (update) | `…EntryPointScaleIntegrationTest`: order ≤0 / >2 decimals, complete with 5.005 / waste 0.001, recipes with 0 / negative / >2-decimal quantities — red (200) before | **Fixed** |
| S6-4 | **Initial stock of a new product** accepted any scale (`ProductService.create`, written to a `DECIMAL(22,6)` row). | `ProductService.java:272` | `anInitialStockOfMoreThanSixDecimalsIsRejected_andNoProductIsCreated`: red before | **Fixed** (create only) |
| S6-5 | **Legacy `POST /api/purchases` null cases had no test.** Null quantity / unit cost are rejected by bean validation (`PurchaseDtos.java:15-18` `@NotNull`, `@Valid` at `PurchaseController.java:38`). | — | `aLegacyPurchaseLineWithAMissingQuantityOrUnitCostIsRejected` (`InventoryQuantityScaleIntegrationTest.java:291`) | **Test added**, passes |

**Not defects (checked):** all Stage 5 validator calls run before mutation and inside a transaction (`PurchasingWorkflowService.java:426, 759, 818, 861, 950, 1135` — methods `createGoodsReceipt`, `createPurchaseReturn`, `applyPurchaseOrder`, `applyPurchaseRfq`, `applySupplierInvoice`, `lockAndPlanDirectReceipt`, each under `@Transactional`; `InventoryService.java:64, 92, 258`; `StockTransferService.java:83`; `PurchaseService.java:75`). Limits agree with the schema: stock `(22,6)` ↔ `STOCK_SCALE=6`, 16 integer digits; documents `(18,2)` ↔ `DOCUMENT_SCALE=2`, 16 integer digits; sale `(22,3)` ↔ entry scale 3, 19 integer digits. In the sale path `convertExact` validates the *final* converted quantity (rejects, never rounds).

## 3. Risks and unknowns (not fixed)

1. **Delivery notes (`DeliveryNoteService.java:176-184`)** check `> 0` and `≤ remaining` but not scale (column `(22,3)`). Also the guard test's own header says delivery "still deducts raw sale units without unit conversion" (Phase 64C). Left alone (separate known gap).
2. **Purchasing does no unit conversion:** `PurchasingWorkflowService` adds the ordered/received quantity directly to stock (`applyReceiptToStock`, `:1387-1400`); I found no use of purchase-unit → stock-unit factors. Correct only if users always enter stock units. Needs confirmation.
3. **Product initial stock goes to `resolvePrimaryStore()`** (`ProductService.java:691-698`: store id 1, else the first store) — a first-store fallback of the kind the inventory code otherwise refuses.
4. **Sales report line costs use the *current* product cost**, not the frozen snapshot: `ReportService.java:2076-2078` (`unitCost = line.getProduct().getCost()`; `totalCost = unitCost × quantity`), while the COGS/financial reports use `SaleLine.costPriceAtSale` (`SaleFinancials.java:131`). The sales-report cost column therefore changes when product cost changes. (Input to decision A; not changed.)
5. **Printed receipts show quantity with `toStringAsFixed(0)`** (see decision C): a 0.375 kg line prints `0`, 1.5 prints `2`.
6. **V160 test coverage gaps:** table size/duration, lock behaviour (`lock_wait_timeout` default is one year), MySQL versions other than 8.0.46, dependent views, classification of "other" definitions (NOT NULL/default mismatch), non-strict mode with a trigger.
7. **Only targeted Flutter tests were re-run** (the new file in both apps and every test file importing `inventory_models`: POS 75 pass, mobile 60 pass). The full Flutter suites were not re-run; Stage 3's pre-existing POS failures stand.
8. The scratchpad directory used by Stages 1–5 was emptied between sessions: the backups, logs and diffs that the Stage 2/5 reports point to under `scratchpad/work/…` no longer exist. The edits themselves are in the working tree.
9. Correction: the Stage 1 report said the credential appears in **13** lines of `.claude/settings.json`; a plain count of lines containing `sshpass -p` gives **20** (count only; see D).

## 4. Skipped-test assessment (6 skips = 5 `@Disabled` sites + 1)

| Skip | Decision |
|---|---|
| `CartQuantityLimitTest.java:171` "limit violations answered HTTP 500" | **Hides a real gap.** `CartService` throws `IllegalArgumentException` (`CartService.java:281, 284`) and `GlobalExceptionHandler` has no handler for it, so invalid cart quantities return 500. Valid future requirement. |
| `HeldTicketSplitMergeQuantityTest.java:298` "split does not validate decimal places" | Valid future requirement; small real gap (a 4-decimal split is rounded to 3 by the `(22,3)` column). |
| `RecurringInvoiceServiceQuantityTest.java:173` "parseLines swallows a bad lines_json" | Valid future requirement; real gap (bad template JSON silently generates an invoice with no lines). |
| `RecurringInvoiceServiceQuantityTest.java:201` (create) and `:212` (update) "do not validate quantities" | Valid future requirement; real gap (templates store 0 / negative / over-precise quantities; the sale path rejects them later at generation time, so stock is not corrupted). |
| `ApplicationIntegrationTest.java:14` `@Testcontainers(disabledWithoutDocker = true)` | **Environment skip**, not a requirement: Docker exists on this machine but Testcontainers did not detect it (cause not investigated). The "context loads on an empty MySQL" intent is also covered by every DB-backed integration test. Obsolete-ish; the class also mixes JUnit 4 annotations (`@ClassRule`, `@AfterClass`) into a JUnit 5 test. |

None was enabled, edited or deleted.

## 5. Files changed (exact) and backups

Backups (session scratchpad, taken before editing): `scratchpad/work/backups/` mirroring `MenaLeabTest/…` for `ProductConversionService.java`, `ProductService.java`, `ProductionService.java`, `DeliveryNoteService.java` (backed up, **not edited**), both `inventory_models.dart`, and `InventoryQuantityScaleIntegrationTest.java`.

| File | Change |
|---|---|
| `backend-spring-boot/…/service/ProductConversionService.java` (already modified) | +4 lines |
| `backend-spring-boot/…/service/ProductService.java` (was clean) | +4 lines |
| `backend-spring-boot/…/service/ProductionService.java` (already modified) | +29 lines (incl. new private `requireValidRecipeQuantities`) |
| `frontend-flutter-pos/lib/features/inventory/models/inventory_models.dart` (already modified) | `openQuantity` getter: +5 −1 |
| `frontend_flutter_mobile_app/lib/features/inventory/models/inventory_models.dart` (already modified) | same, +5 −1 |
| `backend-spring-boot/…/controller/InventoryQuantityScaleIntegrationTest.java` (untracked, Stage 5) | +8 lines (null cases) |
| `backend-spring-boot/…/controller/InventoryEntryPointScaleIntegrationTest.java` | **new**, 11 tests |
| `frontend-flutter-pos/test/purchase_order_open_quantity_test.dart` | **new**, 3 tests |
| `frontend_flutter_mobile_app/test/purchase_order_open_quantity_test.dart` | **new**, 3 tests |
| `local-release-reports/LOCAL_INVENTORY_STAGE6_REVIEW_REPORT.md` | this report |

All edits to existing files are additive hunks (diff against the backups: only `+` lines, except the one-line getter replacement). Working tree: 315 → 319 entries; 0 staged; the pre-existing stash is untouched.

## 6. Commands run and actual results

Isolation (needed again because Stage 5's container was removed): a **new** container `kaknnea-stage6-disposable-8f36692b` from the local `mysql:8.0` image (no pull), MySQL 8.0.46, published only on `127.0.0.1:33912` (port verified free first), data on `tmpfs`, no binds, random credentials never printed, `--log-bin-trust-function-creators=1` (so the trigger test can run). The repository's `DisposableTestEndpoint` guard rejects 3306/3310 and requires these explicit variables. It was **removed afterwards**; the user's `mysql`, `phpmyadmin` and `kaknnea-paging-test-mysql` containers were only listed.

| Command | Result |
|---|---|
| `mvn -o -B test -Dtest=InventoryEntryPointScaleIntegrationTest` (before the fixes) | 12 run (one weak test later removed): **7 failures** (all 200 instead of 400) |
| same class + related production/conversion/product/concurrency classes (after) | **48 run, 0 failures** |
| `flutter test test/purchase_order_open_quantity_test.dart` (POS) before the fix | failed (`Expected 0.2, Actual 0.19999999999999998`); after: 3 pass |
| same, mobile app | 3 pass |
| `flutter test` on all test files importing `inventory_models` | POS 75 pass; mobile 60 pass |
| **`mvn -o -B test` (full backend, once)** | **1,487 run, 0 failures, 0 errors, 6 skipped** |

Pre-existing vs new: **no failing test in the backend.** New failures: none. Pre-existing and unchanged: the Flutter POS failures listed in the Stage 3 report (4 widget tests failing on HEAD too, `item_management_screen_test` hang, `daily_report_test`, two E2E/tool tests) — not re-run in this stage.

## 7. Decision brief

### A. Weighted-average cost (global `Product.cost` vs per-store quantity)

**Where cost is computed and stored.** One column, `products.cost DECIMAL(18,2)` (`Product.java:94-95`), one value for all stores. Written by exactly two receive paths plus manual edits: legacy purchase receive (`PurchaseService.java:130-144`) and goods receipt / supplier bill (`PurchasingWorkflowService.applyReceiptToStock`, `:1387-1397`); manual edit/import in `ProductService.java:636` (and `:532` seed). Formula in both receive paths: `(oldCost × previousQty + unitCost × qty) / (previousQty + qty)`, `previousQty` = the **receiving store's** stock row, rounded to 2 decimals (`HALF_UP`).
**How other flows use it.** Transfers (`StockTransferService`), conversions, production, returns and counts do **not** change cost. Reads: sale COGS snapshot `SaleService.snapshotLineCost` → `componentCost` (`:2395`) freezes `Product.cost × stock-unit quantity` into `SaleLine.costPriceAtSale (18,4)`; financial/COGS reports read the snapshot (`SaleFinancials.java:131`); inventory valuation = `Product.cost × store quantity` (`InventoryService.java:143-153, 194-197`, current cost, per store); sales-report line cost uses the current cost (`ReportService.java:2076-2078`, see risk 4).

**Numeric example.** Store A holds 100 units at cost 5.00 (`Product.cost = 5.00`); Store B holds 0. Receive 10 units at 8.00 into B: `(5.00×0 + 8.00×10)/10 = 8.00`. True weighted cost over all 110 units is `(500+80)/110 = 5.27`. Consequences: valuation `110 × 8.00 = 880` instead of `≈ 580` (+300); the next sale of this product from Store A gets COGS 8.00/unit instead of 5.27 (profit understated by 2.73/unit). Single-store installs are unaffected.

| Option | What changes | Historical data and reports |
|---|---|---|
| 1. Keep one global cost, weight by total on-hand across all stores | `previousQty` = sum of the product's stock over stores (two receive paths, one query, no schema change) | Past `costPriceAtSale` snapshots and COGS reports unchanged; only future receipts differ; current valuation will move once after the first receipt |
| 2. Per-store cost (`stock_items.unit_cost`) | new column + migration (V161-style, gated like V160), COGS snapshot and valuation read the store's cost, transfers carry cost | Snapshots unchanged; backfill each store's cost from today's `Product.cost`; largest change |
| 3. Keep as is, document | none | None; error persists for multi-store receipts |

Related and independent of the choice: `Product.cost` and the average are 2-decimal (a cost of $0.0035 per stock unit becomes 0.00), and the sales-report cost column should read the frozen snapshot.

### B. Purchasing / transfer precision

**What Stage 5 + this stage enforce:** stock rows, movements and counts — exact, ≤6 decimals (stock-in, adjust, count, conversion source and converted result, product initial stock); document lines — exact, ≤2 decimals, positive (transfer, PO, RFQ, goods receipt, return, supplier bills, legacy purchase, production plan/produced/waste/recipe). Sale path — exact, ≤3 decimals for entry, final stock quantity ≤6. **What the schema allows:** stock `(22,6)`, sale `(22,3)`, documents `(18,2)`. There is **no per-unit "fractional allowed" or "decimal places" attribute** (`Unit.java:15-46` has none), so "whole-only for whole units" cannot be enforced server-side today.
**Recommended policy** (your suggestion, made concrete): (1) keep exact-or-reject everywhere; (2) add a `decimal_places` (0 for EACH/PACK, 3 for KG/L/…) attribute to `Unit` and have `QuantityMath` take the unit's limit as `maxScale` (default current behavior when unset); (3) widen the document columns to `(22,3)` in a new, separately gated migration so documents can match the 3-decimal sale scale, and only then raise the document limit from 2 to 3; (4) until then keep documents at 2 decimals. Needs your decision on which existing units are fractional.

### C. Flutter fractional display

**Where quantities are formatted today (non-generated code):**
- **Receipts/prints, integer only (`toStringAsFixed(0)`):** POS `receipt_preview_screen.dart:300`, `receipt_paper_view.dart:806, 989, 1029`, `escpos_receipt_builder.dart:304, 326, 340, 407`, `print_service.dart:1370, 1860`; mobile `receipt_paper_view.dart:931, 1155, 1209`, `print_service.dart:1356, 1959`, `escpos_receipt_builder.dart:334, 351, 361, 444`; mobile `top_products_screen.dart:86`. A 0.375 line prints `0`.
- **Seven private `_qty`/`_fmt`/`qtyText` helpers with different rules:** `cogs_report_screen.dart:150` (int or 2 dp), `inventory_report_pdfs.dart:13` (2 dp, trims zeros), `daily_purchases_screen.dart:165` (int or raw `toString`), `inventory_summary_screen.dart:127` (int or 2 dp), `receive_goods_dialog.dart:65` (int or raw `toString`), `payment_screen.dart:3533` (int or raw `toString`), mobile `bill_detail_page.dart:256` (int or raw `toString`); plus `countFmt` (`inventory_count_format.dart:9`, differs between the two apps).
- **Inline `x == trunc ? 0 : 2` patterns** in `stock_adjustments_screen`, `inventory_history_screen`, `inventory_valuation_screen`, `productions_screen`, `purchase_orders_screen`, `transfer_orders_screen` (both apps).
- **Reports always 2 dp** via `_fmtNum` (`stock_movement_screen.dart:269`, `sales_report_screen.dart:490`, and six more).
- **Raw `$quantity` interpolation:** POS cart (`cart_items_list.dart:453, 546`, `payment_screen.dart:2166`), mobile cart (`cart_page.dart:491, 505`) and mobile `productions_screen.dart:517-521, 802` (shows floating-point noise if any).
**Inconsistencies:** receipts hide fractions; `toString()` helpers can show `0.19999999999999998`; 2-dp helpers hide 3–6 decimals; reports show `1.00` for a whole number.
**Proposal:** one helper `formatQuantity(double v, {int maxDecimals = 3})` per app (`core/utils/quantity_format.dart`): `toStringAsFixed(maxDecimals)`, strip trailing zeros and a dangling dot, normalise `-0` to `0` → `1`, `1.25`, `1.375`, `0.2` (from `0.19999999999999998`). It would be used only in `Text`/PDF/print output and never touches stored or serialized values. Receipts and all `_qty`/`_fmt` helpers would switch to it; stock detail screens could pass `maxDecimals: 6`.

### D. Credential (not displayed)

Still present: `.claude/settings.json` is **tracked**, identical to HEAD, not ignored, and **20 lines** contain `sshpass -p`. One commit in history introduced them, and **14 branches (including remote-tracking refs) contain it**, which suggests it was pushed (not verified). `docs/INCIDENT_REPORT_2026-06-07.md` still has **one** stray line of the shape "code fence + digits" — the fragment noted earlier (count only).
**Separate actions, each needing your approval:** (1) rotate/replace the server login credential at the server (outside this repository); (2) stop tracking the file (`git rm --cached`) and ignore it, or replace the allow-rules with a pattern that carries no secret; (3) delete the stray fragment in the incident report; (4) decide on history cleanup for the commit and all 14 branches (rewriting shared history is its own decision) and check the remote/hosting for copies; (5) check the server logs for use of the credential. Rotation comes first.

## 8. Safety confirmation
No commit, staging, stash, reset, clean, checkout, rebase, pull, fetch or push; the existing stash is untouched. No production, VPS, registry or remote access. No existing database touched: all DB-backed tests ran on the new disposable container described above, which was removed. No credential printed (only counts); no credential rotated. **No process was killed** — no `kill`/`pkill` was used in this stage. The five earlier reports were not modified. Docker commands used: list/inspect, run/remove of the one disposable container.
