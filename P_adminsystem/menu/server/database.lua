AdminSystem.MenuDB = AdminSystem.MenuDB or {}
local ready = false
local waiting = {}

function AdminSystem.MenuDB.Ready(callback)
    if ready then callback() else waiting[#waiting + 1] = callback end
end

local function query(sql)
    local ok, result = pcall(function() return MySQL.query.await(sql) end)
    if not ok then print(('[esx_adminsystem] Database migration failed: %s'):format(tostring(result))) end
    return ok and result or nil
end

local function column(tableName, columnName)
    local rows = query(("SHOW COLUMNS FROM `%s` LIKE '%s'"):format(tableName, columnName))
    return rows and rows[1] or nil
end

local function addColumn(tableName, columnName, definition)
    if not column(tableName, columnName) then
        query(('ALTER TABLE `%s` ADD COLUMN `%s` %s'):format(tableName, columnName, definition))
    end
end

local function index(tableName, indexName, columns)
    local rows = query(("SHOW INDEX FROM `%s` WHERE Key_name = '%s'"):format(tableName, indexName))
    if rows and #rows == 0 then
        query(('CREATE INDEX `%s` ON `%s` (%s)'):format(indexName, tableName, columns))
    end
end

local function migrateUnixColumn(name, tempName, nullable)
    local info = column('admin_bans', name)
    if not info then
        addColumn('admin_bans', name, nullable and 'BIGINT NULL DEFAULT NULL' or 'BIGINT NOT NULL DEFAULT 0')
        return
    end
    local dataType = tostring(info.Type or ''):lower()
    if dataType:find('bigint', 1, true) then return end
    if dataType:find('int', 1, true) then
        query(('ALTER TABLE `admin_bans` MODIFY `%s` %s'):format(name, nullable and 'BIGINT NULL DEFAULT NULL' or 'BIGINT NOT NULL DEFAULT 0'))
        return
    end
    addColumn('admin_bans', tempName, 'BIGINT NULL DEFAULT NULL')
    local value = ('CASE WHEN `%s` IS NULL OR CAST(`%s` AS CHAR) IN (\'\', \'0\', \'0000-00-00 00:00:00\') THEN %s '
        .. 'WHEN CAST(`%s` AS CHAR) REGEXP \'^[0-9]+$\' THEN CASE WHEN CAST(`%s` AS UNSIGNED) > 4102444800 '
        .. 'THEN FLOOR(CAST(`%s` AS UNSIGNED) / 1000) ELSE CAST(`%s` AS UNSIGNED) END '
        .. 'ELSE UNIX_TIMESTAMP(`%s`) END'):format(name, name, nullable and 'NULL' or '0', name, name, name, name, name)
    query(('UPDATE `admin_bans` SET `%s` = %s'):format(tempName, value))
    query(('ALTER TABLE `admin_bans` DROP COLUMN `%s`'):format(name))
    query(('ALTER TABLE `admin_bans` CHANGE COLUMN `%s` `%s` %s'):format(tempName, name, nullable and 'BIGINT NULL DEFAULT NULL' or 'BIGINT NOT NULL DEFAULT 0'))
end

MySQL.ready(function()
    query([[CREATE TABLE IF NOT EXISTS `admin_bans` (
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
    )]])
    query([[CREATE TABLE IF NOT EXISTS `admin_logs` (
        `id` INT AUTO_INCREMENT PRIMARY KEY,
        `admin` VARCHAR(255) NOT NULL,
        `admin_name` VARCHAR(255) DEFAULT 'Unknown',
        `action` VARCHAR(100) NOT NULL,
        `category` VARCHAR(50) NOT NULL,
        `details` TEXT,
        `target` VARCHAR(255) DEFAULT NULL,
        `target_name` VARCHAR(255) DEFAULT NULL,
        `timestamp` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    )]])
    query([[CREATE TABLE IF NOT EXISTS `admin_warnings` (
        `id` INT AUTO_INCREMENT PRIMARY KEY,
        `target_identifier` VARCHAR(255) NOT NULL,
        `target_name` VARCHAR(255) DEFAULT NULL,
        `admin_name` VARCHAR(255) DEFAULT NULL,
        `reason` TEXT NOT NULL,
        `timestamp` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    )]])
    query([[CREATE TABLE IF NOT EXISTS `admin_duty_sessions` (
        `id` INT AUTO_INCREMENT PRIMARY KEY,
        `identifier` VARCHAR(255) NOT NULL,
        `admin_name` VARCHAR(255) DEFAULT 'Unknown',
        `admin_group` VARCHAR(50) DEFAULT 'admin',
        `start_time` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `end_time` TIMESTAMP NULL DEFAULT NULL,
        `duration_minutes` INT DEFAULT 0
    )]])
    addColumn('admin_bans', 'esx_identifier', 'VARCHAR(255) DEFAULT NULL')
    addColumn('admin_bans', 'tokens', 'TEXT DEFAULT NULL')
    addColumn('admin_bans', 'ip', 'VARCHAR(50) DEFAULT NULL')
    addColumn('admin_bans', 'hwid', 'VARCHAR(255) DEFAULT NULL')
    addColumn('admin_bans', 'unbanned_by', 'VARCHAR(255) DEFAULT NULL')
    addColumn('admin_bans', 'unban_date', 'BIGINT DEFAULT NULL')
    migrateUnixColumn('expire', 'expire_unix', false)
    migrateUnixColumn('unban_date', 'unban_date_unix', true)
    query("UPDATE `admin_bans` SET `unbanned_by` = NULL WHERE `unbanned_by` = ''")
    local warningIdentifier = column('admin_warnings', 'target_identifier')
    if warningIdentifier and tostring(warningIdentifier.Type or ''):match('varchar%((%d+)%)') then
        local size = tonumber(tostring(warningIdentifier.Type):match('varchar%((%d+)%)'))
        if size and size < 255 then query('ALTER TABLE `admin_warnings` MODIFY `target_identifier` VARCHAR(255) NOT NULL') end
    end
    index('admin_bans', 'idx_admin_bans_identifier', '`identifier`')
    index('admin_bans', 'idx_admin_bans_esx_identifier', '`esx_identifier`')
    index('admin_logs', 'idx_admin_logs_timestamp', '`timestamp`')
    index('admin_warnings', 'idx_admin_warnings_identifier', '`target_identifier`')
    index('admin_duty_sessions', 'idx_admin_duty_identifier', '`identifier`')
    ready = true
    for _, callback in ipairs(waiting) do callback() end
    waiting = {}
    print('[esx_adminsystem] Menu database verified/updated.')
end)
