# KAKNNEA POS — Rollback plan for the V152–V163 block

Prepared locally on 2026-10-16 (Stage 8); updated 2026-10-17 (Stage 9: migrations run out of band, manual approval). **None of these steps has been run against production, the VPS or any real database.**
The migration-failure behaviour in section 4 was observed against a disposable MySQL 8.0.46 using the real migration files; the
production restore commands are templates, to be rehearsed on a restored copy first. Not a statement that the release is ready.

---

## 1. The honest summary

- **Flyway migrations here are forward-only.** There is not one undo script (`db/migration` holds no `U*` file — checked). A migration
  cannot be "rolled back" by Flyway.
- **The real rollback is: restore the pre-migration backup and redeploy the previous image.** That gives back exactly the pre-migration
  data and loses everything written after the backup.
- **Redeploying the previous image alone is not a rollback.** It leaves the migrated schema in place (the workflow says so itself:
  "image rollback does not reverse Flyway schema changes"). Whether the old code runs on the new schema has **never been tested**
  (section 5).
- The migrations are not transactional (MySQL commits each DDL). If one stops, the earlier ones stay applied. That is a normal,
  recoverable state (section 4), not a corrupt one.

---

## 2. What can be rolled back, and what cannot

| Thing | Can it go back? | How |
|---|---|---|
| Application image (backend, admin) | Yes | the image references of the previous release (the workflow logs `Currently running: backend=… admin=…`; write them down before the window) |
| Database schema (V152–V163) | **Only by restoring the backup** | there is no down migration |
| Data written before the backup | Safe | it is in the backup |
| Data written **between the backup and the rollback** | **Lost** | see section 3; it must be re-entered or reconciled from paper (till slips, receipts) |
| A migration that stopped halfway | Not rolled back; **resumed** | section 4 |
| The widening of columns (V160/V161) | Not reversible by design | restoring the backup is the only way back to `DECIMAL(18,2)` |
| `units.allows_fraction` flips (V162) | An administrator can change it | `UPDATE units SET allows_fraction = 1 WHERE code = …` after the migration; this is a fix-forward, not a rollback |

---

## 3. The point after which rollback means data loss

There are three points on the timeline:

1. **Before the backup is taken** — nothing has changed; stopping is free.
2. **After the migration, before the first business write** — the schema is new but no sale, stock movement or invoice has been written
   with the new code. Restoring the backup now loses **nothing**, because the old backend was stopped (workflow step 2) before the backup
   and nothing has written since. The workflow starts the NEW backend in step 5, so **the release plan keeps the clients (POS, mobile)
   away from it until the smoke checklist and the go/no-go decision are done.** This is the last point at which rollback is free.
3. **After the first business write** (the first real sale, stock-in, transfer, receipt, invoice by a user) — a restore now **discards
   those transactions**. From here the choice is "fix forward" or "roll back and re-enter". Decide by what was written: a handful of sales
   can be re-entered from their receipts; a day of trading cannot be lost casually.

Two things that make point 2 only as safe as the setup allows:

- **The backup must have been taken with the application stopped.** The backup script is a logical `mysqldump` without
  `--single-transaction`; while the application writes, the dump is not a single consistent moment. With the application stopped it is.
- **The restore must have been proven.** An untested dump is not a backup. The release plan requires a rehearsal restore (and its
  duration is the time the rollback will take).

If the database has **binary logging enabled**, point-in-time recovery between the backup and the failure may be possible and would
shrink the loss in point 3. This repository does not say whether it is on in production (open item). Do not count on it until confirmed.

---

## 4. If a migration fails (halfway)

### 4.1 What the state looks like

Since Stage 9 the migration is a separate step that runs **before** the new backend exists (workflow step 4, or
`scripts/migrate-db.sh <image> migrate` by hand). When a migration stops, Flyway records that file as **failed** (`success = 0`) and the
tool exits 1. **The workflow then stops: nothing is deployed, and the previous backend is left stopped on purpose** (the schema may be
partly changed, so starting the old code against it is not safe to do automatically). No application container is crash-looping against
a failed row any more. If someone starts the new backend anyway, with migration off it **validates and refuses to start**, so it cannot
run on a half-migrated schema.
**Everything before the failed file stays applied. Nothing after it ran.** Temporary tables and session variables the migrations use
vanish with the session. Data rows are never changed by a stop.

Observed against a real MySQL for the V158 case (test `aV158StopLeavesV152ToV157InPlace_andRepairThenMigrateFinishesTheBlock`): V152–V157
applied and recorded, V158 recorded as failed with a message that names V158, V159–V162 not run, the unique index not created, the
invoice rows untouched.

### 4.2 What each stop leaves behind and what to do

