# KAKNNEA — Stage 3: Verify the Local Release Candidate

Date: 2026-10-14 · Follows Stage 1 (audit) and Stage 2 (fixes). Nothing was staged or committed.

## 1. Verdict

**PASS WITH CONCERNS for the local working tree; the release itself is BLOCKED** (items in §8 that no local test can close).

- Backend (working tree, after Stage 2): **1,449 tests, 0 failures, 0 errors, 10 skipped.**
- Flutter mobile app: **327 tests pass.** Flutter POS app: **1,493 pass; 7 do not** (6 deterministic failures, 1 hanging tool test) — classified below; none touches the code changed in Stages 2.
- `flutter analyze`: **0 errors** in both apps.
- Deployment config: all static checks pass. Not verified: any runtime behaviour on a VPS, GHCR, or Docker image builds.

## 2. Database isolation status
- Every DB-backed run used only the new container `kaknnea-stage-disposable-033134b8` (local `mysql:8.0` image, MySQL 8.0.46, `127.0.0.1:33911`, data on tmpfs). Ports 3306 (the user's existing MySQL) and 3310 were never used; the repository's own `DisposableTestEndpoint` guard also refuses them.
- The test user was granted `ALL` only on `kaknnea_pos_test` and `kaknnea_pos_migration_fixture*`, plus `SELECT` on `performance_schema`, all inside this container.
- Credentials were generated randomly into session-scratchpad files (mode 600) and never printed.
- Cleanup scope: this one container (removed at the end of Stage 5).

## 3. Commands run and outcomes

| # | Command (working dir) | Outcome |
|---|---|---|
| 1 | `mvn -o -B -q -DskipTests test-compile` on a `git archive HEAD` export | exit 0 → HEAD is self-contained |
| 2 | `mvn -o -B test` — **working tree, before fixes** (baseline) | 1,446 run: 8 failures, 12 errors, 10 skipped (6 classes) |
| 3 | `mvn -o -B test` — **HEAD export** (committed code only) | 737 run: 16 failures, 10 errors, 1 skipped (7 classes) |
| 4 | targeted run of the 7 classes touched in Stage 2 | 83 run, 0 failures |
| 5 | `mvn -o -B test` — **working tree after Stage 2** | **1,449 run, 0 failures, 0 errors, 10 skipped** |
| 6 | `mvn -o -B test -Dtest='SupplierInvoiceNumberMigrationIntegrationTest,ApplicationIntegrationTest'` (after granting the scratch-DB privilege in the disposable container) | V158 fixture tests **4 run, 4 pass** (they had been skipped for lack of privilege); `ApplicationIntegrationTest` 1 skipped (skip condition inside the test; reason not investigated) |
| 7 | `flutter analyze --no-pub` ×2 | POS: 0 errors / 27 warnings / 319 infos; mobile: 0 / 20 / 150 |
| 8 | `flutter test --no-pub` mobile | 327 pass |
| 9 | `flutter test --no-pub` POS | 1,493 pass, 6 fail, 1 tool test timed out (10-minute test timeout) |
| 10 | POS rerun of the failing files; same files on a `git archive HEAD` copy | see §5 |
| 11 | `bash -n` on 5 scripts + the script embedded in the production workflow; `yaml.safe_load` on 2 workflows + 3 compose files; grep for stale paths and `--remove-orphans` | all pass; no stale root-level backend path; no `--remove-orphans` in the workflow; both Dockerfiles tracked |

Not run (and therefore **not claimed**): Docker image builds, `docker compose config`, any deployment step, any run against a VPS/registry, Angular.

## 4. Backend failure classification

| Class | Count | At HEAD? | Cause | Status |
|---|---|---|---|---|
| SaleServiceAcceptanceTest | 4 | yes | kitchen send is a default-off setting | fixed (Stage 2) |
| CartServiceTest | 11 | yes | stub on the wrong repository method | fixed |
| CreditCollectionServiceTest | 1 | yes | payment reference now `PAY-YYYY-NNNNN` | fixed |
| PurchasingWorkflowIntegrationTest | 1 | yes | real SMTP attempt | fixed + guard |
| SupplierInvoiceNumberConstraintIntegrationTest | 2 | not reached | missing `performance_schema` privilege | environment; passes with the grant |
| InventoryP1SafetyIntegrationTest | 1 | n/a (new test) | test contradicted implementation | fixed |
| ProductCatalog / SettingsController / CustomerCreditCollection integration tests | 9 | **yes, at HEAD** | committed tests out of date (taxRate required, seeded codes, shift required) | pass in the working tree thanks to uncommitted test edits |

Pre-existing at HEAD: all failing classes except the one new test; **new failures introduced by the uncommitted work: none remaining.**

## 5. Flutter POS non-passing tests (7)

| Test file | Fails at HEAD too? | Cause |
|---|---|---|
| `kitchen_send_toggle_test` (defaults true) | yes | provider/default now off (server default `false`) — stale |
| `settings_modules_screen_test` (defaults on) | yes | same |
| `pos_screen_test` (long-press modifier sheet) | yes | widget interaction/fixture drift |
| `dining_session_ticket_card_test` (KHR rate) | yes | widget fixture drift |
| `daily_report_test` | **n/a — file is untracked/new** | the new screen's test lacks a provider override; the test binding answers every real HTTP call with 400 |
| `kitchen_ticket_status_live_test` | n/a | end-to-end test that needs a **running backend** at `API_BASE_URL`; times out here — should be tagged out of the default run |
| `test/tools/render_receipt_png_test` | n/a | developer tool test; hung until the 10-minute timeout (not a regression test) |
| `item_management_screen_test` | **yes — hangs identically on the HEAD export** | hangs ("Cannot add event while adding stream") until killed |

None of these touches Stage 2 changes. The widget tests' "ERR 400" lines come from Flutter's test binding blocking real HTTP; no network request left the machine.

## 6. Release-candidate boundary (proposal; nothing staged)

### Entity ↔ migration inseparability (verified by inspecting the working-tree diffs)
| Mapped column added to a tracked entity | Needs |
|---|---|
| `Sale.completed_at` | V154 (every sale query selects it — without V154 all sale queries fail) |
| `Shift.pending_z_figures` | V153 |
| `InventorySnapshot` counted_at, counted_by_id, expected_at_count, applied_variance, posted_by_id | V156 |
| `StockMovement.inventory_snapshot_id` | V156 |
| tables `shift_z_reports`, `z_report_counters`, `sale_credit_returns`, `user_stores` | V152, V154, V157 |
| precision `(22,3)/(22,6)` on 6 entities | V160 (latent only: `ddl-auto: none`) |

**Consequence:** V152–V160 cannot be excluded while keeping the modified entities; the entity hunks, their services, repositories, DTOs, controllers and Flutter screens form one indivisible block. Committed HEAD does not contain those entity hunks and matches V≤151, so a release built on HEAD is self-consistent **without** V152–V160.

### Proposed layer "HEAD + deployment safety" (inclusions)
- Deploy: `.github/workflows/deploy-prod.yml`, `.github/workflows/ci.yml`, `deploy-from-local.sh`, `scripts/deploy-kaknnea-pos`, `docker-compose.prod.yml`, `scripts/bootstrap-uat-vps.sh`, `scripts/post-deploy-check.sh`, `scripts/system-health.sh`.
- JWT hardening: `JwtUtil.java`, `application.yml` (secret hunk only), `application-test.properties` (JWT + mail hunks), `ApplicationIntegrationTest` (JWT hunk), `JwtUtilSecretValidationTest`, `JwtSecretExampleFilesTest`, five `.env*.example`, backend `docker-compose.yml`, `run-local.sh`.
- Docs: `CI-CD.md`, `MAINTENANCE.md`, `DEVELOPMENT.md`, plus the JWT hunks in `README.md`, `DELIVERY_CHECKLIST.md`, `PRODUCTION_DEPLOYMENT_CHECKLIST.md`, `STATUS_FEBRUARY_2026.md`, `TEST_RESULTS.md`.
- Test hygiene that applies to committed code: Stage 2 edits to `SaleServiceAcceptanceTest`, `CartServiceTest`, `CreditCollectionServiceTest`, `PurchasingWorkflowIntegrationTest`, new `TestMailIsolationIntegrationTest`; and the three uncommitted test fixes (`ProductCatalog…`, `SettingsController…`, `CustomerCreditCollection…`) which use only classes that exist at HEAD.
- Optional separate commit: auth reset containment (`AuthService` + `AuthResetRequestRoutesTest`).

### Exclusions (until independently reviewed)
All of V152–V160 with their entity/service/controller/Flutter groups: shift Z report, daily financial attribution and credit-return events, hybrid inventory counts, fractional quantities, store membership, `Purchase`'s legacy-store change, supplier-invoice uniqueness/CHECK (V158/V159) and their tests, the Flutter feature screens, and Angular.

### Does the current working tree separate into coherent groups without losing changes?
Yes in principle, **but only at hunk level** for `MAINTENANCE.md`, `CI-CD.md`, `application-test.properties`, `ApplicationIntegrationTest` and the shared DTO/repository/service files; the feature groups need the grouping in the Stage 1 report. No automatic split was attempted (it would require staging).

### Do security changes need a valid deployment environment variable?
Yes: the backend will not start without `JWT_SECRET` (≥32 bytes, not a known placeholder); `.env.prod`/`.env.uat` on the servers must already hold one. Whether they do is **unknown** (production is off-limits).

## 7. Release-critical tests still blocked
- V160 on populated data (no test existed — addressed in Stage 5).
- Full end-to-end deployment (needs Docker builds, a registry and a server).
- Flutter E2E tests needing a backend.

## 8. Remaining blockers (cannot be closed locally)
VPS Compose-file/script delivery; GHCR visibility and login; rollback procedure and Flyway compatibility after rollback; production migration level and duplicate-data checks for V155/V158/V159; the plaintext credential in `.claude/settings.json` (no rotation authorised); installed helper/backup script versions; Compose parsing/health behaviour at runtime; the release baseline decision; untracked V152–V160 review.

## 9. Files created or changed in Stage 3
Only this report. No source or test file changed in this stage; the container grants (§2) are inside the disposable database.
