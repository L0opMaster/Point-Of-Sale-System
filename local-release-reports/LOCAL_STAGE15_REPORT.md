# Local Stage 15 report: Stores & Registers screen (POS app)

Date: 2026-10-17. **Nothing here implies production readiness. The release is NOT ready.** No backend, Angular or mobile file changed. No git command was run, `.git` was not read.

## Why
A fresh database has no register, and neither Flutter app could create a store or a register, so a POS device could not be assigned to a register ("This device is not assigned to a register"; "No registers are available to assign"). Creating them needed `curl`. The owner asked for an in-app screen instead of a new Flutter project.

## What was added (POS app only)
- **Settings -> Stores & Registers** (route `/stores-registers`, tile next to "Register & POS Device"): lists every store with its registers; add and edit a store (name, address, phone); add a register to a store (code, name); rename a register; switch a register on or off. Assigning THIS device to a register stays on "Register & POS Device" (it must run on the device).
- Offered only to OWNER, MANAGER, ADMIN or PERM_SHIFT_MANAGE (the existing `RegisterAccess.canManageDeviceRegister`); a cashier sees a "not allowed" message and nothing is requested. The backend stays the authority: a 403 shows "You do not have permission to do this."; any other refusal shows the server's reason; nothing is changed on a refusal. Note: the backend requires `PERM_STORE_MANAGE` to create or edit a **store**, and the owner role may not carry it (not verified); if it does not, the store buttons answer 403 and the permission has to be granted.
- Calls used (all existed): `GET/POST /api/stores`, `PUT /api/stores/{id}`, `GET/POST /api/registers`, `PUT /api/registers/{id}`.
- 21 new strings `storesRegisters*` in English and a draft Khmer (listed in `KHMER_STRINGS_REVIEW.md`, section D; AI draft, unreviewed). Generated l10n files regenerated.

## Files
Backups: `/tmp/claude-1000/-home-luffy-KAKNNEA-home-pril-kaknneapos/37f309fb-5c22-404a-b85d-f4f26424d122/scratchpad/bak15/` (`main.dart`, `settings_modules_screen.dart`, both `.arb`, `gen/` generated l10n, `docs/`).
- Created (under `MenaLeabTest/frontend-flutter-pos/`): `lib/core/services/store_admin_service.dart`, `lib/features/pos/screens/stores_registers_screen.dart`, `test/stores_registers_screen_test.dart`; this report.
- Edited: `lib/main.dart`, `lib/features/pos/screens/settings_modules_screen.dart`, `lib/l10n/app_en.arb`, `lib/l10n/app_km.arb`, `lib/l10n/generated/app_localizations*.dart` (regenerated); `release-prep/RELEASE_PLAN.md` (device-setup paragraph, smoke item 19), `release-prep/REHEARSAL_RUNBOOK.md` (items 1 to 19), `release-prep/KHMER_STRINGS_REVIEW.md`, `release-prep/COMMIT_PLAN.md`, `release-prep/commit-plan/commit-03.txt`, `commit-06.txt`.

## Tests
| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| `stores_registers_screen_test.dart` (new) | 8 | 8 | 0 | 0 | owner sees stores and registers; cashier offered nothing; add store (and name required); add register; switch off sends only the flag; rename sends only the name; 403 and server-reason messages |
| POS Flutter full (`render_receipt_png_test` excluded) | 1576 | 1570 | 6 | 0 | the 6 are the known pre-existing failures: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test`, `settings_modules_screen_test` (checked by file name); was 1562 pass, +8 new |
| Backend, mobile | not run | | | | no file changed |

## Disclosures and open points
- Every edited file was backed up first.
- The screen is not in the mobile app. Not manually clicked through against a real backend: only widget tests with a fake service were run.
- **Store creation fix (found by the owner):** `POST/PUT /api/stores` returned 403 for the owner because it required `PERM_STORE_MANAGE`, a permission no migration creates. `StoreController` now allows the OWNER or ADMIN role (or that permission); a manager cannot. The screen shows Add store / edit store only to those roles (`RegisterAccess.canManageStores`). New backend test `StoreManageAuthorizationIntegrationTest` (3) and 2 new screen tests; backups in `bak17/`. See `API_CHANGES.md` 2.3 and OPEN_ITEMS A22.
- **Permission seeded + Force Close from Shift History (owner request):** new migration `V163__add_store_manage_permission.sql` creates `STORE_MANAGE` and grants it to OWNER, ADMIN, SYSTEM_ADMIN (visible in the Roles screen; log in again afterwards); test `StoreManagePermissionSeedIntegrationTest` (2). Shift History now shows a **Force Close Shift** button on each OPEN shift to owners/managers (`shift_history_screen.dart`: counted cash, reason, manager e-mail/password; reuses the existing force-close service call and strings; the server decides CLOSED or pending approval); `shift_history_force_close_test.dart` (4). Backups in `bak18/`. The migration list is now V152 to V163 in the release documents.
- Follow-up in the same stage: the POS sidebar footer no longer shows the fixed text "Kaknnea Store" / "v1.0". `PosDrawerFooter` (in `_pos_drawer.dart`, backed up in `bak16/`) shows the store and register of the device (from the backend, via its register, e.g. "Main Store · REG1"), "Not assigned" when the device has no register, a dash while unknown, and the real app version (`v1.1.0`). 4 new tests in `test/drawer_footer_test.dart`. The unused string `posDrawerStoreName` is left in the .arb files. The mobile app has the same fixed footer text (not changed).
