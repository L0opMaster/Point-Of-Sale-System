# Stage 8 report — local fixes, Flutter quantity inputs, release preparation

Date: 2026-10-16. Local work only. **This is not a statement of production readiness.** Production's database version, the release
commit, the VPS/GHCR procedures, a rehearsal on production-sized data and a physical printer test are all still open (see
`MenaLeabTest/release-prep/OPEN_ITEMS_FOR_HUMAN.md`).

## Verdict

- **Part 1 (local fixes):** items 1–6 done and verified by test output; item 7 answered (one hang is a code defect that I report and
  did not fix as instructed, the other is a headless-environment limitation). One real bug was found and fixed on the way
  (purchase-order open quantity rounded to 2 decimals after V161 widened it to 3).
- **Part 2 (release preparation):** the four files exist in `MenaLeabTest/release-prep/`. The read-only preflight was **verified against
  a legacy (V151) schema on a disposable MySQL 8.0.46**: it is SELECT-only, changes nothing, reports no BLOCKER on clean legacy data, and
  every BLOCKER it defines is a condition the real migration really refuses. It was **not** run against any real database.
- **Final suites:** backend **1569 run, 0 failures, 0 errors, 0 skipped**; mobile Flutter **378 pass, 0 fail**; POS Flutter **1543 pass, 6 fail** (the same six
  pre-existing failures as before, none new), with one file excluded because of a code defect and one because it cannot run headless.
- **Release status: NOT ready.** Reasons are listed in `RELEASE_PLAN.md` section 6 and in the open items.

## Safety confirmation

- No production/VPS contact, no deploy, no push, no `git add/commit/reset/rm/stash/checkout/clean`, no history rewrite. The stash is untouched.
- Start: `git status --porcelain | wc -l` = **401**; `git stash list` = 1 entry (`stash@{0}: On vatanak-deploy: wip: table-release fix + local ide/pom edits`).
  End: see "Git status" below; the stash is **unchanged: 1 entry, same message** (checked through `.git/logs/refs/stash`: `git stash list` is now denied by the new rule, which is the rule working).
- **Database:** only a fresh disposable MySQL 8.0 container, `kaknnea-stage8-disposable-545206b5`: bound to `127.0.0.1` on a random port (not 3306/3310), no bind
  mounts (tmpfs), random credentials stored only in a mode-600 file in the scratchpad, local image, no pull. Isolation was shown (port
  binding, mounts, tmpfs) before use. The user's `mysql`, `phpmyadmin` and `kaknnea-paging-test-mysql` containers were not touched.
  The container and its credential file are removed at the end (see below). The container's root and user passwords were passed to
  `docker exec` on the command line of this local machine (visible in a local process list while they ran); they were never printed or
  written anywhere but that file, and they belong to a throw-away database.
- No process was killed except my own `flutter test` runs that ended on their own `timeout`. No foreign process was touched.
- **Credentials disclosure (one slip):** my first look at `.claude/settings.json` ran `head` with a mask that only covered `sshpass`.
  It printed, in tool output, the **development-default database login (`kaknnea` / `kaknnea`) from the remaining `mysql` allow rules**
  and a **server IP address** from a key-based `ssh` allow rule. No production password was shown (the Stage 7 cleanup had removed the
  `sshpass` rules). Treat the dev default as exposed in this transcript; make sure production does not use it. From then on I used `-l` /
  `-c` only.
- **Still on disk:** the Stage 7 backup of `.claude/settings.json` that **still contains the old `sshpass` credential** is at
  `/tmp/claude-1000/-home-luffy-KAKNNEA-home-pril-kaknneapos/b9edd9d3-e93c-4517-bb51-7249eab34a82/scratchpad/work/backups/.claude/settings.json`
  (found with `grep -l`, contents not read). It belongs to another session's scratchpad, so I did not delete it. Your call:
  `shred -u` on that path.
- Angular was not touched.

## Decisions applied