| Stops at | Why it stops | State left | Resolve |
|---|---|---|---|
| V152 / V157 (plain `CREATE TABLE`) | the table already exists, or an error between the two `CREATE`s in V152 | at most one new, **empty** table | the preflight's P02 predicts "already exists". If one table was created and the file then failed, it is empty and new: drop that empty table by hand, then repair and re-run. Only valid because no application has used it |
| V153 (`ALTER ... ADD COLUMN`) | the column already exists | nothing | investigate (P02), then repair and re-run |
| V154 | an error during the `UPDATE`/backfill | `completed_at` column and index may exist; some rows updated; `sale_credit_returns` may hold some backfilled rows | written to be re-runnable (every step is guarded: column and index only if missing, `CREATE TABLE IF NOT EXISTS`, the `UPDATE` only `WHERE completed_at IS NULL`, the backfills `NOT EXISTS` / amount-difference guarded); **a failure injected into V154 was not tested in Stage 8** — rehearse. Repair and re-run |
| V155 | duplicate `(snapshot_date, store_id, product_id)` | **nothing** (the unique key was not created) | resolve the duplicates by hand (preflight P03-detail lists them); repair; re-run |
| V156 | an error in one guarded `ALTER` | some of the columns/foreign keys added | every step is guarded by an existence check, so repair and re-run completes the rest |
| V158 | duplicate invoice numbers per supplier | **nothing** (tested) | resolve by hand (P04-detail), repair, re-run |
| V159 | MySQL older than 8.0.16 / CHECK not enforced / a bad invoice number / a constraint of that name already present with another definition | **nothing** until the final `ALTER` (tested for the data cases) | fix the cause (P05-detail), repair, re-run. The session's `sql_mode` stays strict until the session ends: Flyway's session ends with the run |
| V160 / V161 | a hand-changed column (state X), a table that mixes legacy and widened columns, a trigger or view, a lock or disk error part-way | **a valid half-widened state**: the tables already copied are widened, the rest legacy | the migration classifies every column and **resumes**: it widens the legacy tables and skips the widened ones (tested: `QuantityColumnWidenMigrationIntegrationTest`, `DocumentQuantityWidenMigrationIntegrationTest`). A mixed table or an X refuses before any change: fix the cause, repair, re-run (tested: `aRefusedRunCanBeRetriedAfterTheCauseIsFixedAndFlywayRepair`) |
| V162 | an error adding the column | nothing or the column only | guarded and re-runnable; the COUNT rule is applied only in the run that adds the column, so an administrator's value is never overwritten |

### 4.3 The way out: fix the cause, then `repair`, then migrate again

1. **Keep the backend stopped** (the workflow already left it stopped) so nothing else touches the schema; the other containers stay as
   they are.
2. Read the failure message in the workflow log (or the output of `migrate-db.sh`). It names the file and, for V155/V158/V159, the kind
   of data problem (counts only; the migrations never print invoice numbers). `scripts/migrate-db.sh <image> info` lists every migration
   and its state; `preflight` re-checks the data.
3. **Fix the cause by hand, in the database, deliberately** (renumber one of two duplicate invoices, correct a snapshot, remove a trigger
   that the migration listed). Never edit a migration file that has run, and never edit `flyway_schema_history` by hand.
   **Do not use `scripts/fix-flyway.sh` on production**: it is a development script that deletes a history row with a raw `DELETE`.
4. Run **`scripts/migrate-db.sh <backend image> repair`**: the release image's own `MigrateMain repair` removes the failed row (MySQL
   cannot roll DDL back, so Flyway leaves the failed entry) and realigns the checksums of the applied migrations to the migration files in
   that image. It is the same operation as Flyway's `repair` (Spring Boot 3.2.2 manages Flyway **9.22.3**), uses the application's own
   `DB_URL` / `DB_USER` / `DB_PASSWORD`, and never prints the password. **Tested** against a real MySQL (`MigrateMainIntegrationTest`: a
   V158 failure on duplicate invoices, the duplicate fixed by hand, `repair`, `migrate` finishes at the latest version) and, for the
   Flyway call itself, in `PreflightReadonlySqlIntegrationTest`. **Not tested:** the container wiring on the VPS
   (`docker compose run --entrypoint java backend …`): rehearse it once with the real image.
   Then run `migrate-db.sh <image> migrate` again.
5. Run `migrate-db.sh <image> validate` (must say nothing is pending), then start the backend: the workflow's step 5 and 6 can be
   re-run by hand (`docker compose up -d --no-deps backend admin`, then the health check). The new backend validates and starts only if
   the schema matches its files.
6. Re-run the preflight's P01 and the post-migration checks of the release plan. Then continue with the smoke checklist.

If the cause cannot be fixed inside the window: **restore the backup** (section 6) while no business write has happened (point 2 of
section 3).

### 4.4 Where the deploy workflow can stop, and what is left

