-- ============================================================================================================================
-- OPTIONAL, MANUAL, ONE-TIME: grant every ACTIVE user a membership of the ONE store, for a single-store business.
--
-- NEVER RUN AUTOMATICALLY. This file is not a Flyway migration (it is not under db/migration and no code reads it), the deploy
-- workflow does not call it, and the application never runs it. A person runs it, by hand, once, after reading
-- STORE_MEMBERSHIP_PLAN.md and the preflight check P14, and only if the business really has exactly one store.
--
-- THE GUARD: it grants NOTHING unless the table `stores` holds EXACTLY ONE row. (The stores table has no "active" column, so every
-- row counts as an active store.) With two or more stores it prints "REFUSED ... Nothing was changed" and the INSERT adds no row;
-- with no store at all it also refuses. A multi-store business assigns memberships by hand (STORE_MEMBERSHIP_PLAN.md, option A).
--
-- WHEN: after V157 has run (it creates user_stores empty) and BEFORE users resume work (before the go decision). Not before the
--       migration: the table does not exist then.
-- WHO:  a database account that may INSERT into user_stores. Take the backup first (the release plan's backup step is enough).
-- HOW:  mysql --table -u <account> -p <database> < backfill_single_store_memberships.sql
--       Repeatable: a user who already has a row (active or revoked) is skipped, so a person you revoked on purpose is never
--       re-granted. It runs in one transaction and ends with ROLLBACK. Read the result blocks, then change the last line to
--       COMMIT and run it again (or run the INSERT by hand and COMMIT). Nothing is committed by accident.
-- WHAT IT DOES NOT DO: it does not touch users, roles, devices or registers; roles still grant no store by themselves; it grants
--       nobody a second store.
-- ============================================================================================================================

START TRANSACTION;

SET @store_count := (SELECT COUNT(*) FROM stores);

-- 1. the guard, in words
SELECT @store_count AS stores,
       (SELECT COUNT(*) FROM users u WHERE u.active = 1
          AND NOT EXISTS (SELECT 1 FROM user_stores us WHERE us.user_id = u.id)) AS active_users_without_any_row,
       CASE
         WHEN @store_count = 1 THEN 'OK: exactly one store - the grant below will run'
         WHEN @store_count = 0 THEN 'REFUSED: no store exists. Nothing was changed.'
         ELSE CONCAT('REFUSED: ', @store_count, ' stores exist, so this script will not guess a store for anyone. ',
                     'Nothing was changed. Assign memberships by hand (STORE_MEMBERSHIP_PLAN.md, option A).')
       END AS guard_message;

-- 2. the grant (granted_by stays NULL: no administrator granted it; the audit trail is this script and the change record).
--    The condition @store_count = 1 is what makes it a no-op when the guard refuses.
INSERT INTO user_stores (user_id, store_id, active, granted_by, created_at)
SELECT u.id, s.id, 1, NULL, CURRENT_TIMESTAMP
FROM users u
JOIN stores s
WHERE @store_count = 1
  AND u.active = 1
  AND NOT EXISTS (SELECT 1 FROM user_stores us WHERE us.user_id = u.id AND us.store_id = s.id);

-- 3. the result inside this transaction
SELECT ROW_COUNT() AS rows_inserted,
       CASE WHEN @store_count = 1 THEN 'granted inside this transaction (not yet committed)'
            ELSE 'REFUSED: nothing was changed' END AS outcome;
SELECT COUNT(*) AS active_memberships_now,
       (SELECT COUNT(*) FROM users u WHERE u.active = 1
          AND NOT EXISTS (SELECT 1 FROM user_stores us WHERE us.user_id = u.id AND us.active = 1)) AS active_users_still_without_membership
FROM user_stores WHERE active = 1;

ROLLBACK;  -- change to COMMIT; only after you have read the results above (and only if the guard said OK)
