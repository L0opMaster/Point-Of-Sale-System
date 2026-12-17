# Store membership plan (V157): who can use which store after the release

Prepared 2026-10-17 (Stage 12) so the owner can choose **after seeing preflight check P14**. Nothing here has been run on production. Written for: the person who runs the release window. Not a statement that the release is ready.

## 1. The problem in one paragraph

V157 creates the table `user_stores` **empty** and grants nobody. From then on a user of an *unbound* client (the Mobile app, a browser, a script) may use a store only if an **active membership** names that user and that store; roles (OWNER, MANAGER, ADMIN) grant none. A POS device **bound to a register** keeps working: its store is the register's store. Without a membership, every store-scoped call from an unbound client answers 403 `Access Denied` (when it names a store) or 400 `Store is required: send storeId (this user has no assigned store)` (when it leaves the store out). So after the migration, *every active user of the Mobile app has no store until somebody grants one.*

## 2. Timing: grants cannot happen before the migration (the release order is stop, backup, migrate, grant, start, smoke test)

The table does not exist until V157 has run, so memberships can only be created **after the migration step and before users resume work** (before the go decision, before smoke test item 11). The order is **stop → backup → migrate → grant memberships → start the app → smoke test** (`RELEASE_PLAN.md` 4.2a). Option B (a database script) fits between the migration and the start. Option A needs the API, so it comes after the start and before any client is let in. **This release uses the manual route**, so nothing starts the new backend before the grant: option B runs before `docker compose up`. (The deploy workflow, used only for later routine releases, has no grant step and no pause between its migration and deploy steps; OPEN_ITEMS A18.) The application never grants anything on its own.

What *can* be done before the deploy: run preflight check **P14**, decide the option, name the person (OPEN_ITEMS A12/A13), and prepare the list of who gets which store.

## 3. Read the preflight first (P14)

`preflight_readonly.sql` check P14 prints, per role, the number of **active users who will have no membership** (before V157 that is every active user: the table does not exist yet and nobody has a row), and `P14-total` with the number of active users and the number of stores.

- **0 active users:** nothing to do (safe). Unusual.
- **Otherwise:** memberships must be granted in the window (this plan). The verdict is REVIEW, not BLOCKER, because it cannot be fixed before V157.
- **`stores=1`:** Option B is possible. **`stores>=2`:** use Option A; Option B refuses (its guard checks for exactly one store).
- Users that only ever sign in on a **bound POS device** need nothing; they are included in the count because SQL cannot tell who uses which client. Decide who really uses Mobile/browser.

## 4. Option A: manual assignment by an administrator (any number of stores; the default recommendation)

Per user and store, as an ADMIN or OWNER user (the endpoints need no store themselves):

```
PUT    /api/users/{userId}/stores/{storeId}     grant (or re-activate); repeating it changes nothing
DELETE /api/users/{userId}/stores/{storeId}     revoke (the row is kept with active = 0)
GET    /api/users/{userId}/stores               an administrator's view, revoked rows included
GET    /api/users/me/stores                     what the signed-in user can use (the Mobile app's store gate reads this)
```

Whether either Flutter app has a screen for this was **not verified**; the API exists and is tested (`UserStoreMembershipIntegrationTest`). With the backend running, call it from a trusted shell with an admin token, one request per membership. Each grant records who granted it (`granted_by`). Use this option when the business has more than one store, when only some users should get a store, or when you want the audit trail of who granted what.

Cost: one call per (user, store). With 8 users and 1 store that is 8 calls; with 30 users and 3 stores, up to 90.

## 5. Option B: one-time backfill for a single-store setup

File: `optional/backfill_single_store_memberships.sql`. **Never run automatically**: it is not a Flyway migration, the workflow and the application do not call it. A person runs it, once, by hand.

- Guard: it inserts nothing unless `stores` holds exactly one row (the `stores` table has no "active" flag, so every row counts as an active store). With two or more stores, or none, it prints `REFUSED: ... Nothing was changed.` and adds no row, also if you switch it to COMMIT.
- Scope: every **active** user without any row for that store gets an active membership (`granted_by` NULL). Users you revoked on purpose (a row with `active = 0`) are skipped, inactive users get nothing, and nobody gets a second store.
- Safety: it runs in one transaction and ends with `ROLLBACK`; read the three result blocks (guard, rows inserted, users still without a membership), then change the last line to `COMMIT;` and run it again.
- Proved on a disposable MySQL in Stage 13 (`LOCAL_STAGE13_REPORT.md`): refuses with no store and with two stores (0 rows, also in the COMMIT variant); with one store it grants every active user, is repeatable (a second run adds nothing) and skips a revoked membership; the dry run (ROLLBACK) leaves the tables unchanged. Never run against production data by the assistant.

Use this option only when the preflight says `stores=1` and you want every active user to reach that store from every client.

Trade-off: it grants the store to *every* active user, including accounts that should not use the Mobile app. Review the list of active users (P14 by role) first, and deactivate or skip accounts you do not want.

## 6. How to verify after the grants (run after V157; read-only)

```
-- active users still without an active membership (must be 0 for the users who need one)
SELECT u.id, u.email, GROUP_CONCAT(DISTINCT r.name) AS roles
FROM users u
LEFT JOIN user_roles ur ON ur.user_id = u.id
LEFT JOIN roles r ON r.id = ur.role_id
WHERE u.active = 1
  AND NOT EXISTS (SELECT 1 FROM user_stores us WHERE us.user_id = u.id AND us.active = 1)
GROUP BY u.id, u.email;

-- memberships per store
SELECT s.id, s.name, COUNT(*) AS active_members
FROM user_stores us JOIN stores s ON s.id = us.store_id
WHERE us.active = 1 GROUP BY s.id, s.name;
```

Then the **smoke test** (RELEASE_PLAN.md section 5, item 11 and item 15): a single-store user who sends **no storeId** reaches their store; a user with no membership gets the clear 400/403.

## 7. Decision

| Situation | Choose |
|---|---|
| P14-total shows `stores=1` and the user list is clean | Option B (faster), or A if you want the audit trail |
| `stores>=2`, or only some users should have a store | Option A |
| 0 active users without a membership | nothing |

Write down who runs it, when, and the number of memberships before and after (OPEN_ITEMS A13).
