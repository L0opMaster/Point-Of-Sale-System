-- V157: User-to-store membership (P2C-3C).
--
-- A user may use a store from an UNBOUND client (e.g. the Mobile app) only when an ACTIVE row here names that user and
-- that store. A POS device bound to a register is unaffected: its trusted store is still the register's store, and
-- membership never widens it.
--
-- * No row is created here and no existing user is backfilled: until an administrator grants a store, a user has none.
--   OWNER / MANAGER / ADMIN roles do NOT imply any store.
-- * Revocation sets active = 0 (the row, and who granted it, are kept); granting again reactivates the same row, so the
--   unique (user_id, store_id) constraint is never violated.
-- * granted_by: the administrator who last granted/reactivated the membership (NULL if that user is later removed).

CREATE TABLE user_stores (
    id         BIGINT     NOT NULL AUTO_INCREMENT,
    user_id    BIGINT     NOT NULL,
    store_id   BIGINT     NOT NULL,
    active     TINYINT(1) NOT NULL DEFAULT 1,
    granted_by BIGINT     NULL,
    created_at TIMESTAMP  NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP  NULL,
    PRIMARY KEY (id),
    CONSTRAINT uk_user_stores_user_store UNIQUE (user_id, store_id),
    CONSTRAINT fk_user_stores_user       FOREIGN KEY (user_id)    REFERENCES users (id),
    CONSTRAINT fk_user_stores_store      FOREIGN KEY (store_id)   REFERENCES stores (id),
    CONSTRAINT fk_user_stores_granted_by FOREIGN KEY (granted_by) REFERENCES users (id) ON DELETE SET NULL,
    INDEX idx_user_stores_store (store_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
