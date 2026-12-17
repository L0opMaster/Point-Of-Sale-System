# Stage 7 report — local inventory work (credentials, display, cost, precision, Testcontainers)

Date: 2026-10-16. Local only. **Not a statement of production readiness** (see "Remaining release blockers").

## Verdict

Steps 1–5 and 7 are done and verified by test output. Step 6 (precision / `allowsFraction`) is done on the backend and in the
Flutter *model + unit form*, with V161 and V162 proven against legacy data in a disposable MySQL 8.0 container; the Flutter
quantity *input* restriction (max 3 decimals while typing) was **not** implemented (see "Skipped"). Full backend suite after
the last change: **1552 tests, 0 failures, 0 errors, 0 skipped** (BUILD SUCCESS, 9:36 min). Mobile Flutter: **344 pass, 0
fail**. POS Flutter: **1509 pass, 6 fail** (all six in the known pre-existing set, none quantity-related) with two files
excluded because they hang (known pre-existing).

## Safety confirmation

- No production/VPS contact, no deploy, no push, no `git add/commit/stash/reset/rm`, stash untouched (`git stash list` = 1 entry before and after).
- `git status --porcelain | wc -l`: 401 now (the starting figure was recorded by the prompt as "around 319"; the difference is the work of Stages 5–7 in this dirty tree; nothing was staged).
- Database: only a fresh disposable MySQL 8.0 container (`kaknnea-stage7-disposable-092e00cd`, loopback port 33913, tmpfs, no bind mounts, random credentials, local image, no pull). **Removed at the end**, env files deleted. The user's `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched (`docker ps -a` after: all three present, unchanged).
- Testcontainers (step 7) was run with `TESTCONTAINERS_RYUK_DISABLED=true` so it would not pull the Ryuk image; it used the local `mysql:8.0` image and left no container behind.
- No process was killed except my own hung `flutter test` run (POS suite, started by me; PIDs checked by start time).
- **Disclosure:** during step 1 the plaintext SSH password from `.claude/settings.json` was once displayed in a tool output (my masking pattern missed an unquoted value). It was not repeated, not written to any file or report, and a scan of the working tree for it finds 0 files. Treat it as exposed in this session's transcript in addition to git history — your rotation (decision D) covers it.

## Per-step results

### 1. Credential cleanup (local files only) — done
- `.claude/settings.json`: 20 allow entries containing `sshpass` removed (52 → 32 entries); JSON valid.
- `docs/INCIDENT_REPORT_2026-06-07.md`: stray fragment on the closing fence (line 135) replaced by a plain fence.
- `.gitignore`: added `.claude/settings.local.json`.
- Verified: working tree has 0 files with the secret value; no tracked file contains `sshpass -p <literal>` (`deploy-from-local.sh` uses `sshpass -p "$SSH_PASS"`, a variable).
- **Command for you (not run):** `git rm --cached .claude/settings.json` — only if you want the file untracked; note it is *tracked and modified*, and **history still contains the credential** (rewrite/rotation are yours).
- Observation: the remaining allow-list still has `Bash(git add:*)`, `git commit`, `git reset`, `git rm`, dev `mysql -u kaknnea -pkaknnea …` defaults and a key-based `ssh -o BatchMode=yes root@<ip>` rule. Worth a review.

### 2. Receipt/display (C) — done
- One helper `formatQuantity(num, {maxDecimals = 3})` in `lib/core/utils/quantity_format.dart` in **both** apps (max 3 dp, trailing zeros trimmed, NaN/∞ → "-", "-0" → "0", ≥1e21 without exponent). Display only; no serialized value changes.
- Receipt qty `toStringAsFixed(0)` (which printed 1.5 as "2") fixed in POS + mobile receipt preview/paper/ESC-POS/print service; ~48 files' local formatters replaced.
- Tests: `quantity_format_test.dart` (9) and `receipt_quantity_text_test.dart` (3) in each app; the receipt tests were red before the fix.
- One existing mobile test expected `-0.50` and now expects `-0.5` (intended consequence of trimming); `inventory_count_state_test.dart:772`.

### 3. Sale-time cost in reports — done
- `ReportService` (~line 2076) uses `SaleLine.costPriceAtSale` when present; legacy lines without a snapshot fall back to the current product cost. Test `SalesReportSaleTimeCostIntegrationTest` (2): red first (99 vs 40), green after.

### 4. Weighted-average cost (A) — done
- `WeightedAverageCost.fold`, weight = total on-hand over **all** stores read *before* the receipt, as a locking (current) read; negative/null stock counts as 0; forward-only, transfers never touch cost.
- Case from the review: $5.00 × 100 + 10 @ $8.00 into an empty store → **5.27** (test passes). Also 150-on-hand → 5.19, single store, zero stock, negative stock, transfer, goods-receipt path: `WeightedAverageCostIntegrationTest` (7) + `WeightedAverageCostTest` (7).
- **Regression found by the full suite and fixed:** the first full run had 4 failures (`GoodsReceiptConcurrencyIntegrationTest` ×2, `SupplierBillReceivingConcurrencyIntegrationTest` ×2, e.g. cost 2.67 vs 3.34) — under concurrency the second receipt folded in a *stale* product cost. Fix: `ProductRepository.findCostForUpdate` (scalar, `PESSIMISTIC_WRITE`) used by `PurchaseService.receive` and `PurchasingWorkflowService.applyReceiptToStock`. Both classes green (6/6, 7/7), and the second full run is clean. (No file backup was taken of `ProductRepository.java` before this one small addition.)

