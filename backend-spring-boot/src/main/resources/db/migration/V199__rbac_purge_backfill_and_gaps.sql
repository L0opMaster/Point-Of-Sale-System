-- V199: RBAC purge, step 11.1 - backfill of the per-user grants, and the gap-fillers, BEFORE the legacy permissions are stripped from the guards.
--  * Every migration from V189 to V198 copied a legacy permission to its granular ones for ROLES only ("not copied: per-user grants
--    (user_permissions)"). A user who holds a legacy permission through user_permissions (permission delegation, V185) therefore has NO granular
--    permission yet and would lose access the day the guards stop accepting the legacy name. Section 4 replays EXACTLY the mapping of V189 - V198 -
--    256 distinct legacy -> granular pairs, extracted from those files and applied file by file in the same order (so a chain such as
--    INVENTORY_MANAGE -> INV_SUMMARY_VIEW (V189) -> REPORTS_INVENTORY_VIEW (V196) resolves as it did for the roles), plus their three "both together" rules.
--  * Six permissions are new (section 1): SYSTEM_GLOBAL_ACCESS and five that cover endpoints which had no granular permission at all
--    (supplier invoices / payments, delivery notes, recurring invoices, predefined tickets). Sections 2 and 3 give them, and POS_REGISTER_PAY /
--    HR_POSITIONS_MANAGE / HR_DEPARTMENTS_MANAGE for the legacy holders V191 / V198 did not cover, to the roles that hold the matching legacy permission,
--    and (section 4) the same to users that hold it individually.
--  * ADDITIVE and idempotent (INSERT IGNORE / NOT EXISTS): nothing is renamed, removed or narrowed; the legacy permissions stay until a later release.
--  * The role-level maps of V189 - V198 are NOT replayed: a role edited since may have had a granular permission revoked on purpose, and putting it back
--    would undo that. Only user_permissions, which nothing ever copied, is replayed.
--  * A user's effective permissions are their role's plus user_permissions. The backfill stores only what the user does not already have through
--    their role (the service never stores a permission the role gives either), and judges the "both together" rules on the effective set.
--
--  Gap-filler decisions (all keep today's access, none widen it):
--      PURCHASE_MANAGE / SUPPLIER_MANAGE / REPORTS_VIEW -> FINANCE_PAYABLES_VIEW  (what GET supplier invoices / payments accepts today)
--      PURCHASE_MANAGE / EXPENSE_MANAGE                 -> FINANCE_PAYABLES_MANAGE (what recording an invoice / a supplier payment accepts today)
--      PAYMENT_PROCESS -> POS_REGISTER_PAY; SETTINGS_MANAGE -> HR_POSITIONS_MANAGE, HR_DEPARTMENTS_MANAGE;
--      POS_SALE -> POS_DELIVERY_MANAGE, POS_RECURRING_INVOICE_MANAGE, POS_PREDEFINED_TICKETS_MANAGE
--    Not mapped: CUSTOMER_MANAGE -> POS_DELIVERY_MANAGE (it reads the delivery-note list today, but the new permission also writes).
--    SYSTEM_GLOBAL_ACCESS goes to the OWNER and SYSTEM_ADMIN roles only; the "member of every store" rule of StoreAccessService is unchanged.

-- 1) The new permissions.
INSERT IGNORE INTO permissions (name, description) VALUES
  ('SYSTEM_GLOBAL_ACCESS', 'System: use and administer every store (the Top Management scope for roles, user stores and company settings)'),
  ('FINANCE_PAYABLES_VIEW', 'Finance > Payables: view supplier invoices and supplier payments'),
  ('FINANCE_PAYABLES_MANAGE', 'Payables: record supplier invoices and pay suppliers'),
  ('POS_DELIVERY_MANAGE', 'POS > Delivery notes: view and manage delivery notes'),
  ('POS_RECURRING_INVOICE_MANAGE', 'POS > Recurring invoices: view and manage recurring invoices'),
  ('POS_PREDEFINED_TICKETS_MANAGE', 'POS > Predefined tickets: view and manage predefined tickets');

-- 2) The roles that hold a legacy permission get the new / uncovered granular permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
JOIN (
      -- gap fillers
      SELECT 'PURCHASE_MANAGE' AS old_name, 'FINANCE_PAYABLES_VIEW' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'FINANCE_PAYABLES_MANAGE' AS new_name
      UNION ALL SELECT 'SUPPLIER_MANAGE' AS old_name, 'FINANCE_PAYABLES_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'FINANCE_PAYABLES_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_PAYABLES_MANAGE' AS new_name
      UNION ALL SELECT 'PAYMENT_PROCESS' AS old_name, 'POS_REGISTER_PAY' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'HR_POSITIONS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'HR_DEPARTMENTS_MANAGE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_DELIVERY_MANAGE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_RECURRING_INVOICE_MANAGE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_PREDEFINED_TICKETS_MANAGE' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 3) SYSTEM_GLOBAL_ACCESS to the OWNER and SYSTEM_ADMIN roles; OWNER holds every new permission (explicit rows, as V186 / V189 - V198 do).
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name IN ('OWNER', 'SYSTEM_ADMIN') AND p.name = 'SYSTEM_GLOBAL_ACCESS'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN ('SYSTEM_GLOBAL_ACCESS', 'FINANCE_PAYABLES_VIEW', 'FINANCE_PAYABLES_MANAGE', 'POS_DELIVERY_MANAGE', 'POS_RECURRING_INVOICE_MANAGE', 'POS_PREDEFINED_TICKETS_MANAGE')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

-- 4) The per-user backfill (user_permissions). A scratch view of what each user holds in all: the role's permissions plus the individual grants.
CREATE OR REPLACE VIEW v199_user_effective_permissions AS
  SELECT ur.user_id AS user_id, rp.permission_id AS permission_id
  FROM user_roles ur JOIN role_permissions rp ON rp.role_id = ur.role_id
  UNION
  SELECT up.user_id AS user_id, up.permission_id AS permission_id FROM user_permissions up;

