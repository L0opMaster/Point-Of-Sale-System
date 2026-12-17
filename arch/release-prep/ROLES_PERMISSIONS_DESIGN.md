# Roles and permissions: design (Phase 1, read-only)

Prepared 2026-10-18. Scope: `backend-spring-boot`, `frontend-flutter-pos`, `frontend_flutter_mobile_app` (shared screens only); other Flutter apps read-only; Angular excluded. **Nothing was edited, run or queried.** All paths are relative to `MenaLeabTest/`. Starting point: `local-release-reports/ROLES_AND_PERMISSIONS_MAP.md`; the items I re-checked against the code are marked **[verified]**. Everything else is carried from that map.

> **Status: APPROVED 2026-10-18 with the decisions and additions in section 10. Section 10 overrides any earlier text it contradicts.**

## 0. Release position

This is a **separate follow-up release**. V152-V163 are treated as shipped and are never edited, including V163. New migrations start at **V164**.

### Depends on the inventory release (V152-V163)
The roles release can only deploy after the inventory release is live in production, because it needs:
- `user_stores` (V157): store membership, used for store scope and, later, a per-store role.
- `registers` and `devices.register_id` (V150/V151): the bound register gives the trusted store of a POS device.
- `STORE_MANAGE` (V163): the permission this release builds on (it is already seeded; no ADMIN row exists to grant it to).
- Shift and Z-report permissions and tables (V152/V153), `POS_REFUND` (V146), `HELD_TICKET_RELEASE` (V139), `DISCOUNT_MANAGE` (V141).

If the inventory release is not live, V164+ would fail or leave grants pointing at missing permissions. Release gate: Flyway reports V163 as success on the target database before V164 is applied.

## 1. What exists today (verified)

### 1.1 V163
`db/migration/V163__add_store_manage_permission.sql`, created 2026-10-18. It inserts `STORE_MANAGE` and grants it to OWNER, ADMIN and SYSTEM_ADMIN. It belongs to the inventory block (V152-V163). The ADMIN grant matches no row, because no `ADMIN` role exists.

### 1.2 Login and permissions
- **Login:** `AuthService.login` reads the user's roles and the union of each role's permissions, adds every permission in the table when the user holds OWNER, ADMIN or SYSTEM_ADMIN, then signs roles and permissions into the JWT. The response also returns them. **[verified, `AuthService.java`]**
- **Authorities:** `JwtAuthFilter` builds `ROLE_x` and `PERM_x` from the token alone, with no database read per request. A role edit therefore reaches a user only after they log in again. **[verified]**
- **Data model:** `roles`, `permissions`, `role_permissions`, and `user_roles` (many-to-many, so a user can hold several roles). `user_stores` carries user, store, active and granted_by, with no role. **[verified, V1/V157]**
- **Users:** `UserService` has only `list`, `create` and `setStatus`. **There is no endpoint to change an existing user's roles.** **[verified]**
- **Roles:** `RoleController` lists roles and edits permissions. It has no create or delete, no OWNER protection, no audit, and `grant-all-roles` gives every role every permission in one call. **[verified]**
- **Manager approval:** a typed manager email and password is checked by role name (MANAGER, OWNER, ADMIN) in `SaleService.verifyRestoreApproval` and `verifyRefundApproval`. Refund approval triggers on a full refund, a non-cash refund, an amount of 50.00 or more, a manual amount, or a force flag. **[verified]**
- **Price and discount:** a client `unitPrice` is authoritative (including 0), and line and invoice discounts are accepted as sent. **[verified, `SaleService.resolveUnitPrice`, `SaleService.java:223,240`]**
- **Dev switches:** `application-local.yml` sets `app.dev.disable-auth: true` and `permit-all: true`; `application-dev.yml` sets `permit-all: true`. Production defaults are false. No code stops them being set outside localhost. **[verified]**
- **ADMIN role:** named in Java guards (37 files contain the text "ADMIN"; that count includes SYSTEM_ADMIN matches). It is not seeded. It is hard-coded in `StoreController.MANAGE_STORES` (`hasAnyRole('OWNER','ADMIN')`), in the refund and restore approval checks, and in `AuthService`'s all-permissions rule. **[verified]**
- **SYSTEM_ADMIN:** gets every permission at login, including `POS_SALE` and `POS_REFUND`. That conflicts with the rule that it has no sales actions.

### 1.3 Corrections to the map
- The cashier holds `POS_SALE`, which covers void, restore, delete, pay and cash events (the map reports this as a gap; confirmed in `SaleController`/`ShiftController` guards per the map, not re-read line by line).
- V163 grants `STORE_MANAGE` to SYSTEM_ADMIN, but a SYSTEM_ADMIN user cannot manage users, roles or memberships, because `hasRole('ADMIN') or hasRole('OWNER')` rejects it.

## 2. Permission catalog

**Principle: no renames.** Old apps and tokens keep working. This release only adds permissions, activates dead ones, and stops checking role names. Duplicate and dead names are retired in a later release, not here.

Group: **S** = sale (till), **M** = management, **B** = both.

### 2.1 Existing permissions (34) and their new status

| Permission | Grp | New meaning / action |
|---|---|---|
| POS_SALE | S | Keep. Create, hold, resume, pay a sale; read catalog; tickets, estimates. No longer implies void, delete or cash events |
| PAYMENT_PROCESS | S | **Activate.** Required by the payment endpoints (currently role-checked) |
| VOID_SALE | S | **Activate.** Void, restore and delete a sale. Also the right an approver must hold |
| POS_REFUND | S | Keep. Also the right an approver must hold for a refund |
| HELD_TICKET_RELEASE | B | Keep |
| DINING_SESSION_VIEW / _MANAGE | S | Keep |
| RESERVATION_VIEW / _MANAGE | S | Keep |
| CUSTOMER_MANAGE | B | Keep (create and edit customers) |
| CUSTOMER_VIEW | B | **Activate** and grant (today nobody holds it) |
| SHIFT_MANAGE | B | Keep, as the "SHIFT_REVIEW" right (review any shift, approve variance, force close, registers, devices) |
| DISCOUNT_MANAGE | M | Keep (the named discount catalog) |
| LOYALTY_MANAGE | M | Keep |
| INVENTORY_MANAGE | M | Keep (stock reads, stock-in, counts, valuation, production) |
| INVENTORY_ADJUST | M | **Activate** for manual stock adjust only (`/api/inventory/adjust`, `/stocks/adjust`) |
| TRANSFER_MANAGE | M | Keep |
| PRODUCT_MANAGE | M | Keep (products, prices, price lists). Table CRUD moves to TABLE_MANAGE |
| PERM_CATEGORY_MANAGE, PERM_MODIFIER_MANAGE | M | Keep (stored with the PERM_ prefix; the filter already copes) |
| PURCHASE_MANAGE, SUPPLIER_MANAGE | M | Keep |
| EXPENSE_MANAGE | M | Keep |
| REPORTS_VIEW | M | Keep. REPORT_VIEW stays as an unchecked duplicate and is retired later |
| SETTINGS_MANAGE | M | Keep |
| STORE_MANAGE | M | Keep (V163) |
| USERS_MANAGE | M | **Activate** for user accounts and store memberships. Replaces `hasRole('ADMIN') or hasRole('OWNER')` |
| EMPLOYEE_VIEW / _MANAGE, PAYROLL_VIEW / _MANAGE | M | Keep |
| ADMIN (PERM_ADMIN) | M | **Stop checking.** Removed from the 54 expressions that OR it in. The row stays until a later release |
| OWNER (PERM_OWNER) | M | Unused. Stays as a row; nothing checks it |
| REPORT_VIEW | M | Unused duplicate; stays as a row |

### 2.2 New permissions (14)

| Permission | Grp | Meaning |
|---|---|---|
| DISCOUNT_APPLY | S | Apply a manual discount at the till, up to the limit |
| DISCOUNT_OVER_LIMIT | S | Apply more than the limit without approval, and approve someone else's |
| PRICE_OVERRIDE | S | Sell at a price other than the catalog or price-list price |
| COST_VIEW | M | See product cost, margins, COGS, profit and loss, inventory valuation |
| SHIFT_OPEN | S | Open a shift on the bound register |
| SHIFT_CLOSE | S | Close the caller's own shift (reviewing others' stays SHIFT_MANAGE) |
| CASH_EVENT | S | Cash in, cash out, drawer open |
| ORDER_AUDIT_VIEW | M | View the order audit log (today role-checked) |
| KITCHEN_OPERATE | S | Kitchen display actions and waiter orders (today riding on POS_SALE) |
| ROLE_MANAGE | M | Edit role permissions and assign roles to users |
| TABLE_MANAGE | M | Create, edit and delete tables and QR tokens |
| CUSTOMER_CREDIT_MANAGE | B | Credit repayments, opening balances and adjustments (today role-checked) |
| OWNER_REPORT_VIEW | M | End-of-day, aging and customer-credit owner reports (today `hasRole('OWNER')`) |
| EXPENSE_VIEW | M | Read expenses (checked today but never defined) |

Totals: **34 now -> 48** (+14). The catalog above covers every business action in the brief: sale create, void, refund, discount, over-limit discount, price override, cost view, shift open, close and review, inventory view and adjust, product manage, report view, user, role, store and settings manage.

## 3. Role matrix

`Y` = granted, `A` = allowed only with manager approval at that moment, `-` = no, `*` = OWNER holds every permission by the bypass. SA = SYSTEM_ADMIN.

| Permission | OWNER | MANAGER | CASHIER | ACCOUNTANT | SA |
|---|---|---|---|---|---|
| POS_SALE | * | Y | Y | - | - |
| PAYMENT_PROCESS | * | Y | Y | - | - |
| VOID_SALE | * | Y | A | - | - |
| POS_REFUND | * | Y | A | - | - |
| DISCOUNT_APPLY | * | Y | Y (<= 10%) | - | - |
| DISCOUNT_OVER_LIMIT | * | Y | A | - | - |
| PRICE_OVERRIDE | * | Y | - | - | - |
| COST_VIEW | * | Y | - | Y | - |
| SHIFT_OPEN / SHIFT_CLOSE | * | Y | Y | - | - |
| SHIFT_MANAGE | * | Y | - | - | - |
| CASH_EVENT | * | Y | Y | - | - |
| HELD_TICKET_RELEASE | * | Y | - | - | - |
| DINING_SESSION_*, RESERVATION_* | * | Y | Y | - | - |
| KITCHEN_OPERATE | * | Y | Y | - | - |
| CUSTOMER_MANAGE / CUSTOMER_VIEW | * | Y | Y | view | - |
| CUSTOMER_CREDIT_MANAGE | * | Y | - | Y | - |
| DISCOUNT_MANAGE, LOYALTY_MANAGE | * | Y | - | - | - |
| PRODUCT_MANAGE, CATEGORY, MODIFIER | * | Y | - | - | - |
| TABLE_MANAGE | * | Y | - | - | - |
| INVENTORY_MANAGE / INVENTORY_ADJUST / TRANSFER_MANAGE | * | Y | - | - | - |
| PURCHASE_MANAGE / SUPPLIER_MANAGE | * | Y | - | - | - |
| EXPENSE_MANAGE / EXPENSE_VIEW | * | Y | - | Y | - |
| REPORTS_VIEW | * | Y | - | Y | - |
| ORDER_AUDIT_VIEW | * | Y | - | - | - |
| OWNER_REPORT_VIEW | * | - | - | - | - |
| EMPLOYEE_VIEW / PAYROLL_VIEW | * | Y | - | Y | - |
| EMPLOYEE_MANAGE | * | Y | - | - | - |
| PAYROLL_MANAGE | * | - | - | Y | - |
| USERS_MANAGE | * | - | - | - | Y |
| ROLE_MANAGE | * | - | - | - | Y (not OWNER or SA role) |
| STORE_MANAGE | * | - | - | - | Y |
| SETTINGS_MANAGE | * | - | - | - | Y |

Rules this encodes:
- **Approval (A):** the approver is a different user, identified by typed email and password, who must hold the matching permission (`VOID_SALE`, `POS_REFUND`, `DISCOUNT_OVER_LIMIT`). This replaces the hard-coded MANAGER, OWNER and ADMIN role names, so an edited role matrix is respected.
- **Discount limit:** 10% is a setting (default 10), enforced on the server per line and per invoice. Above it, the caller needs `DISCOUNT_OVER_LIMIT` or an approver.
- **Price:** the server uses the catalog or price-list price. A client `unitPrice` that differs is rejected unless the caller holds `PRICE_OVERRIDE`. A product whose stored price is 0 still sells at 0, because the catalog price is 0.
- **Cost:** product, report and valuation responses omit cost fields (null) unless the caller holds `COST_VIEW`.
- **No deletion:** sales are never deleted. `DELETE /api/pos/sales/{id}` already sets status VOID; it becomes a deprecated alias of void behind `VOID_SALE`, and the UI stops offering "delete".
- **OWNER:** keeps the all-permissions bypass. That bypass applies to the OWNER role only, no longer to ADMIN or SYSTEM_ADMIN. The OWNER role cannot be edited, emptied or deleted, and cannot be assigned or removed by anyone except an OWNER.
- **SYSTEM_ADMIN:** has users, roles, settings and stores, and no sale permission. A SYSTEM_ADMIN cannot edit the OWNER or SYSTEM_ADMIN role, and cannot grant a user the OWNER role (this prevents escalation).

## 4. User assignment

| | Option 1: one role per user + store memberships | Option 2: role per membership (`user_stores.role_id`) |
|---|---|---|
| Fits today's schema | Yes: `user_roles` exists, `user_stores` has no role | Needs a new column and a backfill |
| POS devices | Unaffected: the bound register decides the store | Most POS users have **no** `user_stores` row (nobody was backfilled, and bound devices do not need one), so a fallback rule is still needed |
| Token | One permission set, as now | The token would depend on the current store; switching store means re-issuing it |
| Old apps | No change | Need per-store permission handling they do not have |
| Capability | A person has one role everywhere | Manager in one store, cashier in another |

