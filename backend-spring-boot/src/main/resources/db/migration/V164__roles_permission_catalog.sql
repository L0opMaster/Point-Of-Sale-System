-- Roles & permissions release (follow-up to the V152-V163 inventory block; nothing earlier is edited).
-- V164: the permissions that did not exist yet. Every statement is INSERT IGNORE on the unique name, so a second run (or a
-- database where one was added by hand) changes nothing. Existing permission names are NOT renamed: old apps and tokens keep
-- working. Grants are in V165. Users read their permissions per request after this release; see ROLES_PERMISSIONS_DESIGN.md.

INSERT IGNORE INTO permissions (name, description) VALUES
  ('DISCOUNT_APPLY',         'Apply a manual discount at the till, up to the configured limit'),
  ('DISCOUNT_OVER_LIMIT',    'Apply a discount above the limit without approval, and approve someone else''s'),
  ('PRICE_OVERRIDE',         'Sell at a price other than the catalog or price-list price, and approve a price override'),
  ('COST_VIEW',              'See product cost, margins, COGS, profit and loss and inventory valuation'),
  ('SHIFT_OPEN',             'Open a shift on the bound register'),
  ('SHIFT_CLOSE',            'Close the caller''s own shift (reviewing others'' shifts is SHIFT_MANAGE)'),
  ('CASH_EVENT',             'Record cash in, cash out and drawer-open events (a reason is required)'),
  ('ORDER_AUDIT_VIEW',       'View the order audit log'),
  ('KITCHEN_OPERATE',        'Kitchen display actions and waiter orders'),
  ('ROLE_MANAGE',            'Edit role permissions and assign roles to users'),
  ('TABLE_MANAGE',           'Create, edit and delete tables and table QR tokens'),
  ('CUSTOMER_CREDIT_MANAGE', 'Customer credit repayments, opening balances and adjustments'),
  ('OWNER_REPORT_VIEW',      'End-of-day, aging and customer-credit owner reports'),
  ('EXPENSE_VIEW',           'Read expenses'),
  ('EXPENSE_APPROVE',        'Approve or revert expenses and other income');
