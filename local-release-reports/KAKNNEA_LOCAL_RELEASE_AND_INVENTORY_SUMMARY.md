# KAKNNEA — Local Release Preparation and Inventory Workstream: Final Summary

Date: 2026-10-14 · Branch `fix-free-product-branch` @ `3d8dc76` · Working tree 309 → 315 entries (6 added, none removed) · nothing staged, committed, pushed, deployed or published.

Stage reports (same directory, `MenaLeabTest/local-release-reports/`):
1. `LOCAL_RELEASE_STAGE1_AUDIT_REPORT.md`
2. `LOCAL_RELEASE_STAGE2_FIX_REPORT.md`
3. `LOCAL_RELEASE_STAGE3_VERIFICATION_REPORT.md`
4. `LOCAL_INVENTORY_STAGE4_AUDIT_REPORT.md`
5. `LOCAL_INVENTORY_STAGE5_IMPLEMENTATION_REPORT.md`

## 1. What was audited and changed

**Audited:** commits `323f857` / `3d8dc76` and the 309-entry working tree; financial reporting, shifts, security configuration, deployment consistency, test quality (Stage 1); inventory quantities, stock correctness, purchasing, costing, migrations V155–V160, Flutter inputs (Stage 4).

**Changed (all additive; every pre-existing uncommitted change preserved at hunk level):**
- *Stage 2, tests/test config only:* stopped a test from opening a real SMTP connection (mock + loopback mail host + guard test); realigned four stale test classes and one contradictory new test with the verified production behavior.
- *Stage 5, production code:* exact-or-reject quantity validation on stock-in, adjust, count entry, transfers and every purchasing line (new `QuantityMath.requireDocumentQuantity`), plus the missing positivity/cost checks on the legacy `POST /api/purchases` (it accepted zero/negative quantities).
- *Stage 5, tests:* `InventoryQuantityScaleIntegrationTest` (14), `QuantityColumnWidenMigrationIntegrationTest` (9), three `QuantityMathTest` cases, `TestMailIsolationIntegrationTest` (1).
- No migration file, no Flutter file, no workflow, script, compose or credential file was edited in this workstream.

## 2. Tests: passed, failed, skipped

| Suite | Result |
|---|---|
| Backend, working tree, before any fix | 1,446 run: 8 failures, 12 errors, 10 skipped (6 classes) |
| Backend, committed HEAD only (`git archive` export) | 737 run: 16 failures, 10 errors, 1 skipped (7 classes) |
| Backend, after Stage 2 | 1,449 run: 0 / 0 / 10 skipped |
| **Backend, final (after Stage 5)** | **1,475 run: 0 failures, 0 errors, 6 skipped** |
| Flutter mobile app | 327 pass |
| Flutter POS app | 1,493 pass; 4 widget tests fail identically on HEAD, `item_management_screen_test` hangs identically on HEAD, the new `daily_report_test` fails (missing provider override), 2 tool/E2E tests need a backend or hang |
| `flutter analyze` | 0 errors in both apps (27 and 20 warnings) |
| Static deployment checks | `bash -n` ×6 incl. the script embedded in the workflow; YAML parse ×5; no stale backend path; no `--remove-orphans` — all pass |

The 6 skips: five `@Disabled` future-requirement tests (fractional quantities in held tickets, recurring invoices, cart limit) and one condition-skipped test in `ApplicationIntegrationTest`.

## 3. Is the local release candidate coherent?

**Yes for a layered candidate; no for the raw working tree.**
- Committed HEAD compiles alone and has no reference to any untracked class.
- The tracked entities that gained columns (`Sale.completed_at`, `Shift.pending_z_figures`, `InventorySnapshot` ×5, `StockMovement.inventory_snapshot_id`) require V153/V154/V156, and `SaleService`'s exact-conversion rules require V160. V152–V160 and their entity/service/controller/Flutter code therefore form **one inseparable block** that cannot be released piecemeal or excluded by file.
- The proposed "HEAD + deployment safety" layer (workflow, scripts, compose image variables, JWT hardening, docs hunks, test hygiene) is self-contained and excludes that block. It needs hunk-level separation of `MAINTENANCE.md` / `CI-CD.md` / `application-test.properties`. Details and the file list are in the Stage 3 report.