| Stops at | State | What the workflow did | What to do |
|---|---|---|---|
| before step 1 (checks: tag, images, Compose file, `FLYWAY_MIGRATE_ON_STARTUP`) | nothing changed | refused, said why | fix the cause (a stale Compose file on the host is the usual one), run it again |
| the approval | nothing changed | waits for the required reviewers | approve or reject; rejecting leaves everything as it was |
| step 1 (pre-flight BLOCKER or error) | database **unchanged** | **never stopped** (no downtime) | fix the data the BLOCKER names (hand fix, never edit the preflight), run again |
| step 3 (backup command failed, or the file is missing, empty, not gzip, or lacks `-- Dump completed`) | database **unchanged** | **started the previous backend again** | find why the backup failed; do not continue without a verified backup |
| step 4 (migration failed) | the schema may be partly changed; **the previous backend stays stopped, nothing deployed** | stopped, printed the guidance | section 4.3; if it cannot be fixed in the window, restore (section 6) |
| step 5 (deploy) | the migration is done; the new backend may not run | stopped | read the container log; the new backend refuses to start on a schema that does not match its files |
| step 6 (health) | new backend running but not healthy | reported a failure (no automatic rollback) | look at the log; decide between fix-forward and section 6 |

---

## 5. Redeploying only the previous image (not a rollback, and not tested)

It is tempting to redeploy the previous backend image against the migrated database. **This has not been tested and should not be the
plan.** What can be said from reading the migrations:

- Additive changes (V152 tables, V153 column, V154 column + table, V156 columns, V157 table, V162 column with a default) are ignored by
  old code that does not map them. Old code would not set `sales.completed_at` on new sales, so the Daily report of the new code would
  see them without a completion time.
- **V155, V158 and V159 add constraints** that old code was never written for: it may try to insert a second line for the same
  `(date, store, product)`, a supplier invoice with a repeated number, or a number with surrounding spaces — and the database will now
  refuse. These show up as errors on screens that worked before.
- V160/V161 widen columns: old code reads and writes them fine.
- V162's flag is not read by old code; the COUNT units are whole-only in the database but old code does not enforce it.

So the old image on the new schema is, at best, a degraded state. The release plan's rehearsal includes starting the previous image against
the migrated copy so this can be written down as a fact instead of a guess. Until then, the only rollback is **restore + previous image**.

---

## 6. Rollback procedure (restore + previous image) — template, rehearse first

Use this when a no-go is declared before the first business write, or when fix-forward is not possible.

1. **Declare it** (the named decision-maker) and write down the time. Keep clients off.
2. **Stop the application containers** (`backend`, `admin`). Leave MySQL running.
3. **Preserve the failed state for the post-mortem** before changing anything: copy the current `flyway_schema_history`, the backend log and,
   if time allows, a dump of the migrated database to a separate location (it can help to find the cause; it is not a recovery source).
4. **Restore into a NEW schema first** (for example `kaknnea_pos_restore_check`) from the pre-migration backup, never directly over the
   production schema. Check: it loads without errors; `flyway_schema_history` ends at the pre-release version (expected 151) with no failed
   row; row counts equal the pre-state recorded in the release plan (4.2 step 3).
5. **Put the restored data in place.** Either restore over the production schema after a second look, or point the application at the
   restored schema. This is the step that discards everything the migrated database holds; it is a deliberate human action, not scripted.
6. **Start the previous images** (the references written down before the window), by the same deploy mechanism that was used for the
   release. The previous backend finds a schema at its own version and starts without running anything.
7. **Verify** with the short smoke checklist: health UP, login, one sale on a bound POS device, stock of one product equals the pre-state,
   the Daily report opens.
8. **Reconcile what was lost**: nothing, if no business write happened after the backup (point 2); otherwise list the transactions of the
   gap (receipts, till slips, supplier documents) and re-enter them. Keep the failed-state material for the post-mortem.
9. Tell users, reopen, and keep the pre-migration backup (it is now the production baseline again).

**Time to roll back** is dominated by the restore: it is what the rehearsal measures (record it in `RELEASE_PLAN.md` section 2.2 together
with the migration time). The window in the release plan reserves 30 minutes for the decision and a rollback; if the measured restore is
longer than that, the window must be longer.

---

## 7. Decision: roll back or fix forward

| Situation | Choice |
|---|---|
| A migration stopped on a data problem (duplicates, bad invoice numbers) | **fix forward**: fix the data, repair, re-run (4.3) — nothing was changed |
| A migration stopped on a lock/disk/timeout error part-way through V160/V161 | **fix forward**: the resume path is tested |
| Migrations succeeded; a smoke item fails but is a display or label problem | fix forward (with the clients still off), re-test |
| Migrations succeeded; stock, cost or totals are wrong in a way that cannot be explained | **roll back** while no business write has happened |
| The smoke test cannot be completed inside the window | **roll back** rather than open a half-verified system |
| The first business writes have happened and a serious fault appears | decide with the owner: fix forward if the fault is bounded; otherwise roll back **and re-enter the gap**; both are costly, which is the reason point 2 exists |

---

## 8. What would make this plan better (not done here)

- Prove the old image against the migrated copy (section 5) and write the result down.
- Time the restore and the migration on a production-sized copy.
- Confirm binary logging and, if on, rehearse point-in-time recovery.
- Add `--single-transaction` or an application-stopped step to the backup, and a restore test to the backup script's routine.
- Rehearse the container wiring of the out-of-band migration (`docker compose run --entrypoint java backend … MigrateMain`) with the real
  image before the window (release plan 2.3): the tool itself is tested, the Compose/Docker call is not.
