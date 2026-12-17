-- V196: RBAC refactor, Reports - the 3-level permissions: parent menu -> report category (_VIEW) -> exports (_EXPORT).
-- (Authorities are PERM_REPORTS_*; the table stores the name without the PERM_ prefix.)
--  * 8 category permissions (REPORTS_SALES_VIEW, REPORTS_STAFF_VIEW, REPORTS_DAILY_VIEW, REPORTS_TAXES_VIEW, REPORTS_INVENTORY_VIEW,
--    REPORTS_FINANCE_VIEW, REPORTS_PROFIT_VIEW, REPORTS_AUDIT_VIEW) and 4 export permissions (REPORTS_SALES_EXPORT, REPORTS_DAILY_EXPORT,
--    REPORTS_INVENTORY_EXPORT, REPORTS_PROFIT_EXPORT) are added (12 in all). The parent "Reports" menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The legacy
--    permissions (REPORTS_VIEW, COST_VIEW, INV_SUMMARY_VIEW) stay and keep working; no controller, interceptor or Flutter screen reads the
--    new names yet. REPORTS_VIEW also stays because it is used as a "manager" marker outside the reports (receipts view-all, store scope, ...).
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      REPORTS_VIEW                 -> the sales, staff, daily, taxes, inventory, finance and audit views and the sales, daily and inventory
--                                      exports (what the report endpoints let a REPORTS_VIEW holder read and download today)
--      REPORTS_VIEW and COST_VIEW   -> the profit view and the profit export (profit and loss, COGS, gross profit and purchase cost need BOTH
--                                      legacy permissions today; COST_VIEW alone opened none of them, so it maps to nothing on its own)
--      INV_SUMMARY_VIEW             -> the inventory view and the inventory export (the stock-movement and purchase-summary reports and the
--                                      stock-movements CSV already accept it)
--    Not copied: per-user grants (user_permissions) of a legacy permission - the guards keep accepting the legacy permission.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 - V195 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('REPORTS_SALES_VIEW', 'Reports > Sales: sales summary, by item, by category, by payment type, by modifier, discounts, receipts report, top products, monthly sales'),
  ('REPORTS_STAFF_VIEW', 'Reports > Staff: sales and performance by cashier'),
  ('REPORTS_DAILY_VIEW', 'Reports > Daily report: the daily report, shift summary and daily payments'),
  ('REPORTS_TAXES_VIEW', 'Reports > Taxes: the tax reports'),
  ('REPORTS_INVENTORY_VIEW', 'Reports > Inventory: stock movements, purchase summary, stock adjustment audit and stock count variance'),
  ('REPORTS_FINANCE_VIEW', 'Reports > Finance: income, expense report, payables, payment in / out, cash adjustments and the receivables / payables summaries'),
  ('REPORTS_PROFIT_VIEW', 'Reports > Profit and cost: profit and loss, cost of goods sold, gross profit and purchase cost'),
  ('REPORTS_AUDIT_VIEW', 'Reports > Audit: the audit trail, audit by category and login history'),
  ('REPORTS_SALES_EXPORT', 'Sales reports: export or print a sales report (CSV, PDF)'),
  ('REPORTS_DAILY_EXPORT', 'Daily report: export the daily report (CSV, PDF, Z summary)'),
  ('REPORTS_INVENTORY_EXPORT', 'Inventory reports: export a stock movements report (CSV)'),
  ('REPORTS_PROFIT_EXPORT', 'Profit and cost reports: export a profit, COGS or purchase cost report (PDF)');

-- 1) A role that holds a single legacy permission gets the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
JOIN (
      SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_SALES_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_STAFF_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_DAILY_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_TAXES_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_INVENTORY_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_FINANCE_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_AUDIT_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_SALES_EXPORT' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_DAILY_EXPORT' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'REPORTS_INVENTORY_EXPORT' AS new_name
      UNION ALL SELECT 'INV_SUMMARY_VIEW' AS old_name, 'REPORTS_INVENTORY_VIEW' AS new_name
      UNION ALL SELECT 'INV_SUMMARY_VIEW' AS old_name, 'REPORTS_INVENTORY_EXPORT' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) A role that holds BOTH REPORTS_VIEW and COST_VIEW gets the profit view and export.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rv.role_id, np.id
FROM role_permissions rv
JOIN permissions pv ON pv.id = rv.permission_id AND pv.name = 'REPORTS_VIEW'
JOIN role_permissions rc ON rc.role_id = rv.role_id
JOIN permissions pc ON pc.id = rc.permission_id AND pc.name = 'COST_VIEW'
JOIN permissions np ON np.name IN ('REPORTS_PROFIT_VIEW', 'REPORTS_PROFIT_EXPORT')
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rv.role_id AND x.permission_id = np.id);

-- 3) OWNER holds every new permission.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
                 'REPORTS_SALES_VIEW', 'REPORTS_STAFF_VIEW', 'REPORTS_DAILY_VIEW', 'REPORTS_TAXES_VIEW',
                 'REPORTS_INVENTORY_VIEW', 'REPORTS_FINANCE_VIEW', 'REPORTS_PROFIT_VIEW', 'REPORTS_AUDIT_VIEW',
                 'REPORTS_SALES_EXPORT', 'REPORTS_DAILY_EXPORT', 'REPORTS_INVENTORY_EXPORT', 'REPORTS_PROFIT_EXPORT'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