| Decision | Applied how |
|---|---|
| POS cart stays integer | no cart change; the smoke item "receipt with 1.5 kg" therefore creates its line through the API (question C4 in the open items) |
| V162: COUNT units whole-only, **new input only**; existing fractional rows still load/display/report | item 5: tested end to end (4 tests); preflight P08/P09 count what would flip and what fractional data exists |
| Keep `api.version=1.44` | `pom.xml` untouched |
| `.claude/settings.json` stays tracked; remove `git add/commit/reset/rm` allows; add denies | done, see "Part 0" |

## Part 0 — `.claude/settings.json`

Backup first (`scratchpad/backups/settings.json`, mode 600, contains the dev-default rules above). Allow rules 32 → 28 (removed
`git rm`, `git add`, `git reset`, `git commit -m`). Added `deny`: `git push`, `git reset --hard`, `git clean`, `git checkout --`,
`git stash`, `git rebase`, `git pull`, `git fetch` (each as `Bash(git … :*)`). JSON validated. The remaining allow list still holds the
old `mysql -u kaknnea -pkaknnea …` rules and a key-based `ssh root@<ip>` rule: worth a review (open items B4).

## Part 1 — results per item

### 1. Git status jump (319 → 401)

There is no earlier listing on disk, so this is **derived from file timestamps** against the Stage 5/6/7 report times, not from a diff of
two listings.

- Two different counts exist: `git status --porcelain` collapses an untracked directory into one entry (401 at the start of this stage),
  `git status --porcelain -uall` lists every file (**409** at the start). Part of any confusion about the number is this.
- By when each of the 409 entries was last changed: **271** at or before the Stage 5 report (151 new + 120 modified); 2 new between
  Stage 5 and 6; **105 between Stage 6 and the Stage 7 report (31 new files + 74 modified tracked files)**; 1 modified later; and 30
  touched after this stage started (these are Stage 8's own edits and new files).
- The Stage 7 change (319 → 401 = +82) is therefore explained as about **31 new untracked files** (`quantity_format.dart` ×2 and their 6
  test files, V161/V162, `WeightedAverageCost`, `ProductUnitRules`, `CartValidationException`, `QuantityMath`, the new backend tests, …) plus
  about **51 tracked files modified for the first time** (the ~48 Flutter files that switched to `formatQuantity`, `pom.xml`, the entities
  and services). 31 + 51 = 82. The 51 is inferred (74 modified in the window minus those that were already modified before it); it cannot be
  proved without the earlier listing.
- **Categories of the 409 entries at the start of Stage 8:** source modified 161 / new 46; tests modified 31 / new 121; migrations new 11
  (V152–V162); config, scripts, workflow, env examples modified 22; docs modified 9 / new 8 (the reports). **No build artifacts and no
  logs appear in the status**: they are already ignored (`target/`, `build/`, `.dart_tool/`, Flutter ephemeral files, `local.properties`).
- **Proposed `.gitignore` additions** (proposal only, nothing edited): `*.bak`; `.env.prod`, `.env.uat`, `.env.qrmenu`, `.env.local`
  (none is ignored today; `git check-ignore` confirms); `**/playwright-report/`; `**/test-results/`.
- **Files that look accidental** (nothing deleted): tracked `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/EstimateController.java.bak`;
  tracked `.DS_Store`; tracked `admin-panel-angular/playwright-report/index.html` and `test-results/.last-run.json` (test artifacts);
  tracked Eclipse files (`.classpath` — also modified, 6 lines removed —, `.project`, 4 files in `.settings/`) although `.classpath`, `.project`,
  `.settings/` and `.DS_Store` are **already in `.gitignore`** (an ignore rule does not untrack: `git rm --cached` would, your call);
  modified `.vscode/settings.json` adds a `cmake.sourceDirectory` with an absolute `/home/luffy/…` path (a local setting).

### 2. `formatQuantity` replacements — money kept as money

Audited all **80** call sites and the **40** diff hunks where an old number formatter was replaced. Every argument is a quantity
(`qty`, `quantity`, `plannedQuantity`, …). Money still goes through `receipt.fmt(...)`, `formatAmount(...)`, `fmt(line.lineTotal)`; the
receipt rows print `${formatQuantity(l.qty)} x ${receipt.fmt(l.unitPrice)}`. The report screens' `_fmtNum(double v)` helpers (which used to be
`toStringAsFixed(2)`) are only ever called with quantities (checked every call site in both apps); revenue uses `formatAmount`.
`sales_by_item_screen` picks `formatAmount` for the revenue chart and `_fmtNum` otherwise. **No money value was switched by mistake; nothing
had to be reverted.** The changed mobile test (`-0.50` → `-0.5`, `inventory_count_state_test.dart:772`) is a stock variance, not money.

