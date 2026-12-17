# Roles & permissions: commit plan (branch `security/roles-permissions`)

Updated 2026-10-19 after Stage 2B.1 (first written after Phase 2B on 2026-10-18). **No git command was run to make this.** The owner runs every git command.
Paths in the lists are relative to `MenaLeabTest/`. Lists are in `release-prep/roles-commit-plan/` and are exact:

| List | Files | Meaning |
|---|---|---|
| `roles-new.txt` | 92 | created by roles: migrations V164-V175, backend classes, tests and test support, release documents and SQL, the reports, and the Phase 2B Flutter files (POS and mobile) |
| `roles-modified-only.txt` | 135 | existing files changed only by roles (no inventory change in them) |
| `overlap-with-inventory.txt` | 82 | existing files that carry inventory work AND roles changes (51 backend/doc files from 2A, `OPEN_ITEMS_FOR_HUMAN.md`, `KHMER_STRINGS_REVIEW.md`, the ARB and generated localization files of both apps, and other Flutter files the inventory work also touched) |
| `roles-2b-files.txt` | 168 | the Phase 2B and Stage 2B.1 subset (new / modified, and whether each also has inventory changes). Every line is also in one of the three lists above |

Total **309** roles files (92 + 135 + 82). `/home/luffy/KAKNNEA/roles-holding/` holds the current version of all 309 with sha256 in `MANIFEST.txt`, plus `_pre_roles_backups/` (copies of the 2A and 2A.1 backups) `_pre_2b_backups/` (the state of each file just before Phase 2B) and `_pre_2b1_backups/` (the state before Stage 2B.1).
Never commit: `local-release-reports/roles-2a-backups/`, `local-release-reports/roles-2a1-backups/`, `target/`, any `android/.gradle/` folder, `build/`, `.dart_tool/`.
State of the tree now: **roles and inventory are mixed** (all 277 present, sha256 matching the manifest). The inventory release must be committed first, from the inventory-only state.

## 1. Switch to the inventory-only state (before the inventory commits)

The pre-roles version of a file is, in this order: `local-release-reports/roles-2a-backups/<file>`, else `local-release-reports/roles-2a1-backups/<file>`, else (files that only Phase 2B touched) `/home/luffy/KAKNNEA/roles-holding/_pre_2b_backups/<file>`. Read this plan from `roles-holding/` first: the `rm` below deletes it from the project.
```
cd /path/to/kaknneapos/MenaLeabTest        # the parent of this folder is the repo root
H=/home/luffy/KAKNNEA/roles-holding; B=local-release-reports; L=release-prep/roles-commit-plan
cp $L/roles-new.txt $L/roles-modified-only.txt $L/overlap-with-inventory.txt /tmp/      # keep the lists, they are deleted with the new files
# 1. roles-created files go away (their current version is in $H)
while read f; do rm -f "$f"; done < /tmp/roles-new.txt
# 2. every other roles file goes back to its pre-roles version
cat /tmp/roles-modified-only.txt /tmp/overlap-with-inventory.txt | while read f; do
  if   [ -e "$B/roles-2a-backups/$f"  ]; then cp "$B/roles-2a-backups/$f"  "$f"
  elif [ -e "$B/roles-2a1-backups/$f" ]; then cp "$B/roles-2a1-backups/$f" "$f"
  else cp "$H/_pre_2b_backups/$f" "$f"; fi
done
```
Careful: `PolicyGate`, `SecurityPolicyService` and `AuthorityService` are roles-created (in `roles-new.txt`): they are deleted, never restored from a backup. Four backups are reconstructions, not copies (see the 2B report, section 9): the POS `app_en.arb`, `app_km.arb` and the three generated `app_localizations*.dart`, and the mobile `reports_hub_screen.dart`; check those against your own inventory work before committing. Stage 2B.1 adds nothing to this list for the swap (its own before-state copies are in `_pre_2b1_backups/`, of which the mobile ARB/generated ones are reconstructions too).
Check: the highest migration is V163; `grep -rl "PolicyGate\|ApprovalCoordinator" backend-spring-boot/src frontend-flutter-pos/lib frontend_flutter_mobile_app/lib` prints nothing; `mvn -o test` (disposable database) passes about 1631 tests; both Flutter suites pass (POS with the 6 known failures, `render_receipt_png_test` excluded). Then commit as `COMMIT_PLAN.md` says.
If you edit inventory files after the holding copy was made, re-check the overlap files by hand: the backups are the state at the start of roles (2A) or of 2B.

