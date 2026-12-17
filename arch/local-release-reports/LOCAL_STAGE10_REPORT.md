# Local Stage 10 report

Date: 2026-10-17 · Scope: deploy workflow order, Adjust cost 403, Angular compatibility (read-only), 5-commit plan, rehearsal runbook. **Nothing here implies production readiness. The release is NOT ready** (open items: `release-prep/OPEN_ITEMS_FOR_HUMAN.md`).

## Results

### 1. Deploy workflow order (edited, never run)
`.github/workflows/deploy-prod.yml` now runs six steps, stopping at the first failure:
1. **Pre-flight, backend still running** (`pull`, then `MigrateMain preflight`). A BLOCKER or a failure to run exits 1 before any downtime: nothing was stopped, nothing changed.
2. Stop the backend.
3. Backup, then **verify**: the newest `kaknnea_pos_*.sql.gz` newer than a marker file in `BACKUP_DIR` (default `/opt/kaknnea-backups`) must exist, be non-empty, pass `gzip -t`, and its last line must start with `-- Dump completed`. If the backup command or any check fails, the previous backend is started again (the database is unchanged) and the run fails.
4. Migrate, then validate. 5. Deploy. 6. Health check (30 × 5 s).

Verified: the file parses as YAML; the SSH script extracted from the `deploy` step passes `bash -n`. **Not verified (and not claimable):** that it runs; that the installed `backup-kaknnea-pos` writes into `/opt/kaknnea-backups` with that file name (assumed from `scripts/vps-backup.sh`; if it differs the verification step fails the run, which is the safe direction); that a preflight on the live database does not load it (it is SELECT-only, never measured). The docs were renumbered to match: `RELEASE_PLAN.md` (six steps), `ROLLBACK_PLAN.md` (step table and cross-references).

### 2. Adjust cost 403 (both Flutter apps)
When `PUT /api/products/{id}/cost` fails with `ApiException.statusCode == 403`, the edit form shows the new string `itemManagementAdjustCostForbidden` ("You do not have permission to adjust product cost. Ask an owner or a manager who can manage products.") instead of the raw error; other failures keep the generic save error. The displayed cost and the cost on record are unchanged. Key added to both `app_en.arb` and `app_km.arb` (Khmer is an AI draft) in both apps, generated l10n files regenerated with `flutter gen-l10n`, and listed in `KHMER_STRINGS_REVIEW.md` as section C (+ checklist line). Each app got two widget tests (403 shows the permission message and not the raw text, nothing adjusted, field still 2.86; a 500 still shows the generic error).

### 3. Angular compatibility (read-only; no Angular file was edited)
The "5 changed Angular files" were compared with their HEAD versions (read directly from the object store with a small script of mine, not with the git binary).

| File | What the change does |
|---|---|
| `src/app/features/products/products-page.component.ts` | One hunk: the stock-adjust request now sends `storeId: 1` (`POST /api/inventory/stocks/adjust`), with a comment that this page has no store selector. |
| `src/app/features/inventory/inventory-page.component.ts` | Count-entry model gets the hybrid-count fields (`expectedAtCount`, `countedAt/By`, `appliedVariance`, `postedAt/By`); the "Expected" cell shows `expectedAtCount ?? expectedQuantity` (snapshot value in a tooltip); the counted input and Save button are disabled when the entry is `POSTED`. |
| `src/app/features/reports/inventory-reports-page.component.ts` | Variance report gets two columns (Expected at Count, Applied Variance), and the Difference column also accepts `variance`. |
| `src/assets/i18n/en.json` | Two new keys (`reports.inventory.col_expected_at_count`, `col_applied_variance`); `inventory.count.expected` becomes "Expected at count"; the count help text is extended. |
| `src/assets/i18n/km.json` | The two new report-column keys in Khmer (AI draft). |

**Does the Angular product form send `cost` on update, and is it editable? Yes to both.** The form has an editable number input for cost (`products-page.component.ts`, the "Inventory" drawer section, `updateNumber('cost', …)`), and `save()` builds a request with `cost: Number(payload.cost)` and sends it with `PUT /api/products/{id}` for an edit. The archive/restore action also PUTs the whole product (including its cost). **No Angular code calls `PUT /api/products/{id}/cost`, and there is no Adjust cost UI.**

**Would "update ignores cost" silently break cost editing in Angular? Yes.** The new backend (`ProductService.update`/`apply`) writes the cost only on create. An Angular user who edits the cost of an existing product gets HTTP 200, the "updated" toast, a reload, and the **old cost back**, with no message. The only way to change a cost is the new endpoint (permission `PERM_PRODUCT_MANAGE`, reason, audit entry), which the Angular app does not use. Not fixed, as asked. A fix would be: make the cost input read-only when editing, plus an Adjust cost dialog (or at minimum, read-only with a hint).

