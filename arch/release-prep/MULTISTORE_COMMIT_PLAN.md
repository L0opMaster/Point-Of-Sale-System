# Multi-store: commit plan (branch `feature/multistore`)

Prepared 2026-10-20 (Step 12). **No git command was run to make this.** The owner runs every git command. Paths are relative to `MenaLeabTest/`.
Written for: the owner. Same method as `ROLES_COMMIT_PLAN.md` (swap files to the previous state, commit, swap back).

## 0. The lists (exact, generated from `/home/luffy/KAKNNEA/multistore-backups/FILES.txt` by `/home/luffy/KAKNNEA/multistore-tools/make_commit_lists.py`)
In `release-prep/multistore-commit-plan/`:

| List | Meaning |
|---|---|
| `multistore-new.txt` | files created by multistore (migrations V176-V181, backend classes, tests, Flutter files, release documents) |
| `multistore-modified-only.txt` | existing files changed by multistore only (no roles change in them) |
| `overlap-with-roles.txt` | existing files that ALSO carry roles changes (the roles version is the "before" state of multistore) |
| `also-has-inventory-changes.txt` | subset of the overlap that also carries inventory work (ARB and generated localization files, `OPEN_ITEMS...`, etc.) |
| `pre-multistore-source.txt` | for every modified file: the step folder (`step2`..`step12`) whose backup is its state **before multistore** (the earliest step that touched it) |

Counts at preparation: see the end of `local-release-reports/MULTISTORE_STEP12_FINAL_REPORT.md` (files changed). `/home/luffy/KAKNNEA/multistore-holding/` holds the CURRENT version of every multistore file with sha256 in `MANIFEST.txt` (regenerate with the script after any later edit). Backups: `/home/luffy/KAKNNEA/multistore-backups/step2..step12/<path>`.
Never commit: `target/`, `build/`, `.dart_tool/`, the scratch folders under `/tmp`, `local-release-reports/*-backups/`.

State now: **inventory, roles and multistore are mixed in the working tree.** Commit order: inventory -> roles (see `ROLES_COMMIT_PLAN.md`, which gives the first two) -> multistore, the last one from the tree after roles is committed.

## 1. Get to the roles-committed state (before the multistore commits)
If the roles commits are already in and the tree still holds multistore edits, nothing to do: the multistore edits are exactly the diff. Otherwise, to build the multistore commit on top of roles:
```
cd /path/to/kaknneapos/MenaLeabTest
H=/home/luffy/KAKNNEA/multistore-holding; K=/home/luffy/KAKNNEA/multistore-backups; L=release-prep/multistore-commit-plan
cp $L/*.txt /tmp/                                   # keep the lists (the new files are deleted below)
# new files go away (their current version is in $H); modified files go back to the state before multistore
while read f; do rm -f "$f"; done < /tmp/multistore-new.txt
while IFS=$'\t' read f step; do cp "$K/$step/$f" "$f"; done < /tmp/pre-multistore-source.txt
```
Check: the highest migration is V175; `grep -rl "StoreScopeGuard" backend-spring-boot/src` prints nothing; `mvn -o test` passes the roles-state suite (about 1957 minus the multistore tests: see the Step reports for the baseline per step); both Flutter suites pass (POS with the 6 known failures). Careful: the generated ARB / localization files (`app_en.arb`, `app_km.arb`, `app_localizations*.dart`) in both apps are roles+inventory+multistore overlap; the earliest backup is the state before the first multistore step touched them, which is right.

## 2. Bring multistore back and commit it
```
grep -v '^#' $H/MANIFEST.txt | cut -f4 | while read f; do mkdir -p "$(dirname "$f")"; cp "$H/$f" "$f"; done
grep -v '^#' $H/MANIFEST.txt | awk -F'\t' '{print $3"  "$4}' | sha256sum -c --quiet     # silent = identical to the manifest
cd ..                                                                                    # repo root
git switch -c feature/multistore
sed 's|^|MenaLeabTest/|' MenaLeabTest/release-prep/multistore-commit-plan/{multistore-new,multistore-modified-only,overlap-with-roles}.txt > /tmp/multistore-all.txt
git add --pathspec-from-file=/tmp/multistore-all.txt
git status --short | grep -v '^A\|^M'                                                    # nothing multistore-related left unstaged
```
Warning: if you edited an overlap file after the holding copy was made, copying from holding overwrites that edit: `diff` first.

## 3. Proposed commits
| # | Commit | Files |
|---|---|---|
| M1 | `feat(backend): multi-store scope for held tickets, tables, reservations, kitchen, settings, numbers, finance, Z Report, daily close (V176-V181)` | all `backend-spring-boot/src/main` in the lists |
| M2 | `test(backend): multi-store tests` | all `backend-spring-boot/src/test` in the lists |
| M3 | `feat(pos): store header, daily close, per-store finance and report screens` | `frontend-flutter-pos/lib` and `/test` in the lists |
| M4 | `feat(mobile): store switcher, All stores on reports, per-store finance forms` | `frontend_flutter_mobile_app` in the lists |
| M5 | `feat(qr-menu): branch name` | `frontend_flutter_qr_menu` files in the lists (read-only app, one allowed edit in Step 6) |
| M6 | `docs: multi-store decisions, reports, release and commit plans, API changes` | `local-release-reports/MULTISTORE_*`, `release-prep/MULTISTORE_*`, `release-prep/multistore*`, `release-prep/API_CHANGES.md` |
R1/R2-style splitting inside one app needs `git add -p` where a file is in the overlap list (it also has roles changes already committed, so only the multistore hunks are new).
