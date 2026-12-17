-- V189: RBAC refactor, step 2 - the 3-level Inventory permissions: parent menu -> screen (_VIEW) -> sensitive actions.
-- (Authorities are PERM_INV_*; the table stores the name without the PERM_ prefix.)
--  * 11 screen permissions (INV_<SCREEN>_VIEW) and 23 action permissions (INV_<SCREEN>_<ACTION>) are added.
--  * The parent "Inventory Management" menu is not a stored permission: the drawer shows it when any _VIEW is held.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The
--    legacy permissions (INVENTORY_MANAGE, INVENTORY_ADJUST, PURCHASE_MANAGE, TRANSFER_MANAGE, SUPPLIER_MANAGE) and the V188 names are
--    still accepted by every endpoint next to the new ones (the Angular and mobile clients keep working).
--  * Every role that holds a legacy permission (or a V188 name) is granted the new permissions that the old one already opened, so
--    existing roles keep exactly the access they had. Per-user grants (user_permissions) are not copied: they keep working through the
--    legacy fallback in the guards.
--  * Money stays in Finance: supplier payments, supplier bills and paying a purchase get NO inventory permission.

INSERT IGNORE INTO permissions (name, description) VALUES
  ('INV_STOCK_LEVELS_VIEW', 'Inventory > Stock levels: view stock per product and store'),
  ('INV_PURCHASES_VIEW', 'Inventory > Purchases: view purchase orders, RFQs, goods receipts and purchase returns'),
  ('INV_TRANSFERS_VIEW', 'Inventory > Transfers: view stock transfers'),
  ('INV_ADJUSTMENTS_VIEW', 'Inventory > Adjustments: view the adjustments screen and its movement list'),
  ('INV_COUNTS_VIEW', 'Inventory > Counts: view stock counts'),
  ('INV_PRODUCTION_VIEW', 'Inventory > Production: view recipes and production orders'),
  ('INV_SUPPLIERS_VIEW', 'Inventory > Suppliers: view suppliers and the supplier catalog'),
  ('INV_HISTORY_VIEW', 'Inventory > History: view the stock movement history'),
  ('INV_VALUATION_VIEW', 'Inventory > Valuation: view stock value at cost'),
  ('INV_DAILY_PURCHASE_VIEW', 'Inventory > Daily purchases: view day-to-day purchase entries'),
  ('INV_SUMMARY_VIEW', 'Inventory > Summary: view the purchase and stock movement summary'),
  ('INV_PURCHASES_CREATE', 'Purchases: create or edit purchase orders and RFQs; submit, send or close a purchase order; attach documents'),
  ('INV_PURCHASES_APPROVE', 'Purchases: approve a purchase order or an RFQ'),
  ('INV_PURCHASES_CANCEL', 'Purchases: cancel a purchase order or an RFQ'),
  ('INV_PURCHASES_RECEIVE', 'Purchases: receive goods (adds stock)'),
  ('INV_PURCHASES_RETURN', 'Purchases: return goods to a supplier (removes stock)'),
  ('INV_TRANSFERS_CREATE', 'Transfers: create a stock transfer'),
  ('INV_TRANSFERS_COMPLETE', 'Transfers: mark a transfer complete (moves stock)'),
  ('INV_TRANSFERS_CANCEL', 'Transfers: cancel a transfer'),
  ('INV_ADJUSTMENTS_CREATE', 'Adjustments: post a manual stock adjustment'),
  ('INV_ADJUSTMENTS_STOCK_IN', 'Adjustments: add stock directly (stock-in)'),
  ('INV_ADJUSTMENTS_CONVERT', 'Adjustments: run a product conversion (moves stock between products)'),
  ('INV_COUNTS_START', 'Counts: start a stock count'),
  ('INV_COUNTS_ENTER', 'Counts: enter or edit counted quantities'),
  ('INV_COUNTS_POST', 'Counts: post a count (writes the stock corrections)'),
  ('INV_PRODUCTION_RECIPE_MANAGE', 'Production: create, edit or deactivate recipes'),
  ('INV_PRODUCTION_CREATE', 'Production: create a production order'),
  ('INV_PRODUCTION_START', 'Production: start a production order'),
  ('INV_PRODUCTION_COMPLETE', 'Production: complete a production order (consumes ingredients, adds stock)'),
  ('INV_PRODUCTION_CANCEL', 'Production: cancel a production order'),
  ('INV_SUPPLIERS_MANAGE', 'Suppliers: add or edit suppliers and supplier catalog entries'),
  ('INV_SUPPLIERS_DELETE', 'Suppliers: delete suppliers'),
  ('INV_DAILY_PURCHASE_MANAGE', 'Daily purchases: add or edit entries'),
  ('INV_DAILY_PURCHASE_DELETE', 'Daily purchases: delete entries');