**A second, harder finding.** At HEAD `StockAdjustRequest.storeId` was optional; the working tree makes it `@NotNull` (`InventoryDtos`). So the Angular **products page needs the `storeId: 1` hunk** or its stock adjustment fails validation; this is the only one of the five that is needed. Its spec `products-page.component.spec.ts` (line 203) still expects the old body (`{productId, quantity, reason}`) and **will fail** until it is updated (not run, not edited). `storeId: 1` is a hard-coded default store: wrong for a user whose store is not 1, and now also subject to the store-membership check (`requireStoreAccess`) added in the same release. The inventory page's own adjust calls were not examined for `storeId`. The other three code/i18n files are optional: Angular works without them (extra response fields are ignored), at the cost of not showing the new count fields and of letting a user edit a POSTED count entry in the UI. The reports page and the two i18n files belong together.

Consequence for the commit plan: `products-page.component.ts` is included in commit 2; the other four stay out. The admin image is built from `admin-panel-angular/`, so committing it changes that image.

### 4. Commit plan (`release-prep/COMMIT_PLAN.md`, replaced; lists in `release-prep/commit-plan/`)
Branch `release/inventory-v162` with 5 commits plus an optional 6th: (1) test infrastructure (+ `.gitignore`, `.claude/settings.json`, untracking junk), 29 files; (2) backend + migrations V152–V162 (+ the Angular products page), 212; (3) POS Flutter, 94; (4) mobile Flutter, 80; (5) deploy workflow + release-prep docs + runbook + the lists themselves, 39; (6, optional) reports, 11. Left out (`do-not-commit.txt`, 6): `.vscode/settings.json`, `.classpath`, four Angular files. The document has the exact git commands (`git switch -c` first, the `git rm --cached` block, one `git add --pathspec-from-file` + `git commit` per commit), a build/test block after the last commit, and the never-commit list. Check 0.1 (compare with `git status`) must be run first. Not verified: that each commit builds alone.

### 5. Rehearsal runbook (`release-prep/REHEARSAL_RUNBOOK.md`, new, never run)
Restore into an isolated MySQL → build the real image → preflight → backup (with the same verification) and a restore check → `MigrateMain` in the container with per-migration times from `flyway_schema_history.execution_time` → start with migration off (and prove the refusal on a pending schema) → smoke checklist → record sheet → destroy. Includes go/no-go criteria and a prominent reminder that the restored data is real customer data. It uses plain `docker run` and its own network, not the production Compose file or `.env.prod`.

## Files changed this stage
- `.github/workflows/deploy-prod.yml`
- `MenaLeabTest/release-prep/`: `RELEASE_PLAN.md`, `ROLLBACK_PLAN.md`, `KHMER_STRINGS_REVIEW.md`, `COMMIT_PLAN.md` (replaced), `REHEARSAL_RUNBOOK.md` (new), `commit-plan/commit-01..06.txt` (replaced the 16 old lists) and `do-not-commit.txt`
- POS Flutter: `lib/features/pos/screens/item_management_screen.dart`, `lib/l10n/app_en.arb`, `app_km.arb`, generated `app_localizations*.dart` (3 files), `test/item_management_screen_test.dart`
- Mobile Flutter: the same set, with `test/item_cost_form_test.dart`
- This report. No Angular file and no backend file was edited.
Backups of every edited file were made in the scratchpad first (none contains a credential).

## Tests run (only the related ones)
- POS: `flutter test test/item_management_screen_test.dart` → 13 passed, 0 failed (2 new).
- Mobile: `flutter test test/item_cost_form_test.dart` → 5 passed, 0 failed (2 new).
- Not run: both full Flutter suites and the backend suite (nothing shared changed except the added l10n key); the workflow, the runbook, the Angular specs. The workflow was only parsed (YAML, `bash -n`).

## Safety confirmation
- No production or VPS contact, no deploy, push or tag. No database was started or touched this stage (no container at all). No credential was printed; no file with a credential was backed up.
- No staging, no commit, no destructive git, stash untouched. **One slip to disclose:** while locating a generated l10n file I ran a single read-only `git ls-files` (via `git -C`). It changed nothing and its output was not used; I should not have run it. Beyond that, the Angular HEAD versions were read straight from `.git/objects` with a script, no git binary.
- No process I did not start was killed (none were started).

## Needs you
1. Decide the Angular question: leave the cost-edit silent failure (and the stale products-page spec) as is, or fix it before the admin image ships.
2. Run the commit-plan check 0.1, then the commands in `COMMIT_PLAN.md`.
3. Confirm where the installed `backup-kaknnea-pos` writes its file (`BACKUP_DIR` assumption in step 3 of the workflow).
4. Review the 16 Khmer drafts (15 earlier + 1 new).
5. All earlier open items stand (V108/V109 output, production environment reviewers, rehearsal, printer test, credentials history).
