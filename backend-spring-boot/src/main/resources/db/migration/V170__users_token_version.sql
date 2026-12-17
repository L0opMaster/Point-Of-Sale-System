-- V170: token_version lets the server reject a user's existing tokens at once (user disabled, password changed or reset).
-- A token carries the version it was issued with; a mismatch on any request means 401. Tokens issued before this release
-- carry no version and are treated as version 0, so they keep working until the user's version is first bumped.
ALTER TABLE users ADD COLUMN token_version INT NOT NULL DEFAULT 0;