-- 1) Roles that hold a legacy permission (or a V188 name) get the new permissions it opened.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
JOIN (
      SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_STOCK_LEVELS_VIEW' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_HISTORY_VIEW' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_SUMMARY_VIEW' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_ADJUSTMENTS_VIEW' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_ADJUSTMENTS_CREATE' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_ADJUSTMENTS_STOCK_IN' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_ADJUSTMENTS_CONVERT' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_COUNTS_VIEW' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_COUNTS_START' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_COUNTS_ENTER' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_COUNTS_POST' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_PRODUCTION_VIEW' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_PRODUCTION_RECIPE_MANAGE' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_PRODUCTION_CREATE' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_PRODUCTION_START' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_PRODUCTION_COMPLETE' AS new_name
      UNION ALL SELECT 'INVENTORY_MANAGE' AS old_name, 'INV_PRODUCTION_CANCEL' AS new_name
      UNION ALL SELECT 'INVENTORY_ADJUST' AS old_name, 'INV_ADJUSTMENTS_VIEW' AS new_name
      UNION ALL SELECT 'INVENTORY_ADJUST' AS old_name, 'INV_ADJUSTMENTS_CREATE' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_PURCHASES_VIEW' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_PURCHASES_CREATE' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_PURCHASES_APPROVE' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_PURCHASES_CANCEL' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_PURCHASES_RECEIVE' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_PURCHASES_RETURN' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_DAILY_PURCHASE_VIEW' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_DAILY_PURCHASE_MANAGE' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'INV_DAILY_PURCHASE_DELETE' AS new_name
      UNION ALL SELECT 'TRANSFER_MANAGE' AS old_name, 'INV_TRANSFERS_VIEW' AS new_name
      UNION ALL SELECT 'TRANSFER_MANAGE' AS old_name, 'INV_TRANSFERS_CREATE' AS new_name
      UNION ALL SELECT 'TRANSFER_MANAGE' AS old_name, 'INV_TRANSFERS_COMPLETE' AS new_name
      UNION ALL SELECT 'TRANSFER_MANAGE' AS old_name, 'INV_TRANSFERS_CANCEL' AS new_name
      UNION ALL SELECT 'SUPPLIER_MANAGE' AS old_name, 'INV_SUPPLIERS_VIEW' AS new_name
      UNION ALL SELECT 'SUPPLIER_MANAGE' AS old_name, 'INV_SUPPLIERS_MANAGE' AS new_name
      UNION ALL SELECT 'SUPPLIER_MANAGE' AS old_name, 'INV_SUPPLIERS_DELETE' AS new_name
      UNION ALL SELECT 'INV_STOCK_LEVELS' AS old_name, 'INV_STOCK_LEVELS_VIEW' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_VIEW' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_CREATE' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_APPROVE' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_CANCEL' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_RECEIVE' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_RETURN' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_VIEW' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_CREATE' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_COMPLETE' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_CANCEL' AS new_name
      UNION ALL SELECT 'INV_ADJUSTMENTS' AS old_name, 'INV_ADJUSTMENTS_VIEW' AS new_name
      UNION ALL SELECT 'INV_ADJUSTMENTS' AS old_name, 'INV_ADJUSTMENTS_CREATE' AS new_name
      UNION ALL SELECT 'INV_ADJUSTMENTS' AS old_name, 'INV_ADJUSTMENTS_STOCK_IN' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_VIEW' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_START' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_ENTER' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_POST' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_VIEW' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_RECIPE_MANAGE' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_CREATE' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_START' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_COMPLETE' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_CANCEL' AS new_name
      UNION ALL SELECT 'INV_SUPPLIERS' AS old_name, 'INV_SUPPLIERS_VIEW' AS new_name
      UNION ALL SELECT 'INV_SUPPLIERS' AS old_name, 'INV_SUPPLIERS_MANAGE' AS new_name
      UNION ALL SELECT 'INV_SUPPLIERS' AS old_name, 'INV_SUPPLIERS_DELETE' AS new_name
      UNION ALL SELECT 'INV_HISTORY' AS old_name, 'INV_HISTORY_VIEW' AS new_name
      UNION ALL SELECT 'INV_VALUATION' AS old_name, 'INV_VALUATION_VIEW' AS new_name
      UNION ALL SELECT 'INV_DAILY_PURCHASE' AS old_name, 'INV_DAILY_PURCHASE_VIEW' AS new_name
      UNION ALL SELECT 'INV_DAILY_PURCHASE' AS old_name, 'INV_DAILY_PURCHASE_MANAGE' AS new_name
      UNION ALL SELECT 'INV_DAILY_PURCHASE' AS old_name, 'INV_DAILY_PURCHASE_DELETE' AS new_name
      UNION ALL SELECT 'INV_SUMMARY' AS old_name, 'INV_SUMMARY_VIEW' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) The valuation screen needed COST_VIEW together with INVENTORY_MANAGE or REPORTS_VIEW (accountants), so those roles get its _VIEW.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT cv.role_id, np.id
FROM role_permissions cv
JOIN permissions cp ON cp.id = cv.permission_id AND cp.name = 'COST_VIEW'
JOIN permissions np ON np.name = 'INV_VALUATION_VIEW'
WHERE EXISTS (SELECT 1 FROM role_permissions o JOIN permissions op ON op.id = o.permission_id
              WHERE o.role_id = cv.role_id AND op.name IN ('INVENTORY_MANAGE', 'REPORTS_VIEW'))
  AND NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = cv.role_id AND x.permission_id = np.id);

-- 3) OWNER and MANAGER hold every new permission by default (as V188 did for its names).
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name IN ('OWNER', 'MANAGER')
  AND p.name IN ('INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_TRANSFERS_VIEW',
                 'INV_ADJUSTMENTS_VIEW', 'INV_COUNTS_VIEW', 'INV_PRODUCTION_VIEW',
                 'INV_SUPPLIERS_VIEW', 'INV_HISTORY_VIEW', 'INV_VALUATION_VIEW',
                 'INV_DAILY_PURCHASE_VIEW', 'INV_SUMMARY_VIEW', 'INV_PURCHASES_CREATE',
                 'INV_PURCHASES_APPROVE', 'INV_PURCHASES_CANCEL', 'INV_PURCHASES_RECEIVE',
                 'INV_PURCHASES_RETURN', 'INV_TRANSFERS_CREATE', 'INV_TRANSFERS_COMPLETE',
                 'INV_TRANSFERS_CANCEL', 'INV_ADJUSTMENTS_CREATE', 'INV_ADJUSTMENTS_STOCK_IN',
                 'INV_ADJUSTMENTS_CONVERT', 'INV_COUNTS_START', 'INV_COUNTS_ENTER',
                 'INV_COUNTS_POST', 'INV_PRODUCTION_RECIPE_MANAGE', 'INV_PRODUCTION_CREATE',
                 'INV_PRODUCTION_START', 'INV_PRODUCTION_COMPLETE', 'INV_PRODUCTION_CANCEL',
                 'INV_SUPPLIERS_MANAGE', 'INV_SUPPLIERS_DELETE', 'INV_DAILY_PURCHASE_MANAGE',
                 'INV_DAILY_PURCHASE_DELETE')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

-- 4) The V188 names are no longer listed in the guards, so a per-user delegation of one (user_permissions) is carried over to the new
--    permissions it opened. Per-user grants of the LEGACY permissions are not copied: the guards still accept those.
INSERT INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (      SELECT 'INV_STOCK_LEVELS' AS old_name, 'INV_STOCK_LEVELS_VIEW' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_VIEW' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_CREATE' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_APPROVE' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_CANCEL' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_RECEIVE' AS new_name
      UNION ALL SELECT 'INV_PURCHASES' AS old_name, 'INV_PURCHASES_RETURN' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_VIEW' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_CREATE' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_COMPLETE' AS new_name
      UNION ALL SELECT 'INV_TRANSFERS' AS old_name, 'INV_TRANSFERS_CANCEL' AS new_name
      UNION ALL SELECT 'INV_ADJUSTMENTS' AS old_name, 'INV_ADJUSTMENTS_VIEW' AS new_name
      UNION ALL SELECT 'INV_ADJUSTMENTS' AS old_name, 'INV_ADJUSTMENTS_CREATE' AS new_name
      UNION ALL SELECT 'INV_ADJUSTMENTS' AS old_name, 'INV_ADJUSTMENTS_STOCK_IN' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_VIEW' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_START' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_ENTER' AS new_name
      UNION ALL SELECT 'INV_COUNTS' AS old_name, 'INV_COUNTS_POST' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_VIEW' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_RECIPE_MANAGE' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_CREATE' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_START' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_COMPLETE' AS new_name
      UNION ALL SELECT 'INV_PRODUCTION' AS old_name, 'INV_PRODUCTION_CANCEL' AS new_name
      UNION ALL SELECT 'INV_SUPPLIERS' AS old_name, 'INV_SUPPLIERS_VIEW' AS new_name
      UNION ALL SELECT 'INV_SUPPLIERS' AS old_name, 'INV_SUPPLIERS_MANAGE' AS new_name
      UNION ALL SELECT 'INV_SUPPLIERS' AS old_name, 'INV_SUPPLIERS_DELETE' AS new_name
      UNION ALL SELECT 'INV_HISTORY' AS old_name, 'INV_HISTORY_VIEW' AS new_name
      UNION ALL SELECT 'INV_VALUATION' AS old_name, 'INV_VALUATION_VIEW' AS new_name
      UNION ALL SELECT 'INV_DAILY_PURCHASE' AS old_name, 'INV_DAILY_PURCHASE_VIEW' AS new_name
      UNION ALL SELECT 'INV_DAILY_PURCHASE' AS old_name, 'INV_DAILY_PURCHASE_MANAGE' AS new_name
      UNION ALL SELECT 'INV_DAILY_PURCHASE' AS old_name, 'INV_DAILY_PURCHASE_DELETE' AS new_name
      UNION ALL SELECT 'INV_SUMMARY' AS old_name, 'INV_SUMMARY_VIEW' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM user_permissions x WHERE x.user_id = up.user_id AND x.permission_id = np.id);
