Config = {}
Config.Locale = 'en'
Config.AdminLogging = true
Config.AdminLogConsole = true
Config.AdminLogDB = true

Config.DiscordWebhook = GetConvar('esx_adminsystem_webhook', '')
Config.AdminLogWebhook = GetConvar('esx_adminsystem_log_webhook', '')
Config.CommandLogs = {
    ['goto'] = GetConvar('esx_adminsystem_goto_webhook', ''),
    bring = GetConvar('esx_adminsystem_bring_webhook', ''),
}

Config.TagVisibleDistance = 30.0

local AdminRanks = {
    'verify1', 'verify2', 'helper', 'supporter', 'admin', 'headadmin',
    'moderator', 'administrator', 'director', 'coordinator', 'gangmanager',
    'factionmanager', 'manager', 'perm14', 'perm15', 'perm16', 'perm17',
    'perm18', 'perm19', 'servermanager', 'generalmanager', 'founder'
}

Config.AdminGroups = AdminRanks
Config.GroupHierarchy = { 'user' }
Config.AllowedSetGroups = { 'user' }
for _, group in ipairs(AdminRanks) do
    Config.GroupHierarchy[#Config.GroupHierarchy + 1] = group
    Config.AllowedSetGroups[#Config.AllowedSetGroups + 1] = group
end

Config.OwnerIdentifiers = {}

Config.Menu = {
    ServerName = 'Persian Vice Admin',
    BanAppealUrl = 'https://discord.gg/',
    DiscordUrl = 'https://discord.gg/',
    BanIP = true,
    LogDeletionHours = 168,
    SteamWebApiKey = GetConvar('esx_adminsystem_steam_key', ''),
    NotificationSystem = 'nui',
    AnnouncementDuration = 7000,
    BanDurations = {
        { label = '1 Hour', seconds = 3600 }, { label = '6 Hours', seconds = 21600 },
        { label = '12 Hours', seconds = 43200 }, { label = '1 Day', seconds = 86400 },
        { label = '3 Days', seconds = 259200 }, { label = '7 Days', seconds = 604800 },
        { label = '14 Days', seconds = 1209600 }, { label = '30 Days', seconds = 2592000 },
        { label = 'Permanent', seconds = 0 },
    },
    AdminVehicle = { model = 'blista', plate = 'ADMIN' },
    AdminIdentifiers = {},
    PermissionOverrides = {},
    HexPermissions = {},
    CategoryWebhooks = {
        moderation = GetConvar('esx_adminsystem_moderation_webhook', ''),
        management = GetConvar('esx_adminsystem_management_webhook', ''),
        playerstate = GetConvar('esx_adminsystem_playerstate_webhook', ''),
        vehicle = GetConvar('esx_adminsystem_vehicle_webhook', ''),
        system = GetConvar('esx_adminsystem_system_webhook', ''),
        spectate = GetConvar('esx_adminsystem_spectate_webhook', ''),
    },
    PhoneNumberTable = '',
    PhoneNumberColumn = '',
    PlaytimeTable = 'users',
    PlaytimeColumn = 'playtime',
    PlayerInfoFields = {
        characterName = true, steamName = true, job = true, job2 = false, metadata_job = false,
        grade = true, group = true, position = true, cash = true, bank = true, black_money = true,
        phone = false, vehiclesOwned = true, inVehicle = true, ping = true, identifiers = true,
        playtime = false, uuid = true,
    },
    EnabledSections = {
        home = true, players = true, offline_players = true, bans = true, kick = false,
        spectate = true, logs = true, admins = true, staffchat = true, vehicles = true,
        client_executor = true, manage_resources = true,
    },
    Commands = {
        AdminPanel = { command = 'amenu', description = 'Open Admin Panel', defaultKey = 'F9', legacyKey = 'DELETE' },
        QuickMenu = { command = 'amenuquick', description = 'Open Quick Admin Menu', defaultKey = 'F10' },
    },
    Keybinds = {
        spectate_exit = 194, spectate_next = 175, spectate_prev = 174, noclip_exit = 194,
        freecam_forward = 32, freecam_backward = 33, freecam_left = 34, freecam_right = 35,
        freecam_up = 38, freecam_down = 44, freecam_speed_boost = 209,
    },
}