-- 4a) the pairs of V189 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V190 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V191 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'POS_SALE' AS old_name, 'POS_REGISTER_VIEW' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_REGISTER_SELL' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_REGISTER_PAY' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_REGISTER_PAY_LATER' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_RECEIPTS_VIEW' AS new_name
      UNION ALL SELECT 'VOID_SALE' AS old_name, 'POS_RECEIPTS_VOID' AS new_name
      UNION ALL SELECT 'VOID_SALE' AS old_name, 'POS_RECEIPTS_RESTORE' AS new_name
      UNION ALL SELECT 'POS_REFUND' AS old_name, 'POS_RECEIPTS_REFUND' AS new_name
      UNION ALL SELECT 'POS_REFUND' AS old_name, 'POS_RECEIPTS_REFUND_APPROVE' AS new_name
      UNION ALL SELECT 'DISCOUNT_APPLY' AS old_name, 'POS_REGISTER_DISCOUNT' AS new_name
      UNION ALL SELECT 'DISCOUNT_OVER_LIMIT' AS old_name, 'POS_REGISTER_DISCOUNT_OVER_LIMIT' AS new_name
      UNION ALL SELECT 'PRICE_OVERRIDE' AS old_name, 'POS_REGISTER_PRICE_OVERRIDE' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'POS_RECEIPTS_VIEW_ALL' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'POS_RECEIPTS_REPRINT_ANY' AS new_name
      UNION ALL SELECT 'ORDER_AUDIT_VIEW' AS old_name, 'POS_ORDER_AUDIT_VIEW' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V192 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'RESERVATION_VIEW' AS old_name, 'DINING_RESERVATIONS_VIEW' AS new_name
      UNION ALL SELECT 'RESERVATION_MANAGE' AS old_name, 'DINING_RESERVATIONS_CREATE' AS new_name
      UNION ALL SELECT 'RESERVATION_MANAGE' AS old_name, 'DINING_RESERVATIONS_ARRIVE' AS new_name
      UNION ALL SELECT 'RESERVATION_MANAGE' AS old_name, 'DINING_RESERVATIONS_CANCEL' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_VIEW' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_EDIT' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_DELETE' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_QR' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_QR_REGENERATE' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_ASSIGN_STORE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_VIEW' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_EDIT' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_DELETE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_QR' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_QR_REGENERATE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_ASSIGN_STORE' AS new_name
      UNION ALL SELECT 'DINING_SESSION_VIEW' AS old_name, 'DINING_TICKETS_VIEW' AS new_name
      UNION ALL SELECT 'DINING_SESSION_MANAGE' AS old_name, 'DINING_TICKETS_MOVE' AS new_name
      UNION ALL SELECT 'DINING_SESSION_MANAGE' AS old_name, 'DINING_TICKETS_CLOSE_SESSION' AS new_name
      UNION ALL SELECT 'HELD_TICKET_RELEASE' AS old_name, 'DINING_TICKETS_RELEASE' AS new_name
      UNION ALL SELECT 'VOID_SALE' AS old_name, 'DINING_TICKETS_VOID' AS new_name
      UNION ALL SELECT 'KITCHEN_OPERATE' AS old_name, 'DINING_KITCHEN_OPERATE' AS new_name
      UNION ALL SELECT 'KITCHEN_OPERATE' AS old_name, 'DINING_KITCHEN_CANCEL' AS new_name
      UNION ALL SELECT 'KITCHEN_OPERATE' AS old_name, 'DINING_KITCHEN_DELIVER' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'DINING_TICKETS_VIEW' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'DINING_KITCHEN_VIEW' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'DINING_KITCHEN_SEND' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V193 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'SHIFT_OPEN' AS old_name, 'SHIFTS_CURRENT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_OPEN' AS old_name, 'SHIFTS_CURRENT_OPEN' AS new_name
      UNION ALL SELECT 'SHIFT_CLOSE' AS old_name, 'SHIFTS_CURRENT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_CLOSE' AS old_name, 'SHIFTS_CURRENT_CLOSE' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_VIEW' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_IN' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_OUT' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_OPEN_DRAWER' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_HISTORY_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_XREPORT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_ZREPORT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REGISTERS_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_OPEN' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_CLOSE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_FORCE_CLOSE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_VARIANCE_APPROVE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_IN' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_OUT' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_OUT_OVER_LIMIT' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_OPEN_DRAWER' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REPORTS_VIEW_ALL' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_ZREPORT_DAILY_CLOSE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REGISTERS_MANAGE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REGISTERS_BIND_DEVICE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SHIFTS_REGISTERS_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SHIFTS_REGISTERS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SHIFTS_REGISTERS_BIND_DEVICE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'SHIFTS_XREPORT_VIEW' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'SHIFTS_ZREPORT_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'SHIFTS_ZREPORT_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'SHIFTS_ZREPORT_DAILY_CLOSE' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'SHIFTS_REPORTS_VIEW_ALL' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V194 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_GENERAL_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_COMPANY_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_TAX_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_PAYMENT_METHODS_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_CURRENCIES_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_PRINTERS_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_POS_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_STORE_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_GENERAL_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_COMPANY_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_TAX_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_PAYMENT_METHODS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_CURRENCIES_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_CURRENCIES_RATE_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_PRINTERS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_POS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_POS_SECURITY_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_STORE_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_COMPANY_DEFAULTS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SETTINGS_LIMITS_MANAGE' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V195 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'CUSTOMER_VIEW' AS old_name, 'CUSTOMERS_LIST_VIEW' AS new_name
      UNION ALL SELECT 'CUSTOMER_VIEW' AS old_name, 'CUSTOMERS_CREDIT_VIEW' AS new_name
      UNION ALL SELECT 'CUSTOMER_VIEW' AS old_name, 'CUSTOMERS_LOYALTY_VIEW' AS new_name
      UNION ALL SELECT 'CUSTOMER_VIEW' AS old_name, 'CUSTOMERS_REWARDS_VIEW' AS new_name
      UNION ALL SELECT 'CUSTOMER_MANAGE' AS old_name, 'CUSTOMERS_LIST_VIEW' AS new_name
      UNION ALL SELECT 'CUSTOMER_MANAGE' AS old_name, 'CUSTOMERS_LIST_CREATE' AS new_name
      UNION ALL SELECT 'CUSTOMER_MANAGE' AS old_name, 'CUSTOMERS_LIST_EDIT' AS new_name
      UNION ALL SELECT 'CUSTOMER_CREDIT_MANAGE' AS old_name, 'CUSTOMERS_CREDIT_VIEW' AS new_name
      UNION ALL SELECT 'CUSTOMER_CREDIT_MANAGE' AS old_name, 'CUSTOMERS_CREDIT_COLLECT' AS new_name
      UNION ALL SELECT 'CUSTOMER_CREDIT_MANAGE' AS old_name, 'CUSTOMERS_CREDIT_OPENING_BALANCE' AS new_name
      UNION ALL SELECT 'CUSTOMER_CREDIT_MANAGE' AS old_name, 'CUSTOMERS_CREDIT_ADJUST' AS new_name
      UNION ALL SELECT 'CUSTOMER_CREDIT_MANAGE' AS old_name, 'CUSTOMERS_CREDIT_LIMIT_MANAGE' AS new_name
      UNION ALL SELECT 'CUSTOMER_CREDIT_MANAGE' AS old_name, 'CUSTOMERS_CREDIT_HOLD_MANAGE' AS new_name
      UNION ALL SELECT 'LOYALTY_MANAGE' AS old_name, 'CUSTOMERS_REWARDS_VIEW' AS new_name
      UNION ALL SELECT 'LOYALTY_MANAGE' AS old_name, 'CUSTOMERS_REWARDS_MANAGE' AS new_name
      UNION ALL SELECT 'LOYALTY_MANAGE' AS old_name, 'CUSTOMERS_LOYALTY_VIEW' AS new_name
      UNION ALL SELECT 'LOYALTY_MANAGE' AS old_name, 'CUSTOMERS_LOYALTY_ADJUST_POINTS' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'CUSTOMERS_CREDIT_COLLECT' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'CUSTOMERS_CREDIT_VIEW' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V196 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V197 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'EXPENSE_VIEW' AS old_name, 'FINANCE_EXPENSES_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_VIEW' AS old_name, 'FINANCE_INCOME_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_EXPENSES_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_EXPENSES_CREATE' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_EXPENSES_EDIT' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_EXPENSES_DELETE' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_EXPENSES_CATEGORIES_MANAGE' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_INCOME_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_INCOME_CREATE' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_INCOME_EDIT' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_INCOME_DELETE' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_INCOME_CATEGORIES_MANAGE' AS new_name
      UNION ALL SELECT 'EXPENSE_APPROVE' AS old_name, 'FINANCE_EXPENSES_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_APPROVE' AS old_name, 'FINANCE_EXPENSES_APPROVE' AS new_name
      UNION ALL SELECT 'EXPENSE_APPROVE' AS old_name, 'FINANCE_INCOME_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_APPROVE' AS old_name, 'FINANCE_INCOME_APPROVE' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'FINANCE_INCOME_VIEW' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the pairs of V198 (in migration order: a granular permission one file hands out can be the legacy name of a later file, e.g. INV_SUMMARY_VIEW -> REPORTS_INVENTORY_*)
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'EMPLOYEE_VIEW' AS old_name, 'HR_EMPLOYEES_VIEW' AS new_name
      UNION ALL SELECT 'EMPLOYEE_VIEW' AS old_name, 'HR_EMPLOYEES_SALARY_VIEW' AS new_name
      UNION ALL SELECT 'EMPLOYEE_MANAGE' AS old_name, 'HR_EMPLOYEES_VIEW' AS new_name
      UNION ALL SELECT 'EMPLOYEE_MANAGE' AS old_name, 'HR_EMPLOYEES_SALARY_VIEW' AS new_name
      UNION ALL SELECT 'EMPLOYEE_MANAGE' AS old_name, 'HR_EMPLOYEES_CREATE' AS new_name
      UNION ALL SELECT 'EMPLOYEE_MANAGE' AS old_name, 'HR_EMPLOYEES_EDIT' AS new_name
      UNION ALL SELECT 'EMPLOYEE_MANAGE' AS old_name, 'HR_EMPLOYEES_DELETE' AS new_name
      UNION ALL SELECT 'USERS_MANAGE' AS old_name, 'USERS_VIEW' AS new_name
      UNION ALL SELECT 'USERS_MANAGE' AS old_name, 'USERS_CREATE' AS new_name
      UNION ALL SELECT 'USERS_MANAGE' AS old_name, 'USERS_STATUS_MANAGE' AS new_name
      UNION ALL SELECT 'USERS_MANAGE' AS old_name, 'USERS_PERMISSIONS_MANAGE' AS new_name
      UNION ALL SELECT 'USERS_MANAGE' AS old_name, 'USERS_STORES_MANAGE' AS new_name
      UNION ALL SELECT 'USERS_MANAGE' AS old_name, 'HR_POSITIONS_MANAGE' AS new_name
      UNION ALL SELECT 'USERS_MANAGE' AS old_name, 'HR_DEPARTMENTS_MANAGE' AS new_name
      UNION ALL SELECT 'ROLE_MANAGE' AS old_name, 'ROLES_VIEW' AS new_name
      UNION ALL SELECT 'ROLE_MANAGE' AS old_name, 'ROLES_PERMISSIONS_EDIT' AS new_name
      UNION ALL SELECT 'ROLE_MANAGE' AS old_name, 'ROLES_AUDIT_VIEW' AS new_name
      UNION ALL SELECT 'ROLE_MANAGE' AS old_name, 'ROLES_CATALOG_VIEW' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4a) the gap-fillers of section 2, for a user who holds the legacy permission individually
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT up.user_id, np.id, up.granted_by
FROM user_permissions up
JOIN permissions op ON op.id = up.permission_id
JOIN (
      SELECT 'PURCHASE_MANAGE' AS old_name, 'FINANCE_PAYABLES_VIEW' AS new_name
      UNION ALL SELECT 'PURCHASE_MANAGE' AS old_name, 'FINANCE_PAYABLES_MANAGE' AS new_name
      UNION ALL SELECT 'SUPPLIER_MANAGE' AS old_name, 'FINANCE_PAYABLES_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'FINANCE_PAYABLES_VIEW' AS new_name
      UNION ALL SELECT 'EXPENSE_MANAGE' AS old_name, 'FINANCE_PAYABLES_MANAGE' AS new_name
      UNION ALL SELECT 'PAYMENT_PROCESS' AS old_name, 'POS_REGISTER_PAY' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'HR_POSITIONS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'HR_DEPARTMENTS_MANAGE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_DELIVERY_MANAGE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_RECURRING_INVOICE_MANAGE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'POS_PREDEFINED_TICKETS_MANAGE' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions e WHERE e.user_id = up.user_id AND e.permission_id = np.id);

-- 4b) The "both together" rules, judged on what the user holds in all, for a user who holds at least one of the pair individually:
--     V189  COST_VIEW and (INVENTORY_MANAGE or REPORTS_VIEW)  -> INV_VALUATION_VIEW
--     V196  REPORTS_VIEW and COST_VIEW                         -> REPORTS_PROFIT_VIEW, REPORTS_PROFIT_EXPORT
--     V198  USERS_MANAGE and ROLE_MANAGE                       -> USERS_ROLE_ASSIGN
INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT e1.user_id, np.id, NULL
FROM v199_user_effective_permissions e1
JOIN permissions p1 ON p1.id = e1.permission_id AND p1.name = 'COST_VIEW'
JOIN permissions np ON np.name = 'INV_VALUATION_VIEW'
WHERE EXISTS (SELECT 1 FROM v199_user_effective_permissions e2 JOIN permissions p2 ON p2.id = e2.permission_id
              WHERE e2.user_id = e1.user_id AND p2.name IN ('INVENTORY_MANAGE', 'REPORTS_VIEW'))
  AND EXISTS (SELECT 1 FROM user_permissions x JOIN permissions xp ON xp.id = x.permission_id
              WHERE x.user_id = e1.user_id AND xp.name IN ('COST_VIEW', 'INVENTORY_MANAGE', 'REPORTS_VIEW'))
  AND NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions t WHERE t.user_id = e1.user_id AND t.permission_id = np.id);

INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT e1.user_id, np.id, NULL
FROM v199_user_effective_permissions e1
JOIN permissions p1 ON p1.id = e1.permission_id AND p1.name = 'REPORTS_VIEW'
JOIN v199_user_effective_permissions e2 ON e2.user_id = e1.user_id
JOIN permissions p2 ON p2.id = e2.permission_id AND p2.name = 'COST_VIEW'
JOIN permissions np ON np.name IN ('REPORTS_PROFIT_VIEW', 'REPORTS_PROFIT_EXPORT')
WHERE EXISTS (SELECT 1 FROM user_permissions x JOIN permissions xp ON xp.id = x.permission_id
              WHERE x.user_id = e1.user_id AND xp.name IN ('REPORTS_VIEW', 'COST_VIEW'))
  AND NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions t WHERE t.user_id = e1.user_id AND t.permission_id = np.id);

INSERT IGNORE INTO user_permissions (user_id, permission_id, granted_by)
SELECT DISTINCT e1.user_id, np.id, NULL
FROM v199_user_effective_permissions e1
JOIN permissions p1 ON p1.id = e1.permission_id AND p1.name = 'USERS_MANAGE'
JOIN v199_user_effective_permissions e2 ON e2.user_id = e1.user_id
JOIN permissions p2 ON p2.id = e2.permission_id AND p2.name = 'ROLE_MANAGE'
JOIN permissions np ON np.name = 'USERS_ROLE_ASSIGN'
WHERE EXISTS (SELECT 1 FROM user_permissions x JOIN permissions xp ON xp.id = x.permission_id
              WHERE x.user_id = e1.user_id AND xp.name IN ('USERS_MANAGE', 'ROLE_MANAGE'))
  AND NOT EXISTS (SELECT 1 FROM v199_user_effective_permissions t WHERE t.user_id = e1.user_id AND t.permission_id = np.id);

DROP VIEW IF EXISTS v199_user_effective_permissions;
