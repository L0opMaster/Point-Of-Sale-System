-- V190: RBAC refactor, Items / Catalog menu - the 3-level permissions: parent menu -> screen (_VIEW) -> sensitive actions.
-- (Authorities are PERM_CATALOG_*; the table stores the name without the PERM_ prefix.)
--  * 6 screen permissions (CATALOG_<SCREEN>_VIEW) and 17 action permissions are added. The parent "Items" menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The
--    legacy permissions (PRODUCT_MANAGE, CATEGORY_MANAGE, MODIFIER_MANAGE, DISCOUNT_MANAGE, SETTINGS_MANAGE) stay and keep working.
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      PRODUCT_MANAGE  -> items (view, create, edit, cost adjust, delete), price lists (view, manage) and the units VIEW (the Units screen
--                         was shown to PRODUCT_MANAGE and its list was already readable by it)
--      CATEGORY_MANAGE -> categories (view, create, edit). The permission row is stored as 'PERM_CATEGORY_MANAGE' (V32 kept the prefix,
--                         unlike the others), so both spellings are mapped.
--      MODIFIER_MANAGE -> modifiers (view, create, edit, delete, assign)
--      DISCOUNT_MANAGE -> discounts (view, create, edit, delete)
--      SETTINGS_MANAGE -> units (view, create, edit): unit writes have always needed SETTINGS_MANAGE, not PRODUCT_MANAGE
--    Not copied: per-user grants (user_permissions) of a legacy permission - the guards keep accepting the legacy permission.
--  * CATALOG_ITEMS_SEED (loads sample data, can reset the catalog) is mapped from nothing: only OWNER holds it by default.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('CATALOG_ITEMS_VIEW', 'Items > Item list: view products'),
  ('CATALOG_CATEGORIES_VIEW', 'Items > Categories: view categories'),
  ('CATALOG_MODIFIERS_VIEW', 'Items > Modifiers: view modifier groups and options'),
  ('CATALOG_UNITS_VIEW', 'Items > Units: view units of measure'),
  ('CATALOG_DISCOUNTS_VIEW', 'Items > Discounts: view the discount definitions'),
  ('CATALOG_PRICE_LISTS_VIEW', 'Items > Price lists: view price lists'),
  ('CATALOG_ITEMS_CREATE', 'Items: add a product (and use the SKU / barcode generators)'),
  ('CATALOG_ITEMS_EDIT', 'Items: edit a product (price, tax, units, flags, variants, bundle components, images, conversion rules)'),
  ('CATALOG_ITEMS_COST_ADJUST', 'Items: adjust the cost of a product (reason required, audited)'),
  ('CATALOG_ITEMS_DELETE', 'Items: delete or archive products'),
  ('CATALOG_ITEMS_SEED', 'Items: load sample data into the catalog (can reset everything) - OWNER only by default'),
  ('CATALOG_CATEGORIES_CREATE', 'Categories: add a category'),
  ('CATALOG_CATEGORIES_EDIT', 'Categories: edit a category and switch it active / inactive'),
  ('CATALOG_MODIFIERS_CREATE', 'Modifiers: create a modifier group with its options'),
  ('CATALOG_MODIFIERS_EDIT', 'Modifiers: edit a modifier group or option'),
  ('CATALOG_MODIFIERS_DELETE', 'Modifiers: delete a modifier group or option'),
  ('CATALOG_MODIFIERS_ASSIGN', 'Modifiers: assign a modifier group to products'),
  ('CATALOG_UNITS_CREATE', 'Units: add a unit'),
  ('CATALOG_UNITS_EDIT', 'Units: edit a unit and switch it active / inactive'),
  ('CATALOG_DISCOUNTS_CREATE', 'Discounts: add a discount definition'),
  ('CATALOG_DISCOUNTS_EDIT', 'Discounts: edit a discount definition'),
  ('CATALOG_DISCOUNTS_DELETE', 'Discounts: delete a discount definition'),
  ('CATALOG_PRICE_LISTS_MANAGE', 'Price lists: create and edit price lists');