### 3. Flutter quantity inputs (both apps)

- New shared helper `lib/core/utils/quantity_input.dart` in each app (identical): `checkQuantityText` (the backend's rules: required, at most
  3 decimals with trailing zeros ignored, whole-only when the unit does not allow fractions, optional sign, positive, ≤ 19 integer digits),
  `quantityInputFormatters` (refuses an edit that would break the rule, so a 4th decimal or a decimal point for a whole-only unit cannot be
  typed or pasted), `validateQuantityField`, `quantityIssueMessage` (localized).
- **Where the rule comes from:** the product's unit. The backend `ProductResponse` now carries `stockUnitAllowsFraction` and
  `saleUnitAllowsFraction` (false only for a product whose unit is whole-only; no unit = fractions allowed, like `ProductUnitRules`); both
  apps parse them (default true for an older server).
- **Forms wired (both apps):** transfer order, purchase order (lines), receive goods (per PO line, via the product ids the screen passes),
  stock adjustment (signed), inventory count, recipe (output + components), production (planned; produced; waste, by the recipe's output
  product), daily purchase (3 decimals; its column is `DECIMAL(15,3)`). **Not touched on purpose:** price, cost, tax rate and discount fields
  (money), and the item form's initial stock (it is parsed with `int.tryParse`, whole-only already). Forms that used to **silently skip** a
  line with a bad quantity (transfer, purchase order, recipe) now stop with a message naming the product.
- **Widget tests** (both apps): `quantity_input_test.dart` (11, the rules and the formatter), `quantity_input_forms_test.dart` (6: receive
  goods, daily purchase, transfer), `quantity_input_purchase_order_test.dart` (3), `quantity_input_counts_test.dart` (2),
  `quantity_input_adjustments_test.dart` (3), `quantity_l10n_test.dart` (8). Each form test covers: a whole-only product takes no decimal point,
  a fractional product accepts 1.125 and refuses a 4th decimal and the value reaches the service/backend exactly, and a stale 1.5 after
  switching to a whole-only product is refused on Save with nothing sent. A mutation check on the transfer form (formatter and Save check
  disabled) made all three of its tests fail; restored, they pass.
- **Not covered by widget tests** (wired, analyzer-clean, rules unit-tested): the recipe form and the production dialogs (planned/produced/waste).
- **Bug found and fixed on the way (test first, red then green):** `PurchaseOrderLine.openQuantity` rounded the remaining quantity to **2**
  decimals, so a line ordered at 1.125 showed 1.13 open after V161 (more than ordered). Now 3. Test cases added to the existing
  `purchase_order_open_quantity_test.dart` (both apps).

### 4. l10n

The "Allows fractions" title and hint (previously hard-coded English in both unit forms) and five new quantity error messages =
**7 new keys** ("required" reuses the existing `commonRequired`) in `app_en.arb` and `app_km.arb` of both apps, generated files regenerated with `flutter gen-l10n`
(English and Khmer; those are the only supported locales). A pattern sweep of the whole Flutter diff and of the new untracked files (both apps) found **no other hard-coded English
UI string** added. `quantity_l10n_test.dart` checks every key exists, is non-empty and differs between English and Khmer. **The Khmer text
was drafted by me, not by a native speaker: please have it reviewed** (open items B2).

### 5. V162 backward compatibility (existing fractional rows)

