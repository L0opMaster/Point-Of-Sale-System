-- V205: retire the last broad legacy permissions, step 1 of 2 - the backfill. V206 deletes the legacy rows right after.
--  * The seven legacy names (PRODUCT_MANAGE, SUPPLIER_MANAGE, MODIFIER_MANAGE, TRANSFER_MANAGE, DISCOUNT_MANAGE, CATEGORY_MANAGE,
--    INVENTORY_ADJUST) leave every guard in the same release. A role or user that holds one gets, here, exactly the granular permissions
--    that keep open every endpoint the legacy name opened (the "Legacy Permission Migration Map": guard-derived parity, NOT the broad
--    V189 / V190 family maps, which would also hand out access no guard gave the legacy name - e.g. the dining-table permissions).
--  * Approved decisions: D1 PRODUCT_MANAGE -> CATALOG_MODIFIERS_VIEW / _CREATE / _EDIT / _DELETE (item managers manage modifiers today);
--    D2 SUPPLIER_MANAGE -> INV_PURCHASES_VIEW (they read every purchase document today); D4 INVENTORY_ADJUST -> INV_ADJUSTMENTS_STOCK_IN
--    (opening stock on a new item). D3: supplier managers do NOT get INV_PURCHASES_CREATE; the attachment upload guard accepts
--    INV_SUPPLIERS_MANAGE instead (a code change, no data).
--  * CATEGORY_MANAGE has no permission row, so nobody holds it: it maps to nothing.
--  * Why roles are backfilled although V199 deliberately did not replay the role maps: while a role holds the legacy name, a granular
--    permission revoked from it changed nothing (the guard accepted the legacy name anyway). Granting it back restores no access the role
--    does not have today.
--  * ADDITIVE and idempotent: INSERT IGNORE on the (owner, permission) primary keys plus NOT EXISTS; nothing is revoked here.

-- The map is an inline derived table, as in V199: its string literals take the collation of permissions.name in the joins (a table of
-- its own would carry the server default collation and fail with "Illegal mix of collations"; a temporary table is also refused by servers
-- that enforce GTID consistency). Both statements below carry the same map.

-- 1) Roles that hold a legacy name get its granular permissions.
INSERT IGNORE INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
JOIN (
        SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_ITEMS_VIEW' AS new_name
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_CREATE'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_EDIT'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_COST_ADJUST'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_DELETE'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_PRICE_LISTS_VIEW'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_PRICE_LISTS_MANAGE'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_UNITS_VIEW'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_VIEW'  -- D1
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_CREATE'  -- D1
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_EDIT'  -- D1
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_DELETE'  -- D1
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_VIEW'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_CREATE'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_EDIT'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_DELETE'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_ASSIGN'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_SUPPLIERS_VIEW'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_SUPPLIERS_MANAGE'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_SUPPLIERS_DELETE'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'FINANCE_PAYABLES_VIEW'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_PURCHASES_VIEW'  -- D2
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_VIEW'
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_CREATE'
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_COMPLETE'
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_CANCEL'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_VIEW'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_CREATE'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_EDIT'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_DELETE'
          UNION ALL SELECT 'INVENTORY_ADJUST', 'INV_ADJUSTMENTS_VIEW'  -- keeps the Stock Adjustments menu entry (V189 gave it too)
          UNION ALL SELECT 'INVENTORY_ADJUST', 'INV_ADJUSTMENTS_CREATE'
          UNION ALL SELECT 'INVENTORY_ADJUST', 'INV_ADJUSTMENTS_STOCK_IN'
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) Users that hold a legacy name INDIVIDUALLY (user_permissions) get its granular permissions - only those their roles do not already
--    give (after step 1), so user_permissions keeps holding exceptions only, as the service stores them. The grant keeps its grantor.
--    A user who holds the legacy name only through a role is covered by step 1.
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
        SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_ITEMS_VIEW' AS new_name
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_CREATE'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_EDIT'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_COST_ADJUST'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_ITEMS_DELETE'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_PRICE_LISTS_VIEW'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_PRICE_LISTS_MANAGE'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_UNITS_VIEW'
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_VIEW'  -- D1
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_CREATE'  -- D1
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_EDIT'  -- D1
          UNION ALL SELECT 'PRODUCT_MANAGE', 'CATALOG_MODIFIERS_DELETE'  -- D1
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_VIEW'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_CREATE'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_EDIT'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_DELETE'
          UNION ALL SELECT 'MODIFIER_MANAGE', 'CATALOG_MODIFIERS_ASSIGN'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_SUPPLIERS_VIEW'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_SUPPLIERS_MANAGE'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_SUPPLIERS_DELETE'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'FINANCE_PAYABLES_VIEW'
          UNION ALL SELECT 'SUPPLIER_MANAGE', 'INV_PURCHASES_VIEW'  -- D2
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_VIEW'
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_CREATE'
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_COMPLETE'
          UNION ALL SELECT 'TRANSFER_MANAGE', 'INV_TRANSFERS_CANCEL'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_VIEW'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_CREATE'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_EDIT'
          UNION ALL SELECT 'DISCOUNT_MANAGE', 'CATALOG_DISCOUNTS_DELETE'
          UNION ALL SELECT 'INVENTORY_ADJUST', 'INV_ADJUSTMENTS_VIEW'  -- keeps the Stock Adjustments menu entry (V189 gave it too)
          UNION ALL SELECT 'INVENTORY_ADJUST', 'INV_ADJUSTMENTS_CREATE'
          UNION ALL SELECT 'INVENTORY_ADJUST', 'INV_ADJUSTMENTS_STOCK_IN'
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM user_permissions x WHERE x.user_id = up.user_id AND x.permission_id = np.id)
  AND NOT EXISTS (SELECT 1 FROM user_roles ur JOIN role_permissions rp ON rp.role_id = ur.role_id
                  WHERE ur.user_id = up.user_id AND rp.permission_id = np.id);

