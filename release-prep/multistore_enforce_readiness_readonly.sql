-- multistore_enforce_readiness_readonly.sql
-- READ-ONLY: SELECT statements only. Nothing here changes data. Run it against a copy or against the live database with a
-- read-only account, then follow release-prep/MULTISTORE_ENFORCE_CHECKLIST.md before switching the security mode to ENFORCE.

-- 1. Active users with no active store membership, by role (OWNER needs none: it may use every store).
SELECT r.name AS role, COUNT(DISTINCT u.id) AS active_users_without_store
  FROM users u
  JOIN user_roles ur ON ur.user_id = u.id
  JOIN roles r ON r.id = ur.role_id
 WHERE u.active = 1
   AND NOT EXISTS (SELECT 1 FROM user_stores us WHERE us.user_id = u.id AND us.active = 1)
 GROUP BY r.name
 ORDER BY active_users_without_store DESC, r.name;

-- 1b. The same users by name (so someone can grant the stores).
SELECT u.id, u.email, u.full_name, GROUP_CONCAT(DISTINCT r.name ORDER BY r.name) AS roles
  FROM users u
  JOIN user_roles ur ON ur.user_id = u.id
  JOIN roles r ON r.id = ur.role_id
 WHERE u.active = 1
   AND NOT EXISTS (SELECT 1 FROM user_stores us WHERE us.user_id = u.id AND us.active = 1)
 GROUP BY u.id, u.email, u.full_name
 ORDER BY u.email;

-- 2. STORE_SCOPE_VIOLATION and STORE_FALLBACK_ONLY_STORE in the last 14 days, by user, endpoint and day.
--    "endpoint" is the first part of the record's detail (a path such as /api/reports/sales, or "held ticket 12", "sale 40" ...).
SELECT DATE(created_at)                         AS day,
       `rule`,
       mode,
       COALESCE(user_email, '(unknown user)')   AS user_email,
       SUBSTRING_INDEX(COALESCE(detail, ''), ':', 1) AS endpoint,
       COUNT(*)                                 AS records,
       COALESCE(SUM(amount), 0)                 AS rows_listed_from_other_stores
  FROM permission_violations
 WHERE `rule` IN ('STORE_SCOPE_VIOLATION', 'STORE_FALLBACK_ONLY_STORE')
   AND created_at >= (NOW() - INTERVAL 14 DAY)
 GROUP BY DATE(created_at), `rule`, mode, user_email, SUBSTRING_INDEX(COALESCE(detail, ''), ':', 1)
 ORDER BY day DESC, records DESC;

-- 2b. Totals per rule and day (the trend to watch: it should be flat at zero for 1-2 weeks before ENFORCE).
SELECT DATE(created_at) AS day, `rule`, COUNT(*) AS records
  FROM permission_violations
 WHERE `rule` IN ('STORE_SCOPE_VIOLATION', 'STORE_FALLBACK_ONLY_STORE')
   AND created_at >= (NOW() - INTERVAL 14 DAY)
 GROUP BY DATE(created_at), `rule`
 ORDER BY day DESC, `rule`;

-- 3. Store-scoped rows with no store (they are visible to owners and managers only until someone assigns them).
SELECT 'sales / held tickets with no store' AS what, COUNT(*) AS rows_without_store
  FROM sales WHERE store_id IS NULL
UNION ALL
SELECT 'open held tickets with no store (HOLD / IN_PROGRESS / DRAFT)', COUNT(*)
  FROM sales WHERE store_id IS NULL AND status IN ('HOLD', 'IN_PROGRESS', 'DRAFT')
UNION ALL
SELECT 'predefined ticket slots with no store', COUNT(*)
  FROM predefined_tickets WHERE store_id IS NULL
UNION ALL
SELECT 'shifts with no store (and no register store)', COUNT(*)
  FROM shifts sh LEFT JOIN registers r ON r.id = sh.register_id WHERE sh.store_id IS NULL AND r.store_id IS NULL
