-- V165: the role matrix, ADDITIVE only. No existing grant is removed here (V166 narrows SYSTEM_ADMIN on purpose). Each insert
-- skips what already exists, so it is safe to run twice. The extra grants to MANAGER/CASHIER/ACCOUNTANT keep what those roles
-- could already do through the old role-name guards, now expressed as permissions.

-- OWNER holds every permission explicitly (the application also treats the OWNER role as holding all of them).
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN (
  SELECT 'MANAGER' AS role_name, 'DISCOUNT_APPLY' AS perm UNION ALL
  SELECT 'MANAGER', 'DISCOUNT_OVER_LIMIT' UNION ALL
  SELECT 'MANAGER', 'PRICE_OVERRIDE' UNION ALL
  SELECT 'MANAGER', 'COST_VIEW' UNION ALL
  SELECT 'MANAGER', 'SHIFT_OPEN' UNION ALL
  SELECT 'MANAGER', 'SHIFT_CLOSE' UNION ALL
  SELECT 'MANAGER', 'CASH_EVENT' UNION ALL
  SELECT 'MANAGER', 'ORDER_AUDIT_VIEW' UNION ALL
  SELECT 'MANAGER', 'KITCHEN_OPERATE' UNION ALL
  SELECT 'MANAGER', 'TABLE_MANAGE' UNION ALL
  SELECT 'MANAGER', 'CUSTOMER_CREDIT_MANAGE' UNION ALL
  SELECT 'MANAGER', 'EXPENSE_VIEW' UNION ALL
  SELECT 'MANAGER', 'VOID_SALE' UNION ALL
  SELECT 'MANAGER', 'CUSTOMER_VIEW' UNION ALL
  SELECT 'CASHIER', 'DISCOUNT_APPLY' UNION ALL
  SELECT 'CASHIER', 'SHIFT_OPEN' UNION ALL
  SELECT 'CASHIER', 'SHIFT_CLOSE' UNION ALL
  SELECT 'CASHIER', 'CASH_EVENT' UNION ALL
  SELECT 'CASHIER', 'KITCHEN_OPERATE' UNION ALL
  SELECT 'CASHIER', 'CUSTOMER_VIEW' UNION ALL
  SELECT 'ACCOUNTANT', 'COST_VIEW' UNION ALL
  SELECT 'ACCOUNTANT', 'EXPENSE_VIEW' UNION ALL
  SELECT 'ACCOUNTANT', 'EXPENSE_APPROVE' UNION ALL
  SELECT 'ACCOUNTANT', 'CUSTOMER_VIEW' UNION ALL
  SELECT 'ACCOUNTANT', 'CUSTOMER_CREDIT_MANAGE'
) g ON g.role_name = r.name
JOIN permissions p ON p.name = g.perm
WHERE NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
