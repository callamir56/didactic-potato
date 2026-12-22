CREATE TABLE IF NOT EXISTS `admin_bans` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `identifier` VARCHAR(255) NOT NULL,
    `esx_identifier` VARCHAR(255) DEFAULT NULL,
    `name` VARCHAR(255) DEFAULT 'Unknown',
    `banner` VARCHAR(255) NOT NULL,
    `banner_name` VARCHAR(255) DEFAULT 'Console',
    `reason` TEXT NOT NULL,
    `expire` BIGINT NOT NULL DEFAULT 0,
    `tokens` TEXT DEFAULT NULL,
    `ip` VARCHAR(50) DEFAULT NULL,
    `hwid` VARCHAR(255) DEFAULT NULL,
    `unbanned_by` VARCHAR(255) DEFAULT NULL,
    `unban_date` BIGINT DEFAULT NULL,
    `timestamp` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS `admin_logs` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `admin` VARCHAR(255) NOT NULL,
    `admin_name` VARCHAR(255) DEFAULT 'Unknown',
    `action` VARCHAR(100) NOT NULL,
    `category` VARCHAR(50) NOT NULL,
    `details` TEXT,
    `target` VARCHAR(255) DEFAULT NULL,
    `target_name` VARCHAR(255) DEFAULT NULL,
    `timestamp` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS `admin_warnings` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `target_identifier` VARCHAR(255) NOT NULL,
    `target_name` VARCHAR(255) DEFAULT NULL,
    `admin_name` VARCHAR(255) DEFAULT NULL,
    `reason` TEXT NOT NULL,
    `timestamp` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS `admin_duty_sessions` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `identifier` VARCHAR(255) NOT NULL,
    `admin_name` VARCHAR(255) DEFAULT 'Unknown',
    `admin_group` VARCHAR(50) DEFAULT 'admin',
    `start_time` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `end_time` TIMESTAMP NULL DEFAULT NULL,
    `duration_minutes` INT DEFAULT 0
);

CREATE TABLE IF NOT EXISTS `admin_reports` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `player_id` INT NOT NULL,
    `player_name` VARCHAR(255) NOT NULL,
    `player_identifier` VARCHAR(255) NOT NULL,
    `category` VARCHAR(100) NOT NULL,
    `title` VARCHAR(255) NOT NULL,
    `description` TEXT NOT NULL,
    `status` VARCHAR(50) NOT NULL DEFAULT 'open',
    `assigned_admin` VARCHAR(255) DEFAULT NULL,
    `assigned_admin_name` VARCHAR(255) DEFAULT NULL,
    `close_reason` TEXT DEFAULT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `closed_at` TIMESTAMP NULL DEFAULT NULL
);

CREATE TABLE IF NOT EXISTS `admin_report_messages` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `report_id` INT NOT NULL,
    `sender_id` INT NOT NULL,
    `sender_name` VARCHAR(255) NOT NULL,
    `sender_type` VARCHAR(20) NOT NULL DEFAULT 'player',
    `message` TEXT NOT NULL,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (`report_id`) REFERENCES `admin_reports`(`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `prp_admin_logs` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    `category` VARCHAR(32) DEFAULT NULL,
    `title` VARCHAR(64) DEFAULT NULL,
    `message` TEXT DEFAULT NULL,
    `admin_name` VARCHAR(64) DEFAULT NULL,
    `admin_rank` VARCHAR(32) DEFAULT NULL,
    `admin_identifier` VARCHAR(64) DEFAULT NULL,
    `admin_src` INT UNSIGNED DEFAULT NULL,
    `target_name` VARCHAR(64) DEFAULT NULL,
    `target_steam` VARCHAR(64) DEFAULT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    KEY `idx_category` (`category`),
    KEY `idx_created` (`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
