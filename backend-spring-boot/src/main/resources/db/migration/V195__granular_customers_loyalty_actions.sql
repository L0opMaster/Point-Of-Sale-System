-- V195: RBAC refactor, Customers & Loyalty - the 3-level permissions: parent menu -> screen (_VIEW) -> sensitive actions.
-- (Authorities are PERM_CUSTOMERS_*; the table stores the name without the PERM_ prefix.)
--  * 4 screen permissions (CUSTOMERS_LIST_VIEW, CUSTOMERS_CREDIT_VIEW, CUSTOMERS_LOYALTY_VIEW, CUSTOMERS_REWARDS_VIEW) and 10 action
--    permissions are added (14 in all). The parent "Customers" menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The
--    legacy permissions (CUSTOMER_VIEW, CUSTOMER_MANAGE, CUSTOMER_CREDIT_MANAGE, LOYALTY_MANAGE, POS_SALE) stay and keep working; no
--    controller, service or Flutter screen reads the new names yet.
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      CUSTOMER_VIEW          -> list, credit, loyalty and rewards views
--      CUSTOMER_MANAGE        -> list view, add customer, edit customer (NOT delete: see below)
--      CUSTOMER_CREDIT_MANAGE -> credit view, collect payment, opening balance, credit / debit notes, change credit limit, credit hold
--      LOYALTY_MANAGE         -> rewards view and manage, loyalty view, adjust points
--      POS_SALE               -> credit view, collect payment (the collection and sale-repayment endpoints accept nothing else today)
--    Not copied: per-user grants (user_permissions) of a legacy permission - the guards keep accepting the legacy permission.
--  * CUSTOMERS_LIST_DELETE is mapped from nothing: deleting a customer was reachable by every CUSTOMER_MANAGE holder (cashiers included).
--    It is seeded to MANAGER and OWNER only; a custom role is granted it by hand.
--  * CUSTOMERS_CREDIT_LIMIT_MANAGE and CUSTOMERS_CREDIT_HOLD_MANAGE are new rights (today a cashier with CUSTOMER_MANAGE or POS_SALE can
--    change a credit limit through the customer form, and nothing sets a credit hold): only CUSTOMER_CREDIT_MANAGE holders get them.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 - V194 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('CUSTOMERS_LIST_VIEW', 'Customers > Customer list: view, search and open customers and their purchase history'),
  ('CUSTOMERS_CREDIT_VIEW', 'Customers > Credit accounts: view customer credit balances, the credit ledger and the receivables summary'),
  ('CUSTOMERS_LOYALTY_VIEW', 'Customers > Loyalty points: view a customer''s points balance and points history'),
  ('CUSTOMERS_REWARDS_VIEW', 'Customers > Rewards: view the loyalty rewards catalog'),
  ('CUSTOMERS_LIST_CREATE', 'Customer list: add a customer'),
  ('CUSTOMERS_LIST_EDIT', 'Customer list: edit a customer''s details (not the credit limit)'),
  ('CUSTOMERS_LIST_DELETE', 'Customer list: delete a customer'),
  ('CUSTOMERS_CREDIT_LIMIT_MANAGE', 'Credit accounts: change a customer''s credit limit (0 means unlimited)'),
  ('CUSTOMERS_CREDIT_COLLECT', 'Credit accounts: collect a payment against a customer''s credit (customer payment or repayment of a credit sale)'),
  ('CUSTOMERS_CREDIT_OPENING_BALANCE', 'Credit accounts: record a customer''s opening balance'),
  ('CUSTOMERS_CREDIT_ADJUST', 'Credit accounts: post a credit note or a debit note to a customer''s account'),
  ('CUSTOMERS_CREDIT_HOLD_MANAGE', 'Credit accounts: put a customer on credit hold or release the hold'),
  ('CUSTOMERS_LOYALTY_ADJUST_POINTS', 'Loyalty points: adjust a customer''s points balance by hand'),
  ('CUSTOMERS_REWARDS_MANAGE', 'Rewards: create and edit loyalty rewards and switch them active / inactive');

-- 1) Every role that holds a legacy permission gets the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) Deleting a customer: MANAGER and OWNER only.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name IN ('MANAGER', 'OWNER') AND p.name = 'CUSTOMERS_LIST_DELETE'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

-- 3) OWNER holds every new permission.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
                 'CUSTOMERS_LIST_VIEW', 'CUSTOMERS_CREDIT_VIEW', 'CUSTOMERS_LOYALTY_VIEW', 'CUSTOMERS_REWARDS_VIEW',
                 'CUSTOMERS_LIST_CREATE', 'CUSTOMERS_LIST_EDIT', 'CUSTOMERS_LIST_DELETE',
                 'CUSTOMERS_CREDIT_LIMIT_MANAGE', 'CUSTOMERS_CREDIT_COLLECT', 'CUSTOMERS_CREDIT_OPENING_BALANCE',
                 'CUSTOMERS_CREDIT_ADJUST', 'CUSTOMERS_CREDIT_HOLD_MANAGE',
                 'CUSTOMERS_LOYALTY_ADJUST_POINTS', 'CUSTOMERS_REWARDS_MANAGE'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
