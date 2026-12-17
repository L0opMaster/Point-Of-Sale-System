-- V171: the account V95 created (system.admin@kaknnea.local) ships with a password that is written in the repository.
-- If its stored hash is STILL the seed hash, the password was never changed: disable the account and end any session it holds.
-- Nothing is printed. An owner re-enables it (PUT /api/users/{id}/status) after setting a new password. If the password was
-- changed (the hash differs), or the account does not exist, this changes nothing. The comparison is on the stored bcrypt hash.
UPDATE users
SET active = 0, token_version = token_version + 1
WHERE email = 'system.admin@kaknnea.local'
  AND password_hash = '$2a$10$wSr0RBFuDlX17/BqATEoseZLW.j74GsTVj7KV19HK.tyiPBCymlP.';
