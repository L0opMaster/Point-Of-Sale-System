-- V193: RBAC refactor, Shifts & Cash - the 3-level permissions: parent menu -> screen (_VIEW) -> sensitive actions.
-- (Authorities are PERM_SHIFTS_*; the table stores the name without the PERM_ prefix.)
--  * 6 screen permissions (SHIFTS_CURRENT_VIEW, SHIFTS_CASH_VIEW, SHIFTS_HISTORY_VIEW, SHIFTS_XREPORT_VIEW, SHIFTS_ZREPORT_VIEW,
--    SHIFTS_REGISTERS_VIEW) and 12 action permissions are added (18 in all). The parent "Shifts" menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The
--    legacy permissions (SHIFT_OPEN, SHIFT_CLOSE, CASH_EVENT, SHIFT_MANAGE, SETTINGS_MANAGE, POS_SALE, REPORTS_VIEW) stay and keep working;
--    no controller, service, PolicyGate rule or Flutter screen reads the new names yet.
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      SHIFT_OPEN      -> current view, open
--      SHIFT_CLOSE     -> current view, close (one's own shift)
--      CASH_EVENT      -> cash view, cash in, cash out, open drawer (NOT the over-limit right: that stays a manager's)
--      SHIFT_MANAGE    -> all 18 SHIFTS_* permissions: today it opens shift history, force close, variance approval, every cash event, any
--                         shift's X / Z report, the daily close, the over-limit cash-out exemption and register / device administration
--      SETTINGS_MANAGE -> registers view, manage, bind device (the register and device endpoints already accept it)
--      POS_SALE        -> X report view, Z report view (the till user's own reports)
--      REPORTS_VIEW    -> Z report view, daily close, view all (what the report endpoints already let a reports user read)
--    Not copied: per-user grants (user_permissions) of a legacy permission - the guards keep accepting the legacy permission.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 - V192 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('SHIFTS_CURRENT_VIEW', 'Shifts > Shift: view this register''s current shift and open the shift screen'),
  ('SHIFTS_CASH_VIEW', 'Shifts > Cash events: view the cash events of a shift'),
  ('SHIFTS_HISTORY_VIEW', 'Shifts > Shift history: view the shifts of the store'),
  ('SHIFTS_XREPORT_VIEW', 'Shifts > X report: view the X report of the current shift'),
  ('SHIFTS_ZREPORT_VIEW', 'Shifts > Z report: view the stored Z reports of closed shifts'),
  ('SHIFTS_REGISTERS_VIEW', 'Shifts > Registers and devices: view the registers and the register of this device'),
  ('SHIFTS_CURRENT_OPEN', 'Shift: open a shift on a register with an opening float'),
  ('SHIFTS_CURRENT_CLOSE', 'Shift: close your own shift (count the drawer)'),
  ('SHIFTS_CURRENT_FORCE_CLOSE', 'Shift: close another cashier''s shift or one with tickets still in progress (manager credentials and a reason)'),
  ('SHIFTS_VARIANCE_APPROVE', 'Shift: approve a counted variance or send the count back for a recount'),
  ('SHIFTS_CASH_IN', 'Cash events: record cash in or paid in'),
  ('SHIFTS_CASH_OUT', 'Cash events: record cash out or paid out (above the store limit it needs the over-limit right or a manager''s approval)'),
  ('SHIFTS_CASH_OUT_OVER_LIMIT', 'Cash events: pay cash out above the store limit without approval, and approve another user''s'),
  ('SHIFTS_CASH_OPEN_DRAWER', 'Cash events: open the cash drawer without a sale'),
  ('SHIFTS_REPORTS_VIEW_ALL', 'Reports: view the X and Z reports of every cashier and shift (others see their own)'),
  ('SHIFTS_ZREPORT_DAILY_CLOSE', 'Z report: open the store daily close'),
  ('SHIFTS_REGISTERS_MANAGE', 'Registers: create and edit a register'),
  ('SHIFTS_REGISTERS_BIND_DEVICE', 'Registers: bind a device to a register or unbind it');

-- 1) Roles that hold a legacy permission get the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
JOIN (
      SELECT 'SHIFT_OPEN' AS old_name, 'SHIFTS_CURRENT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_OPEN' AS old_name, 'SHIFTS_CURRENT_OPEN' AS new_name
      UNION ALL SELECT 'SHIFT_CLOSE' AS old_name, 'SHIFTS_CURRENT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_CLOSE' AS old_name, 'SHIFTS_CURRENT_CLOSE' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_VIEW' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_IN' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_OUT' AS new_name
      UNION ALL SELECT 'CASH_EVENT' AS old_name, 'SHIFTS_CASH_OPEN_DRAWER' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_HISTORY_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_XREPORT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_ZREPORT_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REGISTERS_VIEW' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_OPEN' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_CLOSE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CURRENT_FORCE_CLOSE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_VARIANCE_APPROVE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_IN' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_OUT' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_OUT_OVER_LIMIT' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_CASH_OPEN_DRAWER' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REPORTS_VIEW_ALL' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_ZREPORT_DAILY_CLOSE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REGISTERS_MANAGE' AS new_name
      UNION ALL SELECT 'SHIFT_MANAGE' AS old_name, 'SHIFTS_REGISTERS_BIND_DEVICE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SHIFTS_REGISTERS_VIEW' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SHIFTS_REGISTERS_MANAGE' AS new_name
      UNION ALL SELECT 'SETTINGS_MANAGE' AS old_name, 'SHIFTS_REGISTERS_BIND_DEVICE' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'SHIFTS_XREPORT_VIEW' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'SHIFTS_ZREPORT_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'SHIFTS_ZREPORT_VIEW' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'SHIFTS_ZREPORT_DAILY_CLOSE' AS new_name
      UNION ALL SELECT 'REPORTS_VIEW' AS old_name, 'SHIFTS_REPORTS_VIEW_ALL' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) OWNER holds every new permission.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
                 'SHIFTS_CURRENT_VIEW', 'SHIFTS_CASH_VIEW', 'SHIFTS_HISTORY_VIEW',
                 'SHIFTS_XREPORT_VIEW', 'SHIFTS_ZREPORT_VIEW', 'SHIFTS_REGISTERS_VIEW',
                 'SHIFTS_CURRENT_OPEN', 'SHIFTS_CURRENT_CLOSE', 'SHIFTS_CURRENT_FORCE_CLOSE',
                 'SHIFTS_VARIANCE_APPROVE', 'SHIFTS_CASH_IN', 'SHIFTS_CASH_OUT',
                 'SHIFTS_CASH_OUT_OVER_LIMIT', 'SHIFTS_CASH_OPEN_DRAWER', 'SHIFTS_REPORTS_VIEW_ALL',
                 'SHIFTS_ZREPORT_DAILY_CLOSE', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
