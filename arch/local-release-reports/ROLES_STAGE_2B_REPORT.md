# Roles & permissions: Phase 2B report (POS and mobile Flutter apps, with a small backend part)

Prepared 2026-10-18. Paths relative to `MenaLeabTest/`. Nothing committed (no git command was used to build any list, with one disclosed exception in section 8). **Waiting for your review; Phase 3 / the roles commit are not started.**

## 1. Verdict

Implemented and tested: permission helper with server refresh, menus by permission (POS drawer and mobile "More"), buttons and fields by permission, one shared manager approval dialog, the 401/403 error handling, the role screen (grouped permissions, OWNER locked, system administrator limits, audit history, role assignment with confirmation), the store limits screen, V173, and English plus Khmer draft strings. All suites green except the 6 known POS failures. **Not done / different from the brief** are listed in section 7 (decisions) and section 8 (disclosures): most importantly, the POS app has no "void" button, so the void approval is implemented and tested at service level only; and hiding the Settings menu without `SETTINGS_MANAGE` takes the printer and language settings away from cashiers.

## 2. Menu -> permission mapping (12 menus)

A user sees an entry when they hold **at least one** of its permissions (names with or without the `PERM_` prefix are the same). A menu is shown when at least one of its entries is. A page that is not in the map is hidden on purpose. The map is `features/pos/screens/drawer_permissions.dart` (identical copy in the mobile app); no role name is looked at anywhere in the UI.

| # | Menu | Entry -> permission(s) |
|---|---|---|
| 1 | Register | `POS_SALE` |
| 2 | Held Tickets | `POS_SALE` (the stuck-ticket release inside needs `HELD_TICKET_RELEASE`) |
| 3 | Inventory Management | Stock lookup, counts, productions, history, summary -> `INVENTORY_MANAGE`; purchase orders, daily purchases -> `PURCHASE_MANAGE`; transfers -> `TRANSFER_MANAGE`; stock adjustments -> `INVENTORY_ADJUST` or `INVENTORY_MANAGE`; suppliers -> `SUPPLIER_MANAGE`; valuation -> `COST_VIEW` |
| 4 | Receipts | Receipts -> `POS_SALE`; Order audit log -> `ORDER_AUDIT_VIEW` |
| 5 | Reports | Sales reports (summary, by item, category, employee, payment type, receipts, modifier, discounts, taxes), Income -> `REPORTS_VIEW`; Profit & loss, COGS, purchase cost -> `COST_VIEW`; Expenses, Other income -> `EXPENSE_VIEW` or `EXPENSE_MANAGE` |
| 6 | Items | Item list, add item, units -> `PRODUCT_MANAGE`; categories -> `CATEGORY_MANAGE`; modifiers -> `MODIFIER_MANAGE`; discounts -> `DISCOUNT_MANAGE` |
| 7 | Employees | Employee list -> `EMPLOYEE_VIEW` or `EMPLOYEE_MANAGE`; user accounts -> `USERS_MANAGE`; roles, permissions -> `ROLE_MANAGE` |
| 8 | Customers | List -> `CUSTOMER_VIEW` or `CUSTOMER_MANAGE`; add customer -> `CUSTOMER_MANAGE` |
| 9 | Tables | List, add table -> `TABLE_MANAGE` (in the mobile app the Reservations entry sits inside this menu) |
| 10 | Reservations | `RESERVATION_VIEW` or `RESERVATION_MANAGE` |
| 11 | Shifts | Manage shift -> `SHIFT_OPEN`, `SHIFT_CLOSE` or `SHIFT_MANAGE`; shift history -> `SHIFT_MANAGE` |
| 12 | Settings | `SETTINGS_MANAGE` |

What each seeded role then sees (tested in `drawer_permissions_test.dart` and `more_page_test.dart`): **CASHIER** Register, Held Tickets, Receipts, Customers, Reservations, Shifts. **MANAGER** everything except Settings. **ACCOUNTANT** Reports (cost included), Employees (list), Customers (view), and the Valuation entry of Inventory. **SYSTEM_ADMIN** Employees (user accounts, roles, permissions) and Settings. **OWNER** all 12.

