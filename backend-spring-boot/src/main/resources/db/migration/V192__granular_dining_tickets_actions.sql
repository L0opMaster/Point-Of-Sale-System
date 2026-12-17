-- V192: RBAC refactor, Dining & Tickets - the 3-level permissions: parent menu -> screen (_VIEW) -> sensitive actions.
-- (Authorities are PERM_DINING_*; the table stores the name without the PERM_ prefix.)
--  * 4 screen permissions (DINING_TABLES_VIEW, DINING_RESERVATIONS_VIEW, DINING_TICKETS_VIEW, DINING_KITCHEN_VIEW) and 17 action
--    permissions are added. The parent "Dining & Tickets" menu is not a stored permission.
--  * ADDITIVE and idempotent (INSERT IGNORE on the unique name, NOT EXISTS on every grant): nothing is renamed, removed or narrowed. The
--    legacy permissions (RESERVATION_*, TABLE_MANAGE, PRODUCT_MANAGE, DINING_SESSION_*, HELD_TICKET_RELEASE, VOID_SALE, KITCHEN_OPERATE,
--    POS_SALE) stay and keep working; no controller, guard or Flutter screen reads the new names yet.
--  * Every role that holds a legacy permission is granted the new permissions that go with it, so existing roles keep the access they have:
--      RESERVATION_VIEW      -> reservations view
--      RESERVATION_MANAGE    -> reservations create, arrive (arrive / seat / complete), cancel (cancel / no-show)
--      TABLE_MANAGE          -> every DINING_TABLES_* permission (view + 5 actions)
--      PRODUCT_MANAGE        -> every DINING_TABLES_* permission too: the table endpoints are guarded by PRODUCT_MANAGE today
--                               (so any role holding it, custom roles included, gets the table permissions)
--      DINING_SESSION_VIEW   -> tickets view
--      DINING_SESSION_MANAGE -> tickets move, tickets close session
--      HELD_TICKET_RELEASE   -> tickets release
--      VOID_SALE             -> tickets void
--      KITCHEN_OPERATE       -> kitchen operate, cancel, deliver
--      POS_SALE              -> tickets view, kitchen view, kitchen send (every kitchen / waiter endpoint is POS_SALE today)
--    Not copied: per-user grants (user_permissions) of a legacy permission - the guards keep accepting the legacy permission.
--  * DINING_TICKETS_SPLIT_MERGE is mapped from nothing (no screen uses it): MANAGER and OWNER hold it by default.
--  * OWNER holds every new permission (explicit rows, as V186 / V189 / V190 / V191 do; the application also treats OWNER as holding all of them).

INSERT IGNORE INTO permissions (name, description) VALUES
  ('DINING_TABLES_VIEW', 'Dining > Tables: view the table list, QR screen and the floor plan'),
  ('DINING_RESERVATIONS_VIEW', 'Dining > Reservations: view table reservations'),
  ('DINING_TICKETS_VIEW', 'Dining > Held tickets: view held / open tickets and the table bills (dining sessions)'),
  ('DINING_KITCHEN_VIEW', 'Dining > Kitchen: view kitchen tickets and their status'),
  ('DINING_TABLES_EDIT', 'Tables: add and edit a table, switch tables active / inactive'),
  ('DINING_TABLES_DELETE', 'Tables: delete tables (one or in bulk)'),
  ('DINING_TABLES_QR', 'Tables: show, print and share the QR code of a table'),
  ('DINING_TABLES_QR_REGENERATE', 'Tables: regenerate the QR code of a table (the printed code stops working)'),
  ('DINING_TABLES_ASSIGN_STORE', 'Tables: put a table, ticket or reservation that has no store into a store (Needs a store)'),
  ('DINING_RESERVATIONS_CREATE', 'Reservations: create a reservation'),
  ('DINING_RESERVATIONS_ARRIVE', 'Reservations: mark a guest arrived, seat them and complete the reservation'),
  ('DINING_RESERVATIONS_CANCEL', 'Reservations: cancel a reservation or mark it a no-show'),
  ('DINING_TICKETS_RELEASE', 'Held tickets: release a stuck in-progress ticket back to held'),
  ('DINING_TICKETS_VOID', 'Held tickets: delete (void) a ticket that was sent to the kitchen or paid on, and approve the void of another user'),
  ('DINING_TICKETS_MOVE', 'Held tickets: move a ticket or a whole table bill to another table, assign a ticket'),
  ('DINING_TICKETS_SPLIT_MERGE', 'Held tickets: split a ticket into several or merge tickets - MANAGER and OWNER only by default'),
  ('DINING_TICKETS_CLOSE_SESSION', 'Held tickets: close the dining session of a table (clear the table)'),
  ('DINING_KITCHEN_SEND', 'Kitchen: send an order to the kitchen, accept or reject a waiter / QR order'),
  ('DINING_KITCHEN_OPERATE', 'Kitchen: start cooking and finish (bump) a kitchen ticket'),
  ('DINING_KITCHEN_CANCEL', 'Kitchen: cancel a kitchen ticket'),
  ('DINING_KITCHEN_DELIVER', 'Kitchen: mark a finished ticket as received by the customer (waiter)');