## 4. Are the inventory fixes locally verified?

**Yes, for what was fixed** — each change has regression tests that were observed red before the change (except the count-entry cases, added after it) and are green now, within a full green suite. V160 is now verified against legacy data on MySQL 8.0.46 (value/index/foreign-key preservation, resume, no-op, refusal of mixed tables and triggers, strict and non-strict mode, retry after `repair`).
**Not fixed, awaiting decisions:** weighted-average cost uses per-store quantity with a global cost; cost precision `(18,2)`; document columns stay 2-decimal; Flutter display/validation for fractional units; unfinished fractional support in held tickets/recurring invoices.

## 5. What remains unverified or blocked

- Anything that needs the VPS, GHCR, GitHub or production: delivery of the Compose file and scripts to the server, package visibility and registry login, rollback, installed helper/backup versions, the production migration level and duplicate-data checks for V155/V158/V159, the production `.env.prod` `JWT_SECRET`.
- V160 runtime and locking on production-sized tables; MySQL versions other than 8.0.46; views/routines in production.
- Docker image builds and the end-to-end GitHub Actions run were never executed.
- Credential exposure: `.claude/settings.json` (tracked) holds a plaintext remote-login credential in 13 lines. It was never printed and no rotation was performed; rotation/removal is the owner's decision.
- The release-baseline decision and review of V152–V160 and their feature groups.

## 6. What must happen before any production deployment

1. Decide the baseline (recommended: committed HEAD as the base of a new release branch plus the reviewed deployment layer) and which feature groups are in scope; V152–V160 only as a whole.
2. Separately authorized, read-only checks of the VPS and database: which commit/migration level runs, helper provenance, `.env`/`.env.prod` state, Compose version, UAT network, GHCR visibility.
3. Rotate or remove the exposed credential.
4. Decide the open product questions (cost basis, document precision, fractional units).
5. Rehearse on UAT, including a V160 run against a copy of production-sized data, before any production tag.

## 7. Safety confirmation and disclosures

- **No production or VPS system, SSH, GitHub, registry or remote was contacted; nothing was deployed, published or pushed; no Git state was changed** (no commit, stage, reset, clean, stash, checkout, pull, fetch; the one pre-existing stash is untouched; branch and HEAD unchanged).
- **No existing database was touched.** All DB-backed tests ran on a new, local, disposable MySQL container (`127.0.0.1:33911`, tmpfs, random credentials never printed), which was removed at the end; the user's `mysql` (port 3306), `phpmyadmin` and `kaknnea-paging-test-mysql` containers were only listed, never started, stopped or connected to.
- **Disclosure 1 — SMTP attempt:** the first baseline run executed a test that made the application attempt a connection to the default mail host (`smtp.gmail.com:587`). No credentials were configured, authentication failed, and nothing was sent. Stage 2 fixed the cause.
- **Disclosure 2 — Docker use:** unlike the earlier read-only phases, this workstream authorized local builds/tests, so I ran `docker ps/images` (listing) and created/removed the one disposable container.
- **Disclosure 3 — process kills:** I killed one hung `flutter_tester` process that my own run had started, and once ran `pkill -f flutter_tester`, which could also have ended any other Flutter test process on the machine.
- Secrets: no credential value was printed or written to any report; the scratchpad files holding the disposable DB credentials were deleted.
- Files outside the repository that were created: session scratchpad only (backups of edited files, logs, `git archive` exports, diffs).
- Files added or changed in the repository by this workstream: 3 new test files and the report directory (new); `CartServiceTest`, `SaleServiceAcceptanceTest` (newly modified); and additive hunks in already-modified files listed in the Stage 2 and Stage 5 reports.