Buttons and fields: cash in / cash out `CASH_EVENT`; close own shift `SHIFT_CLOSE`; force-close another's shift and the approval list `SHIFT_MANAGE`; open shift `SHIFT_OPEN`; item **Cost** field and *Adjust cost* `COST_VIEW` (the form shows no empty cost column or field, and still saves); profit / COGS / purchase-cost cards `COST_VIEW`; expenses and other income management `EXPENSE_MANAGE`; stores and devices `STORE_MANAGE` / `SHIFT_MANAGE`; approval limits fields editable only with `SETTINGS_MANAGE`; refund `POS_REFUND` (otherwise a manager's approval); restore `VOID_SALE` (otherwise a manager's approval).

## 3. Approval flow

The app never decides whether an approval is valid. It collects an approver's e-mail and password in **one shared dialog** (`core/widgets/approval_dialog.dart`), the server checks them (`POST /api/approvals`) and answers with a one-time token bound to the action, target and amount, and the app sends that token with the action. A wrong password or an approver without the right comes back from the server, is shown in the dialog (the dialog stays open, the password field is cleared), and nothing is sent. Cancelling does nothing.

| Action | When the app asks (before sending, even in AUDIT mode) | Token sent as |
|---|---|---|
| Void | user lacks `VOID_SALE` | `approvalToken` on `PUT /api/pos/sales/{id}/void` (service ready, no button, see section 7) |
| Restore a voided sale | user lacks `VOID_SALE` (a holder types a manager's credentials as before) | `approvalToken` |
| Refund | user lacks `POS_REFUND` (a holder keeps typing a manager's credentials: the server's rule for big or non-cash refunds still wants a second person) | `approvalToken` |
| Discount above the limit | the discount (line + invoice) is over the store's limit, or the user lacks `DISCOUNT_APPLY` and discounts at all, and lacks `DISCOUNT_OVER_LIMIT`; asked when the sale is sent for payment | `approvalTokens` on create/update of the sale |
| Price override (typing 0 on a priced item included) | the POS has no price-editing screen, so this is **reactive only**: the server's 403 names the action and amount | `approvalTokens` |
| Cash-out above the limit | user lacks `SHIFT_MANAGE` and the amount is over the store's limit; a reason is always required | `approvalToken` on the cash event |

Reactive path: any 403 `APPROVAL_REQUIRED` (the body now carries `actionType`, `targetId` and `amount`) opens the same dialog for exactly that action and the call is repeated with the token (up to 4 rounds, e.g. a loyalty reward). The limits (`discountLimitPercent`, `cashEventLimit`) are read from the server (`GET /api/auth/me`, the same numbers as POS Settings); nothing is hardcoded. The token's amount equals the discount or cash-out the server computes (two decimals).

Other errors: **403 FORBIDDEN** shows the server's explanation (or "You do not have permission to do this" in the user's language) and the app re-reads its permissions; **401 SESSION_REVOKED** logs out, returns to the login screen and shows "Your session ended, please log in again"; a plain 401 logs out as before.

Permissions refresh: `GET /api/auth/me` on start, after sign-in, every 5 minutes, after a 403 FORBIDDEN, and after a role or limit change. Limits come from the same call.

## 4. Role management screen (Employees -> Role; needs `ROLE_MANAGE`)

- Lists roles with their permission count; opening a role shows every permission as a switch, grouped **Sale / Management / Both** (the S/M/B table of the design; an unknown permission counts as Management). Changes are saved with an optional reason that goes to the history; the server's refusal is shown as it is.
- **OWNER** is locked: the row says "Read only", the editor shows the switches that cannot move and no Save. **SYSTEM_ADMIN** cannot edit OWNER or SYSTEM_ADMIN: the server says who may edit what (`GET /api/roles/access`, new), so the app never looks at the caller's role name; the SYSTEM_ADMIN role is editable by an owner only.
- **Assign a role to a user** (Employees -> User Account -> the person icon): the choices are the roles the caller may give (a system administrator cannot give OWNER or SYSTEM_ADMIN, and the button is disabled on an OWNER or SYSTEM_ADMIN account and on one's own account), a confirmation names both roles, then `PUT /api/users/{id}/roles`; the server's refusals (last-owner protection, "only an owner...") are shown in the dialog.
- **History** (clock icon in the role screen): who changed what, when, why, newest first (`GET /api/roles/audit`, new).
- It cannot: create or delete roles (the API does not allow it), edit one's own role, or change the permission catalog.

## 5. Store settings

POS Settings has an **Approval limits** section: discount limit (%) and cash-out limit in the store currency (the label shows it, from `GET /api/settings/pos`). With `SETTINGS_MANAGE` they are editable (validated 0-100 and >= 0, saved with `PUT /api/settings/pos`, then the app re-reads them); without it they are visible and read only.

## 6. Backend part (item 8 and what the apps needed)

- **V173** `approval_tokens.cash_event_id`: a used large-cash-out approval records the cash event it approved (`CashEventService` writes it after saving the event); the approvals report A06 joins on the id instead of the 5-second match. Test: the id is stored and the real A06 statement finds the approver.
- `GET /api/roles/access`, `GET /api/roles/audit` (both `ROLE_MANAGE`), tests for both; the 403 `APPROVAL_REQUIRED` body adds `targetId` and `amount` (tested).
- Release documents updated: `ROLES_RELEASE_PLAN.md`, `ROLES_ROLLBACK_PLAN.md` (V173), `ROLES_PERMISSIONS_DESIGN.md`, `KHMER_STRINGS_REVIEW.md` (section C, 50 strings, English + Khmer draft), `ROLES_COMMIT_PLAN.md`.

## 7. Tests

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend full (disposable MySQL 8.0, after `mvn clean`) | 1722 | 1722 | 0 | 0 | was 1719; +3 for V173/the report join, `roles/access`, `roles/audit` (and extra assertions on the 403 body) |
| POS Flutter full (`render_receipt_png_test` excluded as before) | 1663 | 1657 | 6 | 0 | the 6 are the known ones, by file: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test`, `settings_modules_screen_test`; was 1586 run |
| Mobile Flutter full | 454 | 454 | 0 | 0 | was 391 |

New tests (POS; the mobile app has the same files with its package name, minus the force-close cases that screen does not have): `drawer_permissions_test` (the 12 menus for CASHIER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN, OWNER, signed-out, an edited role; sub-items), `approval_flow_test` (cashier void -> dialog -> token -> success; wrong manager password refused by the server and the dialog stays; empty credentials not sent; manager not asked; discount over / within / at the store's limit, line + invoice added, limit read from the policy; reactive 403 with amount; unknown action; cash-out; refund with token and no typed credentials), `session_and_permission_sync_test` (401 SESSION_REVOKED -> hook order, logout, login notice; 403 FORBIDDEN messages and the refresh hook; `/api/auth/me` refresh, failure, other-account answer, periodic sync), `role_management_2b_test` (OWNER locked, system administrator limits, groups and toggles, reason, server refusals, history, role assignment with confirmation), `key_buttons_by_permission_test` (shift buttons per role, cash in/out reason and approval), `approval_limits_settings_test`, plus an item-form test without `COST_VIEW`. Existing tests whose fixtures had a user with a role name and no permissions now carry the permissions of that role (`test/fixtures/role_permissions.dart`); two ADMIN-role cases became "any role holding the permission".

## 8. Decisions for the owner

1. **Settings menu.** The brief hides Settings without `SETTINGS_MANAGE`. In this app that screen also holds each device's language, theme, printer and personal password change. A cashier can no longer reach them. Recommendation: add a small always-visible "My account & device" entry (language, printer, change password) that needs no permission. Not done, because it is a product decision.
2. **Void.** The POS has no void button. Voiding an unpaid ticket is "delete held ticket", which uses the held-ticket endpoint and is **not** under `VOID_SALE` on the server. The approval flow for the real void endpoint is built and tested, but nothing in the POS calls it. Decide: add a Void action (and move held-ticket deletion under `VOID_SALE` on the server), or leave deletion as it is.
3. **Hold with a discount.** Holding a ticket (held-ticket endpoint) is not checked against the discount limit on the server; the check happens when the sale is paid. The app asks at payment. Closing this needs a server change.
4. **Mobile bottom bar.** The mobile app's bottom tabs (Register, Tickets, Receipts) are not permission-gated (a system administrator still sees them); only "More" is. Say if you want them gated.
5. **Refund and restore for managers** keep typing a manager's credentials (a second person), because the server refuses a person approving their own action and its threshold rule for big or non-cash refunds wants a second person. Alternative: let a holder of the right refund without a second person.
6. **Khmer** texts are drafts for your review (`KHMER_STRINGS_REVIEW.md`, section C).
7. **Not covered by the app's up-front ask** (the server's 403 still opens the dialog): the loyalty reward on a sale or table bill, a typed price (no screen for it), and the dining-session combined pay.

## 9. Disclosures

- **Backups made late (breach of "back up before editing"), reconstructed, and marked as such in `roles-2b-files.txt`:** the POS `app_en.arb`, `app_km.arb` and the three generated `app_localizations*.dart` (edited and regenerated before backup; rebuilt by removing my keys and regenerating), and the mobile `reports_hub_screen.dart` (edited before backup; rebuilt by reversing my edit). They cannot be compared byte for byte with the true originals.
- **One git command was run by mistake:** a read-only `git show` inside a comparison (output discarded). I also read `.git/index` with a script (as in the separation task) to tell committed files from changed ones. Nothing was staged, committed or changed.
- The scratchpad folder was cleared by the environment during the work; the helper scripts now live in `/home/luffy/KAKNNEA/roles-2b-tools/` (outside the project). A new disposable MySQL container was used for the backend runs and removed; its credentials file was shredded; no secret printed. The existing `mysql` and `phpmyadmin` containers and the stash were not touched.
- `render_receipt_png_test` hangs here and is excluded, as in the earlier baselines. The 6 known POS failures are unchanged.
- Gradle cache files under each app's `android/.gradle/` changed while tools ran (not by me on purpose, not part of 2B, not in any list).
- Not done: no manual click-through on a device, no printing, no Khmer layout check. The refund and restore dialogs of the receipts screens are covered through the shared flow and service tests, not by a widget test of those dialogs. Only the cash-out and discount paths have screen-level tests.
- 50 strings x 2 languages were added to both apps' ARB files and the generated localization files regenerated in both apps.

## 10. Split status

Every 2B file was backed up before its edit (except the late ones above) in `/home/luffy/KAKNNEA/roles-holding/_pre_2b_backups/`; `release-prep/roles-commit-plan/roles-2b-files.txt` lists each file as NEW or MODIFIED and whether it also had inventory changes. All 2B files are copied into `roles-holding/` and `MANIFEST.txt` has their sha256; `ROLES_COMMIT_PLAN.md` Sections 1 and 2 include them.

## 11. Files

123 files in Phase 2B (`release-prep/roles-commit-plan/roles-2b-files.txt` has the same list with whether each file also carries inventory changes). **N** = new, **M** = modified.

**Backend** (9)

- M `backend-spring-boot/src/main/java/com/kaknnea/pos/controller/RoleController.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/exception/ApprovalRequiredException.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/exception/GlobalExceptionHandler.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/service/ApprovalService.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/service/CashEventService.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/service/PolicyGate.java`
- N `backend-spring-boot/src/main/resources/db/migration/V173__approval_token_cash_event_link.sql`
- M `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ApprovalAndPolicyIntegrationTest.java`
- M `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/AuthRevocationAndRolesIntegrationTest.java`

**POS app (lib)** (40)

- M `frontend-flutter-pos/lib/core/providers/auth_provider.dart`
- N `frontend-flutter-pos/lib/core/providers/me_provider.dart`
- M `frontend-flutter-pos/lib/core/services/api_service.dart`
- N `frontend-flutter-pos/lib/core/services/approval_coordinator.dart`
- M `frontend-flutter-pos/lib/core/services/auth_service.dart`
- N `frontend-flutter-pos/lib/core/utils/api_error_text.dart`
- M `frontend-flutter-pos/lib/core/utils/financial_access.dart`
- N `frontend-flutter-pos/lib/core/utils/permissions.dart`
- M `frontend-flutter-pos/lib/core/utils/register_access.dart`
- M `frontend-flutter-pos/lib/core/utils/shift_access.dart`
- N `frontend-flutter-pos/lib/core/widgets/approval_dialog.dart`
- M `frontend-flutter-pos/lib/features/auth/screens/login_screen.dart`
- N `frontend-flutter-pos/lib/features/pos/models/permission_groups.dart`
- M `frontend-flutter-pos/lib/features/pos/models/role_model.dart`
- M `frontend-flutter-pos/lib/features/pos/providers/cash_event_provider.dart`
- M `frontend-flutter-pos/lib/features/pos/providers/role_provider.dart`
- M `frontend-flutter-pos/lib/features/pos/providers/user_account_provider.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/_pos_drawer.dart`
- N `frontend-flutter-pos/lib/features/pos/screens/drawer_permissions.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/item_management_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/open_ticket_page.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/pos_settings_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/receipts_screen.dart`
- N `frontend-flutter-pos/lib/features/pos/screens/role_audit_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/role_management_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/shift_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/user_account_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/services/cash_event_service.dart`
- M `frontend-flutter-pos/lib/features/pos/services/role_service.dart`
- N `frontend-flutter-pos/lib/features/pos/services/sale_approvals.dart`
- M `frontend-flutter-pos/lib/features/pos/services/sale_service.dart`
- M `frontend-flutter-pos/lib/features/pos/services/user_account_service.dart`
- M `frontend-flutter-pos/lib/features/reports/screens/reports_hub_screen.dart`
- M `frontend-flutter-pos/lib/l10n/app_en.arb`
- M `frontend-flutter-pos/lib/l10n/app_km.arb`
- M `frontend-flutter-pos/lib/l10n/generated/app_localizations.dart`
- M `frontend-flutter-pos/lib/l10n/generated/app_localizations_en.dart`
- M `frontend-flutter-pos/lib/l10n/generated/app_localizations_km.dart`
- M `frontend-flutter-pos/lib/main.dart`

**POS app (tests)** (19)

- N `frontend-flutter-pos/test/approval_flow_test.dart`
- N `frontend-flutter-pos/test/approval_limits_settings_test.dart`
- M `frontend-flutter-pos/test/cost_reports_test.dart`
- N `frontend-flutter-pos/test/drawer_permissions_test.dart`
- M `frontend-flutter-pos/test/drawer_shell_flow_test.dart`
- M `frontend-flutter-pos/test/finance_entries_test.dart`
- M `frontend-flutter-pos/test/financial_access_test.dart`
- N `frontend-flutter-pos/test/fixtures/role_permissions.dart`
- M `frontend-flutter-pos/test/item_management_screen_test.dart`
- N `frontend-flutter-pos/test/key_buttons_by_permission_test.dart`
- M `frontend-flutter-pos/test/open_ticket_page_release_test.dart`
- M `frontend-flutter-pos/test/register_device_screen_test.dart`
- N `frontend-flutter-pos/test/role_management_2b_test.dart`
- N `frontend-flutter-pos/test/session_and_permission_sync_test.dart`
- M `frontend-flutter-pos/test/shift_force_close_test.dart`
- M `frontend-flutter-pos/test/shift_history_force_close_test.dart`
- M `frontend-flutter-pos/test/shift_management_test.dart`
- M `frontend-flutter-pos/test/shift_screen_test.dart`
- M `frontend-flutter-pos/test/stores_registers_screen_test.dart`

**Mobile app (lib)** (36)

- M `frontend_flutter_mobile_app/lib/core/providers/auth_provider.dart`
- N `frontend_flutter_mobile_app/lib/core/providers/me_provider.dart`
- M `frontend_flutter_mobile_app/lib/core/services/api_service.dart`
- N `frontend_flutter_mobile_app/lib/core/services/approval_coordinator.dart`
- M `frontend_flutter_mobile_app/lib/core/services/auth_service.dart`
- N `frontend_flutter_mobile_app/lib/core/utils/api_error_text.dart`
- M `frontend_flutter_mobile_app/lib/core/utils/financial_access.dart`
- N `frontend_flutter_mobile_app/lib/core/utils/permissions.dart`
- N `frontend_flutter_mobile_app/lib/core/widgets/approval_dialog.dart`
- M `frontend_flutter_mobile_app/lib/features/auth/screens/login_screen.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/models/permission_groups.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/models/role_model.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/providers/cash_event_provider.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/providers/role_provider.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/providers/user_account_provider.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/screens/drawer_permissions.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/payment_page.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/pos_settings_screen.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/receipt_detail_page.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/screens/role_audit_screen.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/role_management_screen.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/shift_screen.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/user_account_screen.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/services/cash_event_service.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/services/role_service.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/services/sale_approvals.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/services/sale_service.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/services/user_account_service.dart`
- M `frontend_flutter_mobile_app/lib/features/reports/screens/reports_hub_screen.dart`
- M `frontend_flutter_mobile_app/lib/features/shell/more_page.dart`
- M `frontend_flutter_mobile_app/lib/l10n/app_en.arb`
- M `frontend_flutter_mobile_app/lib/l10n/app_km.arb`
- M `frontend_flutter_mobile_app/lib/l10n/generated/app_localizations.dart`
- M `frontend_flutter_mobile_app/lib/l10n/generated/app_localizations_en.dart`
- M `frontend_flutter_mobile_app/lib/l10n/generated/app_localizations_km.dart`
- M `frontend_flutter_mobile_app/lib/main.dart`

**Mobile app (tests)** (11)

- N `frontend_flutter_mobile_app/test/approval_flow_test.dart`
- N `frontend_flutter_mobile_app/test/approval_limits_settings_test.dart`
- M `frontend_flutter_mobile_app/test/cost_reports_test.dart`
- M `frontend_flutter_mobile_app/test/finance_entries_test.dart`
- M `frontend_flutter_mobile_app/test/financial_access_test.dart`
- N `frontend_flutter_mobile_app/test/fixtures/role_permissions.dart`
- N `frontend_flutter_mobile_app/test/key_buttons_by_permission_test.dart`
- M `frontend_flutter_mobile_app/test/more_page_test.dart`
- N `frontend_flutter_mobile_app/test/role_management_2b_test.dart`
- N `frontend_flutter_mobile_app/test/session_and_permission_sync_test.dart`
- M `frontend_flutter_mobile_app/test/support/store_context_support.dart`

**Release documents and reports** (8)

- N `local-release-reports/ROLES_STAGE_2B_REPORT.md`
- M `release-prep/KHMER_STRINGS_REVIEW.md`
- M `release-prep/ROLES_COMMIT_PLAN.md`
- M `release-prep/ROLES_PERMISSIONS_DESIGN.md`
- M `release-prep/ROLES_RELEASE_PLAN.md`
- M `release-prep/ROLES_ROLLBACK_PLAN.md`
- N `release-prep/roles-commit-plan/roles-2b-files.txt`
- M `release-prep/roles_approvals_report_readonly.sql`

## 12. My next steps

Nothing to run. When you are ready: review sections 8 and 9, then follow `release-prep/ROLES_COMMIT_PLAN.md` (Section 1 puts the tree in the inventory-only state for the inventory commits, Section 2 brings all 277 roles files back and commits them on `security/roles-permissions`).