`UnitFractionLegacyRowsIntegrationTest` (4 tests, run on the disposable DB). The legacy state is built the realistic way: a COUNT-group
unit that still allows fractions, stock-in 6.75 and a paid cash sale of 1.5 (5.25 on hand) written through the real API, then the unit is
switched to whole-only. Then: the stock list, the inventory catalog (stock 5.25), the movements list, **sales-by-item** (quantity sold
1.5), **inventory valuation** (5.25), the **stock-movements report** (6.75) all load and show the real fractions; only new fractional
writes are refused (stock-in 0.5, adjust −0.5, sale 0.5 → 400, nothing changes) while whole writes still work with the fractional remainder
untouched; and the product API reports `stockUnitAllowsFraction` / `saleUnitAllowsFraction` as `false` after the switch and `true` before.
A second proof is in the preflight test: a fractional stock row in an EACH product survives V160–V162 unchanged while EACH becomes
whole-only.

### 6. Weighted-average cost locking — which kind

**Pessimistic locking, not a reload and not a version check.** In `PurchaseService.receive` and `PurchasingWorkflowService`'s receipt
path: (1) the **product row** is locked `PESSIMISTIC_WRITE` (`findByIdForUpdate`), which serializes every receipt (and every other stock
writer: sale, stock-in, adjust, transfer, conversion, production) of that product; (2) the product's stock rows are read under
`PESSIMISTIC_READ` (`totalOnHandLocked`); (3) the **current cost is read as a scalar under the same lock** (`findCostForUpdate`,
`PESSIMISTIC_WRITE`), on purpose not an entity query: an entity could be the instance loaded before the wait, and a plain read in REPEATABLE
READ uses the transaction's snapshot. Lock order is consistent everywhere (product row first, then stock rows; purchase lines are sorted by
product id), so I found no deadlock-prone path. `Product` has no `@Version` (only `StockItem` has one). The concurrency classes
(`GoodsReceiptConcurrencyIntegrationTest`, `SupplierBillReceivingConcurrencyIntegrationTest`, `ConversionAndPurchaseConcurrencyIntegrationTest`, …)
are part of the final backend run. **One gap:** product create/update and the bulk import write `cost` through `ProductService.apply(...)`
with **no lock and no "cost unchanged" check**, so a product edit saved from a form opened before a receipt can overwrite the new weighted
cost (open items C3). Not changed.

### 7. The two hanging POS test files

- **`item_management_screen_test.dart` — code defect, reported not fixed.** The hang is the second test ("displays error"), not the file's
  setup. `ItemManagementScreen` loads with `while (hasMore) await loadMore()` (`item_management_screen.dart:85`). On a failed fetch
  `ProductNotifier.loadProducts` leaves `hasMore = true` and `loadMore`'s `catch` only clears `isLoadingMore`, so the loop re-requests
  **immediately and forever** (a request storm against a failing backend in production, a hang in tests; my 180 s `timeout` ended the run).
  The other four tests of the file run in seconds: one passes and **three are stale** (they expect the old product dialog; the screen is now
  the full-screen `ProductFormScreen`). Suggested fix in the open items (C1).
- **`tools/render_receipt_png_test.dart` — not fixable as a test.** It is a developer tool: `ReceiptBitmapRenderer.renderImage` mounts an
  overlay and awaits two real frames and `toImage`; a `testWidgets` body produces frames only when it pumps. I tried `tester.runAsync` with
  the render started in real time and frames pumped (two variants, 90 s timeout each): it still never completes, and the process then hangs
  at shutdown with `Cannot close sink while adding stream` — exactly what `receipt_bitmap_renderer_test.dart` already documents. Not an app
  bug. File restored byte-identical to HEAD from my backup. Suggestion (open items C2).
- Never killed another process; both runs ended on my `timeout`; no `flutter_tester` process was left (checked).

## Part 2 — release preparation (`MenaLeabTest/release-prep/`)

