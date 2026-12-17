# Roles & permissions: rollback plan (V164-V172)

Prepared 2026-10-18. Nothing here was run against production. Same principle as the inventory plan: there is no down migration; the safe rollback is **the verified backup**. The steps below are for a partial, in-place undo when a restore is not wanted.

## 1. First, the switch that needs no rollback

Behaviour problems (tills refused, managers swamped by approvals) are solved without touching code or data:
`UPDATE system_settings SET setting_value='AUDIT' WHERE setting_key='security.enforcement_mode';` (effective on the next request).

## 2. Code rollback (previous backend image)

The previous backend ignores the new tables and columns, so the old image runs on the new schema **except**:
- the old code reads roles/permissions from the token and has `ADMIN`-role checks, so after V166/V168 SYSTEM_ADMIN (no selling) and the removed ADMIN role behave as the new data says;
- V170 `token_version` is unknown to it (harmless);
- sessions: tokens carry a `ver` claim the old code ignores.

## 3. Per migration

| Migration | Undo |
|---|---|
| V164, V165 | nothing needed. To remove: `DELETE FROM role_permissions WHERE permission_id IN (SELECT id FROM permissions WHERE name IN ('DISCOUNT_APPLY','DISCOUNT_OVER_LIMIT','PRICE_OVERRIDE','COST_VIEW','SHIFT_OPEN','SHIFT_CLOSE','CASH_EVENT','ORDER_AUDIT_VIEW','KITCHEN_OPERATE','ROLE_MANAGE','TABLE_MANAGE','CUSTOMER_CREDIT_MANAGE','OWNER_REPORT_VIEW','EXPENSE_VIEW','EXPENSE_APPROVE'));` then delete those `permissions` rows. `VOID_SALE` existed before this release and is **not** in that list. |
| V166 | re-grant what SYSTEM_ADMIN had: `INSERT INTO role_permissions (role_id, permission_id) SELECT r.id, p.id FROM roles r JOIN permissions p WHERE r.name='SYSTEM_ADMIN' AND p.name NOT IN (<the 15 new names above>) AND NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id=r.id AND x.permission_id=p.id);` (V95 gave it every permission that existed then). |
| V167 | keep (audit data). `DROP TABLE` only after the data is exported. |
| V168 | the ADMIN role was never seeded; the only data change is its holders (now SYSTEM_ADMIN). The preflight R03 list is the record of who they were: `INSERT INTO roles (name,description,active) VALUES ('ADMIN','hand-made legacy role',1)` and re-attach them. |
| V169 | `DELETE FROM system_settings WHERE setting_key LIKE 'security.%'` |
| V170 | `ALTER TABLE users DROP COLUMN token_version` (only after the new backend is gone) |
| V171 | `UPDATE users SET active=1 WHERE email='system.admin@kaknnea.local'` (it is disabled again by running V171 only if the seed hash is still there; do not re-enable an account on the seed password) |
| V172 | `ALTER TABLE business_settings DROP COLUMN discount_limit_percent, DROP COLUMN cash_out_limit` (only after the new backend is gone: the entity maps them) |
| V175 | `ALTER TABLE sales DROP FOREIGN KEY fk_sales_void_approver, DROP INDEX idx_sales_voided_at, DROP COLUMN void_approver_id` (only after the new backend is gone; the other void columns pre-date this release and stay) |
| V174 (default 50, seeded 200000 KHR / 50 USD / 50) | `ALTER TABLE business_settings DROP COLUMN refund_approval_limit` (only after the new backend is gone: the entity maps it) |
| V173 | `ALTER TABLE approval_tokens DROP INDEX idx_approval_cash_event, DROP COLUMN cash_event_id` (only after the new backend is gone; the approvals report A06 then needs the old 5-second join back) |

## 4. Restore

Restore the backup taken in step 3 of the release plan (see the inventory `ROLLBACK_PLAN.md` for the procedure). All approvals/violations since the backup are lost with it; export them first (`roles_approvals_report_readonly.sql`).

## 5. Triggers

Roll back (or switch to AUDIT) when: managers are blocked by approval prompts at opening time; a till cannot sell; a role edit locks out all owners (restore the OWNER user: `PUT /api/users/{id}/status` by another owner, or SQL `UPDATE users SET active=1 WHERE ...`); the migration fails on V168/V171 on real data.
