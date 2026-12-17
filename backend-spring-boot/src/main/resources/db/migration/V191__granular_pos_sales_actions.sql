-- V191: RBAC refactor, POS Register & Receipts - the 3-level permissions: parent menu -> screen (_VIEW) -> sensitive actions.
-- (Authorities are PERM_POS_*; the table stores the name without the PERM_ prefix.)
--  * 3 screen permissions (POS_REGISTER_VIEW, POS_RECEIPTS_VIEW, POS_ORDER_AUDIT_VIEW) and 12 action permissions are added.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed.
--    The legacy permissions (POS_SALE, VOID_SALE, POS_REFUND, DISCOUNT_APPLY, DISCOUNT_OVER_LIMIT, PRICE_OVERRIDE, REPORTS_VIEW,
--    ORDER_AUDIT_VIEW) stay and keep working; no controller, PolicyGate or approval rule reads the new names yet.
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      POS_SALE            -> register view, sell, pay, pay later; receipts view
--      VOID_SALE           -> receipts void, receipts restore
--      POS_REFUND          -> receipts refund, receipts refund approve (today one permission means both "refund" and "approve a refund")
--      DISCOUNT_APPLY      -> register discount
--      DISCOUNT_OVER_LIMIT -> register discount over limit
--      PRICE_OVERRIDE      -> register price override
--      REPORTS_VIEW        -> receipts view-all, receipts reprint-any (a role with REPORTS_VIEW but not POS_SALE, e.g. the accountant, gets
--                             these two without a receipts view: they only widen a receipts view the role does not hold)
--      ORDER_AUDIT_VIEW    -> order audit view
--    Not copied: per-user grants (user_permissions) of a legacy permission - the guards keep accepting the legacy permission.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 / V190 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('POS_REGISTER_VIEW', 'POS > Register: open the sales register'),
  ('POS_RECEIPTS_VIEW', 'POS > Receipts: view receipts (your own store and your own sales)'),
  ('POS_ORDER_AUDIT_VIEW', 'POS > Order audit log: view the order audit log'),
  ('POS_REGISTER_SELL', 'Register: build a sale - add, change and remove cart lines, clear the cart, pick a customer'),
  ('POS_REGISTER_PAY', 'Register: take payment (single or split) and complete a sale'),
  ('POS_REGISTER_PAY_LATER', 'Register: sell on credit (pay later) - creates customer debt'),
  ('POS_REGISTER_DISCOUNT', 'Register: apply a manual discount up to the store limit'),
  ('POS_REGISTER_DISCOUNT_OVER_LIMIT', 'Register: apply a discount above the store limit without approval, and approve another user''s'),
  ('POS_REGISTER_PRICE_OVERRIDE', 'Register: sell at a price other than the catalog price, and approve a price override'),
  ('POS_RECEIPTS_VIEW_ALL', 'Receipts: see the receipts of every store and every cashier'),
  ('POS_RECEIPTS_REPRINT_ANY', 'Receipts: reprint a receipt from any day (a cashier is limited to today / the open shift)'),
  ('POS_RECEIPTS_REFUND', 'Receipts: refund a sale (cash alone up to the store limit; above it another refund approver is needed)'),
  ('POS_RECEIPTS_REFUND_APPROVE', 'Receipts: approve another user''s refund'),
  ('POS_RECEIPTS_VOID', 'Receipts: void a sale, and approve another user''s void'),
  ('POS_RECEIPTS_RESTORE', 'Receipts: restore a voided sale');

-- 1) Roles that hold a legacy permission get the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) OWNER holds every new permission.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN ('POS_REGISTER_VIEW', 'POS_RECEIPTS_VIEW', 'POS_ORDER_AUDIT_VIEW',
                 'POS_REGISTER_SELL', 'POS_REGISTER_PAY', 'POS_REGISTER_PAY_LATER',
                 'POS_REGISTER_DISCOUNT', 'POS_REGISTER_DISCOUNT_OVER_LIMIT', 'POS_REGISTER_PRICE_OVERRIDE',
                 'POS_RECEIPTS_VIEW_ALL', 'POS_RECEIPTS_REPRINT_ANY', 'POS_RECEIPTS_REFUND',
                 'POS_RECEIPTS_REFUND_APPROVE', 'POS_RECEIPTS_VOID', 'POS_RECEIPTS_RESTORE'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