UNION ALL
SELECT 'tables with no store', COUNT(*) FROM tables WHERE store_id IS NULL
UNION ALL
SELECT 'live reservations with no store (CONFIRMED / ARRIVED / SEATED)', COUNT(*)
  FROM reservations WHERE store_id IS NULL AND status IN ('CONFIRMED', 'ARRIVED', 'SEATED')
UNION ALL
SELECT 'purchases with no store', COUNT(*) FROM purchases WHERE store_id IS NULL
UNION ALL
SELECT 'purchase RFQs with no store', COUNT(*) FROM purchase_rfqs WHERE store_id IS NULL
UNION ALL
SELECT 'supplier invoices with no store', COUNT(*) FROM supplier_invoices WHERE store_id IS NULL
UNION ALL
SELECT 'carts with no store', COUNT(*) FROM carts WHERE store_id IS NULL
UNION ALL
SELECT 'devices with no register (not bound to a store)', COUNT(*) FROM devices WHERE register_id IS NULL AND active = 1;

-- 3b. The open held tickets that have no store, so they can be assigned.
SELECT s.id, s.status, s.display_name, s.created_at, s.shift_id, u.email AS created_by
  FROM sales s LEFT JOIN users u ON u.id = s.cashier_id
 WHERE s.store_id IS NULL AND s.status IN ('HOLD', 'IN_PROGRESS', 'DRAFT')
 ORDER BY s.created_at;

-- 3c. Predefined slots that V176 could not place (their old free text is in legacy_store_label).
SELECT id, legacy_store_label, terminal_id, name FROM predefined_tickets WHERE store_id IS NULL ORDER BY id;

-- 3d. Tables with no store, so they can be assigned (the "Needs a store" list in the apps does the same).
SELECT id, table_number, display_name, section, is_active FROM tables WHERE store_id IS NULL ORDER BY table_number;

-- 3e. Table numbers used twice in the same store (the database now refuses this for a table with a store; tables with no store share
--     one scope and are checked by the service only). Expected: no rows.
SELECT COALESCE(CAST(store_id AS CHAR), '(no store)') AS store, table_number, COUNT(*) AS tables_with_this_number
  FROM tables
 GROUP BY store_id, table_number
HAVING COUNT(*) > 1;

-- 3f. Reservations whose store differs from their table's store. Expected: no rows.
SELECT r.id, r.store_id AS reservation_store, t.store_id AS table_store, t.table_number
  FROM reservations r JOIN tables t ON t.id = r.table_id
 WHERE t.store_id IS NOT NULL AND (r.store_id IS NULL OR r.store_id <> t.store_id);

-- 3g. Open tickets with no store that are older than the alert time (default 4 hours): they are never auto-voided; a manager places them.
SELECT s.id, s.status, s.display_name, s.created_at, TIMESTAMPDIFF(HOUR, s.created_at, NOW()) AS age_hours
  FROM sales s
 WHERE s.store_id IS NULL AND s.status IN ('HOLD', 'IN_PROGRESS', 'DRAFT')
   AND s.created_at < (NOW() - INTERVAL COALESCE((SELECT unassigned_ticket_alert_hours FROM business_settings ORDER BY id LIMIT 1), 4) HOUR)
 ORDER BY s.created_at;

-- 4. Context: the stores that exist, and how many active members each has.
SELECT st.id, st.name,
       (SELECT COUNT(*) FROM user_stores us WHERE us.store_id = st.id AND us.active = 1) AS active_members,
       (SELECT COUNT(*) FROM registers r WHERE r.store_id = st.id AND r.active = 1)      AS active_registers
  FROM stores st ORDER BY st.id;

-- 5. The current security mode (AUDIT = log only; ENFORCE = refuse).
SELECT setting_key, setting_value FROM system_settings WHERE setting_key = 'security.enforcement_mode';
