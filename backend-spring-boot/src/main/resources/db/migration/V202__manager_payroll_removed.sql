-- V202: a branch manager no longer holds the payroll permissions.
-- V92 gave the MANAGER role PAYROLL_VIEW, but a payroll run is company-wide (built from every store's employees, no store of its own), so
-- it is Top Management's. The payroll endpoints now also require SYSTEM_GLOBAL_ACCESS; this removes the seeded grant so the role matches.
-- Per-user grants (user_permissions) are left alone: the endpoint guard refuses them without all-stores access anyway.
-- Rollback: INSERT INTO role_permissions (role_id, permission_id) SELECT r.id, p.id FROM roles r JOIN permissions p ON p.name = 'PAYROLL_VIEW' WHERE r.name = 'MANAGER';
DELETE rp FROM role_permissions rp
JOIN roles r ON r.id = rp.role_id
JOIN permissions p ON p.id = rp.permission_id
WHERE r.name = 'MANAGER' AND p.name IN ('PAYROLL_VIEW', 'PAYROLL_MANAGE');