-- 1) Roles that hold a legacy permission get the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
JOIN (
      SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_ITEMS_VIEW' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_ITEMS_CREATE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_ITEMS_EDIT' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_ITEMS_COST_ADJUST' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_ITEMS_DELETE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_PRICE_LISTS_VIEW' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_PRICE_LISTS_MANAGE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'CATALOG_UNITS_VIEW' AS new_name
      UNION ALL SELECT 'CATEGORY_MANAGE' AS old_name, 'CATALOG_CATEGORIES_VIEW' AS new_name
      UNION ALL SELECT 'PERM_CATEGORY_MANAGE' AS old_name, 'CATALOG_CATEGORIES_VIEW' AS new_name
      UNION ALL SELECT 'CATEGORY_MANAGE' AS old_name, 'CATALOG_CATEGORIES_CREATE' AS new_name
      UNION ALL SELECT 'PERM_CATEGORY_MANAGE' AS old_name, 'CATALOG_CATEGORIES_CREATE' AS new_name
      UNION ALL SELECT 'CATEGORY_MANAGE' AS old_name, 'CATALOG_CATEGORIES_EDIT' AS new_name
      UNION ALL SELECT 'PERM_CATEGORY_MANAGE' AS old_name, 'CATALOG_CATEGORIES_EDIT' AS new_name
      UNION ALL SELECT 'MODIFIER_MANAGE' AS old_name, 'CATALOG_MODIFIERS_VIEW' AS new_name
      UNION ALL SELECT 'MODIFIER_MANAGE' AS old_name, 'CATALOG_MODIFIERS_CREATE' AS new_name
      UNION ALL SELECT 'MODIFIER_MANAGE' AS old_name, 'CATALOG_MODIFIERS_EDIT' AS new_name
      UNION ALL SELECT 'MODIFIER_MANAGE' AS old_name, 'CATALOG_MODIFIERS_DELETE' AS new_name
      UNION ALL SELECT 'MODIFIER_MANAGE' AS old_name, 'CATALOG_MODIFIERS_ASSIGN' AS new_name
      UNION ALL SELECT 'DISCOUNT_MANAGE' AS old_name, 'CATALOG_DISCOUNTS_VIEW' AS new_name
      UNION ALL SELECT 'DISCOUNT_MANAGE' AS old_name, 'CATALOG_DISCOUNTS_CREATE' AS new_name
      UNION ALL SELECT 'DISCOUNT_MANAGE' AS old_name, 'CATALOG_DISCOUNTS_EDIT' AS new_name
      UNION ALL SELECT 'DISCOUNT_MANAGE' AS old_name, 'CATALOG_DISCOUNTS_DELETE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'CATALOG_UNITS_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'CATALOG_UNITS_CREATE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'CATALOG_UNITS_EDIT' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) OWNER holds every new permission, including the sample-data one.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
'CATALOG_ITEMS_VIEW', 'CATALOG_CATEGORIES_VIEW', 'CATALOG_MODIFIERS_VIEW',
                 'CATALOG_UNITS_VIEW', 'CATALOG_DISCOUNTS_VIEW', 'CATALOG_PRICE_LISTS_VIEW',
                 'CATALOG_ITEMS_CREATE', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_COST_ADJUST',
                 'CATALOG_ITEMS_DELETE', 'CATALOG_ITEMS_SEED', 'CATALOG_CATEGORIES_CREATE',
                 'CATALOG_CATEGORIES_EDIT', 'CATALOG_MODIFIERS_CREATE', 'CATALOG_MODIFIERS_EDIT',
                 'CATALOG_MODIFIERS_DELETE', 'CATALOG_MODIFIERS_ASSIGN', 'CATALOG_UNITS_CREATE',
                 'CATALOG_UNITS_EDIT', 'CATALOG_DISCOUNTS_CREATE', 'CATALOG_DISCOUNTS_EDIT',
                 'CATALOG_DISCOUNTS_DELETE', 'CATALOG_PRICE_LISTS_MANAGE'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
