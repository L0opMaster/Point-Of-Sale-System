-- V197: RBAC refactor, Finance (Expenses and Other Income) - the 3-level permissions: parent menu -> section (_VIEW) -> actions.
-- (Authorities are PERM_FINANCE_*; the table stores the name without the PERM_ prefix.)
--  * 2 section permissions (FINANCE_EXPENSES_VIEW, FINANCE_INCOME_VIEW) and 10 action permissions (CREATE, EDIT, DELETE, APPROVE and
--    CATEGORIES_MANAGE for each of expenses and other income) are added (12 in all). The parent "Finance" menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The legacy
--    permissions (EXPENSE_VIEW, EXPENSE_MANAGE, EXPENSE_APPROVE, REPORTS_VIEW) stay and keep working; no controller, service or Flutter screen
--    reads the new names yet.
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      EXPENSE_VIEW    -> the expenses view and the income view
--      EXPENSE_MANAGE  -> the expenses and income views plus create, edit, delete and categories-manage for both (not approve)
--      EXPENSE_APPROVE -> the expenses and income views plus approve for both
--      REPORTS_VIEW    -> the income view
--    Not copied: per-user grants (user_permissions) of a legacy permission - the guards keep accepting the legacy permission.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 - V196 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('FINANCE_EXPENSES_VIEW', 'Finance > Expenses: view the expense list and details'),
  ('FINANCE_INCOME_VIEW', 'Finance > Other income: view the other income list and details'),
  ('FINANCE_EXPENSES_CREATE', 'Expenses: record a new expense'),
  ('FINANCE_EXPENSES_EDIT', 'Expenses: edit an expense'),
  ('FINANCE_EXPENSES_DELETE', 'Expenses: delete an expense'),
  ('FINANCE_EXPENSES_APPROVE', 'Expenses: approve or revert an expense'),
  ('FINANCE_EXPENSES_CATEGORIES_MANAGE', 'Expenses: create, edit and delete expense categories'),
  ('FINANCE_INCOME_CREATE', 'Other income: record a new other income'),
  ('FINANCE_INCOME_EDIT', 'Other income: edit an other income'),
  ('FINANCE_INCOME_DELETE', 'Other income: delete an other income'),
  ('FINANCE_INCOME_APPROVE', 'Other income: approve or revert an other income'),
  ('FINANCE_INCOME_CATEGORIES_MANAGE', 'Other income: create, edit and delete other income categories');

-- 1) A role that holds a legacy permission gets the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) OWNER holds every new permission.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
                 'FINANCE_EXPENSES_VIEW', 'FINANCE_INCOME_VIEW',
                 'FINANCE_EXPENSES_CREATE', 'FINANCE_EXPENSES_EDIT', 'FINANCE_EXPENSES_DELETE', 'FINANCE_EXPENSES_APPROVE', 'FINANCE_EXPENSES_CATEGORIES_MANAGE',
                 'FINANCE_INCOME_CREATE', 'FINANCE_INCOME_EDIT', 'FINANCE_INCOME_DELETE', 'FINANCE_INCOME_APPROVE', 'FINANCE_INCOME_CATEGORIES_MANAGE'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
