-- Manager/admin manual release of a stuck IN_PROGRESS held ticket (see
-- HeldTicketService#release). Dedicated permission so this can be granted
-- to a custom role without making it OWNER/MANAGER outright — same seeding
-- pattern as TRANSFER_MANAGE (V110) and LOYALTY_MANAGE (V135). The
-- controller's @PreAuthorize also allows hasAnyRole('OWNER','MANAGER','ADMIN')
-- directly, matching the rest of the codebase's manager-tier convention, so
-- this permission only matters for a role that isn't already one of those.

INSERT IGNORE INTO permissions (name, description) VALUES
  ('HELD_TICKET_RELEASE', 'Manually release a stuck in-progress held ticket back to HOLD');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id
FROM roles r, permissions p
WHERE p.name = 'HELD_TICKET_RELEASE'
  AND r.name IN ('OWNER', 'MANAGER')
  AND NOT EXISTS (
    SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id
  );