**Recommendation: Option 1 for this release.** Reasoning: the existing mobile membership work is only just in place and unreleased, bound POS devices ignore memberships, and option 2 cannot be made correct without a fallback anyway. The schema is kept forward-compatible: a nullable `user_stores.role_id` can be added in a later release (V16x) without breaking option 1, with the rule "membership role if set, otherwise the user's role".

How it works:
- **Single role:** the UI offers one role per user. The database stays many-to-many for compatibility. A preflight report lists users who hold more than one role, and they keep the union of permissions until someone reviews them.
- **New endpoint:** `PUT /api/users/{id}/roles` (`USERS_MANAGE` plus `ROLE_MANAGE`), audited. This is missing today.
- **Login returns:** `roles`, `permissions` (same field names, so old apps keep working), plus new fields `stores` (membership stores and the bound register's store), `defaultStoreId`, and `effectivePermissions` for the current store. In option 1 the last equals `permissions`; the field exists so apps need no change when option 2 arrives.
- **Fresh permissions:** `JwtAuthFilter` loads authorities from the database with a short cache (about 60 seconds) instead of trusting the token. New endpoint `GET /api/auth/me` returns current roles and permissions so the app can refresh without logging in again. This makes a role edit or a deactivated user take effect without waiting for token expiry. **Open question 2.**

## 5. Data scope per feature

| # | Drawer feature | Scope | Notes and gaps |
|---|---|---|---|
| 1 | Register | **Per store** | Sales, shifts and registers carry `store_id`. Catalog and price lists shared |
| 2 | Held tickets | **Per store (unverified)** | Held tickets are sales rows; `PredefinedTicket` has a store reference. Not checked end to end. **Open question 5** |
| 3 | Inventory Management | **Per store** | Stock, counts, transfers carry a store. Suppliers, units, product catalog shared |
| 4 | Receipts | **Per store** | Sales per store. The audit log has no store filter today **[unverified]** |
| 5 | Reports | **Mixed** | Sales and shift reports per store; owner reports and inventory valuation can span stores (OWNER only). Finance (expenses, other income, payroll) has **no store column**: company-wide |
| 6 | Items | **Shared** | Products, categories, modifiers, units, discounts have no store column. Prices are not per store |
| 7 | Employees | **Shared** | No store column on employees, users or payroll. Gap if payroll must split by store |
| 8 | Customers | **Shared** | No store column; credit is company-wide |
| 9 | Tables | **Per store, but no store column** | `tables` (V41) has no `store_id` **[verified]**. Every store sees every table. Needs a column to be per store |
| 10 | Reservations | **Per store, but no store column** | Follows tables (V120 references `tables`); same gap |
| 11 | Shifts | **Per store** | Shifts and registers carry `store_id` |
| 12 | Settings | **Mixed: company / store / device** | Company profile, tax, currency, payment methods: company. Receipt and invoice settings: store at most (the `settings` table in V14 has a `store_id`, but `BusinessSettings` and `SystemSetting` have none). Printer and drawer: per device. Needs an explicit split |

Schema gaps: `tables` and `reservations` (add `store_id`), `settings` (decide the split), `audit` store filter. These are **not** part of the permission work; they are listed so the permission model does not assume store isolation that the data does not have. Until `tables.store_id` exists, `TABLE_MANAGE` and reservation permissions are company-wide.

## 6. Enforcement plan

### 6.1 Backend: endpoint to permission mapping
Existing guards are rewritten as `hasAuthority('PERM_x')` only, with no `hasRole`. OWNER keeps access through the bypass, not through a role name.

| Endpoints | New guard |
|---|---|
| `POST /api/pos/sales`, `PUT /{id}`, hold, resume, accept, reject, pay, credit, confirm, repayments, receipt, invoice, email, kitchen-ticket | `POS_SALE` (pay and credit also `PAYMENT_PROCESS`) |
| `PUT /{id}/void`, `POST /{id}/restore`, `DELETE /{id}` | `VOID_SALE`, or `POS_SALE` plus approver holding `VOID_SALE` |
| `POST /{id}/refund` | `POS_REFUND`, or `POS_SALE` plus approver holding `POS_REFUND` (the existing 50.00 threshold rules stay) |
| Cart/line discount, invoice discount in create and update | `DISCOUNT_APPLY`; over limit needs `DISCOUNT_OVER_LIMIT` or approver |
| `unitPrice` in sale lines | `PRICE_OVERRIDE` when it differs from the resolved price |
| Product, reports, valuation responses | `COST_VIEW` or cost fields removed |
| `POST /api/shifts/open` / `close` | `SHIFT_OPEN` / `SHIFT_CLOSE` (or `SHIFT_MANAGE`) |
| `POST /api/shifts/{id}/cash-events` | `CASH_EVENT` (or `SHIFT_MANAGE`) |
| Kitchen tickets, waiter orders | `KITCHEN_OPERATE` (or `POS_SALE` during transition) |
| `CartController`, `PaymentController` (role-only) | `POS_SALE` / `PAYMENT_PROCESS`; `PUT/DELETE /{id}`, refund, daily: `POS_REFUND` / `REPORTS_VIEW` |
| `CustomerController` repayments, opening balance, adjustments, credit ledger; `CreditCollectionController` | `CUSTOMER_CREDIT_MANAGE` (ledger read: `CUSTOMER_VIEW`) |
| `OrderAuditLogController` | `ORDER_AUDIT_VIEW` |
| `OwnerReportController` | `OWNER_REPORT_VIEW` |
| `RoleController` | `ROLE_MANAGE` (read: `ROLE_MANAGE` or `USERS_MANAGE`); OWNER role immutable; `grant-all` endpoints removed or OWNER-only |
| `PermissionController` | `ROLE_MANAGE` |
| `UserController` create, status, stores | `USERS_MANAGE` (list stays on its current permissions) |
| `StoreController` POST/PUT | `STORE_MANAGE` only (the `hasAnyRole('OWNER','ADMIN')` branch is removed) |
| `PaymentMethodController` | `SETTINGS_MANAGE` |
| `RecurringInvoiceController.generate-now`, `SaleController` legacy migration | `SETTINGS_MANAGE` |
| Table endpoints | reads `POS_SALE`; writes `TABLE_MANAGE` |
| `ExpenseController` reads | `EXPENSE_VIEW` (the permission now exists) |

### 6.2 The 40 endpoints with no check today
- **Public by design (14):** `/auth/*` (4), `/api/auth/*` (4), `/api/public/qr/*` (5), `/api/settings/public` (1). Stay public. Add rate limiting later (open question 8).
- **Held tickets (9), predefined tickets (5):** `POS_SALE`. Release stays `HELD_TICKET_RELEASE`.
- **Payment reads (5):** `PAYMENT_PROCESS` or `REPORTS_VIEW`.
- **Sale estimates (7):** `POS_SALE`.
- Result after the change: 0 authenticated business endpoints without a permission; only login, reset, public QR menu and public settings remain open.

### 6.3 Server-side rules
- **Price:** see section 3. Applied in `SaleService.resolveUnitPrice`.
- **Discount:** limit read from settings (new key `discount.cashier_limit_percent`, default 10), checked at lines 223 and 240 and in the dining-session bill path.
- **Void and refund approval:** one shared `ApprovalService.verify(email, password, requiredPermission)`; it rejects self-approval, checks the user is active and not locked, and records the approver in the audit entry. Replaces the two duplicated role-name checks.
- **Cost:** a response filter (or DTO mapping) nulls `cost`, `costPrice`, margin and valuation figures for callers without `COST_VIEW`.
- **ADMIN cleanup:** every `hasRole('ADMIN')`, `"ADMIN".equals(...)` and `hasAnyRole(... 'ADMIN' ...)` is replaced by a permission check (about 37 files, to be counted exactly in Phase 2). `StoreController.MANAGE_STORES` becomes `hasAuthority('PERM_STORE_MANAGE')`. `AuthService` stops treating ADMIN as an elevated role. V163's ADMIN grant is left as it is (a no-op); **V164+ removes any `ADMIN` role and its grants if one exists** (see section 7).
- **Auth-bypass lock:** a startup check refuses to start when `app.dev.disable-auth` or `app.security.permit-all` is true unless **both** hold: the active profile is `local` or `dev`, and the datasource host is `localhost`, `127.0.0.1` or `::1`. Otherwise the application fails fast with a clear message (no secrets printed). The checked-in `application-dev.yml` `permit-all: true` is removed or turned off by default.

### 6.4 Flutter (POS, and mobile where shared)
- **One helper**, `core/utils/permission_access.dart` (POS) and the equivalent in mobile: `can(user, 'X')`, `canAny`, `isOwner` (OWNER only, for the bypass). It replaces `financial_access.dart`, `shift_access.dart`, `register_access.dart` and the inline role checks in `_pos_drawer.dart:118`, `open_ticket_page.dart:335` and `more_page.dart:46`.
- **Drawer menus by permission** (`features/pos/screens/_pos_drawer.dart`): Register/Held tickets `POS_SALE`; Inventory `INVENTORY_MANAGE` (entries: purchase orders `PURCHASE_MANAGE`, transfers `TRANSFER_MANAGE`, suppliers `SUPPLIER_MANAGE`, valuation `COST_VIEW`); Receipts `POS_SALE`; Order audit `ORDER_AUDIT_VIEW`; Reports `REPORTS_VIEW` (profit, COGS, purchase cost `COST_VIEW`); Items `PRODUCT_MANAGE`, Discounts `DISCOUNT_MANAGE`; Employees `EMPLOYEE_VIEW`, Users `USERS_MANAGE`, Roles/Permissions `ROLE_MANAGE`; Customers `CUSTOMER_VIEW`; Tables `TABLE_MANAGE` (reads `POS_SALE`); Reservations `RESERVATION_VIEW`; Shifts `SHIFT_OPEN` (history/approval `SHIFT_MANAGE`); Settings `SETTINGS_MANAGE`. A group with no visible entry is hidden.
- **Buttons:** void, refund, delete, discount, price edit, cost field, cash in/out, drawer open, shift close, export, settings. Shown by permission; the line "price edit" is disabled without `PRICE_OVERRIDE`; cost fields are not rendered without `COST_VIEW`.
- **Manager-approval dialog:** one shared dialog (email and password, reason). Used when the user lacks the permission but the action allows approval (void, refund, over-limit discount). It sends the approver credentials with the request and shows the server's refusal text.
- **403 handling:** one interceptor maps 403 to "You do not have permission to do this" and, on a stale-token case, calls `/api/auth/me` once and retries before showing the message.
- **Role management screen** (`role_management_screen.dart`, `permission_screen.dart`): permissions grouped by section; OWNER role read-only; changes are written with a confirmation and an audit entry; a "view history" list per role.
- **Audit of role changes:** new table `role_permission_audit` (role, permission, action GRANT/REVOKE, actor, time, reason); also written for user-role changes. Shown to `ROLE_MANAGE` and OWNER.
- **Strings:** new l10n keys go in the POS and mobile ARB files and are listed in `release-prep/KHMER_STRINGS_REVIEW.md`.

## 7. Migrations, compatibility and rollout

### 7.1 Migrations (next free version after V163 is V164)
| Version | Purpose |
|---|---|
| V164 | `INSERT IGNORE` the 14 new permissions with descriptions (idempotent) |
| V165 | Role matrix: grants per section 3, written as additive `INSERT ... NOT EXISTS`. **Equivalence rules** so nobody loses access they use today: MANAGER, CASHIER, ACCOUNTANT keep every grant they hold now; new permissions are added; VOID_SALE, POS_REFUND stay as they are |
| V166 | SYSTEM_ADMIN: **revoke** the sale permissions (`POS_SALE`, `POS_REFUND`, `VOID_SALE`, `PAYMENT_PROCESS`, `HELD_TICKET_RELEASE`, `DINING_SESSION_*`, `RESERVATION_*`, `SHIFT_MANAGE` unless wanted), grant `USERS_MANAGE`, `ROLE_MANAGE`, `STORE_MANAGE`, `SETTINGS_MANAGE`. This is the only migration that removes access (decision 3) |
| V167 | `role_permission_audit` table (and user-role change audit) |
| V168 | Remove a legacy `ADMIN` role and its `role_permissions`/`user_roles` rows **if it exists** (it is not seeded); fix-forward for V163's no-op grant. Never edits V163 |
| V169 | Setting default `discount.cashier_limit_percent = 10` |

Each migration is written and tested on a disposable MySQL seeded with legacy data (the production-like shape: roles and grants as of V163, users holding one and several roles). Checks: row counts of `user_roles` unchanged, no user loses a permission except under V166, V164-V169 idempotent on a second run.

### 7.2 Existing users
- OWNER, MANAGER, CASHIER, ACCOUNTANT keep what they have and gain the new additive permissions that match their role.
- **Cashiers lose nothing in function but gain limits:** void, refund and over-limit discounts now ask for an approver; price edits are rejected; cost fields disappear. This is the intended behaviour change and must be announced.
- Users with several roles keep the union; a report lists them.
- SYSTEM_ADMIN loses sale actions (V166). If a real person uses that account to sell, they must be given a CASHIER or MANAGER account.
- Role edits take effect within the cache window rather than at next login.

### 7.3 Old app versions
- Old POS and mobile builds still send discounts and `unitPrice` freely. After the backend change they receive **403 or 400** on void/refund (no approver supplied), over-limit discounts and price edits, and they show their generic error text. They show menus the user can no longer use, and the server refuses them.
- Old builds read `permissions` from login (field kept) and ignore the new fields.
- Mitigation: ship the new apps before or together with the enforcement; keep the server switch `app.security.enforce-limits` (default on) so enforcement of the new rules can be relaxed for one release if old tills cannot be updated in time. **Open question 4.**

### 7.4 Rollout order
1. Inventory release live; Flyway shows V163 success.
2. Disposable-DB rehearsal of V164-V169 on a copy of the legacy shape.
3. Deploy the backend with enforcement and the new endpoints, compatibility switch on.
4. Release the POS and mobile apps (helper, menus, approval dialog).
5. Ask users to log in again once; verify per role with the checklist.
6. Turn the compatibility switch off after the apps are updated.
7. A later release retires dead permission rows and decides on option 2.

Rollback: the migrations only add rows apart from V166 and V168, so a backend rollback leaves harmless extra rows; V166 and V168 are reversible by re-inserting the listed grants (listed in the migration comment).

## 8. Open questions (the code does not answer these)
1. Should cash in/out (`CASH_EVENT`) be allowed to cashiers without a limit, or only with a reason and a cap?
2. Is a 60-second permission cache acceptable, or must a role change apply instantly (database read per request)?
3. Who actually uses the `SYSTEM_ADMIN` account today, and do they sell? V166 removes that.
4. Are all tills updated at once? If not, how long should the compatibility switch stay on?
5. Held tickets and predefined tickets: confirm they are per store end to end.
6. Is the "free product" flow (sell at 0) always a catalog price of 0, or do cashiers type 0 on a priced product? The second needs `PRICE_OVERRIDE` or an approver.
7. Should a cashier be able to see other cashiers' receipts, or only their own?
8. Rate limiting for the public login and reset endpoints (not a permission question, but the 40-endpoint list exposes it).
9. Do store-level roles (option 2) matter within the next two releases?
10. `tables.store_id`: is a multi-store restaurant planned? It decides whether `TABLE_MANAGE` must be store-scoped.

## 9. Not verified
- No database, no tests, no running app. Migration shapes and counts come from files only.
- Endpoint counts come from the map. I did not re-count the 438 methods.
- Mobile app: only the shared Settings/More entries were read.
- Other Flutter apps were not re-read; the map's statement that they carry no permission code is carried over.

## 10. Approved decisions and additions (override earlier sections)

### 10.1 Decisions
1. **Option 1** (one role per user + store memberships). The nullable `user_stores.role_id` path is kept for later.
2. **Cache:** about 60 s for role/permission edits. **Exception, immediate:** disabling a user, deleting a user, or resetting/changing their password rejects that user's existing tokens on the next request (server-side `token_version` on `users`, carried in the JWT and compared on every request, not cached).
3. **SYSTEM_ADMIN sales preflight:** a read-only query counts sales made by SYSTEM_ADMIN accounts in the last 30 days (added to the preflight SQL for the roles release). V166 proceeds as designed.
4. **Audit mode replaces the compatibility switch.** Setting `security.enforcement_mode` = `AUDIT` (default in the first release) or `ENFORCE`. In AUDIT the violations (void/refund without approval, discount over limit, price override, cash out over limit) are allowed but written to a violation log with user, store, sale, amount and rule. In ENFORCE they are refused (403/400). Tests cover both modes.
5. **Cash in/out:** cashiers allowed with a **required reason**; amounts above the configurable limit (`security.cash_event_limit`) need manager approval; always logged.
6. **Price 0:** a product whose catalog price is 0 sells at 0 freely. A typed price different from the resolved catalog/price-list price (including 0) is a price override: `PRICE_OVERRIDE` or manager approval. A free item on a priced product is a 100% discount and follows discount rules.
7. **Receipts:** cashiers see their own store's receipts; reprint limited to the current shift/day; no export. Managers and above see all.
8. **`tables.store_id` is deferred** to a separate release. Not in this one.

### 10.2 Additions
- **A. Server-side approval token.** `POST /api/approvals` takes the approver's email and password (PIN later) plus `actionType`, `targetId` (sale id, or null) and `amount`; the server checks the approver holds the permission for that action type (`VOID_SALE`, `POS_REFUND`, `DISCOUNT_OVER_LIMIT`, `PRICE_OVERRIDE`, `CASH_EVENT_OVERLIMIT`), is active, is not the requester, and returns a short-lived (about 2 min), **one-time** token bound to action type, target and amount. The protected request carries `approvalToken`; the server consumes it, checks the binding, and records the approver id. Existing inline `managerEmail/managerPassword` refund and restore fields keep working during the transition (same checks, now permission-based). The Flutter dialog only collects credentials.
- **B. Owner lockout protection.** The system refuses to disable, demote, delete the last active OWNER user, and refuses to remove any permission from the OWNER role or change its assignment so that no active OWNER remains.
- **C. Approver audit.** `approver_id` and `approval_reason` are stored on voids, refunds, over-limit discounts, price overrides and cash events above the limit (columns or an `approval_events` table; see V16x list below).
- **D. Phasing.** Phase 2A = backend (migrations, enforcement, audit/enforce mode, approval token, `PUT /api/users/{id}/roles`, `GET /api/auth/me`, immediate revocation, owner lockout, auth-bypass lock, ADMIN cleanup), then stop for review. Phase 2B = Flutter POS and mobile after 2A is approved.

### 10.3 Migration list (revised)
V164 permissions (+14) · V165 role matrix (additive) · V166 SYSTEM_ADMIN revoke of sale permissions · V167 `role_permission_audit` and `permission_violations` · V168 remove legacy ADMIN role if present · V169 settings defaults (`security.enforcement_mode=AUDIT`, discount limit 10, cash event limit) · V170 `users.token_version` · V171 approval tokens table and approver columns. Exact numbering is recorded in the Stage 2A report.

## 11. Implementation notes from Phase 2A (deviations from the design above)

- **15 new permissions, not 14** (49 in total): `EXPENSE_APPROVE` was added so that expense and other-income approval stays with the OWNER and ACCOUNTANT roles, as before. Without it the approval guard would have had to widen to managers.
- **Migrations as built:** V164 catalog, V165 matrix, V166 SYSTEM_ADMIN administration-only, V167 audit tables, V168 remove the hand-made ADMIN role (its holders become SYSTEM_ADMIN), V169 policy settings, V170 `users.token_version`. Files are named in `backend-spring-boot/src/main/resources/db/migration/`.
- **Approver record:** instead of `approver_id` columns on sales and cash events, every approval is a row in `approval_tokens` (approver, requester, action, target, amount, reason, when used, what for). One place to audit, no change to the hot sale tables.
- **The OWNER bypass** is a servlet filter (`OwnerAuthorityFilter`) that adds every permission to an authenticated OWNER request, so every `hasAuthority` check and every service-level permission test sees it. The login response still lists all permissions for an OWNER so apps can show them.
- **Refunds:** a caller without `POS_REFUND` is refused (403 `APPROVAL_REQUIRED`) in AUDIT mode too, because before this release such a caller never reached the refund at all; AUDIT mode must not loosen that. The endpoint now admits `POS_SALE` holders only so that an approval token can be presented.
- **`GET /api/roles`** and `/api/permissions` need `ROLE_MANAGE`; a user with only `USERS_MANAGE` cannot list roles.
- **Self-service limits:** nobody may change their own roles or status; only an OWNER may touch an OWNER or SYSTEM_ADMIN account or give those roles.
- **Out of scope in 2A (named, not hidden):** the Flutter apps (2B); discounts applied through the cart checkout and dining-session bill paths, and sale estimates, are not yet under the discount/price policy (the sale create/update path is); the receipt LIST is not filtered by store.

## Phase 2B (Flutter) as built

Menus, buttons, the approval dialog, the role and limit screens: see `local-release-reports/ROLES_STAGE_2B_REPORT.md` (menu to permission mapping, approval flow, role screen). Backend additions in 2B: `GET /api/roles/access` (which roles the caller may edit and assign, so apps never look at role names), `GET /api/roles/audit` (role change history), the 403 `APPROVAL_REQUIRED` body now also carries `targetId` and `amount`, and V173 (`approval_tokens.cash_event_id`).

## Stage 2B.1 as built

Decisions applied after the 2B review (details in `local-release-reports/ROLES_STAGE_2B1_REPORT.md`): "My account & device" for everyone; deleting a held ticket that was sent to the kitchen or paid on needs `VOID_SALE` or approval and a reason, and is kept as a voided record; Void on a completed sale (a full refund); the discount limit applies when a ticket is held; the mobile bottom tabs follow `POS_SALE`; refunds by a `POS_REFUND` holder are alone up to `refund_approval_limit`, above it another holder approves, the OWNER never needs approval. Migrations V174 (refund limit) and V175 (void approver). New rules in `PolicyGate`: `VOID_NO_REASON`.


Decisions applied in 2B.2: refund limit defaults 200000 KHR / 50 USD / 50 (V174); a non-cash refund always needs a second `POS_REFUND` user (OWNER exempt); the receipt of a voided sale carries `voided`, `voidedAt`, `voidReason`, `voidedBy`, `voidApprover`; a held-ticket line accepts `discount` (line total) or `discountAmount` (per unit).
