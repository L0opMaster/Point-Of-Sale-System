# Roles & permissions: Stage 2A report (backend)

Prepared 2026-10-18. Scope: `backend-spring-boot` only. The Flutter apps (Phase 2B) are not touched. Angular, other Flutter apps, git, production, the existing databases: not touched. All paths are relative to `MenaLeabTest/`. **Waiting for your review before Phase 2B.**

## 1. What was built

| Area | Result |
|---|---|
| Migrations | V164 catalog (+15 permissions) · V165 role matrix (additive) · V166 SYSTEM_ADMIN = administration only · V167 audit tables · V168 hand-made `ADMIN` role removed (holders become SYSTEM_ADMIN) · V169 policy settings · V170 `users.token_version`. V152-V163 not edited (V163's ADMIN grant is fixed forward by V168). |
| Permissions | 34 → **49**. 15 new, not 14: `EXPENSE_APPROVE` was added so expense approval stays with OWNER/ACCOUNTANT. `VOID_SALE`, `PAYMENT_PROCESS`, `USERS_MANAGE`, `INVENTORY_ADJUST`(grant only), `CUSTOMER_VIEW` are now checked. |
| Enforcement | 40 controllers rewritten: **no `hasRole`, `hasAnyRole`, `PERM_ADMIN` or `ADMIN` left in any guard.** The only role-name tests in code are `OWNER` (structural bypass; only an owner may touch an owner/system-admin account) in `UserService`, `RoleController`, `StoreAccessService`. The 7 estimate endpoints that had no guard are now `POS_SALE`. |
| Owner bypass | `OwnerAuthorityFilter`: an authenticated OWNER request receives every permission. SYSTEM_ADMIN and the old ADMIN no longer do. |
| Fresh permissions | Roles/permissions are read from the database per user (cache 60 s, cleared by role edits), not from the token. |
| Immediate revocation | The active flag and `token_version` are read on **every** request. Disabling or re-enabling a user, or changing/resetting a password, ends their sessions on the next call (401 `SESSION_REVOKED`). Tokens issued before this release carry no version and keep working until the first bump. A stale token sent to login/reset is ignored, not rejected. |
| Approval token | `POST /api/approvals` (approver e-mail + password, `actionType`, `targetId`, `amount`) → one-time token, 2 min, SHA-256 stored, bound to action + target + amount + requester, approver must hold the matching permission, no self-approval, 5 wrong passwords lock the approver for 15 min. Actions: `VOID_SALE`, `RESTORE_SALE`, `POS_REFUND`, `DISCOUNT_OVER_LIMIT`, `PRICE_OVERRIDE`, `CASH_EVENT_OVERLIMIT`. |
| Audit / enforce mode | `security.enforcement_mode` (default **AUDIT**). AUDIT: the violation is allowed and written to `permission_violations` (rule, user, store, sale, amount, detail). ENFORCE: refused with 403 `APPROVAL_REQUIRED` (the refusal is logged in its own transaction). |
| Rules in the sale path | void/delete of a sale · restore · refund · discount over `security.discount_limit_percent` (10) · typed price ≠ catalog price (0 on a priced product included; a 0-price product sells at 0 freely) · cash in/out needs a reason · cash out over `security.cash_event_limit` (100) needs approval · reprint of a receipt older than the shift/day. |
| Approver record | Every approval is a row in `approval_tokens` (approver, requester, action, target, amount, reason, used at, used for). |
| Cost | `cost` is null in product responses without `COST_VIEW`; profit-loss, COGS, gross-profit, purchase-cost and both valuation reports need `COST_VIEW` as well as their report right. |
| APIs | `GET /api/auth/me` (fresh roles, permissions, `effectivePermissions`, stores, mode, limits) · `PUT /api/users/{id}/roles` (one role, audited) · role edits audited in `role_permission_audit` · `grant-all` for all roles **removed**. |
| Protection | Last active OWNER cannot be disabled or demoted; the OWNER role cannot be edited; only an OWNER edits SYSTEM_ADMIN or gives OWNER/SYSTEM_ADMIN; nobody changes their own roles/status. |
| Bypass lock | `AuthBypassLock`: `disable-auth` / `permit-all` refuse to start unless the profile is `local`/`dev` **and** the database host is loopback. `application-dev.yml` `permit-all` is now false. |
| Preflight | `release-prep/roles_preflight_readonly.sql` (SELECT only): V163 applied, **sales by SYSTEM_ADMIN accounts in the last 30 days (R02)**, ADMIN holders, multi-role users, last OWNER, accounts still on the seeded password hash, role grant counts. |

## 2. Behaviour changes you should expect (decide before release)

1. **SYSTEM_ADMIN can no longer sell** (V166). Run R02 first.
2. **Cashier**: loses read access to expenses and other income (the old guard listed CASHIER); cannot see cost; cannot approve anything. Gains nothing new. Refund by a cashier is refused in **both** modes unless a token is presented (before this release it never reached the refund at all).
3. **Accountant**: read access to products, categories, inventory, suppliers/purchasing documents and sales now comes through `REPORTS_VIEW` (accountant holds it); customer screens through `CUSTOMER_VIEW`. A custom role with only `REPORTS_VIEW` would now read those too.
4. **Shifts**: open/close/cash events need `SHIFT_OPEN` / `SHIFT_CLOSE` / `CASH_EVENT` (the seeded cashier and manager hold them; `POS_SALE` alone no longer opens a shift).
5. `GET /api/roles`, `/api/permissions`: `ROLE_MANAGE` only.
6. Role names open nothing: a token or test carrying only `ROLE_MANAGER` is refused; real users are unaffected because their role carries the permissions.
7. Old apps keep working in AUDIT mode; expect `permission_violations` rows from every till that sends `unitPrice` (modifier prices, price lists) or discounts. **Read that table for a week before switching to ENFORCE.**

## 3. Corrections to the earlier map

- Held tickets, predefined tickets and payment reads were **not** open: they carry a class-level `@PreAuthorize` (roles CASHIER/MANAGER/OWNER) that the map's per-method scan missed. The genuinely unguarded business endpoints were the 7 sale-estimate ones. All are now permission-guarded.
- `password_reset_tokens` has no migration (the table does not exist) so reset-by-token cannot work in this schema; the version bump is in the code but could not be exercised. Email reset is already disabled.

## 4. Test results

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Baseline, before any change (scratch copy of the tree) | 1631 | 1616 | 0 | 1 | 15 errors, all `NoSuchFile ../release-prep/preflight_readonly.sql`: the copy had no sibling `release-prep/`; they read that file in the real tree. No other failure. |
| New tests on the UNCHANGED code (red) | 56 | 4 | 42 | 0 | 10 errors. Proves the tests fail without the change. |
| After the change, first full run | 1691 | 1375 | 311 | 0 | 5 errors: tests that encode role-name rules (see §5). |
| **After the change, final full run** | **1701** | **1701** | **0** | **0** | disposable MySQL 8.0 (own container, loopback port, tmpfs), `max_connections` 1500, **0 skipped** |

New tests: migrations (schema, seed, matrix, idempotence), legacy-data migration (V1..V163 + planted users incl. a hand-made ADMIN holder → V164+), guards (role names open nothing, OWNER bypass, previously open endpoints), revocation (disable / password change / pre-release token), `GET /api/auth/me`, role assignment + audit, OWNER protection, last-OWNER, approval token (one-time, expiry, wrong action/target/amount, self, inactive, wrong password), void/discount/price/cash policy in **both** modes, refund without the right, cost visibility, receipt reprint, auth-bypass lock, preflight SQL (SELECT-only, runs, changes nothing).

## 5. Existing tests changed (all backed up)

The old tests simulate a role by its NAME (`roles = "CASHIER"`, `"ROLE_ADMIN"`). That is no longer how access works. Changes, by kind:
- `@WithMockUser(roles = X)` → `@AsSeededRole(X)` (new: loads the seeded role's real permissions from the database); `TestAuthorities.expand` (new) does the same for hand-built authority lists and a bare `PERM_POS_SALE` becomes the seeded till user. A test proves the copy equals the database.
- `ROLE_ADMIN` → `ROLE_OWNER`; `StoreManageAuthorizationIntegrationTest`: the ADMIN case now asserts 403.
- Where a test meant "a role with no permissions" it now says so (`ROLE_CLERK` / `ROLE_CASHIER` alone).
- Cost reports, valuation: `PERM_COST_VIEW` added to the test users.
- `CartRefundLedgerIntegrationTest`: the cashier no longer holds `PERM_POS_REFUND` (the test says a cashier cannot refund).
- `AuthServiceResetRequestTest`, `HeldTicketServiceTest`: unit tests follow the new token signature / `SHIFT_MANAGE`.
- `CustomerCreditFinancialIntegrationTest`: the legacy payment-refund refusal is a 500 (its blanket `catch`); the test user now reaches it, so it asserts 5xx. I did not change that endpoint's status codes.

## 6. Disclosures

- **Not covered by the discount/price policy yet:** discounts applied through the cart checkout and the dining-session bill/reward paths, and sale estimates. The sale create/update path is covered.
- **Receipts:** the reprint limit is done; the receipt LIST is not filtered by store, and there is no export for cashiers (report CSVs need `REPORTS_VIEW`, which cashiers lack).
- **Approver audit** lives in `approval_tokens`, not as columns on sales/cash events (design change, deliberate).
- **Test hygiene:** ENFORCE-mode refusals are logged in a separate transaction, so those rows persist in the throw-away test database; tests count `mode = 'AUDIT'` only.
- **Known weak spot, not introduced here:** V95 seeds `system.admin@kaknnea.local` with the documented seed password; preflight R07 lists accounts still on it. Change it before release.
- A SYSTEM_ADMIN can still create a user with a sales role and use that account (it may manage users); every role change is audited. Separation of duty beyond that is not enforced.
- No git command, no push/deploy/tag, no production access. The existing `mysql` / `phpmyadmin` containers and the stash were not touched; my container was removed, its credentials file shredded. Nothing printed a secret.

## 7. Rollout notes

1. Run `release-prep/roles_preflight_readonly.sql`: R01 (V163 live), R02 (SYSTEM_ADMIN sales = 0), R03 (ADMIN holders), R04 (multi-role users), R06 (an OWNER exists), R07 (seed passwords).
2. Deploy the backend in AUDIT mode (default). Users need not log in again; their sessions continue.
3. Release the Flutter apps (Phase 2B), then read `permission_violations`, then `UPDATE system_settings SET setting_value='ENFORCE' WHERE setting_key='security.enforcement_mode'` (takes effect on the next request; set back to AUDIT to relax).
4. Rollback: the migrations only add rows apart from V166 and V168; to undo V166 re-grant the removed pairs (V95) to SYSTEM_ADMIN.

## 8. Files

New (29): `backend-spring-boot/src/main/resources/db/migration/V164..V170`; `security/AuthBypassLock`, `AuthorityService`, `OwnerAuthorityFilter`; `service/ApprovalService`, `PolicyGate`, `RoleAuditService`, `SecurityPolicyService`; `controller/ApprovalController`, `MeController`; `exception/ApprovalRequiredException`; 8 test classes + 3 under `testsupport/`; `release-prep/roles_preflight_readonly.sql`. Updated: `release-prep/ROLES_PERMISSIONS_DESIGN.md`.

Modified (116, each backed up with its path under `local-release-reports/roles-2a-backups/` before the first edit): 40 controllers, `SecurityConfig`, `JwtAuthFilter`, `JwtUtil`, `AuthService`, `UserService`, `SaleService`, `CashEventService`, `ShiftService`, `ShiftResolver`, `ProductService`, the DTOs (`SaleDtos`, `CashEventDtos`, `AuthDtos`, `UserDtos`, `RolePermissionDtos`), `User`, `GlobalExceptionHandler`, `application-dev.yml`, and the tests of §5. Two files were backed up after an edit and reconstructed: `GlobalExceptionHandler` (original restored by removing my block) and `RolePermissionDtos` (original recreated from the text I had read).

## 9. For Phase 2B (Flutter), the contract

`POST /api/approvals` → `{token}`; send it as `approvalToken` (void body, refund, restore, cash event) or `approvalTokens: []` (sale create/update). 403 with `code: APPROVAL_REQUIRED` and `actionType` = open the approval dialog and retry. 401 `SESSION_REVOKED` = sign in again (also after a password change). `GET /api/auth/me` refreshes permissions; it also returns `enforcementMode`, `discountLimitPercent`, `cashEventLimit`. Cash in/out must send a `reason`.
