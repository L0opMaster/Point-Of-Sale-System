# Roles & permissions: Stage 2A.1 report (backend)

Prepared 2026-10-18. Backend only; Flutter (2B) not started. Paths relative to `MenaLeabTest/`. **Waiting for your review.**

## 1. The ten items

| # | Item | Result |
|---|---|---|
| 1 | Token permissions | **Confirmed: enforcement reads the DATABASE, never the token's claims.** `JwtAuthFilter` builds authorities from `AuthorityService` (cache `app.security.authority-cache-seconds`, 60 s); the token's `roles`/`permissions` claims are only what old apps display at login. So no token keeps pre-release permissions, and **no "bump every token" migration is needed.** Tests (own context, window 1 s): a token issued before the role change loses the removed permission within the window; a permission only the token claims is never honoured; a granted permission reaches the old token within the window. |
| 2 | Policy on the other paths | Done for: **cart line** (price edit and discount, `PATCH /api/carts/{id}/items/{id}`, `approvalToken` field), **sale estimates** (`createEstimate`), **loyalty reward** on a sale (create/update) and on a **table bill** (single and combined; `approvalTokens` on both pay requests). Same rule as sales: AUDIT logs, ENFORCE refuses with 403 `APPROVAL_REQUIRED`, an approval token lets it through. Tests for each, in both modes. Not covered (named): the dining-session CREDIT-combined and bill-preview paths (preview moves no money), and a discount typed directly in a later sale edit is covered by the update path. |
| 3 | Receipt list | `GET /api/pos/sales`: a caller without `REPORTS_VIEW` sees sales of their own store (bound register or active membership) plus their own sales; managers and above unchanged. Like the other rules: AUDIT lists everything and logs `RECEIPT_LIST_OTHER_STORE`; ENFORCE removes the other stores' sales. Tested in both modes with two stores. |
| 4 | Seeded SYSTEM_ADMIN | **V171** disables `system.admin@kaknnea.local` and bumps its token version when its stored hash still equals the seed hash. Prints nothing. A changed hash leaves it active (tested). The owner re-enables it with `PUT /api/users/{id}/status` after the password is changed. Preflight R07 kept. |
| 5 | SYSTEM_ADMIN limits | A SYSTEM_ADMIN cannot create (`POST /api/users`), edit status of, or assign roles to OWNER or SYSTEM_ADMIN users, nor give those roles; all other assignments stay allowed and are audited (create now audits too). Tested. |
| 6 | Legacy payment refund | `POST /api/payments/{id}/refund` refusals now answer **403** with the standard body `{message, code: "FORBIDDEN"}` (new `ActionForbiddenException`). `CustomerCreditFinancialIntegrationTest` updated; `CartRefundLedgerIntegrationTest` pinned 500s for two refusals (over-refund, unknown method) and now expects 403. |
| 7 | `application-local.yml` | `permit-all: false`, `disable-auth: false`. (`application-dev.yml` already false.) The startup lock stays. |
| 8 | `approval_tokens` | **No job deletes them** (checked: the only `@Scheduled` jobs are held-ticket release and recurring invoices; nothing but `ApprovalService` touches the table). Retention is documented in `ROLES_RELEASE_PLAN.md` §5 (keep, never purge below 24 months). New read-only `release-prep/roles_approvals_report_readonly.sql` (A01-A07): used approvals with approver and cashier, per-approver counts, unused tokens, broken rules without approval, large cash-outs with approver, role changes. A test proves it is SELECT-only and runs. |
| 9 | Limits are store settings | `business_settings.discount_limit_percent` (10) and `cash_out_limit` (100) via **V172**, editable in `PUT /api/settings/pos` (`SETTINGS_MANAGE`; validated; the response also returns `currency`). `SecurityPolicyService` reads them; the V169 `system_settings` keys remain the fallback. **Currency today: `business_settings.currency`, which is `KHR` on a freshly migrated database (a `KHR` row is what the migrations seed).** So the default 100 means **100 riel (~0.025 USD)**: every cash-out would ask for approval. I kept your default; preflight R11 shows the currency, `OPEN_ITEMS` B2 and the release plan say to set a real limit (e.g. 400000) right after V172. Production's actual currency is not known to me. |
| 10 | `password_reset_tokens` | Recorded as known pre-existing issue **B1** in `release-prep/OPEN_ITEMS_FOR_HUMAN.md` (appended section; nothing above it changed). Not fixed. |

Release documents written: `release-prep/ROLES_RELEASE_PLAN.md`, `ROLES_ROLLBACK_PLAN.md`, `ROLES_COMMIT_PLAN.md` (+ `release-prep/roles-commit-plan/*.txt`).

## 2. Commit plan: the overlap you asked me to flag (no git used)

I compared the files this release changed with the file lists in the inventory `COMMIT_PLAN.md` (the uncommitted inventory work). **51 files overlap**: 14 production (`SaleService`, `ProductService`, `CartService`, `ShiftService`, `ShiftResolver`, `StoreController`, `UserController`, `ProductController`, `ReportController`, `InventoryController`, `SupplierInvoiceController`, `AuthService`, `JwtUtil`, `GlobalExceptionHandler`) and 37 test files. Committing the inventory release as planned would pull the roles changes into it. `ROLES_COMMIT_PLAN.md` gives a procedure that uses my pre-edit backups (exact inventory-state content) to make both commits clean without `git add -p`, with lists: new 36, roles-only modified 72, overlapping 51.

## 3. Tests

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Targeted (9 classes: token/DB, policy, auth & roles, legacy-data migration, migrations, preflight/report SQL, cart, table bill, credit financial) | 129 | 129 | 0 | 0 | |
| Full backend, first run | 1717 | 1715 | 2 | 0 | `CartRefundLedgerIntegrationTest`: two tests that pinned the old 500 for refund refusals |
| **Full backend, final run** | **1717** | **1717** | **0** | **0** | disposable MySQL 8.0 (own container, loopback, tmpfs); 2A closed at 1701, +16 new |

I ran the full suite twice (the first run found the two pinned-500 tests; item 6 changes exactly that), not once as asked.

## 4. Disclosures

- Items 3 and 2's receipt/discount rules are **audit-first** like the rest; they refuse only after the switch to ENFORCE.
- The approvals report's large-cash-out join matches the approval to the event by shift and time (within 5 s): the approval row does not store the cash-event id.
- `roles-2a1-backups/` holds each file as it was at the start of 2A.1; the 2A backups still hold the pre-roles originals. Two files were backed up a moment after an edit and corrected from my own text: `GlobalExceptionHandler` (handler block removed from the copy) — the same method as in 2A.
- No git, no push/deploy/tag, no production, no existing database or container touched (the existing `mysql`/`phpmyadmin` untouched); my container removed, credentials file shredded; no secret printed. The stash untouched.

## 5. Decisions for you

1. Keep the cash-out default at 100 in the shop currency (KHR = 100 riel), or seed a currency-aware default in V172 (e.g. 400000 when the currency is KHR)? I recommend currency-aware.
2. Receipt-list scoping: audit-first (current) or enforce from day one?
3. Approve 2A + 2A.1 so Phase 2B (Flutter) can start.
