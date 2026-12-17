-- V198: RBAC refactor, Employees, Users and Roles - the 3-level permissions: parent menu -> screen (_VIEW) -> actions.
-- (Authorities are PERM_HR_*, PERM_USERS_*, PERM_ROLES_*; the table stores the name without the PERM_ prefix.)
--  * 18 permissions are added: 7 for employees (HR_EMPLOYEES_VIEW / _SALARY_VIEW / _CREATE / _EDIT / _DELETE, HR_POSITIONS_MANAGE,
--    HR_DEPARTMENTS_MANAGE), 6 for user accounts (USERS_VIEW / _CREATE / _STATUS_MANAGE / _ROLE_ASSIGN / _PERMISSIONS_MANAGE / _STORES_MANAGE) and
--    5 for roles (ROLES_VIEW / _PERMISSIONS_EDIT / _GRANT_ALL / _AUDIT_VIEW / _CATALOG_VIEW). The parent menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The legacy
--    permissions (EMPLOYEE_VIEW, EMPLOYEE_MANAGE, USERS_MANAGE, ROLE_MANAGE) stay and keep working; no controller, service or Flutter screen reads
--    the new names yet.
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      EMPLOYEE_VIEW              -> the employee view and the salary view (salary was visible with the view alone)
--      EMPLOYEE_MANAGE            -> the employee and salary views plus create, edit and delete
--      USERS_MANAGE               -> the user view, create, status, per-user permissions and stores, plus the position / department rights (the
--                                    position and department endpoints have always accepted USERS_MANAGE). It does NOT grant the employee view,
--                                    which USERS_MANAGE never opened.
--      ROLE_MANAGE                -> the role view, permission edit, audit view and catalog view
--      USERS_MANAGE and ROLE_MANAGE (both) -> USERS_ROLE_ASSIGN (changing a user's role has always needed both)
--    ROLES_GRANT_ALL is deliberately not mapped from ROLE_MANAGE: it goes to the OWNER role only (a custom role gets it by hand).
--    Not mapped here: SETTINGS_MANAGE on the position and department endpoints (the guards keep accepting it), per-user grants (user_permissions)
--    of a legacy permission (the guards keep accepting the legacy permission).
--  * OWNER holds every new permission (explicit rows, as V186 / V189 - V197 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('HR_EMPLOYEES_VIEW', 'Employees > Employee list: view employees and their profiles'),
  ('HR_EMPLOYEES_SALARY_VIEW', 'Employees: see the salary of an employee'),
  ('HR_EMPLOYEES_CREATE', 'Employees: add an employee'),
  ('HR_EMPLOYEES_EDIT', 'Employees: edit an employee, activate or deactivate an employee'),
  ('HR_EMPLOYEES_DELETE', 'Employees: delete an employee'),
  ('HR_POSITIONS_MANAGE', 'Employees: add a position'),
  ('HR_DEPARTMENTS_MANAGE', 'Employees: add a department'),
  ('USERS_VIEW', 'Users > User accounts: view user accounts'),
  ('USERS_CREATE', 'User accounts: create a login'),
  ('USERS_STATUS_MANAGE', 'User accounts: enable or disable a login'),
  ('USERS_ROLE_ASSIGN', 'User accounts: change the role of a user'),
  ('USERS_PERMISSIONS_MANAGE', 'User accounts: give or take away extra permissions of a user'),
  ('USERS_STORES_MANAGE', 'User accounts: assign a user to stores or remove them'),
  ('ROLES_VIEW', 'Roles > Roles: view roles and their permissions'),
  ('ROLES_PERMISSIONS_EDIT', 'Roles: edit the permissions of a role'),
  ('ROLES_GRANT_ALL', 'Roles: give a role every permission'),
  ('ROLES_AUDIT_VIEW', 'Roles: read the role and permission audit log'),
  ('ROLES_CATALOG_VIEW', 'Roles > Permission catalog: view the list of all permissions');

-- 1) A role that holds a single legacy permission gets the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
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
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) A role that holds BOTH USERS_MANAGE and ROLE_MANAGE gets USERS_ROLE_ASSIGN.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT ru.role_id, np.id
FROM role_permissions ru
JOIN permissions pu ON pu.id = ru.permission_id AND pu.name = 'USERS_MANAGE'
JOIN role_permissions rr ON rr.role_id = ru.role_id
JOIN permissions pr ON pr.id = rr.permission_id AND pr.name = 'ROLE_MANAGE'
JOIN permissions np ON np.name = 'USERS_ROLE_ASSIGN'
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = ru.role_id AND x.permission_id = np.id);

-- 3) OWNER holds every new permission, ROLES_GRANT_ALL included (no other role is given it here).
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
                 'HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_SALARY_VIEW', 'HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_EDIT', 'HR_EMPLOYEES_DELETE',
                 'HR_POSITIONS_MANAGE', 'HR_DEPARTMENTS_MANAGE',
                 'USERS_VIEW', 'USERS_CREATE', 'USERS_STATUS_MANAGE', 'USERS_ROLE_ASSIGN', 'USERS_PERMISSIONS_MANAGE', 'USERS_STORES_MANAGE',
                 'ROLES_VIEW', 'ROLES_PERMISSIONS_EDIT', 'ROLES_GRANT_ALL', 'ROLES_AUDIT_VIEW', 'ROLES_CATALOG_VIEW'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
