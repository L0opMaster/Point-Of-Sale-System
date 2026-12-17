# Roles & permissions: release plan (V164-V172)

Prepared 2026-10-18 (Stage 2A.1). A separate release from the inventory block (V152-V163). Nothing here has been run against production.
Companion files: `ROLES_ROLLBACK_PLAN.md`, `ROLES_COMMIT_PLAN.md`, `ROLES_PERMISSIONS_DESIGN.md`, `local-release-reports/ROLES_STAGE_2A_REPORT.md`, `ROLES_STAGE_2A1_REPORT.md`.

## 0. Hard dependency

The roles release deploys **only after the inventory release (V152-V163) is live and verified**. It needs `user_stores` (V157) and the registers (V150/V151) for store scope, the shift tables (V152/V153), `POS_REFUND` (V146), `HELD_TICKET_RELEASE` (V139), `DISCOUNT_MANAGE` (V141) and `STORE_MANAGE` (V163). Preflight **R01** checks that V163 is applied; it is a BLOCKER.
This release does not edit V152-V163 or any inventory release document.

## 1. What ships

Migrations V164-V175, the permission/approval/revocation code, the policy (audit mode first), and the Flutter apps of Phase 2B (POS and mobile: menus and buttons by permission, the manager approval dialog, role and limit screens). The backend also works with older apps in AUDIT mode.

| Migration | Effect | Reversible |
|---|---|---|
| V164 | 15 new permissions | harmless rows |
| V165 | role matrix, additive | harmless rows |
| V166 | SYSTEM_ADMIN loses everything except users/roles/stores/settings | re-grant (see rollback) |
| V167 | audit tables | harmless |
| V168 | hand-made ADMIN role removed, holders become SYSTEM_ADMIN | re-create (rollback) |
| V169 | policy settings (mode AUDIT) | harmless |
| V170 | `users.token_version` | harmless |
| V171 | disables `system.admin@kaknnea.local` **only if** its hash is still the seed hash | `UPDATE users SET active=1` |
| V175 | `sales.void_approver_id`: who approved a void (sales already had voided_at, voided_by_id, void_reason; the application now fills all four for every void and every deleted held ticket) | harmless column |
| V174 | `business_settings.refund_approval_limit`, seeded by the shop currency (KHR 200000, USD 50, other 50; changed in 2B.2, V174 was unreleased) | harmless column |
| V173 | `approval_tokens.cash_event_id`: a used large-cash-out approval records which cash event it approved; the approvals report (A06) joins on it | harmless column |
| V172 | `business_settings.discount_limit_percent` (10), `cash_out_limit` (seeded by the shop currency: KHR 400000, USD 100, other 100) | harmless columns |

Tokens: roles and permissions come from the **database** (60 s cache), not from the token, so no token keeps pre-release permissions and **no migration bumping every user's token version is needed**. Disabling a user or changing a password ends their sessions at once.

## 2. Before the release (preflight, read-only)

Run `roles_preflight_readonly.sql` on a restored copy (or with a read-only account). Resolve before going on:

| Check | Meaning | Action when not OK |
|---|---|---|
| R01 | V163 applied | BLOCKER: deploy the inventory release first |
| R02 | sales by SYSTEM_ADMIN accounts in the last 30 days | any: give that person a CASHIER/MANAGER account first (V166 removes selling) |
| R03 | users holding a hand-made ADMIN role | they become SYSTEM_ADMIN (no selling): confirm |
| R04 | users with more than one role | decide one role each; until then they keep the union |
| R06 | an active OWNER exists | BLOCKER when 0 |
| R07 | active accounts still on the seeded password hash | change them. `system.admin@...` is disabled by V171 anyway |
| R10 | tables of V167 already exist | BLOCKER |
| R11 | shop currency | KHR/USD: nothing to do (V172 seeds 400000 / 100). Any other currency: set `cashOutLimit` right after V172 |

## 3. Order

1. Inventory release live; R01 passes.
2. Rehearse V164-V172 on a restored copy (the legacy-data test `RolesMigrationsLegacyDataIntegrationTest` does this on a disposable database; do it once on the real copy and compare row counts of `users`, `user_roles`, `role_permissions`).
3. Verified backup (as in the inventory runbook), then migrate (out-of-band migration tool as in the inventory release), then start the new backend.
4. Smoke checks as an owner, a manager and a cashier (login, `GET /api/auth/me`, a sale, a shift, a report).
5. Set the shop's limits (POS settings: `discountLimitPercent`, `cashOutLimit`); re-enable the system administrator after giving it a new password (owner: `PUT /api/users/{id}/status`).
6. **The receipt list is enforced from the first release, in every mode**: a user without `REPORTS_VIEW` sees only their own store's receipts and their own sales. **Stay in AUDIT mode** (`security.enforcement_mode = AUDIT`, the default). Nothing is refused except what was always refused (a refund by someone without the refund right now needs an approval token).
7. Release the Flutter apps (Phase 2B). They show menus and buttons by permission and ALWAYS ask a manager for a void, refund, discount above the store limit, price change or large cash-out, even in AUDIT mode; they read the limits from the server. Users are not signed out; permissions refresh from `GET /api/auth/me` (start, sign-in, every 5 minutes, after a 403). Note for the owner: the POS Settings menu now needs `SETTINGS_MANAGE`, so a cashier no longer reaches it (see the 2B report, decision 1).

