AdminSystem = AdminSystem or {}
Locales = Locales or {}

local actualESX
local fallbackESX = {}

-- Functions that come from another resource (such as the ESX shared object) are
-- funcref tables with a __call metamethod, so type() reports them as 'table'.
function AdminSystem.IsCallable(value)
    if type(value) == 'function' then return true end
    if type(value) ~= 'table' then return false end
    local mt = getmetatable(value)
    return type(mt) == 'table' and type(mt.__call) == 'function'
end

local function exportESX()
    if GetResourceState('es_extended') ~= 'started' then return nil end
    local ok, object = pcall(function() return exports['es_extended']:getSharedObject() end)
    if ok and type(object) == 'table' then
        if IsDuplicityVersion() and AdminSystem.IsCallable(object.GetPlayerFromId) then return object end
        if not IsDuplicityVersion() and (AdminSystem.IsCallable(object.GetPlayerData) or AdminSystem.IsCallable(object.TriggerServerCallback)) then return object end
    end
    return nil
end

function AdminSystem.RefreshESX()
    local object = exportESX()
    if object then actualESX = object end
    if not actualESX and type(rawget(_G, 'ESX')) == 'table' and AdminSystem.IsCallable(ESX.GetPlayerFromId) and ESX ~= fallbackESX then
        actualESX = ESX
    end
    ESX = actualESX or fallbackESX
    if Framework then Framework.Name = actualESX and 'esx' or 'standalone' end
    if actualESX and AdminSystem.DiscordLogFields then actualESX.DiscordLogFields = AdminSystem.DiscordLogFields end
    return actualESX
end

function AdminSystem.GetESX()
    if not actualESX then return AdminSystem.RefreshESX() end
    return actualESX
end

function AdminSystem.HasESX()
    return AdminSystem.GetESX() ~= nil
end

function AdminSystem.IsPlayerOnline(source)
    source = tonumber(source)
    if not source or source <= 0 or type(GetPlayerName) ~= 'function' then return false end
    if GetPlayerName(source) ~= nil then return true end
    if type(GetPlayers) == 'function' then
        for _, id in ipairs(GetPlayers()) do if tonumber(id) == source then return true end end
    end
    return false
end

