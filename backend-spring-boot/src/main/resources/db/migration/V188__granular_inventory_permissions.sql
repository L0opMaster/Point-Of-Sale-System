-- V188: RBAC refactor, step 1 - one explicit permission per Inventory Management screen (the 11 drawer entries).
-- (Authorities are PERM_INV_*; the table stores the name without the PERM_ prefix.)
-- ADDITIVE and idempotent: nothing is renamed, removed or narrowed. The old permissions (INVENTORY_MANAGE, INVENTORY_ADJUST,
-- PURCHASE_MANAGE, TRANSFER_MANAGE, SUPPLIER_MANAGE) keep working and are still accepted by every endpoint next to the new ones, so a custom
-- role or a per-user grant that holds only an old permission loses nothing. Only OWNER and MANAGER get the new ones by default; any other role
-- is given them through the role screen / per-user permissions.

INSERT IGNORE INTO permissions (name, description) VALUES
  ('INV_STOCK_LEVELS',   'Inventory > Stock levels: look up stock per product and store'),
  ('INV_PURCHASES',      'Inventory > Purchases: purchase orders, RFQs, goods receipts, purchase returns and supplier bills'),
  ('INV_TRANSFERS',      'Inventory > Transfers: create, complete and cancel stock transfers between stores'),
  ('INV_ADJUSTMENTS',    'Inventory > Adjustments: manual stock adjustments and stock-in'),
  ('INV_COUNTS',         'Inventory > Counts: start, enter and post stock counts'),
  ('INV_PRODUCTION',     'Inventory > Production: recipes and production orders'),
  ('INV_SUPPLIERS',      'Inventory > Suppliers: supplier list, details and supplier catalog'),
  ('INV_HISTORY',        'Inventory > History: the stock movement history'),
  ('INV_VALUATION',      'Inventory > Valuation: stock value at cost'),
  ('INV_DAILY_PURCHASE', 'Inventory > Daily purchases: day-to-day purchase entries'),
  ('INV_SUMMARY',        'Inventory > Summary: purchase and stock movement summary');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name IN ('OWNER', 'MANAGER')
  AND p.name IN ('INV_STOCK_LEVELS', 'INV_PURCHASES', 'INV_TRANSFERS', 'INV_ADJUSTMENTS', 'INV_COUNTS', 'INV_PRODUCTION',
                 'INV_SUPPLIERS', 'INV_HISTORY', 'INV_VALUATION', 'INV_DAILY_PURCHASE', 'INV_SUMMARY')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
