-- ============================================================================================================================
-- KAKNNEA POS - read-only PRE-FLIGHT for the ROLES & PERMISSIONS release (V164..V170).
--
-- WHO RUNS THIS: a person with access to the production database (or, better, a restored COPY). Nothing in the repository
-- runs it against production. SELECT statements only: no INSERT, UPDATE, DELETE, DDL, SET, temporary table or procedure
-- (RolesPreflightReadonlySqlTest refuses any statement that is not a SELECT). Separate from preflight_readonly.sql, which
-- belongs to the inventory release (V152..V163) and is not touched by this release.
--
--     mysql --table -u <read-only user> -p <database> < roles_preflight_readonly.sql > roles_preflight_result.txt
--
-- verdict: OK = nothing to do; BLOCKER = do not release until resolved; REVIEW = a person must look and decide; INFO = a number to record.
-- DETAIL checks ("-detail") list the rows involved; ZERO ROWS means nothing offends.
-- ============================================================================================================================

-- R01  The inventory block must be live first: V163 applied successfully.  BLOCKER when it is not.
SELECT 'R01' AS check_id,
       'Flyway: V163 applied successfully (the inventory release is live)' AS what,
       COALESCE((SELECT MAX(CAST(version AS UNSIGNED)) FROM flyway_schema_history WHERE success = 1 AND version REGEXP '^[0-9]+$'), 0) AS found,
       CASE WHEN EXISTS (SELECT 1 FROM flyway_schema_history WHERE version = '163' AND success = 1) THEN 'OK' ELSE 'BLOCKER' END AS verdict,
       'a row for version 163 with success = 1' AS safe_when,
       'no such row: deploy the inventory release first' AS blocks_when;

-- R02  Sales made by SYSTEM_ADMIN accounts in the last 30 days. V166 removes sale permissions from SYSTEM_ADMIN.
SELECT 'R02' AS check_id,
       'sales made by a SYSTEM_ADMIN account in the last 30 days' AS what,
       COUNT(*) AS found,
       CASE WHEN COUNT(*) = 0 THEN 'OK' ELSE 'REVIEW' END AS verdict,
       '0 sales' AS safe_when,
       'more than 0: that person needs a CASHIER or MANAGER account before V166' AS blocks_when
FROM sales s
JOIN user_roles ur ON ur.user_id = s.cashier_id
JOIN roles r ON r.id = ur.role_id AND r.name = 'SYSTEM_ADMIN'
WHERE s.created_at >= (NOW() - INTERVAL 30 DAY);

SELECT 'R02-detail' AS check_id, u.email AS account, COUNT(*) AS sales_last_30_days, MAX(s.created_at) AS last_sale
FROM sales s
JOIN user_roles ur ON ur.user_id = s.cashier_id
JOIN roles r ON r.id = ur.role_id AND r.name = 'SYSTEM_ADMIN'
JOIN users u ON u.id = s.cashier_id
WHERE s.created_at >= (NOW() - INTERVAL 30 DAY)
GROUP BY u.email;

-- R03  Users holding a role named ADMIN (never seeded, so only a hand-made role). V168 moves them to SYSTEM_ADMIN and deletes the role.
SELECT 'R03' AS check_id,
       'users holding a hand-made ADMIN role' AS what,
       (SELECT COUNT(*) FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.name = 'ADMIN') AS found,
       CASE WHEN (SELECT COUNT(*) FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.name = 'ADMIN') = 0 THEN 'OK' ELSE 'REVIEW' END AS verdict,
       '0' AS safe_when,
       'more than 0: they will become SYSTEM_ADMIN (no sales); confirm that is what they need' AS blocks_when;

SELECT 'R03-detail' AS check_id, u.email AS account, u.active
FROM users u JOIN user_roles ur ON ur.user_id = u.id JOIN roles r ON r.id = ur.role_id AND r.name = 'ADMIN';

-- R04  Users with more than one role. The design is one role per user; they keep the union of their permissions until reviewed.
SELECT 'R04' AS check_id,
       'users holding more than one role' AS what,
       COUNT(*) AS found,
       CASE WHEN COUNT(*) = 0 THEN 'OK' ELSE 'REVIEW' END AS verdict,
       '0' AS safe_when,
       'more than 0: decide the one role each should keep' AS blocks_when
FROM (SELECT user_id FROM user_roles GROUP BY user_id HAVING COUNT(*) > 1) multi;

SELECT 'R04-detail' AS check_id, u.email AS account, GROUP_CONCAT(r.name ORDER BY r.name) AS roles
FROM users u JOIN user_roles ur ON ur.user_id = u.id JOIN roles r ON r.id = ur.role_id
GROUP BY u.id, u.email HAVING COUNT(*) > 1;

-- R05  Active users per role (copy into the release record) and accounts with no role at all.
SELECT 'R05' AS check_id, r.name AS what, COUNT(DISTINCT CASE WHEN u.active = 1 THEN u.id END) AS found, 'INFO' AS verdict,
       '' AS safe_when, '' AS blocks_when
