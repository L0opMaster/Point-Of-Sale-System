-- V217: Toggleable self-register device permission (Option B — Balanced Security & Smooth UX)
-- Default ON for SUPER_ADMIN, OWNER (structural), SYSTEM_ADMIN, and MANAGER;
-- Default OFF for CASHIER / WAITER / KITCHEN (toggleable ON/OFF per Role or User anytime).

INSERT IGNORE INTO permissions (name, description)
VALUES ('DEVICE_SELF_REGISTER', 'Devices: register and bind own device to a register or store');

INSERT IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r
JOIN permissions p ON p.name = 'DEVICE_SELF_REGISTER'
WHERE r.name IN ('SUPER_ADMIN', 'SYSTEM_ADMIN', 'MANAGER');
