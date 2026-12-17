-- V208: OWNER and MANAGER get DEVICE_TERMINATE back, the emergency stop for a stolen device, which V207 took away with the other device rights.
--  * Only this one: DEVICE_TERMINATE_ALL (any store, reinstating) and SHIFTS_REGISTERS_BIND_DEVICE stay SYSTEM_ADMIN's. DeviceService still limits
--    the caller to their own store, so a branch manager stops a device of their branch and nothing wider, and only top management brings it back.
--  * It is no longer an infrastructure permission (InfrastructurePermissions), so the OWNER's runtime widening includes it again.
-- Rollback: DELETE rp FROM role_permissions rp JOIN roles r ON r.id = rp.role_id JOIN permissions p ON p.id = rp.permission_id
--           WHERE r.name IN ('OWNER', 'MANAGER') AND p.name = 'DEVICE_TERMINATE';
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name = 'DEVICE_TERMINATE'
WHERE r.name IN ('OWNER', 'MANAGER')
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
