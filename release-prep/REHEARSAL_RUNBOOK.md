# Rehearsal runbook: restore a production backup, migrate it, start the release, smoke-test it, destroy it

Prepared 2026-10-17 (Stage 10). **Written, never run.** Passing this rehearsal does not make the release ready; it produces the numbers and the evidence the go/no-go decision needs (`RELEASE_PLAN.md` sections 3, 5 and 6).

> **The restored data is real customer data** (names, phones, sales, staff accounts, password hashes). Treat the rehearsal machine like production: it must not be shared, must not be reachable from the network, must not be backed up or synced (no cloud drive, no Time Machine), no screenshots or logs of rows leave it, and **step 11 (destroy) is part of the rehearsal, not optional**. If the machine is lost or shared before step 11, tell the owner: that is a data incident.

**Not for the production VPS.** Run this on a non-production machine (a laptop or a throw-away VM) that has Docker with Compose v2 and about 3× the backup's size in free disk. Nothing below touches production: the only production contact is that you copy an existing backup file *off* it beforehand, which the owner does.

## 0. Before you start

- The owner has copied a recent production backup (`kaknnea_pos_*.sql.gz`, taken by `backup-kaknnea-pos`) to the machine, with the *same MySQL minor version* known (production runs `mysql:8.0`; use the same tag as `docker-compose.prod.yml`).
- The release commit is checked out **clean** (`git status` empty) and is the one that would be tagged. Write down its SHA.
- Pick a working folder outside the repository, for example `~/rehearsal`, with permissions `700`. Every file below goes there.
- Never `cat`, `echo` or paste a password, `.env` file or dump contents into a terminal log, chat or ticket. The commands below read secrets from files.
- Do **not** use `docker-compose.prod.yml` or `.env.prod`: they point at production names and volumes. The rehearsal uses plain `docker run` on its own network.

## 1. Record the starting facts (write them in the record sheet, section 12)

- Date, machine, who is running it, release commit SHA, MySQL image tag.
- Backup file name, its age, size (`ls -l`), and the result of `gzip -t <file>` and `gzip -dc <file> | tail -n 1` (must be `-- Dump completed ...`). **If this fails the backup is bad: stop, that is itself a no-go finding.**
- Disk free before and after (`df -h`).

## 2. Create an isolated MySQL and restore the backup (time it)

```
mkdir -p ~/rehearsal && chmod 700 ~/rehearsal && cd ~/rehearsal
umask 077
openssl rand -hex 24 > mysql_root.pw ; openssl rand -hex 24 > app_db.pw ; openssl rand -hex 32 > jwt.pw
docker network create rehearsal-net
docker run -d --name rehearsal-mysql --network rehearsal-net \
  -p 127.0.0.1:33306:3306 --tmpfs /var/lib/mysql:rw,size=8g \
  -e MYSQL_ROOT_PASSWORD="$(cat mysql_root.pw)" \
  mysql:8.0 --max-connections=300 --character-set-server=utf8mb4
```

- `127.0.0.1` binding and `--tmpfs` are deliberate: loopback only, and the data vanishes when the container stops (adjust `size` to the dump; if the data does not fit in RAM use a named volume and remove it in step 11).
- Wait until `docker exec rehearsal-mysql mysqladmin ping -uroot -p"$(cat ~/rehearsal/mysql_root.pw)"` answers.
- Create the database and an application account **named differently from production's** (so no production name is reused):

```
docker exec -i rehearsal-mysql mysql -uroot -p"$(cat mysql_root.pw)" -e \
  "CREATE DATABASE kaknnea_pos CHARACTER SET utf8mb4; CREATE USER 'rehearsal_app'@'%' IDENTIFIED BY '$(cat app_db.pw)'; GRANT ALL ON kaknnea_pos.* TO 'rehearsal_app'@'%';"
```

- Restore, timed, with the schema named in the dump (check with `gzip -dc <file> | head -n 40 | grep -i "use \|create database"`; if the dump does not select a database, add `kaknnea_pos` to the mysql command):

