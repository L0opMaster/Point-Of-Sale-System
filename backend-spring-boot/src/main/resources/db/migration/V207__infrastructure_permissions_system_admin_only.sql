-- V207: separate IT infrastructure from business operations in the default roles.
--
-- Stores, registers and devices are SYSTEM_ADMIN's. The brief's names map to the real permissions:
--   stores create/edit (there is no delete endpoint)     STORE_MANAGE
--   registers create/edit                                SHIFTS_REGISTERS_MANAGE
--   device enrollment, binding, store assignment         SHIFTS_REGISTERS_BIND_DEVICE
--   device terminate, reinstate, force-unbind            DEVICE_TERMINATE, DEVICE_TERMINATE_ALL
-- Removing OWNER's rows alone would change nothing: the OWNER role is widened to every permission at runtime, so this ships with
-- InfrastructurePermissions, which that widening leaves out. SHIFTS_REGISTERS_VIEW stays: reading them is not administering them.
--
--  * Per-user grants (user_permissions) are left alone, as in V202: they are someone's explicit decision.
--  * ROLES_CREATE and ROLES_GRANT_ALL are added to SYSTEM_ADMIN. OWNER keeps them.
--  * MANAGER loses the company-wide settings writes: they are not branch-level. Those endpoints also require all-stores scope, so a manager of
--    one store among several could never use them, but a manager who is a member of EVERY store (any manager of a single-store shop) could,
--    and for them this IS a change: tax, currencies, payment methods and printers become OWNER's and SYSTEM_ADMIN's. SETTINGS_STORE_MANAGE,
--    SETTINGS_LIMITS_MANAGE and the SETTINGS_POS_* rights stay: they act on the manager's own store.
--  * ACCOUNTANT is finance and reports. CUSTOMERS_CREDIT_* stays (receivables), with CUSTOMERS_LIST_VIEW to reach them; POS_RECEIPTS_VIEW_ALL,
--    _REPRINT_ANY and the Z report rights stay (sales records). Loyalty and employee records go. INV_PURCHASES_VIEW is added.
--  * CASHIER already holds only frontline rights: unchanged.
--
-- Rollback: put the rows back with the same joins, in the same shape as V202's rollback.
DELETE rp FROM role_permissions rp
JOIN roles r ON r.id = rp.role_id
JOIN permissions p ON p.id = rp.permission_id
WHERE r.name IN ('OWNER', 'MANAGER')
  AND p.name IN ('STORE_MANAGE', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE', 'DEVICE_TERMINATE', 'DEVICE_TERMINATE_ALL');

DELETE rp FROM role_permissions rp
JOIN roles r ON r.id = rp.role_id
JOIN permissions p ON p.id = rp.permission_id
WHERE r.name = 'MANAGER'
  AND p.name IN ('SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_COMPANY_MANAGE', 'SETTINGS_GENERAL_MANAGE', 'SETTINGS_TAX_MANAGE', 'SETTINGS_PRINTERS_MANAGE',
                 'SETTINGS_PAYMENT_METHODS_MANAGE', 'SETTINGS_CURRENCIES_MANAGE', 'SETTINGS_CURRENCIES_RATE_MANAGE');

DELETE rp FROM role_permissions rp
JOIN roles r ON r.id = rp.role_id
JOIN permissions p ON p.id = rp.permission_id
WHERE r.name = 'ACCOUNTANT'
  AND p.name IN ('CUSTOMERS_LOYALTY_VIEW', 'CUSTOMERS_REWARDS_VIEW', 'EMPLOYEE_VIEW', 'HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_SALARY_VIEW');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name IN ('STORE_MANAGE', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE', 'DEVICE_TERMINATE', 'DEVICE_TERMINATE_ALL',
                                 'ROLES_CREATE', 'ROLES_GRANT_ALL')
WHERE r.name = 'SYSTEM_ADMIN'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name = 'INV_PURCHASES_VIEW'
WHERE r.name = 'ACCOUNTANT'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
