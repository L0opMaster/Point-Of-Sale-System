-- Named discount catalog (management-only, OWNER/MANAGER) — same
-- FIXED/PERCENT discount_type/discount_value shape as rewards (V134), and
-- the same "dedicated *_MANAGE permission, granted to OWNER/MANAGER" seeding
-- pattern as LOYALTY_MANAGE (V135). Not yet consumed anywhere else — the
-- cart/checkout discount entry stays the existing free-form fixed/percent
-- input; this is purely the catalog admins define ahead of that future wiring.

CREATE TABLE discounts (
    id             BIGINT PRIMARY KEY AUTO_INCREMENT,
    name_en        VARCHAR(150) NOT NULL,
    name_km        VARCHAR(150) NULL,
    -- FIXED: discount_value is a currency amount. PERCENT: a percentage
    -- (e.g. 10.00 = 10%).
    discount_type  VARCHAR(20) NOT NULL DEFAULT 'FIXED',
    discount_value DECIMAL(18,2) NOT NULL,
    active         TINYINT(1) NOT NULL DEFAULT 1,
    created_at     TIMESTAMP NULL,
    updated_at     TIMESTAMP NULL
);

INSERT IGNORE INTO permissions (name, description) VALUES
  ('DISCOUNT_MANAGE', 'Manage the named discount catalog (create/edit/delete)');

-- Grant DISCOUNT_MANAGE to OWNER and MANAGER — discount CRUD already falls
-- back to hasAnyRole('OWNER', 'MANAGER') in code, so this only matters for a
-- custom role someone wants to grant discount-management rights to without
-- making it OWNER/MANAGER.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r, permissions p
WHERE p.name = 'DISCOUNT_MANAGE'
  AND r.name IN ('OWNER', 'MANAGER')
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );
