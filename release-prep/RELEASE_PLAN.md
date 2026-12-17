# KAKNNEA POS — Release plan for the V152–V163 block

Prepared locally on 2026-10-16 (Stage 8); updated 2026-10-17 (Stage 9: out-of-band migration, manual approval, cost protection). **Nothing in this plan has been executed against any real database, the VPS or GHCR.**
It is a plan to be rehearsed and then executed by a person with production access. It is not a statement that the release is
production-ready: see "Go / no-go criteria" and `OPEN_ITEMS_FOR_HUMAN.md`.

Companion files in this folder: `preflight_readonly.sql` (the read-only database check), `ROLLBACK_PLAN.md`,
`OPEN_ITEMS_FOR_HUMAN.md`.

---

## 1. Release scope — exactly what is in it

### 1.1 The coupled block

V152–V163 are **one coupled block**. None of the eleven migrations may be applied without the code that reads the schema they
produce, and the code must not be released without them (tracked entities already declare columns that only V153/V154/V156 create;
the sale path's exact-quantity rules need V160/V161; the unit rule needs V162).

| Migration | What it does | Touches existing data? | Lock / cost |
|---|---|---|---|
| V152 | new tables `shift_z_reports`, `z_report_counters` (plain `CREATE TABLE`) | no | none |
| V153 | `shifts.pending_z_figures LONGTEXT NULL` (plain `ALTER`) | no | short |
| V154 | `sales.completed_at`, index on it, new `sale_credit_returns`; **UPDATE of every completed sale** and a backfill parsed from `audit_logs` | **yes** | scales with `sales` and `audit_logs` |
| V155 | unique key `(snapshot_date, store_id, product_id)` on `inventory_snapshots` | no, but **stops on duplicates** | index build |
| V156 | hybrid-count columns on `inventory_snapshots`, `stock_movements.inventory_snapshot_id`, three foreign keys | no | scales with `inventory_snapshots`, `stock_movements` |
| V157 | new `user_stores` (store membership), **empty, nobody is backfilled** | no | none |
| V158 | unique `(supplier_id, invoice_number)` on `supplier_invoices` | no, but **stops on duplicates** | index build |
| V159 | CHECK constraint on `invoice_number`; needs MySQL 8.0.16+ | no, but **stops on bad rows** | table copy, `LOCK=SHARED` |
| V160 | widens 13 columns (sale-unit `DECIMAL(22,3)`, stock-unit `DECIMAL(22,6)`) in 6 hot tables | no (type only) | table copies, `LOCK=SHARED` |
| V161 | widens 16 columns to `DECIMAL(22,3)` in 12 document tables | no (type only) | table copies, `LOCK=SHARED` |
| V162 | `units.allows_fraction`; every **COUNT-group unit becomes whole-only** | updates `units` | trivial |
| V163 | permission `STORE_MANAGE` (create and edit stores), granted to OWNER, ADMIN and SYSTEM_ADMIN; two small INSERTs | no | none |

`LOCK=SHARED` means readers continue and **writers are blocked** for the duration of each table copy: a sale that writes
`sale_lines` or `stock_movements` waits. That is why the application is stopped for the migration (section 4).

### 1.2 What the repository actually contains today (git, 2026-10-16)

- Branch `fix-free-product-branch`, HEAD `3d8dc76`. **`main` is at `9f0bcef`; the branch is 94 commits ahead of it and `main` is 15
  commits ahead of the branch.** The highest migration on `main` is **V109**; the branch has V108–V151 committed. Whatever the release is
  built from, it is not `main` as it stands.
- **V152–V163 and everything that depends on them are uncommitted**: 11 untracked migration files plus, by `git status`
  (2026-10-16, `-uall`): source 161 modified + 46 new, tests 31 modified + 121 new, config/scripts/workflow 22 modified,
  docs 9 modified + 8 new = 409 entries. **Nothing is staged.** The deploy workflow itself (`.github/workflows/deploy-prod.yml`,
  +157/−13), `docker-compose.prod.yml` and the deploy scripts are among the uncommitted files: the machinery that deploys is part of
  what is not yet committed.
- **A tag push no longer deploys (Stage 9).** Pushing a tag `v*` only builds and publishes the two images (`build-and-push`). Deploying
  is a separate, manual run of the same workflow (`workflow_dispatch`, tag selected as the ref and typed again), then the jobs
  `verify-release` and `deploy`; the `deploy` job uses the `production` environment, whose **required reviewers must be set in the
  repository settings** (not verifiable from the repository). The workflow file is still uncommitted, like the rest of the block.
- The workflow also builds the Angular admin image from `admin-panel-angular/`; two Angular i18n files are modified in the working
  tree (`en.json`, `km.json`). Angular is out of scope for this release, but those edits would be built into the admin image if they are
  committed. Decide to include or exclude them when the commit is cut.

### 1.3 What the production database is at today — not known

The Stage 1 audit deliberately did not infer it. **Nothing in this repository says which Flyway version production is at**, and `main`
(V109) suggests it may be lower than V151. The plan below is written for the expected case (**production at V151**). Check P01 of the
preflight first:

| P01 says | Meaning | What to do |
|---|---|---|
| highest version 151, no V152+ rows, no failed row | expected | proceed with this plan |
| highest version below 151 | the release also carries V(n+1)–V151 (committed on the branch, never applied to production). Notably V150/V151 add registers and bind devices: **`devices.register_id` is NULL for every existing device (no register is guessed)**, so each POS device must be bound to a register by an administrator after the release, or it has no trusted store (P12 prints the counts) | the rehearsal (4.1) must start from the copy's real version and cover the whole range; re-size the window; plan the device binding; the V152+ preflight checks still apply but are not enough |
| any V152+ row, or a failed row | a partial or earlier attempt | do not proceed; follow the partial-state section of `ROLLBACK_PLAN.md` |

### 1.4 Rule for what gets tagged

Cut **one deliberate commit** that contains the 11 migrations and all code, tests and scripts the release needs, and **run the full
suites on a clean checkout of that commit** (not on this working tree, which carries uncommitted state of every stage). The tag goes on
that exact commit. A reviewed commit plan is a precondition; it does not exist yet (open item).

---

## 2. Expected duration

Every V152–V163 file is fast except the four that read or rebuild big tables: **V154** (UPDATE over all completed sales + index +
audit-log backfill), **V156** (foreign keys on `inventory_snapshots` and `stock_movements`), **V160** (copies `sale_lines`,
`stock_movements`, `stock_items`, `inventory_snapshots`, `delivery_note_lines`, `kitchen_ticket_lines`), and the small copies of
V158/V159/V161.

### 2.1 One measurement (indicative only — not production)

Measured in this session on the disposable MySQL 8.0.46 container (tmpfs storage, a developer laptop, default settings), with
**synthetic** data and the real migration files, V151 → V162 one version at a time:

| Table | Approx. rows | Data MB | Index MB |
|---|---|---|---|
| sale_lines | 1,932,581 | 274.8 | 148.4 |
| stock_movements | 1,991,682 | 135.7 | 328.4 |
| sales | 591,840 | 128.7 | 230.0 |
| inventory_snapshots | 497,913 | 35.6 | 56.2 |
| audit_logs | 498,136 | 33.6 | 53.2 |
| purchase_lines | 298,878 | 21.5 | 23.1 |
| stock_items | 199,252 | 14.5 | 19.5 |
| supplier_invoices | 99,494 | 11.5 | 19.1 |

| Step | Seconds | | Step | Seconds |
|---|---|---|---|---|
| V152 | 0.07 | | V158 | 0.44 |
| V153 | 0.06 | | V159 | 1.30 |
| V154 | 24.39 | | V160 | 32.50 |
| V155 | 0.45 | | V161 | 1.32 |
| V156 | 25.76 | | V162 | 0.05 |
| V157 | 0.05 | | **Total** | **≈ 86** |

What this does and does not tell you: it shows which steps dominate (V154, V156 and V160 together are ≈ 96 % of the 86 s) and that the order of
magnitude is **minutes, not hours, for a database of this size on fast storage**. It does **not** predict production: the real
storage, buffer pool, row counts, `audit_logs` content and concurrent load all differ. The synthetic `audit_logs` held only 5,000
credit-refund rows, so the V154 backfill parse was barely exercised.

### 2.2 The number that decides the window: a rehearsal on a restored copy

**Expected migration duration for production: TO BE FILLED IN from the rehearsal (4.1).** The inputs, from the preflight, are P10
(rows V154 touches), P11 (every altered table's size) and P11b (total MB copied). Record here:

| Item | Value |
|---|---|
| P11b total MB copied | _fill in_ |
| P10 sales updated / audit credit-refund rows | _fill in_ |
| Rehearsal total, V151 → V162 | _fill in (seconds)_ |
| Rehearsal slowest single step | _fill in_ |

### 2.3 Why the migration no longer runs inside the application (decision 4)

Until Stage 8 the migration ran **inside the backend at start-up**, behind a deploy job that waited **20 × 5 s = 100 s** for health: a
migration longer than about 100 s minus start-up time would have made the workflow report a failure while the migration was still
running, and the synthetic run above (≈ 86 s on fast storage) was already at that edge. Decision 4 removes the problem instead of tuning
it:

- **Production never migrates at application start-up.** `docker-compose.prod.yml` sets `FLYWAY_MIGRATE_ON_STARTUP: "false"`. The
  application then only **validates**: if a migration is pending, failed or altered it **refuses to start** (proved, below). Local
  development, the test suites and anything that does not set the variable keep migrating at start-up, as before.
- **The schema is changed out of band, by the release image's own tool**, `com.kaknnea.pos.tools.MigrateMain` (inside the application
  jar: it carries exactly this release's migration files, starts no web server and no scheduler, never prints the database password).
  Commands: `preflight`, `migrate`, `validate`, `info`, `repair`. On the VPS: `scripts/migrate-db.sh <backend image> <command>`; the
  deploy workflow runs the same call.
- **The health wait now covers application start-up only**: 30 × 5 s = 150 s (it was 100 s). The migration has no time limit from the
  workflow: it finishes (or fails) before the new application is started.

Proved on this laptop against a disposable MySQL 8.0.46 with the **packaged jar** (`MigrateMain` and the app itself, no Docker image
build): (A) `MigrateMain migrate` took an empty database to V162 and `validate` said "nothing is pending"; (B) the application started
with `FLYWAY_MIGRATE_ON_STARTUP=false` on that database, Flyway only validated, `/actuator/health` was UP, the history table was
untouched; (C) on a database migrated only to V151 the application with the variable false **exited with code 1**
(`FlywayValidateException: Detected resolved migration not applied to database: 152 … 153 … 154 …`), changed nothing (history rows
before = after, no V152 table); (D) with the variable true (the default) the same database was migrated by the application itself. **Not
proved here:** the container wiring (`docker compose run --entrypoint java backend … PropertiesLauncher`): no Docker image was built (the
build needs a registry), so rehearse it once on the VPS with the real image before the window.

Never kill the migration while it runs: a killed `ALTER TABLE` is the half-applied state `ROLLBACK_PLAN.md` describes.

---

## 3. Preconditions (all must be true before the window)

1. A reviewed commit exists that contains the block and everything it needs; it was built and tested **as that commit** (clean checkout):
   backend full suite, both Flutter suites, with the failures separated into "pre-existing" and "new" (see the latest report for the
   current baseline). `COMMIT_PLAN.md` proposes how to cut it.
2. The preflight ran on **production** (read-only) and every check is `OK`, or each `REVIEW` has a written decision, and there is no
   `BLOCKER`. It ran **again, within the hour before the window** (data changes). The workflow runs it a third time, from the release
   image, as step 2 and stops on a BLOCKER.
3. The full procedure was **rehearsed on a restored copy of a recent production backup** on the same MySQL minor version (4.1), including
   the smoke checklist, the out-of-band migration with the real image, and the rollback restore; the durations were recorded in 2.2.
4. The pre-migration backup procedure was **tested by restoring it** into a throw-away database and checking row counts (the backup
   script is a logical `mysqldump`; an untested dump is not a backup).
5. The previous release's image reference (backend and admin) is written down. The workflow prints it as `Currently running: backend=…`.
6. **The manual approval is configured.** `deploy-prod.yml` deploys only from a manual run (`workflow_dispatch`, with the tag selected as
   the ref and typed again) and its job uses the GitHub environment `production`. **Required reviewers on that environment are a
   repository setting this repository's files cannot create or verify**: someone with admin rights sets it (Settings → Environments →
   production → Required reviewers) and writes down who the reviewers are.
7. GHCR pull on the VPS, the SSH route to the VPS and the installed helper scripts (`backup-kaknnea-pos`, `deploy-kaknnea-pos`, and the
   new `scripts/migrate-db.sh` if the manual route is used) are confirmed to be the intended versions. The **Compose file on the host
   must already be this release's version**: it must set `FLYWAY_MIGRATE_ON_STARTUP: "false"` for the backend; the workflow does not
   update it and **refuses to deploy** when the resolved configuration does not say so.
8. A person is named for each of: running the window, approving the deployment, granting store memberships right after the migration
   (V157, see 4.2 step 9), the printer test, and the go/no-go decision.
9. All shifts are closed and no dining session/held ticket is open at the start (the block changes how shifts, Z reports and credit
   returns are recorded).
10. Decisions already made apply: the POS cart stays integer in this release; COUNT-group units become whole-only and **no unit is
    exempted for now**; one global weighted-average cost per product, forward only; **a normal product save never changes the cost**
    (receipts and the separate "Adjust cost" action own it).

---

## 4. Order of steps

### 4.1 Before the window (no downtime)

1. **Cut the release commit** (1.4, `COMMIT_PLAN.md`). **Do not tag yet**: a tag push only builds and publishes the two images (it
   deploys nothing), but it is the first visible step of the release.
2. **Run the preflight on production** (read-only account, quiet hour). Save the output. Resolve any BLOCKER by hand-fixing the data
   (never by editing the preflight): duplicate snapshots, duplicate/untrimmed supplier invoice numbers. Re-run until clean. New in
   Stage 9: P09b lists the fractional quantities **per COUNT unit** (no exemption is planned: look at them anyway), P13 flags an
   account named like the development default (`kaknnea`) or `root` in use.
   New in Stage 12: **P14** counts the active users who will have no store membership after V157 (by role) and the number of stores. **The membership
   preflight must pass, or the memberships must be granted before users resume work:** 0 users without a membership is the only "safe" result; any
   other number is a REVIEW (it cannot be a blocker: `user_stores` does not exist before V157), and the owner chooses option A or B in
   `STORE_MEMBERSHIP_PLAN.md` *before the window* and names the person who applies it (OPEN_ITEMS A13).
3. **Restore the latest production backup into a disposable MySQL 8.0 container** (loopback, no bind mounts, nothing shared with
   production), run the preflight on it, then run the migrations on it exactly as the release will: `scripts/migrate-db.sh <image>
   migrate` against the copy, then start the application with `FLYWAY_MIGRATE_ON_STARTUP=false` and check it starts. Record per-step
   times (2.2). Two things learned while verifying this plan on the disposable server: (a) with MySQL's default `max_connections` (151) a
   long backend test run exhausted connections (error 1040) and skipped the migration tests, so give the rehearsal server headroom; (b)
   the lock-ordering concurrency tests read `performance_schema.data_locks`, so the account that runs them needs `SELECT` on
   `performance_schema` and `PROCESS`. Both are limits of a test server, not of production.
4. On the migrated copy, run the **smoke checklist (section 5)**, start the **previous** image against it to learn whether the old code
   tolerates the new schema (not tested anywhere yet; matters for the rollback plan), and **time the restore** of the dump.
5. **Compare V108 and V109 between `main` and this branch** (open item A2b): `main` and the branch keep their migrations in different
   directories and V108/V109 are listed as added on the branch. If production runs `main`'s V108/V109 and their content differs, Flyway
   refuses to validate (checksum). The read-only commands are in `OPEN_ITEMS_FOR_HUMAN.md`.
6. **Announce the window** (recommendation below) to every POS and mobile user. Ask for shifts to be closed.

### 4.2 In the window

> **Decision (Stage 14): THIS release uses the manual route** (the order in 4.2a below: stop, backup, migrate, grant memberships, start the app,
> smoke test). The deploy workflow `.github/workflows/deploy-prod.yml` is **for later routine releases, not for this release**: do not
> run it for this one, and it was not changed. Everything below that is described as "the workflow" documents that later route.
> Its missing pause before the app starts (so memberships can be granted first) stays open as a later improvement (OPEN_ITEMS A18).

Recommended **window: 2 hours** for a database of the size measured above, **at night / when no sales are expected**. Size it as:
backup and verification 15 min + migration (3 × the rehearsal total, at least 20 min; it no longer has to fit in a health wait) + deploy
and health 10 min + smoke checklist 30 min + a 30 min reserve for the go/no-go decision and a rollback if needed. If the rehearsal total
exceeds 20 minutes, extend the window accordingly and do not start without the extra time.

**How a LATER routine release is started with the workflow (not this release).** (1) Push the release tag: the workflow **builds and publishes** the two images, nothing else.
(2) When that run has finished, open Actions → "Deploy to production" → **Run workflow**, choose **the tag** as the ref, **type the tag
again** to confirm. (3) The job `verify-release` checks that both images of that commit are published; (4) the job `deploy` waits for
the **required reviewers of the `production` environment**; (5) after approval it runs the six steps below, in this order, and stops at
the first that fails. A tag push alone never deploys. The manual route (no workflow) is the same steps with `backup-kaknnea-pos`,
`scripts/migrate-db.sh` and `docker compose up`.

Before approving, the person who runs the window does (the workflow does **not** do these):
a. Confirm all shifts are closed and the clients (POS and mobile) are told to stop; write down the pre-state row counts of `sales`,
   `sale_lines`, `stock_items`, `stock_movements`, `purchase_orders`, `supplier_invoices`, `inventory_snapshots`, `units`, `users`, and
   `SELECT SUM(quantity) FROM stock_items`.
b. Run the preflight by hand one last time (read-only): no BLOCKER.

The six steps of the workflow (**later routine releases only; this release does the same things by hand, in the order of 4.2a**; the application's database is untouched until step 4):
1. **Pre-flight check, while the current backend is still running**: the images are pulled (no container is restarted), then the release
   image runs `MigrateMain preflight` (read-only, SELECT-only). A **BLOCKER or an error fails the run before any downtime**: nothing was
   stopped and nothing changed.
2. **Stop the backend.** The admin container keeps running.
3. **Back up, then verify the backup file**: `backup-kaknnea-pos`, then the newest `kaknnea_pos_*.sql.gz` in `BACKUP_DIR` (default
   `/opt/kaknnea-backups`; an assumption about the installed helper, not verified) must exist, be non-empty, pass `gzip -t` and end with
   `-- Dump completed`. If the command or any check fails, the database is unchanged and the previous backend is started again. Copy the
   backup **off the VPS** afterwards (the workflow cannot).
4. **Out-of-band migration**: the release image runs `MigrateMain migrate`, then `validate`. If it **fails, the previous backend is left
   stopped on purpose** (the schema may be partly changed) and nothing is deployed: follow `ROLLBACK_PLAN.md` section 4.
5. **Deploy the image**: `docker compose up -d --no-deps backend admin` with the new image references. The new backend starts with
   migration off: it validates (instant when step 4 worked) and **refuses to start** if the schema and the files disagree.
6. **Health check**: up to 30 × 5 s for `/actuator/health`.

After the six workflow steps, by hand, in this order (the numbers continue the list above):
7. **Verify the migration result** (read-only):
   - `flyway_schema_history`: V152…V163 all `success = 1`, no failed row (`scripts/migrate-db.sh <image> info`);
   - preflight P06 now reports the 29 columns as widened (the script is a pre-flight; after the release its P01/P02 report the applied
     state as REVIEW/BLOCKER by design);
   - `SELECT code, base_unit_group, allows_fraction FROM units` — COUNT-group units are 0, others 1 (and compare with P08's list);
   - the row counts of step a are **identical** to the pre-state: V152–V163 add tables and columns and change types, they must not add,
     remove or change a business row (the only table that gains rows is the new `sale_credit_returns`, from the V154 backfill).
8. **Keep business writes off** until the smoke checklist passes: the rollback plan's point of no return is the first business write
   after the migration. The deploy started the backend, so keep the **clients** (POS, mobile, waiter, kitchen, QR) away from it until the
   go decision; use the admin/API from a trusted machine only.
9. **Grant the store memberships** (if they are not granted yet; see 4.2a): `STORE_MEMBERSHIP_PLAN.md`, option A or B. The new table is
   empty. From now on a user of an **unbound** client (the Mobile app, a browser) reaches a store only through an active membership;
   OWNER/MANAGER/ADMIN do not imply any store. A POS device bound to a register keeps working. Without this step, mobile users see no
   store, and a request that leaves the store out gets 400 "no assigned store". Verify with the read-only queries in
   `STORE_MEMBERSHIP_PLAN.md` section 6 (active users without an active membership must be 0 for everyone who needs one).
10. **Smoke checklist (section 5)**, then the **go / no-go decision** (section 6), a named person, time-boxed.
11. Re-open to users. Watch the log and the first sales closely.

### 4.2a The order, explicitly: stop, backup, migrate, grant memberships, start the app, smoke test

```
1. stop         the backend (and keep every client away)               workflow step 2
2. backup       and verify the backup file, copy it off the VPS         workflow step 3
3. migrate      MigrateMain migrate + validate (V152..V163)             workflow step 4
4. grant        store memberships (V157 created user_stores EMPTY)      NOT a workflow step
5. start        the new backend (migration off)                         workflow steps 5-6
6. smoke test   section 5, items 1-15 (16-18), then go / no-go
```

(The pre-flight runs before step 1, while the old backend is still live; it fails the run before any downtime.)

**This release: the manual route, in this order.** Commands are the ones the workflow runs (`deploy-prod.yml`), typed by the person who runs the
window on the VPS in `/opt/kaknnea-pos`; none of them has been run by the assistant, and the installed helper `backup-kaknnea-pos` is not
in the repository. `<image>` is the immutable backend image reference of the release commit (never `:latest`).

```
0. before the window   scripts/migrate-db.sh <image> preflight        read-only, backend still running; no BLOCKER; read P14 (memberships)
1. stop                docker compose -f docker-compose.prod.yml --env-file .env.prod stop backend        clients are kept away
2. backup              backup-kaknnea-pos ; then check the newest kaknnea_pos_*.sql.gz in the backup directory: non-empty, `gzip -t`,
                       `gzip -dc <file> | tail -n 1` starts with "-- Dump completed"; copy it OFF the VPS
3. migrate             scripts/migrate-db.sh <image> migrate ; scripts/migrate-db.sh <image> validate           (V152..V163)
4. grant memberships   option B (single store): optional/backfill_single_store_memberships.sql (dry run, read the guard message, then the
                       COMMIT variant) - works with the backend stopped. Option A (administrator, API) needs the running app, so with
                       option A this step is 4b: after step 5, before any client is let in.
5. start the app       BACKEND_IMAGE=<image> ADMIN_IMAGE=<admin image> docker compose -f docker-compose.prod.yml --env-file .env.prod \
                       up -d --no-deps backend admin ; wait for /actuator/health (up to 150 s); the compose file must set
                       FLYWAY_MIGRATE_ON_STARTUP to false
6. smoke test          section 5 (items 1-19); then go / no-go (section 6); then re-open to users
```

Keep the clients (POS, mobile, waiter, kitchen, QR) away from the new backend from step 1 until the go decision (step 8 below). On the manual
route nothing starts the new backend before the grant, so the order above is literal for option B.

**Later routine releases with the workflow:** the workflow has **no pause** between its migration step and its deploy step (it starts the new
backend right after the migration), so the grant would happen after the app is up; that is acceptable only while clients are kept away, and the
hold step that would make the order literal is not built (OPEN_ITEMS A18, a later improvement).

**Device setup (once per POS, before or right after the window).** A POS device must be assigned to a register or its inventory screens stay
closed ("This device is not assigned to a register"). As an owner or manager: Settings -> **Stores & Registers** (create the store if it does
not exist, then its register, e.g. REG1), then on each POS device Settings -> **Register & POS Device** -> Assign Register. Check: the
device screen shows the register and the store, and Stock Adjustments opens. (The Stores & Registers screen is in the POS app, version 1.1.0+2;
the mobile app does not have it.)

**Why the grant cannot come earlier:** `user_stores` does not exist before the migration. What can be done earlier is deciding the option
and naming the person (preflight P14, `STORE_MEMBERSHIP_PLAN.md`).

**Smoke items that depend on the grant:** 11 (mobile store gate), 15 (single-store user without `storeId`), and the all-stores check
(item 16). They must not be run before step 4.

### 4.3 After the window

- Keep the pre-migration backup and the previous images for at least 14 days (the backup script deletes dumps older than `KEEP_DAYS`,
  default 14: **copy this one elsewhere or raise `KEEP_DAYS`**).
- Next business day: run the Daily report and the Z report of the first shift; compare sales totals with the till.
- Re-run the preflight's P09/P09b (fractional quantities) to see whether anyone still needs fractions in a whole-only unit. **No unit is
  exempted for now** (decision 7); if that changes, an administrator sets `allows_fraction = 1` for that unit only.

---

## 5. Smoke test checklist (run on the rehearsal copy first, then in the window)

Use a real KG-type product (fractions allowed) and a real EACH/BOX product (whole-only). Record the expected value before acting.
(The earlier "receipt with 1.5 kg" item was **dropped** by decision 2: the POS cart is integer in this release, so a fractional line is
not something users can create from the POS; a fractional receipt is not part of the release check.)

| # | Check | Expected |
|---|---|---|
| 1 | Log in on a bound POS device; open a shift. | the register's store is used; no store picker |
| 2 | **Sale**: sell 2 of an EACH product for cash, pay, close. | sale completes; stock −2; receipt prints (Khmer and English text legible: hardware test, open items); Daily report counts it under the business day of `completed_at` |
| 3 | **Stock in**: add 2.5 KG of the KG product; then try 2.5 of the EACH product. | KG accepted (stock +2.5); EACH refused with "whole numbers" message and nothing stored; typing a 4th decimal is impossible in both apps |
| 4 | **Transfer** 1.5 KG store A → store B; complete it. | A −1.5, B +1.5, two movements, document shows 1.5; the same on EACH with 1.5 is refused |
| 5 | **Purchase receipt cost.** Note the product's cost C and its total on hand N across ALL stores. Create a purchase order for q at price p, approve, receive. | new cost = (N × C + q × p) / (N + q), 2 decimals (example from the tests: 100 on hand at 5.00, receive 10 at 8.00 → **5.27**); the stock row is +q; the movement exists |
| 6 | **Purchase receipt of a fraction**: receive 1.125 KG of a PO line of 3 KG. | open quantity shows 1.875 (third decimal kept); stock +1.125 |
| 7 | **Inventory count**: start today's count, count 7 for a whole-only product and 4.125 for the KG product, post. | counts saved; 2.5 for the whole-only product cannot be typed; variance posted as one movement |
| 8 | **Reports**: Daily report, Sales by item, COGS, Inventory valuation, Stock movements, Z report of the closed shift (print 80 mm and A4), X report. | numbers agree with the till; COGS uses each sale's own cost snapshot; Z report prints |
| 9 | **Existing fractional rows still show**: open stock and history of a product that had fractional stock before the release (P09/P09b list them). | they display and report unchanged; only NEW fractional input to a whole-only unit is refused |
| 10 | **Units screen**: open a COUNT-group unit and a KG unit. | "Allows fractions" is off / on respectively, text shows in English and Khmer |
| 11 | **Mobile**: a user without a membership sees no store (and a call without `storeId` gets 400 "no assigned store"); after a membership is granted the store appears; a stock-in works. | as described; this is V157 |
| 12 | **Supplier invoice**: enter a bill with a number that has a trailing space; enter the same number twice for one supplier. | both refused by the application/database (V158/V159); the same number for another supplier is accepted |
| 13 | **Health**: `/actuator/health` is UP; backend log has no repeating errors; `flyway_schema_history` has no failed row. | clean |
| 14 | **Product cost is protected**: open an item, note its cost; change only its price and save; then use **Adjust cost** with a reason. | the cost field is read-only while editing and is unchanged after the save; Adjust cost needs a reason, changes the cost, and an audit entry `PRODUCT_COST_ADJUST` exists; a goods receipt afterwards still folds its cost in normally |
| 15 | **Single-store user, no `storeId`** (API_CHANGES.md section 2): sign in as a user with exactly ONE membership (Mobile or a browser, not a bound POS device) and call stock adjust, stock-in, the stock list and a stock count **without** a `storeId`; then as a user with TWO memberships (or none) call the same without it. | the single-store user's calls succeed and act on their one store (check the store of the stock row/movement); the two-store user gets 400 `this user has several stores, send storeId`; the user with none gets 400 `this user has no assigned store`; naming a store the user does not have is 403 |
| 16 | **No screen relies on an all-stores read** (Stage 13: none was found in the current POS and mobile apps; every inventory read passes the signed-in store). Open the inventory movements, count, valuation and summary screens in both apps as a user with ONE store, then as a user with TWO stores (select each). | each screen shows the selected store's data; none shows an error because no store was sent; a two-store user on Mobile must pick a store before the screens load. Record any screen that shows nothing or 400 |
| 17 | **The other apps still work** (waiter order, kitchen display, QR menu, customer display, barcode scanner; none calls a store-scoped endpoint): sign in on the waiter app, create a table order; open it on the kitchen display, start cooking and finish it; confirm 'customer received' on the waiter app; place one QR order; pair the customer display and the barcode scanner once. On an installation with SEVERAL stores note that the order-time stock check is skipped for waiter/QR orders (the shift has no store yet); stock is checked when the order is paid. | each step completes; kitchen and waiter apps show quantities correctly (decimal quantities parse); no 400/403 from any of these apps |
| 18 | **Inventory valuation report is scoped**: `GET /api/reports/inventory-valuation` (or the valuation screen) as the OWNER with no store, as a single-store user with no store, and as that user naming another store. | owner: all stores; single-store user: only their store; other store: 403 |
| 19 | **Device and register setup**: on a POS device, open Settings -> Register & POS Device; as an owner create a store/register in Settings -> Stores & Registers if none exists, assign the register, open Stock Adjustments. | the device shows its register and store; inventory screens open; the top banner of an inventory screen names the store |

Any failure of 2, 3, 4, 5, 8, 14, 15, 17 or 18 is a **no-go** candidate (section 6).

---

## 6. Go / no-go criteria

**GO only if all are true** at the decision point (after the smoke checklist, before any business write):

- the pre-migration backup exists, is off the VPS and its restore was proven;
- every migration V152–V163 is recorded successful, none failed, none repeated, and the new backend started with migration **off**;
- the pre/post row counts reconcile and no data was lost or altered by the migration;
- checklist items 1–19 pass, in particular sale (2), stock-in (3), transfer (4), purchase cost (5), reports (8), cost protection (14), single-store user without a `storeId` (15);
- the membership preflight (P14) was read and the memberships were granted per `STORE_MEMBERSHIP_PLAN.md`, and the verification query shows no needed user without one;
- the printed receipt and Z report are legible on the **real printer** (2, 8) — until a physical printer test has been done, this release
  is **not** declared ready (it has never been verified on hardware);
- the backend log shows no repeating error and health stays UP for at least 15 minutes with no traffic and 15 minutes with the first
  controlled traffic;
- the person named in 3.8 for the decision says go.

**NO-GO (roll back, or fix forward if listed in `ROLLBACK_PLAN.md` as safe to fix forward) if any:**

- a migration failed and cannot be repaired within the window by the documented steps;
- any checklist item 2, 3, 4, 5, 8, 14, 15, 17 or 18 fails, or a total in a report disagrees with the till;
- stock quantities or costs differ from the pre-state without a business transaction;
- the previous image was not recorded (no way back to a known version);
- the window is about to end before the checklist is complete (do not leave the system half-verified: decide, and if no-go, roll back while no business write has happened).

**Before the window, the release is a NO-GO** if any precondition in section 3 is open. As of this document, these are open:
production preflight not run, no rehearsal on a production copy (including the container wiring of the out-of-band migration), restore
of the backup not proven, no reviewed commit, the `production` environment's required reviewers not confirmed, no printer test,
VPS/GHCR/rollback procedures unverified, V108/V109 difference between `main` and the branch not checked, credential history unresolved,
production's Flyway version unknown.