-- 1) Roles that hold a legacy permission get the new permissions that go with it.
INSERT INTO role_permissions (role_id, permission_id)
SELECT DISTINCT rp.role_id, np.id
FROM role_permissions rp
JOIN permissions op ON op.id = rp.permission_id
JOIN (
      SELECT 'RESERVATION_VIEW' AS old_name, 'DINING_RESERVATIONS_VIEW' AS new_name
      UNION ALL SELECT 'RESERVATION_MANAGE' AS old_name, 'DINING_RESERVATIONS_CREATE' AS new_name
      UNION ALL SELECT 'RESERVATION_MANAGE' AS old_name, 'DINING_RESERVATIONS_ARRIVE' AS new_name
      UNION ALL SELECT 'RESERVATION_MANAGE' AS old_name, 'DINING_RESERVATIONS_CANCEL' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_VIEW' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_EDIT' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_DELETE' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_QR' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_QR_REGENERATE' AS new_name
      UNION ALL SELECT 'TABLE_MANAGE' AS old_name, 'DINING_TABLES_ASSIGN_STORE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_VIEW' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_EDIT' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_DELETE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_QR' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_QR_REGENERATE' AS new_name
      UNION ALL SELECT 'PRODUCT_MANAGE' AS old_name, 'DINING_TABLES_ASSIGN_STORE' AS new_name
      UNION ALL SELECT 'DINING_SESSION_VIEW' AS old_name, 'DINING_TICKETS_VIEW' AS new_name
      UNION ALL SELECT 'DINING_SESSION_MANAGE' AS old_name, 'DINING_TICKETS_MOVE' AS new_name
      UNION ALL SELECT 'DINING_SESSION_MANAGE' AS old_name, 'DINING_TICKETS_CLOSE_SESSION' AS new_name
      UNION ALL SELECT 'HELD_TICKET_RELEASE' AS old_name, 'DINING_TICKETS_RELEASE' AS new_name
      UNION ALL SELECT 'VOID_SALE' AS old_name, 'DINING_TICKETS_VOID' AS new_name
      UNION ALL SELECT 'KITCHEN_OPERATE' AS old_name, 'DINING_KITCHEN_OPERATE' AS new_name
      UNION ALL SELECT 'KITCHEN_OPERATE' AS old_name, 'DINING_KITCHEN_CANCEL' AS new_name
      UNION ALL SELECT 'KITCHEN_OPERATE' AS old_name, 'DINING_KITCHEN_DELIVER' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'DINING_TICKETS_VIEW' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'DINING_KITCHEN_VIEW' AS new_name
      UNION ALL SELECT 'POS_SALE' AS old_name, 'DINING_KITCHEN_SEND' AS new_name
      ) m ON m.old_name = op.name
JOIN permissions np ON np.name = m.new_name
WHERE NOT EXISTS (SELECT 1 FROM role_permissions x WHERE x.role_id = rp.role_id AND x.permission_id = np.id);

-- 2) The split / merge permission goes to MANAGER and OWNER directly (nothing legacy maps to it).
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name IN ('MANAGER', 'OWNER')
  AND p.name = 'DINING_TICKETS_SPLIT_MERGE'
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);

-- 3) OWNER holds every new permission.
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p
WHERE r.name = 'OWNER'
  AND p.name IN (
                 'DINING_TABLES_VIEW', 'DINING_RESERVATIONS_VIEW', 'DINING_TICKETS_VIEW',
                 'DINING_KITCHEN_VIEW', 'DINING_TABLES_EDIT', 'DINING_TABLES_DELETE',
                 'DINING_TABLES_QR', 'DINING_TABLES_QR_REGENERATE', 'DINING_TABLES_ASSIGN_STORE',
                 'DINING_RESERVATIONS_CREATE', 'DINING_RESERVATIONS_ARRIVE', 'DINING_RESERVATIONS_CANCEL',
                 'DINING_TICKETS_RELEASE', 'DINING_TICKETS_VOID', 'DINING_TICKETS_MOVE',
                 'DINING_TICKETS_SPLIT_MERGE', 'DINING_TICKETS_CLOSE_SESSION', 'DINING_KITCHEN_SEND',
                 'DINING_KITCHEN_OPERATE', 'DINING_KITCHEN_CANCEL', 'DINING_KITCHEN_DELIVER'
  )
  AND NOT EXISTS (SELECT 1 FROM role_permissions rp WHERE rp.role_id = r.id AND rp.permission_id = p.id);
