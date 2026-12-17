-- V194: RBAC refactor, Settings - the 3-level permissions: parent menu -> category (_VIEW) -> sensitive actions (_MANAGE and friends).
-- (Authorities are PERM_SETTINGS_*; the table stores the name without the PERM_ prefix.)
--  * 8 category permissions (SETTINGS_<CATEGORY>_VIEW), 12 action permissions and 1 maintenance permission are added (21 in all). The parent
--    "Settings" menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The legacy
--    permission SETTINGS_MANAGE stays and keeps working; no controller, service or Flutter screen reads the new names yet.
--  * Every role that holds SETTINGS_MANAGE is granted the 20 new permissions that go with it (every new one except SETTINGS_MAINTENANCE_RUN), so
--    existing roles keep the access they have. Not copied: per-user grants (user_permissions) of SETTINGS_MANAGE - the guards keep accepting it.
--  * SETTINGS_MAINTENANCE_RUN (the settings maintenance jobs) is mapped from nothing: only OWNER holds it by default, as the sample-data
--    permission CATALOG_ITEMS_SEED does. A role that held SETTINGS_MANAGE could run those jobs before and keeps doing so through the legacy
--    permission until the guards are changed.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 - V193 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('SETTINGS_GENERAL_VIEW', 'Settings > General: view the general settings and the import templates'),
  ('SETTINGS_COMPANY_VIEW', 'Settings > Company profile: view the company profile'),
  ('SETTINGS_TAX_VIEW', 'Settings > Tax: view the tax settings'),
  ('SETTINGS_PAYMENT_METHODS_VIEW', 'Settings > Payment methods: view the payment methods'),
  ('SETTINGS_CURRENCIES_VIEW', 'Settings > Currencies: view the currencies and their exchange rates'),
  ('SETTINGS_PRINTERS_VIEW', 'Settings > Printers: view the printer and receipt settings'),
  ('SETTINGS_POS_VIEW', 'Settings > POS settings: view the POS layout, open-ticket and POS options'),
  ('SETTINGS_STORE_VIEW', 'Settings > Company and store values: view the company defaults and each store''s own values'),
  ('SETTINGS_GENERAL_MANAGE', 'General: change the default language, currency, formats, KHQR on receipts, the require-shift rule and the kitchen send switch'),
  ('SETTINGS_COMPANY_MANAGE', 'Company profile: change the business name, logo, address, phone, website, KHQR image and menu address'),
  ('SETTINGS_TAX_MANAGE', 'Tax: change the tax rate and the tax modes'),
  ('SETTINGS_PAYMENT_METHODS_MANAGE', 'Payment methods: create, edit and switch payment methods active / inactive'),
  ('SETTINGS_CURRENCIES_MANAGE', 'Currencies: create, edit and switch currencies active / inactive'),
  ('SETTINGS_CURRENCIES_RATE_MANAGE', 'Currencies: change an exchange rate'),
  ('SETTINGS_PRINTERS_MANAGE', 'Printers: change the printer and receipt settings'),
  ('SETTINGS_POS_MANAGE', 'POS settings: change the sale screen, cash rounding, receipt, display, kitchen, stock-alert and loyalty options and the POS layout'),
  ('SETTINGS_POS_SECURITY_MANAGE', 'POS settings: change the PIN and discount-reason requirements and the discount presets'),
  ('SETTINGS_STORE_MANAGE', 'Company and store values: change one store''s own values (timers, shift rule, profile, receipt footer, invoice prefix, brand colour)'),
  ('SETTINGS_COMPANY_DEFAULTS_MANAGE', 'Company and store values: change the company defaults every store inherits'),
  ('SETTINGS_LIMITS_MANAGE', 'Company and store values: change the approval limits (discount, cash out, refund) of the company or of a store'),
  ('SETTINGS_MAINTENANCE_RUN', 'Maintenance: run the settings maintenance jobs (migrate legacy holds, generate recurring invoices now) - OWNER only by default');

-- 1) Every role that holds SETTINGS_MANAGE gets the 20 new permissions that go with it (all but the maintenance one).
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) OWNER holds every new permission, the maintenance one included (and nobody else is given it).
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
                 'SETTINGS_GENERAL_VIEW', 'SETTINGS_COMPANY_VIEW',
                 'SETTINGS_TAX_VIEW', 'SETTINGS_PAYMENT_METHODS_VIEW',
                 'SETTINGS_CURRENCIES_VIEW', 'SETTINGS_PRINTERS_VIEW',
                 'SETTINGS_POS_VIEW', 'SETTINGS_STORE_VIEW',
                 'SETTINGS_GENERAL_MANAGE', 'SETTINGS_COMPANY_MANAGE',
                 'SETTINGS_TAX_MANAGE', 'SETTINGS_PAYMENT_METHODS_MANAGE',
                 'SETTINGS_CURRENCIES_MANAGE', 'SETTINGS_CURRENCIES_RATE_MANAGE',
                 'SETTINGS_PRINTERS_MANAGE', 'SETTINGS_POS_MANAGE',
                 'SETTINGS_POS_SECURITY_MANAGE', 'SETTINGS_STORE_MANAGE',
                 'SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_LIMITS_MANAGE',
                 'SETTINGS_MAINTENANCE_RUN'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
