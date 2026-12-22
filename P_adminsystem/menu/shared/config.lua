Config.Menu = Config.Menu or {}
local menu = Config.Menu
local function default(key, value)
    if menu[key] == nil then menu[key] = value end
end

default('ServerName', 'Persian Vice Admin')
default('BanAppealUrl', 'https://discord.gg/')
default('DiscordUrl', 'https://discord.gg/')
default('BanIP', true)
default('LogDeletionHours', 168)
default('SteamWebApiKey', '')
default('NotificationSystem', 'nui')
default('AnnouncementDuration', 7000)
default('AdminVehicle', { model = 'blista', plate = 'ADMIN' })
default('AdminIdentifiers', {})
default('PermissionOverrides', {})
default('HexPermissions', {})
default('CategoryWebhooks', {})
default('PhoneNumberTable', '')
default('PhoneNumberColumn', '')
default('PropertiesTable', 'owned_properties')
default('PropertiesOwnerColumn', 'owner')
default('PlaytimeTable', 'users')
default('PlaytimeColumn', 'playtime')
default('PlayerInfoFields', {
    characterName = true, steamName = true, job = true, job2 = false, metadata_job = false,
    grade = true, group = true, position = true, cash = true, bank = true, black_money = true,
    phone = false, vehiclesOwned = true, inVehicle = true, ping = true, identifiers = true,
    playtime = false, uuid = true,
})
default('EnabledSections', {
    home = true, players = true, offline_players = true, bans = true, kick = false,
    spectate = true, logs = true, admins = true, staffchat = true, vehicles = true,
    client_executor = true, manage_resources = true,
})
default('BanDurations', {
    { label = '1 Hour', seconds = 3600 }, { label = '6 Hours', seconds = 21600 },
    { label = '12 Hours', seconds = 43200 }, { label = '1 Day', seconds = 86400 },
    { label = '3 Days', seconds = 259200 }, { label = '7 Days', seconds = 604800 },
    { label = '14 Days', seconds = 1209600 }, { label = '30 Days', seconds = 2592000 },
    { label = 'Permanent', seconds = 0 },
})
default('Commands', {
    AdminPanel = { command = 'amenu', description = 'Open Admin Panel', defaultKey = 'F9', legacyKey = 'DELETE' },
    QuickMenu = { command = 'amenuquick', description = 'Open Quick Admin Menu', defaultKey = 'F10' },
})
default('Keybinds', {
    spectate_exit = 194, spectate_next = 175, spectate_prev = 174, noclip_exit = 194,
    freecam_forward = 32, freecam_backward = 33, freecam_left = 34, freecam_right = 35,
    freecam_up = 38, freecam_down = 44, freecam_speed_boost = 209,
})
default('StaffChatColors', {
    verify1 = '#95A5A6', verify2 = '#7F8C8D', helper = '#2ECC71', supporter = '#1ABC9C',
    admin = '#3498DB', headadmin = '#2980B9', moderator = '#9B59B6', administrator = '#8E44AD',
    director = '#E67E22', coordinator = '#F39C12', gangmanager = '#D35400', factionmanager = '#C0392B',
    manager = '#E74C3C', perm14 = '#34495E', perm15 = '#2C3E50', perm16 = '#7F8C8D',
    perm17 = '#95A5A6', perm18 = '#16A085', perm19 = '#27AE60', servermanager = '#F1C40F',
    generalmanager = '#D4AF37', founder = '#FFD700',
})

default('AdminDutyCheck', nil)
default('GetPlayerUUID', function(source)
    local player = Framework.GetPlayer(source)
    if not player then return '' end
    return player.identifier or (player.getIdentifier and player.getIdentifier()) or ''
end)

menu.AdminGroups = {}
menu.GroupRanks = {}
for _, group in ipairs(Config.GroupHierarchy or {}) do
    local name = AdminSystem.NormalizeGroup(group)
    local rank = AdminSystem.GetGroupRank(name)
    if rank and name ~= 'user' then menu.AdminGroups[name] = true end
    if rank then menu.GroupRanks[name] = rank end
end
for alias, canonical in pairs(AdminSystem.GroupAliases) do
    if menu.GroupRanks[canonical] then menu.GroupRanks[alias] = menu.GroupRanks[canonical] end
    if menu.AdminGroups[canonical] then menu.AdminGroups[alias] = true end
end

local permissionTiers = {
    { 'verify1', { staff_chat = true } },
    { 'helper', {
        noclip = true, goto_player = true, bring = true, freeze = true, spectate = true,
        kick = true, warn = true, send_dm = true, heal = true, revive = true, kill = true,
        teleport = true, spawn_vehicle = true, fix_vehicle = true, view_inventory = true, view_logs = true,
    } },
    { 'admin', { ban = true, send_announcement = true, offline_players = true, screenshot = true } },
    { 'headadmin', { clear_inventory = true } },
    { 'administrator', { give_item = true, remove_item = true } },
    { 'manager', {
        set_job = true, set_money = true, remove_money = true, manage_vehicles = true,
        delete_all_vehicles = true, offline_set_job = true, offline_set_money = true,
        offline_remove_money = true, offline_give_item = true, offline_remove_item = true,
        offline_give_vehicle = true, offline_set_position = true, view_ip = true,
    } },
    { 'founder', { set_group = true, offline_set_group = true, client_executor = true, manage_resources = true } },
}

menu.Permissions = {}
for _, group in ipairs(Config.GroupHierarchy or {}) do
    local name = AdminSystem.NormalizeGroup(group)
    local rank = AdminSystem.GetGroupRank(name)
    if rank and rank > 1 then
        local permissions = {}
        for _, tier in ipairs(permissionTiers) do
            local tierRank = AdminSystem.GetGroupRank(tier[1])
            if tierRank and rank >= tierRank then
                for permission, value in pairs(tier[2]) do permissions[permission] = value end
            end
        end
        menu.Permissions[name] = permissions
    end
end
for alias, canonical in pairs(AdminSystem.GroupAliases) do
    if menu.Permissions[canonical] then menu.Permissions[alias] = menu.Permissions[canonical] end
end

function AdminSystem.GetMenuPermissions(group, identifiers)
    local canonical = AdminSystem.ResolveGroup(group)
    local permissions = {}
    if not AdminSystem.IsStaffGroup(canonical) then return permissions end
    for key, value in pairs(menu.Permissions[canonical] or {}) do permissions[key] = value end
    for _, key in ipairs({ canonical, AdminSystem.NormalizeGroup(group) }) do
        local overrides = (menu.PermissionOverrides or {})[key]
        if type(overrides) == 'table' then
            for permission, value in pairs(overrides) do permissions[permission] = value == true end
        end
    end
    if menu.HexPermissions then
        for _, identifier in ipairs(identifiers or {}) do
            local overrides = menu.HexPermissions[identifier]
            if type(overrides) == 'table' then
                for permission, value in pairs(overrides) do permissions[permission] = value == true end
            end
        end
    end
    if (permissions.set_group or permissions.offline_set_group) and Config.OwnerIdentifiers and #Config.OwnerIdentifiers > 0 then
        if not AdminSystem.IsOwnerIdentifier(identifiers) then
            permissions.set_group, permissions.offline_set_group = false, false
        end
    end
    return permissions
end