## 4. Audit mode first, enforce later

In AUDIT mode a void/refund/discount/price/cash violation is **allowed and logged** to `permission_violations`. Read `roles_approvals_report_readonly.sql` (A04, A05) daily for about a week. Switch when the log is mostly explained by tills that now send approval tokens:

```sql
UPDATE system_settings SET setting_value = 'ENFORCE' WHERE setting_key = 'security.enforcement_mode';   -- next request
UPDATE system_settings SET setting_value = 'AUDIT'   WHERE setting_key = 'security.enforcement_mode';   -- relax again, no restart
```
Before ENFORCE: Phase 2B apps deployed on every till (an old app cannot present an approval token and would be refused), limits set, managers know their password is the approval.

## 5. Retention

`approval_tokens` (every approval: approver, requester, action, target, amount, reason, used at/for), `permission_violations` and `role_permission_audit` are **never deleted by the application** (checked: the only scheduled jobs are the held-ticket release and the recurring invoices; nothing references these tables except the code that writes them). Keep them at least as long as the sales records (they are audit evidence). Growth is small: one row per approval or violation; index on `created_at`. If a purge is ever wanted, it must be a reviewed manual job, never below 24 months. Unused tokens (expired, `used_at IS NULL`) carry no secret (only a SHA-256 hash).

## 6. After the release

Verify: Flyway V164-V172 success; `SELECT COUNT(*) FROM permissions` = 49; the roles report (A01-A07) runs; one approval round-trip; one disabled-user rejection (401). Record R-check results and the A-report baseline in the release record.

## 8. Stage 2B.1: what changes at the till (read before switching to ENFORCE)

- **Deleting a held ticket** that was sent to the kitchen or has a payment needs `VOID_SALE` or a manager's approval token **and a reason**; an empty or never-sent ticket stays free to delete. The ticket is kept as a voided record (voided_at, voided_by_id, void_reason, void_approver_id), never removed. AUDIT mode lets it through and logs `VOID_WITHOUT_APPROVAL` / `VOID_NO_REASON`; ENFORCE refuses (403 `APPROVAL_REQUIRED`, or 400 for a missing reason). Taking every line off such a ticket is the same void. Older apps send DELETE with no body: in ENFORCE they get the 403 for a guarded ticket.
- **Void of a completed sale** (`PUT /api/pos/sales/{id}/void`): a PAID sale is voided by a **full refund** of everything paid (one refund per payment method, stock and loyalty back, cash drawer event), authorised by the void approval; the sale ends **REFUNDED**, not VOID, so Daily, X and Z read it as the refund it is. Credit sales and sales already refunded in part are not voided (a return or a refund corrects them). The reason is required in ENFORCE.
- **Holding a ticket with a discount** is checked like a sale: only a save that RAISES the ticket's discount needs `DISCOUNT_APPLY` within the store limit, `DISCOUNT_OVER_LIMIT`, or a manager's token bound to the ticket's total discount; keeping or lowering it needs nothing.
- **Refunds**: a holder of `POS_REFUND` refunds alone up to `business_settings.refund_approval_limit` (editable in POS Settings with `SETTINGS_MANAGE`); above it another user who may refund must approve (token or that user's credentials; never the same person). The OWNER never needs approval. A caller without `POS_REFUND` always needs a token. This replaces the earlier amount/method rules for callers wired to the policy.
- **Non-cash refunds** (any method other than CASH) ALWAYS need another user who may refund to approve, at any amount, never the same person. The OWNER is exempt. Cash keeps the one-person-under-the-limit rule. (The apps' manual refund sends CASH today; the non-cash rule bites on API callers and on the Void path, which carries its own approval.)
- The new apps always ask for these approvals, also in AUDIT mode.
- The approvals report has a new section **A08** (voided sales and deleted held tickets, with the approver).


## 9. Stage 2B.2 notes

- **Update all devices before switching to ENFORCE.** An old app cannot present an approval token, and it does not delete a ticket that was already sent to the kitchen (it sends DELETE with no body and gets 403). Accepted; roll the new apps out to every till and phone first.
- **Receipt of a voided sale** shows VOIDED, the reason, who voided it and who approved (both apps, on screen; the printed copy is unchanged).
- **Held-ticket line discounts**: the apps used to send the per-unit `discountAmount` while the server read `discount` (a line total), so discounts were lost on hold. The server now accepts both names (`discount` wins) and returns both; the apps send `discount` as the line total.
- **Refund limit defaults**: 200000 KHR / 50 USD / otherwise 50 (V174 itself, not a new migration).
