CREATE DATABASE IF NOT EXISTS stride CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE stride;

CREATE TABLE IF NOT EXISTS accounts (
    id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    apple_sub VARCHAR(255) COLLATE utf8mb4_bin UNIQUE NOT NULL,
    encrypted_refresh_token TEXT NOT NULL,
    archive_json MEDIUMTEXT NULL,
    deleting BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS sessions (
    token_hash BINARY(32) PRIMARY KEY,
    account_id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    expires_at DATETIME NOT NULL,
    INDEX sessions_account (account_id),
    INDEX sessions_expiry (expires_at),
    CONSTRAINT sessions_account_fk FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS auth_challenges (
    nonce_hash BINARY(32) PRIMARY KEY,
    expires_at DATETIME NOT NULL,
    INDEX challenge_expiry (expires_at)
) ENGINE=InnoDB;