### 5. Bugs behind disabled tests — done
- `RecurringInvoiceService`: invalid/blank/unreadable/empty `lines_json` now fails with a clear `ApiException` and never invoices with no lines; lines validated (product required, quantity via `QuantityMath`) on create, update and generation. 3 parameterized tests enabled: red 19 failures before, 27/27 green after.
- Cart limits: new `CartValidationException` (extends `IllegalArgumentException`) → HTTP 400 `{"message": …}` in `GlobalExceptionHandler`; `CartQuantityLimitTest` enabled; `CartLimitHttpIntegrationTest` (3).
- Held-ticket split decimal test enabled (see step 6). **No `@Disabled` remains in the backend tests**; stale javadocs that said otherwise were updated. `ApplicationIntegrationTest` is no longer skipped (step 7).

### 6. Precision (B) — mostly done
Plan as implemented:
- **Policy:** user-entered quantities ≤ 3 decimals; stored stock keeps 6; document quantity columns widened to `DECIMAL(22,3)`.
- **V161** (`V161__widen_document_quantity_columns.sql`): 16 columns in 12 tables (production_recipes.output_quantity, production_recipe_lines.component_quantity, product_bundle_components.component_quantity, purchase_rfq_lines.requested_quantity, production_orders planned/produced/waste, production_order_lines planned/consumed, supplier_invoice_lines.quantity, purchase_return_lines.quantity, goods_receipt_lines.received_quantity, purchase_order_lines ordered/received, stock_transfer_lines.quantity, purchase_lines.quantity), V160-style safety model.
- **V162** (`V162__units_allows_fraction.sql`): `units.allows_fraction BOOLEAN NOT NULL DEFAULT TRUE`; existing units with `base_unit_group = COUNT` (any case) become **whole-only**, all others keep fractions. Re-runnable; a re-run never overwrites an administrator's value. New units default to `!COUNT`.
- **API:** `UnitRequest.allowsFraction` (optional) / `UnitResponse.allowsFraction`. **Enforcement** (`QuantityMath.requireUnitQuantity` / `requireStockMovementQuantity`, `ProductUnitRules`): stock-in/adjust/count, transfers, purchases/PO/RFQ/invoice/GRN/returns, production (orders, recipes), conversions, initial stock, sale lines (follow the SALE unit; stock movements follow the STOCK unit; a product with no unit has no rule), held-ticket split (same rule).
- **Flutter:** `Unit.allowsFraction` parsed in both apps (default true for older servers); "Allows fractions" switch added to the unit form in both apps (omitted for a new unit unless touched, so the server's group default applies). `unit_allows_fraction_test.dart` (2 per app).
- **Tests:** `UnitFractionRuleIntegrationTest` (13), `QuantityMathTest` (40), `InventoryQuantityScaleIntegrationTest`/`InventoryEntryPointScaleIntegrationTest` updated to the 3-dp policy (acceptance controls moved from EACH to KG, because EACH is whole-only after V162).
- **V161 legacy-data test** `DocumentQuantityWidenMigrationIntegrationTest` (10 tests, 10 pass, none skipped): values preserved (incl. the widest legacy value and default-zero columns), exact 16 target types, indexes/FKs unchanged, strict and non-strict `sql_mode`, 3-dp value stored exactly afterwards, resume of a half-widened schema, no-op on a widened schema, mixed-table and trigger refusals before anything is widened, retry after `flyway repair`.
- **V162 legacy-data test** `UnitsAllowsFractionMigrationIntegrationTest` (1, passes): legacy `count`/`WEIGHT`/custom units get the right flag, no row lost, re-run keeps an administrator's change.
- **Coupling:** V161 and V162 join the coupled block **V152–V162**; none of them (nor the code reading the flag) may go to production alone.

### 7. Testcontainers — fixed
- Root cause (read from the Testcontainers log): `BadRequestException … client version 1.32 is too old. Minimum supported API version is 1.40` — docker-java in Testcontainers 1.19.x defaults to API 1.32, the local Docker engine (API 1.56) refuses it, so Testcontainers reported "no Docker" and `disabledWithoutDocker=true` silently skipped the test. Socket permissions and `DOCKER_HOST` were fine (user is in the `docker` group).
- Fix without system changes: `pom.xml` surefire `systemPropertyVariables` → `api.version=1.44` (backup in scratchpad). `ApplicationIntegrationTest` now runs: Flyway V1…V162 on a fresh `mysql:8.0` container and the context loads (1 test, 0 skipped, ~73 s).
- Locally, with no network, also set `TESTCONTAINERS_RYUK_DISABLED=true` (otherwise Testcontainers tries to pull the Ryuk image). No system command needed.

## Files changed this stage

Backups of originals are under the session scratchpad (`…/scratchpad/work/backups/`, mirrors the repo layout; the `.claude/settings.json` backup contains the old rules including the credential, mode 600 — delete it when you are done).

New: `V161…sql`, `V162…sql`, `WeightedAverageCost`, `ProductUnitRules`, `CartValidationException`, `QuantityMath` (new file in this tree), tests `WeightedAverageCostTest`, `QuantityMathTest`, `WeightedAverageCostIntegrationTest`, `SalesReportSaleTimeCostIntegrationTest`, `CartLimitHttpIntegrationTest`, `UnitFractionRuleIntegrationTest`, `DocumentQuantityWidenMigrationIntegrationTest`, `UnitsAllowsFractionMigrationIntegrationTest`; Flutter `quantity_format.dart` + 3 test files in each app.

Modified (backend): `pom.xml`; `ReportService`; `RecurringInvoiceService`; `CartService`; `CartItem`; `GlobalExceptionHandler`; `StockItemRepository`; `ProductRepository`; `PurchaseService`; `PurchasingWorkflowService`; `InventoryService`; `StockTransferService`; `SaleService`; `ProductionService`; `ProductConversionService`; `ProductService`; `HeldTicketService`; `DeliveryNoteService`; `UnitService`; `Unit`; `UnitDtos`; 12 entities (precision annotations). Modified tests: `CartQuantityLimitTest`, `HeldTicketSplitMergeQuantityTest`, `RecurringInvoiceServiceQuantityTest`, `InventoryQuantityScaleIntegrationTest`, `InventoryEntryPointScaleIntegrationTest`.
Modified (Flutter, both apps): ~48 files switched to `formatQuantity`; `unit_models.dart`; `unit_management_screen.dart`; mobile `inventory_count_state_test.dart`.
Other: `.claude/settings.json`, `.gitignore`, `docs/INCIDENT_REPORT_2026-06-07.md`.

## Commands and real counts

| Run | Result |
|---|---|
| `mvn -o -B test` (full, run 1, before the fix) | 1552 run, **4 failures** (the stale-cost concurrency tests above) |
| `mvn -o -B test` (full, run 2, after the fix, disposable DB env) | **1552 run, 0 failures, 0 errors, 0 skipped**, 9:36 min |
| `DocumentQuantityWidenMigrationIntegrationTest` | 10/10 |
| `UnitsAllowsFractionMigrationIntegrationTest` | 1/1 |
| `ApplicationIntegrationTest` (Testcontainers) | 1/1, not skipped |
| `flutter test --no-pub` mobile app | **344 pass, 0 fail** |
| `flutter test --no-pub` POS (all files except the two hangers) | **1509 pass, 6 fail** |

POS failures (all pre-existing, none related to this stage; reasons seen in the log are a date-dependent "Business Day", a missing "Exchange rate" text, a missing `ProductModifierSheet`, a "Bad state: No element", and kitchen-toggle/live-backend tests): `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test`, `settings_modules_screen_test`. Excluded because they hang/fail to load (pre-existing): `item_management_screen_test`, `tools/render_receipt_png_test`. The only test affected by this stage was the one mobile expectation changed in step 2.

## Skipped / not done, and why

- **Flutter quantity input formatter (max 3 decimals while typing):** not implemented. The backend rejects >3 decimals with a clear error and the display helper is in place, but the inventory forms do not yet stop the user at 3 digits. Left for a follow-up so it can be done with the forms' own tests.
- **POS cart quantity is `int`:** a fractional sale from the POS UI is impossible today regardless of the unit flag (the backend accepts it per unit). See question 1.
- The new "Allows fractions" labels are plain English strings, not in the ARB/l10n files (no Khmer text). To do with the next l10n pass.

## Decisions I did not make (questions)

1. Should the POS cart support fractional quantities for KG/L units (it is `int` today)? Changing it touches cart, totals, receipts and the offline/queue formats.
2. V162 makes every existing COUNT-group unit whole-only. Any existing sale/stock flow that used fractions of such a unit is now rejected. Confirm that default (or tell me which units to exempt) before it goes anywhere near real data.
3. Keep `api.version=1.44` in `pom.xml` permanently, or pin Testcontainers to a newer version instead (needs the artifacts, not available offline here)?
4. Should `git rm --cached .claude/settings.json` be run (your command, above), and do you want the remaining `git add/commit/reset/rm` allow-rules removed from that file?

## Remaining release blockers (unchanged by this stage)

- V152–V162 are one coupled block; the production-data checks (V159 invoice-number CHECK, DECIMAL(18,2)→(22,3)/(22,6) widening on real tables, lock/copy time) have not been run on a production-sized copy.
- VPS/GHCR/rollback procedure, credential history rewrite and server key migration (decision D, yours) are outside this work and still open.
- Printer/physical-device verification of the receipt and Z-report output is still outstanding; Angular and the pre-existing POS Flutter failures above are unaddressed.
- Nothing is staged or committed; the working tree is large (401 entries) and needs a deliberate, reviewed commit plan.
