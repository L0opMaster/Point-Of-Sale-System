-- V211: Dedicated Vendor Maintainer role (SUPER_ADMIN) completely outside the client's 5 default roles
-- (OWNER, SYSTEM_ADMIN, MANAGER, ACCOUNTANT, CASHIER), plus company_feature_modules for vendor-controlled
-- paid add-ons and self-service scaling entitlements.

-- 1. Seed SUPER_ADMIN role (Vendor / System Maintainer)
INSERT IGNORE INTO roles (name, description, active)
VALUES ('SUPER_ADMIN', 'Vendor System Maintainer - platform, branch, terminal and module licensing', TRUE);

-- 2. Grant SUPER_ADMIN every permission
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p
WHERE r.name = 'SUPER_ADMIN'
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );

-- 3. Remove licensed-infrastructure permissions from client SYSTEM_ADMIN so clients cannot self-provision
-- unpaid branches or terminals (SUPER_ADMIN can still enable SELF_SERVICE_TERMINALS / SELF_SERVICE_BRANCHES).
DELETE rp FROM role_permissions rp
JOIN roles r ON r.id = rp.role_id
JOIN permissions p ON p.id = rp.permission_id
WHERE r.name = 'SYSTEM_ADMIN'
  AND p.name IN ('STORE_MANAGE', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE', 'DEVICE_TERMINATE_ALL');

-- 4. Seed initial active Vendor Maintainer account (super.admin@kaknnea.local / Password123! - change after first login)
INSERT IGNORE INTO users (email, password_hash, full_name, phone, active, created_at)
VALUES (
  'super.admin@kaknnea.local',
  '$2a$10$wSr0RBFuDlX17/BqATEoseZLW.j74GsTVj7KV19HK.tyiPBCymlP.',
  'Super Admin (Vendor)',
  '+855 10 000 000',
  TRUE,
  NOW()
);

INSERT INTO user_roles (user_id, role_id)
SELECT u.id, r.id
FROM users u
JOIN roles r ON r.name = 'SUPER_ADMIN'
WHERE u.email = 'super.admin@kaknnea.local'
  AND NOT EXISTS (
    SELECT 1 FROM user_roles ur WHERE ur.user_id = u.id AND ur.role_id = r.id
  );

-- 5. Company feature modules & self-service scaling entitlements (toggled exclusively by SUPER_ADMIN)
CREATE TABLE IF NOT EXISTS company_feature_modules (
  module_key   VARCHAR(40)  PRIMARY KEY,
  display_name VARCHAR(80)  NOT NULL,
  category     VARCHAR(32)  NOT NULL DEFAULT 'BUSINESS',
  enabled      BOOLEAN      NOT NULL DEFAULT TRUE,
  updated_at   TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_by   VARCHAR(120) NULL
);

INSERT IGNORE INTO company_feature_modules (module_key, display_name, category, enabled) VALUES
  ('INVENTORY',              'Inventory Management',           'BUSINESS',  TRUE),
  ('PURCHASING',             'Purchasing & Suppliers',         'BUSINESS',  TRUE),
  ('FINANCE',                'Finance & Profit Reports',       'BUSINESS',  TRUE),
  ('CUSTOMERS_LOYALTY',      'Customers, Credit & Loyalty',    'BUSINESS',  TRUE),
  ('HR_EMPLOYEES',           'HR & Employees',                 'BUSINESS',  TRUE),
  ('KITCHEN_DISPLAY',        'Kitchen / Bar Display (KDS)',    'COMPANION', TRUE),
  ('DINING_WAITER',          'Dining Tables, Reservations & Waiter', 'COMPANION', TRUE),
  ('QR_MENU',                'Customer QR Self-Order Menu',    'COMPANION', TRUE),
  ('SELF_SERVICE_TERMINALS', 'Allow Client Terminal Management', 'SCALING', FALSE),
  ('SELF_SERVICE_BRANCHES',  'Allow Client Branch Management',   'SCALING', FALSE);