```
time (gzip -dc /path/to/kaknnea_pos_YYYYMMDD_HHMMSS.sql.gz | docker exec -i rehearsal-mysql mysql -uroot -p"$(cat mysql_root.pw)" kaknnea_pos)
```

**Record:** restore wall-clock time (this is also the *restore-from-backup* time the rollback plan needs), any error line (an error is a finding: the backup may be incomplete), and that it ended without error.

## 3. Take the "before" facts (read-only)

Run and save (counts only; do not export rows):

- `SELECT version, success FROM flyway_schema_history ORDER BY installed_rank DESC LIMIT 5;` (expected last version: production's; **record it, it settles the open item "production's Flyway version is unknown"**).
- Row counts of `sales`, `sale_lines`, `stock_items`, `stock_movements`, `purchase_orders`, `supplier_invoices`, `inventory_snapshots`, `units`, `users`, and `SELECT SUM(quantity) FROM stock_items`.
- Database size: `SELECT ROUND(SUM(data_length+index_length)/1048576) AS mb FROM information_schema.tables WHERE table_schema='kaknnea_pos';`

## 4. Build the real image (time it)

From the clean checkout of the release commit:

```
cd <repo>/MenaLeabTest/backend-spring-boot
time docker build -t rehearsal-backend:$(git rev-parse --short HEAD) .
```

(`git rev-parse` is read-only. If you prefer not to run git, type the short SHA by hand.) This is the image whose `MigrateMain` and migration files the release will use; do not substitute a locally built jar. **Record:** build time, image digest (`docker image inspect --format '{{.Id}}' <tag>`), (the Dockerfile builds with `-DskipTests`: the image build proves nothing about tests; the suites are a separate step).

Make an environment file for the one-off containers, mode 600, **not inside the repository**:

```
cat > ~/rehearsal/app.env <<EOF
DB_URL=jdbc:mysql://rehearsal-mysql:3306/kaknnea_pos?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC
DB_USER=rehearsal_app
DB_PASSWORD=$(cat ~/rehearsal/app_db.pw)
JWT_SECRET=$(cat ~/rehearsal/jwt.pw)
EOF
chmod 600 ~/rehearsal/app.env
```

Set `IMG=rehearsal-backend:<sha>` in your shell for the following steps, and use a helper so every tool call is identical to the workflow's:

```
migrate_tool() { docker run --rm --network rehearsal-net --env-file ~/rehearsal/app.env \
  --entrypoint java "$IMG" -cp /app/app.jar -Dloader.main=com.kaknnea.pos.tools.MigrateMain \
  org.springframework.boot.loader.launch.PropertiesLauncher "$@"; }
```

This is the container call that has **never run in a real image** (open item): if it fails here (class path, loader, entrypoint), that is the most valuable finding of the rehearsal; fix `scripts/migrate-db.sh` and `deploy-prod.yml` before anything else.

## 5. Preflight (read-only; time it)

```
time migrate_tool preflight          # exit code 0 = no BLOCKER
echo "exit=$?"
```

Save the summary rows (verdict per check). **Do not run `--details` and do not keep its output**: it lists offending rows that hold business data. Record every `REVIEW` and `BLOCKER` by check id (P01 to P13) and a decision for each. Note P09b (fractional rows per COUNT unit) and P13 (accounts named like the development default). A BLOCKER here is exactly what the real deploy would stop on: hand-fix the cause in the restored copy, record *what* you fixed, and repeat the preflight until clean. The same fix must then be applied to production before the window.

## 6. Backup (run it and prove the file)

Run the same kind of logical backup the deploy takes, against the rehearsal database, and apply the **same verification the workflow applies**:

```
cd ~/rehearsal
time docker exec rehearsal-mysql mysqldump -uroot -p"$(cat mysql_root.pw)" --single-transaction --routines --triggers kaknnea_pos | gzip > pre_migration.sql.gz
test -s pre_migration.sql.gz && gzip -t pre_migration.sql.gz && gzip -dc pre_migration.sql.gz | tail -n 1 | grep -q '^-- Dump completed' && echo "backup verified"
ls -l pre_migration.sql.gz
```

(The installed `backup-kaknnea-pos` is not in the repository and cannot be run here: this step proves the *method* and its time; the real script's output location and marker are still an open item to confirm on the VPS.) **Record:** time, size, "backup verified" or the failing check. Then **prove a restore of it**: create a second database `kaknnea_pos_restore_check`, load `pre_migration.sql.gz` into it, compare the row counts of step 3, drop it. Record the time. (This closes "restoring a backup has never been proven" for the *method*.)

## 7. Migrate with `MigrateMain` in the container (time each migration)

```
start=$(date +%s)
time migrate_tool info                 # all pending migrations listed? record the count and versions
time migrate_tool migrate              # exit code 0
echo "exit=$? total_seconds=$(( $(date +%s) - start ))"
time migrate_tool validate             # must say nothing is pending
```

**Per-migration duration.** Flyway records each one:

```
docker exec -i rehearsal-mysql mysql -uroot -p"$(cat mysql_root.pw)" kaknnea_pos -e \
 "SELECT version, description, execution_time AS ms, success FROM flyway_schema_history WHERE installed_rank > (SELECT MAX(installed_rank) FROM flyway_schema_history WHERE version = '<last version recorded in step 3>') ORDER BY installed_rank;"
```

Copy the table (versions, ms, success) into the record sheet. Sum it, compare to the wall-clock total, and convert to the window: the release plan sizes the migration slot as **3 × this total, at least 20 minutes**. If V152 to V163 total more than 20 minutes, the window must grow.

Also record: peak disk use, any warning in the output, and `SELECT COUNT(*) FROM flyway_schema_history WHERE success = 0;` (must be 0).

Rows after: repeat the step-3 counts. **They must equal the step-3 counts** (V152 to V163 add tables and columns and change types; they change no business rows). Any difference is a no-go finding.

Optional, valuable: restore step 6's backup into a fresh schema again and run `migrate_tool migrate` with `-e FLYWAY_TARGET=<version>` set in the env file to rehearse a staged release, and kill nothing while it runs (a killed `ALTER TABLE` leaves a half-applied state, see `ROLLBACK_PLAN.md`).

## 7b. Grant the store memberships (between the migration and the start)

The release order is stop, backup, migrate, **grant memberships**, start the app, smoke test (`RELEASE_PLAN.md` 4.2a). On the rehearsal copy, after the migration and before step 8: read preflight P14 (step 5 output), then rehearse the chosen option from `STORE_MEMBERSHIP_PLAN.md` on the restored copy. Option B is a database script: run `optional/backfill_single_store_memberships.sql` (it rolls back by default; read its guard message, then run the COMMIT variant) and record the number of memberships before and after; it refuses with a message when the copy has more than one store. For option A the API needs the running app, so do it after step 8 and before the smoke test. Never run either against anything but the restored copy.

## 8. Start the application with migration off

```
docker run -d --name rehearsal-backend --network rehearsal-net --env-file ~/rehearsal/app.env \
  -e FLYWAY_MIGRATE_ON_STARTUP=false -p 127.0.0.1:18081:8081 "$IMG"
```

Check, within 150 s (the workflow's health window): `curl -sf http://127.0.0.1:18081/actuator/health` (the container listens on 8081 in the workflow's check; if the image uses another management port, use that and note it). Record the time to healthy and whether the log (`docker logs rehearsal-backend`, **look at it, do not save or paste it**: it can contain business data) shows repeating errors. Then prove the guard: restore step 6's backup into a *third* schema, point a second container at it with migration off, and confirm it **refuses to start** with a pending-migration message. Drop that schema.

Optional but asked by the release plan (4.1 step 4): start the **previous** production image against the migrated copy and write down whether it tolerates the new schema (matters for rollback).

## 9. Smoke checklist

Run `RELEASE_PLAN.md` section 5, items 1 to 19, against the rehearsal backend. The POS and mobile apps must point at `http://127.0.0.1:18081` (the rehearsal machine only). Staff accounts in the restored copy carry production password hashes: **do not guess passwords**; create a rehearsal-only owner account in the restored database (or ask the owner for a rehearsal reset), and delete it with everything else in step 11.
Items 2 and 8 print: unless a printer is attached to the rehearsal machine, mark "printed output" as **not tested** (the physical printer test stays open). Record pass, fail or not-tested for every item with the observed value (for item 5 the new cost, for item 14 the audit entry).
Do not create any sale, customer or receipt that looks real: use clearly named test products and customers.

## 10. Record sheet (fill during the run; keep the filled sheet **without** row data)

| Item | Value |
|---|---|
| Date, machine, operator | |
| Release commit SHA, image id, MySQL tag | |
| Backup file name, age, size, `gzip -t`, completion marker | |
| Production Flyway version found (step 3) | |
| Restore time | |
| Database size (MB) | |
| Image build time | |
| Preflight verdicts P01 to P13 (OK/REVIEW/BLOCKER) and decisions | |
| Preflight run time | |
| Backup time, size, marker, restore-check time | |
| Pending migrations (count, versions) | |
| **Per migration: version, ms, success** | |
| Migration wall-clock total | |
| Counts before = counts after? | |
| `validate` after migrate | |
| Time to healthy with migration off | |
| Refusal on a pending schema shown? | |
| Previous image tolerated the new schema? | |
| Smoke items 1 to 19: pass / fail / not tested | |
| Anything unexpected | |

## 11. Destroy the restored data (do not skip)

```
docker rm -f rehearsal-backend rehearsal-mysql 2>/dev/null
docker volume ls --filter name=rehearsal -q | xargs -r docker volume rm
docker network rm rehearsal-net
docker rmi rehearsal-backend:<sha>     # optional; the image holds no data
shred -u ~/rehearsal/pre_migration.sql.gz ~/rehearsal/*.pw ~/rehearsal/app.env
shred -u /path/to/kaknnea_pos_YYYYMMDD_HHMMSS.sql.gz       # the production backup copy
rmdir ~/rehearsal 2>/dev/null; ls -la ~/rehearsal 2>&1 | head
docker ps -a --filter name=rehearsal -q ; docker volume ls --filter name=rehearsal -q    # both must print nothing
```

`shred` is weak on SSDs and journaling file systems; for real protection the machine should use full-disk encryption (check before step 2) and, for a throw-away VM, be deleted. Also empty the shell history lines that contain file names, and confirm no copy of the backup sits in Downloads, a cloud-synced folder, or a mail attachment. Write down who confirmed the destruction and when.

## 12. Go / no-go from this rehearsal

The rehearsal **supports a go** only if **all** of these hold (they do not by themselves make the release ready; the open items in `OPEN_ITEMS_FOR_HUMAN.md`, the physical printer test and the reviewers setting are separate):

- the backup restored without error and the dump ends with the completion marker; a restore of the *pre-migration* backup also matched the counts;
- `MigrateMain` ran in the **real image** (info, preflight, migrate, validate), exit code 0 each, with no failed row in `flyway_schema_history`;
- the preflight has no BLOCKER on this data (or each was hand-fixed and the fix is written down for production), every REVIEW has a decision, and the production Flyway version is recorded and agrees with what the branch expects (V108/V109 question included);
- row counts before and after the migration are identical;
- the application started with migration off and reported healthy, **and refused to start** on a pending schema;
- smoke items 2, 3, 4, 5, 8, 14, 15, 17 and 18 passed (printed output: not tested counts as open, not as pass);
- the measured migration total fits the window (3 × total, at least 20 minutes, inside the 2-hour window) and the restore time fits the rollback plan;
- step 11 was completed and confirmed.

It is a **no-go** if any of the above fails, if a migration needs a manual fix not yet written into the release plan, if the container call needs a change not yet made in the scripts and the workflow, or if the destruction in step 11 cannot be confirmed. A no-go means: fix, then run the rehearsal again on a fresh restore (never re-use a partly migrated copy).