## 2. Bring the roles state back and commit it on its own branch

```
# from MenaLeabTest/, after the inventory commits are in
H=/home/luffy/KAKNNEA/roles-holding
grep -v '^#' $H/MANIFEST.txt | cut -f4 | while read f; do mkdir -p "$(dirname "$f")"; cp "$H/$f" "$f"; done
grep -v '^#' $H/MANIFEST.txt | awk -F'\t' '{print $3"  "$4}' | sha256sum -c --quiet      # silent = every file identical to the manifest
cd ..                                                     # repo root
git switch -c security/roles-permissions
sed 's|^|MenaLeabTest/|' MenaLeabTest/release-prep/roles-commit-plan/roles-new.txt MenaLeabTest/release-prep/roles-commit-plan/roles-modified-only.txt MenaLeabTest/release-prep/roles-commit-plan/overlap-with-inventory.txt > /tmp/roles-all.txt
wc -l /tmp/roles-all.txt                                  # 309
git add --pathspec-from-file=/tmp/roles-all.txt
git status --short | grep -v '^A\|^M'                     # nothing roles-related should be left unstaged
```
Warning: if the inventory work changed an overlap file after the holding copy was made, copying from holding would overwrite that change. Compare first (`diff` against the committed version).

## 3. Proposed commits

The simplest safe split (R1 and R2 touch the same files, so a finer split needs `git add -p`):

| # | Commit | Files |
|---|---|---|
| R1 | `feat(backend): roles, permissions, approvals, audit/enforce policy, token revocation, role admin API, void and refund rules (V164-V175)` | all of `backend-spring-boot/src/main` in the lists |
| R2 | `test(backend): roles-release tests and seeded-role test support` | all of `backend-spring-boot/src/test` in the lists |
| R3 | `feat(pos): permission-based menus and buttons, manager approval dialog, role screen, approval limits` | all of `frontend-flutter-pos/` in the lists (lib, tests, generated localization files) |
| R4 | `feat(mobile): permission-based menus, manager approval dialog, role screen, approval limits` | all of `frontend_flutter_mobile_app/` in the lists |
| R5 | `docs(release): roles release plan, rollback, commit plan, preflight and approvals SQL, design, Khmer review, stage reports` | `release-prep/*` and `local-release-reports/ROLES_*` in the lists |

Select with e.g. `git add MenaLeabTest/backend-spring-boot/src/main` (only roles files differ then, once the inventory is committed), then `src/test`, `MenaLeabTest/frontend-flutter-pos`, `MenaLeabTest/frontend_flutter_mobile_app`, then the docs. After the commits `git status` must show nothing but the backups folders, `target/` and the `android/.gradle/` cache files.

## 4. Checks (state of this plan)

Backend `mvn -o test` on the disposable database: **1767 tests, 0 failures, 0 skipped**. POS Flutter: 1696 completed excluding the hanging developer tool `render_receipt_png_test`, 1690 pass, the 6 known failures only. Mobile Flutter: 477 pass. Highest migration V175. Defaults: AUDIT mode (receipt list enforced from day one); cash-out limit seeded 400000 KHR / 100 USD; refund limit seeded 200000 KHR / 50 USD / 50 (2B.2). Non-cash refunds always need a second POS_REFUND user (OWNER exempt).
