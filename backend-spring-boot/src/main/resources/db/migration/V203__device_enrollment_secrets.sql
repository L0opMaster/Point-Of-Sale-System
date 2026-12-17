-- V203: device enrollment secrets (Master Plan phase J: terminal id spoofing).
--
-- A terminal id is client-declared: anyone who learns one (from a screen, a log, a lost phone) could sign in "as" that device and inherit
-- its register and store. Now a device can be ENROLLED: a manager issues a one-time enrollment code (POST /api/devices/enrollment-codes),
-- the device exchanges it for a long random secret (POST /api/auth/device-enrollment) and keeps the secret in its secure storage. The
-- server keeps only a SHA-256 hash of it (devices.secret_hash), and from then on a sign-in with that terminal id must present the secret
-- (X-Device-Secret). A new enrollment of the same device replaces the secret (a reinstalled POS).
--
-- Codes are kept as hashes too, with who issued them, for 15 minutes, and can be used once.
ALTER TABLE devices
    ADD COLUMN secret_hash CHAR(64) NULL AFTER active,
    ADD COLUMN secret_issued_at DATETIME(6) NULL AFTER secret_hash;

CREATE TABLE device_enrollment_codes (
    id                 BIGINT AUTO_INCREMENT PRIMARY KEY,
    code_hash          CHAR(64)    NOT NULL,
    issued_by_user_id  BIGINT      NULL,
    created_at         DATETIME(6) NOT NULL,
    expires_at         DATETIME(6) NOT NULL,
    used_at            DATETIME(6) NULL,
    used_terminal_id   VARCHAR(80) NULL,
    CONSTRAINT uk_device_enrollment_codes_hash UNIQUE (code_hash),
    CONSTRAINT fk_device_enrollment_codes_issuer FOREIGN KEY (issued_by_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