| File | Content |
|---|---|
| `preflight_readonly.sql` | 22 read-only statements: server version (P00), Flyway state and failed rows (P01), objects the block creates already existing (P02), V155 duplicates (P03), V158 duplicates (P04), V159 bad numbers (P05), V160/V161 column definitions L/G/X for all 29 columns (P06), triggers/views on the 18 tables (P07), V162 units that flip (P08), existing fractional quantities and **open documents** that a whole-only unit would block (P09), V154 inputs (P10), sizes of every table the block touches (P11, P11b), who needs store memberships (P12). Each row says what is safe and what blocks |
| `RELEASE_PLAN.md` | scope (and the facts that production's version is unknown, `main` is at V109, the block and the deploy workflow are uncommitted, **a tag push is the deployment**), measured timings, the 100 s health-wait limit, preconditions, steps, window recommendation (2 h), 14-item smoke checklist, go/no-go criteria |
| `ROLLBACK_PLAN.md` | forward-only migrations, restore + previous image as the real rollback, the point after which rollback means data loss, a table of what each migration leaves behind if it stops and how to resume, the `flyway repair` path (as tested), why "previous image only" is not a rollback (untested), a restore template, roll-back-vs-fix-forward table |
| `OPEN_ITEMS_FOR_HUMAN.md` | A1–A14 (block the release), B1–B8, C1–C6 (my findings needing a decision) |

**Verification (`PreflightReadonlySqlIntegrationTest`, 13 tests, disposable MySQL 8.0.46, real Flyway V1–V151 fixture, 0 skipped):**
the file holds only SELECT statements (a keyword lint over every statement) and a checksum of every table is identical before and after
running it; a clean legacy database shows no BLOCKER and V151 → V162 then succeeds; each BLOCKER is paired with the real refusal —
duplicate snapshots (V155), duplicate and untrimmed invoice numbers (V158, V159), a hand-changed column (V160), a trigger and a view (V160),
an existing `user_stores` (V157), a failed Flyway row — and **a V158 stop leaves V152–V157 applied and recorded, V158 failed, nothing
later run, no row touched, and after the operator fixes the duplicate, `repair` + `migrate` finishes the block**. Fractional rows in COUNT
units are reported as REVIEW with correct per-source counts, and survive the migration.
**Measured timing (indicative, synthetic data, tmpfs, laptop):** V151 → V162 in about **86 s** (V154 24.4 s, V156 25.8 s, V160 32.5 s, the
rest under 1.5 s each) for ~1.9 M `sale_lines`, ~2.0 M `stock_movements`, ~0.6 M `sales`, ~0.5 M `inventory_snapshots`; this is close to
the deploy workflow's 100 s health wait. The throw-away benchmark class was deleted after the run.

## Final test runs

### The first full backend run (and why it is not the reported one)

My first full run of this stage ended **1569 run, 9 failures, 2 errors, 11 skipped**. Every one of them was a limit of my **disposable test
server**, not of the code, and I proved it by fixing the server and re-running:
- the 10 + 1 skips (`DocumentQuantityWidenMigrationIntegrationTest`, `UnitsAllowsFractionMigrationIntegrationTest`) were MySQL error **1040,
  too many connections** (the default `max_connections` of 151 was used up by the cached Spring contexts: `Max_used_connections` was 152,
  `Connection_errors_max_connections` 81);
- the 2 errors (`SupplierInvoiceNumberConstraintIntegrationTest`) and the 9 failures (`InventoryHybridCountIntegrationTest`, 30 s
  time-outs) came from my test account having no `SELECT` on `performance_schema` and no `PROCESS`: the lock-ordering tests read
  `performance_schema.data_locks`.
I raised `max_connections` and granted those two privileges **on the throw-away container only**, re-ran the five affected classes
(Hybrid 21/21, Document widen 10/10, Units flag 1/1, Quantity widen 9/9, Preflight 13/13, 0 skipped) and then ran the **whole suite again from
scratch: the clean result above**. The first run is kept as `mvn_full_run1.log` in the scratchpad. The lesson for a rehearsal server is in
`RELEASE_PLAN.md` 4.1.

| Run | Command | Result |
|---|---|---|
| Backend, full | `mvn -o -B test` (disposable DB env, `TESTCONTAINERS_RYUK_DISABLED=true`) | **1569 run, 0 failures, 0 errors, 0 skipped** (BUILD SUCCESS, 6:18 min; Stage 7 had 1552, the +17 are the 4 + 13 new tests) |
| Mobile Flutter | `flutter test --no-pub` | **378 pass, 0 fail** (344 + 34 new) |
| POS Flutter | `flutter test --no-pub` on an explicit list of all test files except the two below | **1543 pass, 6 fail** (1509 + 34 new) |

POS failures are the **same six as before** (all pre-existing, none quantity-related): `daily_report_test` (a date-dependent "Business Day"),
`dining_session_ticket_card_test` (missing "Exchange rate" text), `kitchen_send_toggle_test`, `settings_modules_screen_test`,
`kitchen_ticket_status_live_test` (needs a live backend), `pos_screen_test` (a missing `ProductModifierSheet`). **New failures: none.**
Excluded: `item_management_screen_test` (code defect C1, plus 3 stale tests) and `tools/render_receipt_png_test` (headless limitation).
The 34 new tests per app are 33 in the new test files (11 + 6 + 3 + 2 + 3 + 8) plus one added case in `purchase_order_open_quantity_test.dart`.
`flutter analyze` over `lib` and the new tests: **0 errors** in both apps (info and warning counts are the pre-existing ones; none of the
warnings is in a file touched this stage).

## Files changed this stage

**Backend (2 main, 2 tests):** `dto/ProductDtos.java` (two response fields), `service/ProductService.java` (fills them);
new tests `UnitFractionLegacyRowsIntegrationTest`, `PreflightReadonlySqlIntegrationTest`.
**Flutter, both apps:** new `core/utils/quantity_input.dart`; `product_models.dart` (the two flags); `inventory_models.dart` (`openQuantity`);
`create_purchase_order`, `create_transfer_order`, `create_recipe`, `receive_goods_dialog`, `purchase_orders_screen`, `daily_purchase_dialog`,
`inventory_counts_screen`, `stock_adjustments_screen`, `productions_screen`, `unit_management_screen`; `app_en.arb`, `app_km.arb` and the three
regenerated l10n files; seven new test files (`quantity_input_test`, `…_forms_test`, `…_purchase_order_test`, `…_counts_test`,
`…_adjustments_test`, `quantity_l10n_test`) plus the edited `purchase_order_open_quantity_test`.
**Repository config:** `.claude/settings.json`. **New folder:** `MenaLeabTest/release-prep/` (4 files). **This report.**
`test/tools/render_receipt_png_test.dart` has a newer timestamp but is byte-identical to HEAD (restored from backup after two experiments).

**Backups** (originals before each edit): `…/57cb6186-3cff-4140-b116-00ad38f619c0/scratchpad/backups/` (settings.json in mode 600; Flutter
files mirrored under `frontend-flutter-pos/…` and `frontend_flutter_mobile_app/…`; backend `ProductDtos.java`, `ProductService.java`). Files
created new this stage have no backup (nothing to restore).

## Git status (end of stage)

`git status --porcelain | wc -l` = **426** (start: 401); `git status --porcelain -uall | wc -l` = **438** (start: 409); **0 staged**.
The 25/29 new entries are exactly this stage's work: 28 untracked files (new tests, `quantity_input.dart` ×2, `release-prep/` ×4, this report)
and the tracked files edited for the first time (`ProductDtos.java`, `create_recipe`, `daily_purchase_dialog`, `product_models`,
`create_purchase_order`, … in both apps); files that were already modified before and edited again add no entry. Build outputs add none.
Nothing was staged, committed, reset, cleaned, stashed or pushed.

## Questions / decisions I did not make

1. **Fix the endless retry loop in Item Management (C1)?** It is a real defect (request storm when the backend fails). I was told to report.
2. **Smoke item "receipt print with 1.5 kg"** conflicts with the integer cart. The plan creates the line through the API. Keep, or drop?
3. **Product edits overwrite `cost` without a lock (C3):** lock/ignore-unchanged, or make cost read-only once a product has stock?
4. **The 100-second health wait (A8)** against a migration that may take longer: out-of-band migration, a longer wait, or accept a red run?
5. **Exemptions from whole-only COUNT units (A14)** once P08/P09 show the real data.
6. **The old `sshpass` backup in the Stage 7 scratchpad:** delete it (path above)?
7. **Git:** `git rm --cached` for the tracked accidental files, the `.gitignore` additions, and the release commit/branch plan (A3); history rewrite (A11).
8. **`render_receipt_png_test`:** tag it as a manual tool and exclude it, or move it to `integration_test`?