function AdminSystem.GetStableIdentifiers(source)
    local result = {}
    if not tonumber(source) or tonumber(source) <= 0 or type(GetPlayerIdentifiers) ~= 'function' then return result end
    local identifiers = GetPlayerIdentifiers(tonumber(source)) or {}
    for _, prefix in ipairs({ 'license', 'license2', 'steam', 'discord', 'fivem', 'live', 'xbl', 'hwid' }) do
        for _, id in ipairs(identifiers) do
            if type(id) == 'string' and id:match('^' .. prefix .. ':') and id:match('^[%w:_-]+$') then
                local exists = false
                for _, previous in ipairs(result) do if previous == id then exists = true; break end end
                if not exists then result[#result + 1] = id end
            end
        end
    end
    return result
end

function AdminSystem.GetNativeIdentifier(source)
    local identifiers = AdminSystem.GetStableIdentifiers(source)
    return identifiers[1]
end

function AdminSystem.NotifyPlayer(source, message)
    source = tonumber(source)
    if not IsDuplicityVersion() then
        TriggerEvent('esx_adminsystem:menu:notification', 'info', message)
        return
    end
    if not source or source <= 0 then return end
    if AdminSystem.HasESX() then
        TriggerClientEvent('esx:showNotification', source, message)
    elseif Config.Menu and Config.Menu.NotificationSystem == 'ox_lib' then
        TriggerClientEvent('ox_lib:notify', source, { type = 'info', description = message })
    else
        TriggerClientEvent('esx_adminsystem:menu:notification', source, 'info', message)
    end
end

function AdminSystem.GetNativePlayer(source)
    source = tonumber(source)
    if not AdminSystem.IsPlayerOnline(source) then return nil end
    local player = { source = source, identifier = AdminSystem.GetNativeIdentifier(source), name = GetPlayerName(source) or 'Unknown', inventory = {}, loadout = {} }
    function player.getName() return GetPlayerName(source) or player.name end
    function player.getIdentifier() return player.identifier end
    function player.getGroup() return AdminSystem.GetPlayerGroup(source) end
    function player.setGroup(group) return AdminSystem.SetPlayerGroup(source, group) end
    function player.getCoords()
        local ped = GetPlayerPed(source)
        if ped and ped ~= 0 then return GetEntityCoords(ped) end
    end
    function player.setCoords(coords)
        if not coords or coords.x == nil or coords.y == nil or coords.z == nil then return end
        local ped = GetPlayerPed(source)
        if ped and ped ~= 0 and type(SetEntityCoords) == 'function' then
            SetEntityCoords(ped, coords.x, coords.y, coords.z, false, false, false, false)
        end
        TriggerClientEvent('esx_adminsystem:menu:teleportTo', source, coords)
    end
    function player.getJob() return { name = 'unemployed', label = 'Unemployed', grade = 0, grade_label = '0' } end
    function player.getAccounts() return {} end
    function player.getInventory() return player.inventory end
    function player.getLoadout() return player.loadout end
    function player.showNotification(message) AdminSystem.NotifyPlayer(source, message) end
    function player.triggerEvent(name, ...)
        if name == 'esx:showNotification' then return player.showNotification(...) end
        if name == 'esx:killPlayer' then name = 'esx_adminsystem:menu:kill' end
        if name == 'esx:freezePlayer' then
            local action = ...
            name = action == 'unfreeze' and 'esx_adminsystem:menu:unfreeze' or 'esx_adminsystem:menu:freeze'
            return TriggerClientEvent(name, source)
        end
        if name == 'esx:tpm' then name = 'esx_adminsystem:teleportToWaypoint' end
        return TriggerClientEvent(name, source, ...)
    end
    function player.kick(reason) DropPlayer(source, reason) end
    function player.addInventoryItem(name, count, metadata)
        if Config.Menu and Config.Menu.InventorySystem == 'ox_inventory' then return exports.ox_inventory:AddItem(source, name, count, metadata) end
        if Config.Menu and Config.Menu.InventorySystem == 'qs-inventory' then return exports['qs-inventory']:AddItem(source, name, count) end
        if Config.Menu and Config.Menu.InventorySystem == 'core_inventory' then return exports.core_inventory:addItem(source, name, count) end
        return false
    end
    function player.addWeapon(name, ammo) TriggerClientEvent('esx_adminsystem:giveWeapon', source, name, ammo) end
    function player.removeWeapon(name) TriggerClientEvent('esx_adminsystem:removeWeapon', source, name) end
    return player
end

function AdminSystem.GetPlayer(source)
    source = tonumber(source)
    if not source or source <= 0 then return nil end
    local object = AdminSystem.GetESX()
    if object and AdminSystem.IsCallable(object.GetPlayerFromId) then
        return object.GetPlayerFromId(source)
    end
    return AdminSystem.GetNativePlayer(source)
end

function AdminSystem.GetPlayerIds()
    local ids = {}
    if type(GetPlayers) == 'function' then
        for _, id in ipairs(GetPlayers()) do
            id = tonumber(id)
            if id and id > 0 then ids[#ids + 1] = id end
        end
    end
    return ids
end

fallbackESX.GetPlayerFromId = AdminSystem.GetNativePlayer
fallbackESX.GetPlayers = AdminSystem.GetPlayerIds
function fallbackESX.GetExtendedPlayers()
    local players = {}
    for _, id in ipairs(AdminSystem.GetPlayerIds()) do
        local player = AdminSystem.GetNativePlayer(id)
        if player then players[#players + 1] = player end
    end
    return players
end
function fallbackESX.RegisterServerCallback() end
function fallbackESX.GetPlayerData() return {} end
function fallbackESX.ShowNotification(message) AdminSystem.NotifyPlayer(GetPlayerServerId and GetPlayerServerId(PlayerId()) or 0, message) end
function fallbackESX.TriggerServerCallback() end
function fallbackESX.DoesJobExist() return false end
function fallbackESX.GetJobs() return {} end
function fallbackESX.GetItems()
    if GetResourceState('ox_inventory') == 'started' then
        local ok, items = pcall(function() return exports.ox_inventory:Items() end)
        if ok and type(items) == 'table' then return items end
    end
    return {}
end
function fallbackESX.GetItem(name)
    local items = fallbackESX.GetItems()
    return items[name]
end
function fallbackESX.RefreshJobs() end
function fallbackESX.DiscordLogFields(...)
    if AdminSystem.DiscordLogFields then return AdminSystem.DiscordLogFields(...) end
end
fallbackESX.Game = {}
function fallbackESX.Game.GetVehicleProperties(vehicle)
    if lib and lib.getVehicleProperties then return lib.getVehicleProperties(vehicle) end
end

if type(Translate) ~= 'function' then
function Translate(key, ...)
    local language = Config and Config.Locale or 'en'
    local strings = Locales[language] or Locales.en or {}
    local text = strings[key] or (Locales.en and Locales.en[key]) or key
    if select('#', ...) == 0 then return text end
    local ok, formatted = pcall(string.format, text, ...)
    return ok and formatted or text
end
end

if type(TranslateCap) ~= 'function' then
function TranslateCap(key, ...)
    local text = Translate(key, ...)
    return (text:gsub('^%l', string.upper))
end
end

if type(locale) ~= 'function' then
    local menuStrings
    function locale(key, ...)
        if not menuStrings then
            local raw = type(LoadResourceFile) == 'function' and LoadResourceFile(GetCurrentResourceName(), 'locales/en.json')
            local ok, decoded = pcall(json.decode, raw or '{}')
            menuStrings = ok and type(decoded) == 'table' and decoded or {}
        end
        local text = menuStrings[key] or key
        if select('#', ...) == 0 then return text end
        local ok, formatted = pcall(string.format, text, ...)
        return ok and formatted or text
    end
end

AdminSystem.RefreshESX()
AddEventHandler('onResourceStart', function(resource)
    if resource == 'es_extended' then AdminSystem.RefreshESX() end
end)
AddEventHandler('onResourceStop', function(resource)
    if resource == 'es_extended' then
        actualESX = nil
        ESX = fallbackESX
        if Framework then Framework.Name = 'standalone' end
    end
end)