FROM roles r LEFT JOIN user_roles ur ON ur.role_id = r.id LEFT JOIN users u ON u.id = ur.user_id
GROUP BY r.name;

SELECT 'R05-detail' AS check_id, u.email AS account_without_role
FROM users u WHERE u.active = 1 AND NOT EXISTS (SELECT 1 FROM user_roles ur WHERE ur.user_id = u.id);

-- R06  There must be at least one active OWNER (the release refuses to disable or demote the last one).
SELECT 'R06' AS check_id,
       'active users holding the OWNER role' AS what,
       COUNT(DISTINCT u.id) AS found,
       CASE WHEN COUNT(DISTINCT u.id) >= 1 THEN 'OK' ELSE 'BLOCKER' END AS verdict,
       'at least 1' AS safe_when,
       '0: nobody could administer the roles' AS blocks_when
FROM users u JOIN user_roles ur ON ur.user_id = u.id JOIN roles r ON r.id = ur.role_id AND r.name = 'OWNER'
WHERE u.active = 1;

-- R07  Active accounts that still use the password hash seeded by V2/V95 (the documented seed password). They must be changed.
SELECT 'R07' AS check_id,
       'active accounts still on the seeded password hash' AS what,
       COUNT(*) AS found,
       CASE WHEN COUNT(*) = 0 THEN 'OK' ELSE 'REVIEW' END AS verdict,
       '0' AS safe_when,
       'more than 0: change those passwords; the seed password is in the repository' AS blocks_when
FROM users WHERE active = 1 AND password_hash = '$2a$10$wSr0RBFuDlX17/BqATEoseZLW.j74GsTVj7KV19HK.tyiPBCymlP.';

SELECT 'R07-detail' AS check_id, u.email AS account, GROUP_CONCAT(r.name ORDER BY r.name) AS roles
FROM users u LEFT JOIN user_roles ur ON ur.user_id = u.id LEFT JOIN roles r ON r.id = ur.role_id
WHERE u.active = 1 AND u.password_hash = '$2a$10$wSr0RBFuDlX17/BqATEoseZLW.j74GsTVj7KV19HK.tyiPBCymlP.'
GROUP BY u.id, u.email;

-- R08  Permissions per role today (copy into the release record; hand edits from the Roles screen show here).
SELECT 'R08' AS check_id, r.name AS what, COUNT(rp.permission_id) AS found, 'INFO' AS verdict, '' AS safe_when, '' AS blocks_when
FROM roles r LEFT JOIN role_permissions rp ON rp.role_id = r.id GROUP BY r.name;

-- R09  Permissions the release will add that already exist (a hand-added one is fine: V164 skips it).
SELECT 'R09' AS check_id, 'new permission names that already exist' AS what, COUNT(*) AS found, 'INFO' AS verdict, '' AS safe_when, '' AS blocks_when
FROM permissions WHERE name IN ('DISCOUNT_APPLY','DISCOUNT_OVER_LIMIT','PRICE_OVERRIDE','COST_VIEW','SHIFT_OPEN','SHIFT_CLOSE','CASH_EVENT',
  'ORDER_AUDIT_VIEW','KITCHEN_OPERATE','ROLE_MANAGE','TABLE_MANAGE','CUSTOMER_CREDIT_MANAGE','OWNER_REPORT_VIEW','EXPENSE_VIEW','EXPENSE_APPROVE');

-- R10  Tables the release creates must not exist yet.
SELECT 'R10' AS check_id, 'tables of V167 already existing' AS what, COUNT(*) AS found,
       CASE WHEN COUNT(*) = 0 THEN 'OK' ELSE 'BLOCKER' END AS verdict, '0' AS safe_when, 'V167 would fail' AS blocks_when
FROM information_schema.tables
WHERE table_schema = DATABASE() AND table_name IN ('role_permission_audit', 'permission_violations', 'approval_tokens');

-- R11  The shop currency (business_settings.currency). V172 seeds the cash-out limit by currency: KHR 400000, USD 100, any other
--      currency 100 (in that currency's own units). For a currency other than KHR or USD, set a real limit right after the release.
--      V174 seeds the refund approval limit the same way (KHR 400000, USD 100, other 100).
SELECT 'R11' AS check_id,
       'shop currency (V172 seeds the cash-out limit: KHR 400000, USD 100, other 100)' AS what,
       COALESCE((SELECT currency FROM business_settings ORDER BY id LIMIT 1), '(no settings row)') AS found,
       CASE WHEN UPPER(TRIM((SELECT currency FROM business_settings ORDER BY id LIMIT 1))) IN ('KHR', 'USD') THEN 'INFO' ELSE 'REVIEW' END AS verdict,
       'KHR or USD (V172 seeds a sensible limit)' AS safe_when,
       'another currency: set the limit after V172 (POS settings, cashOutLimit)' AS blocks_when;
