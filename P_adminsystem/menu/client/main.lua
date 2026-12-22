lib.locale(Config.Locale)
local quickMenuOpen = false
local adminPanelOpen = false
local isSpectating = false
local spectateTarget = nil
local spectateOrigCoords = nil
local spectateOrigBucket = nil
local function IsAdmin(group)
    group = group or lib.callback.await('esx_adminsystem:menu:getMyGroup', false)
    return AdminSystem.CanAccessMenu(group)
end
local function GetAdminGroup()
    return lib.callback.await('esx_adminsystem:menu:getMyGroup', false)
end
local function SendNUI(action, payload)
    local adminData = action == 'openAdminPanel' or action == 'openQuickMenu' or action:sub(1, 3) == 'set'
        or action == 'receiveAllJobs' or action == 'receiveAnalytics' or action == 'receiveScreenshot'
        or action == 'addStaffMessage' or action == 'addConsoleLog'
    if adminData and not AdminSystem.CanClientAccessMenu() then return end
    SendNUIMessage({ action = action, payload = payload })
end

local function CanOpenMenu()
    local group = GetAdminGroup()
    if not IsAdmin(group) then
        AdminSystem.SetClientMenuAccess(false)
        if AdminSystem.IsStaffGroup(group) then
            TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('menu_rank_required'))
        end
        return false
    end
    local allowed = lib.callback.await('esx_adminsystem:menu:checkDuty', false) == true
    AdminSystem.SetClientMenuAccess(allowed)
    if not allowed then TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('not_on_duty')) end
    return allowed
end

local function CloseAdminMenus()
    local wasOpen = adminPanelOpen or quickMenuOpen
    adminPanelOpen, quickMenuOpen = false, false
    SendNUI('closeAdminPanel')
    SendNUI('closeQuickMenu')
    SendNUI('clearAdminData')
    if wasOpen then SetNuiFocus(false, false) end
end

local nativeRegisterNUICallback = RegisterNUICallback
local publicNui = { closeQuickMenu = true, closeAdminPanel = true, closeWarnModal = true, closeDMReceiveModal = true, closeAnnouncementReceiveModal = true, checkDuty = true }
local function RegisterNUICallback(name, handler)
    return nativeRegisterNUICallback(name, function(data, cb)
        if not publicNui[name] and not AdminSystem.CanClientAccessMenu() then
            if cb then cb({}) end
            return
        end
        return handler(data or {}, cb)
    end)
end
local uiLocales = {}
CreateThread(function()
    local jsonStr = LoadResourceFile(GetCurrentResourceName(), 'locales/' .. (Config.Locale or 'en') .. '.json')
    if not jsonStr and Config.Locale ~= 'en' then jsonStr = LoadResourceFile(GetCurrentResourceName(), 'locales/en.json') end
    if jsonStr then
        local ok, parsed = pcall(json.decode, jsonStr)
        if ok and type(parsed) == 'table' then uiLocales = parsed end
    end
end)
local function UpdatePlayerList()
    local players = lib.callback.await('esx_adminsystem:menu:getPlayers', false)
    SendNUI('setPlayers', players)
end
RegisterCommand(Config.Menu.Commands.QuickMenu.command, function()
    if quickMenuOpen then
        quickMenuOpen = false
        SendNUI('closeQuickMenu')
        SetNuiFocus(false, false)
        return
    end
    if not CanOpenMenu() then return end
    quickMenuOpen = true
    adminPanelOpen = false
    SendNUI('closeAdminPanel')
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if not quickMenuOpen or not AdminSystem.CanClientAccessMenu() then return end
    SendNUI('setMyPermissions', perms)
    SendNUI('setEnabledSections', Config.Menu.EnabledSections)
    SendNUI('setBanDurations', Config.Menu.BanDurations)
    SendNUI('setLocales', uiLocales)
    SendNUI('setServerName', Config.Menu.ServerName)
    UpdatePlayerList()
    if not quickMenuOpen then return end
    if not AdminSystem.CanClientAccessMenu() or not lib.callback.await('esx_adminsystem:menu:checkDuty', false) then
        AdminSystem.SetClientMenuAccess(false)
        CloseAdminMenus()
        return
    end
    SendNUI('openQuickMenu')
    SetNuiFocus(true, true)
end, false)
RegisterKeyMapping(Config.Menu.Commands.QuickMenu.command, Config.Menu.Commands.QuickMenu.description, 'keyboard', Config.Menu.Commands.QuickMenu.defaultKey)
RegisterCommand('tr_adminmenu_quick', function() ExecuteCommand(Config.Menu.Commands.QuickMenu.command) end, false)
local function toggleAdminPanel()
    if adminPanelOpen then
        adminPanelOpen = false
        SendNUI('closeAdminPanel')
        SetNuiFocus(false, false)
        return
    end
    if not CanOpenMenu() then return end
    adminPanelOpen = true
    quickMenuOpen = false
    SendNUI('closeQuickMenu')
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if not adminPanelOpen or not AdminSystem.CanClientAccessMenu() then return end
    SendNUI('setMyPermissions', perms)
    SendNUI('setEnabledSections', Config.Menu.EnabledSections)
    SendNUI('setBanDurations', Config.Menu.BanDurations)
    SendNUI('setLocales', uiLocales)
    SendNUI('setServerName', Config.Menu.ServerName)
    SendNUI('setMyName', GetPlayerName(PlayerId()))
    SendNUI('setMyGroup', GetAdminGroup())
    SendNUI('setMyId', GetPlayerServerId(PlayerId()))
    local avatar = lib.callback.await('esx_adminsystem:menu:getMyAvatar', false)
    if not adminPanelOpen or not AdminSystem.CanClientAccessMenu() then return end
    SendNUI('setMyAvatar', avatar)
    UpdatePlayerList()
    if not adminPanelOpen then return end
    if not AdminSystem.CanClientAccessMenu() or not lib.callback.await('esx_adminsystem:menu:checkDuty', false) then
        AdminSystem.SetClientMenuAccess(false)
        CloseAdminMenus()
        return
    end
    SendNUI('openAdminPanel')
    SetNuiFocus(true, true)
end
RegisterCommand(Config.Menu.Commands.AdminPanel.command, toggleAdminPanel, false)
if Config.Menu.Commands.AdminPanel.legacyKey and Config.Menu.Commands.AdminPanel.legacyKey ~= '' then
    RegisterKeyMapping(Config.Menu.Commands.AdminPanel.command, Config.Menu.Commands.AdminPanel.description, 'keyboard', Config.Menu.Commands.AdminPanel.legacyKey)
end
RegisterCommand('amenu_f9', toggleAdminPanel, false)
RegisterKeyMapping('amenu_f9', Config.Menu.Commands.AdminPanel.description .. ' (F9)', 'keyboard', Config.Menu.Commands.AdminPanel.defaultKey)
RegisterCommand('adminmenu', toggleAdminPanel, false)
RegisterNUICallback('closeQuickMenu', function(_, cb)
    quickMenuOpen = false
    SetNuiFocus(false, false)
    cb({})
end)
RegisterNUICallback('closeAdminPanel', function(_, cb)
    adminPanelOpen = false
    SetNuiFocus(false, false)
    cb({})
end)
RegisterNUICallback('closeWarnModal', function(_, cb)
    SetNuiFocus(false, false)
    cb({})
end)
RegisterNUICallback('getAllJobs', function(_, cb)
    local jobs = lib.callback.await('esx_adminsystem:menu:getAllJobs', false)
    SendNUI('receiveAllJobs', jobs)
    cb({})
end)
RegisterNUICallback('getAnalytics', function(_, cb)
    local data = lib.callback.await('esx_adminsystem:menu:getAnalytics', false)
    SendNUI('receiveAnalytics', data)
    cb({})
end)
RegisterNUICallback('closeDMReceiveModal', function(_, cb)
    SetNuiFocus(false, false)
    cb({})
end)
RegisterNUICallback('closeAnnouncementReceiveModal', function(_, cb)
    SetNuiFocus(false, false)
    cb({})
end)
RegisterNUICallback('quickAction', function(data, cb)
    local action = data.action
    local targetId = tonumber(data.targetId)
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if not AdminSystem.CanClientAccessMenu() then return cb({}) end
    if action == 'noclip' and perms.noclip then
        TriggerEvent('esx_adminsystem:menu:toggleNoclip')
    elseif action == 'goto' and targetId then
        TriggerServerEvent('esx_adminsystem:menu:goto', targetId)
    elseif action == 'bring' and targetId then
        TriggerServerEvent('esx_adminsystem:menu:bring', targetId)
    elseif action == 'spawnvehicle' and perms.spawn_vehicle then
        SpawnAdminVehicle()
    elseif action == 'dv' and perms.manage_vehicles then
        DeleteCurrentVehicle()
    elseif action == 'fix' and perms.fix_vehicle then
        FixCurrentVehicle()
    elseif action == 'heal' and targetId then
        TriggerServerEvent('esx_adminsystem:menu:heal', targetId)
    elseif action == 'revive' and targetId then
        TriggerServerEvent('esx_adminsystem:menu:revive', targetId)
    elseif action == 'kill' and targetId then
        TriggerServerEvent('esx_adminsystem:menu:kill', targetId)
    elseif action == 'kick' and targetId then
        TriggerServerEvent('esx_adminsystem:menu:kick', targetId, data.reason or 'Kicked via Quick Actions')
    elseif action == 'tpm' and perms.teleport then
        local waypoint = GetFirstBlipInfoId(8)
        if DoesBlipExist(waypoint) then
            local coords = GetBlipInfoIdCoord(waypoint)
            local found, z = false, 0.0
            for i = 1, 1000 do
                SetEntityCoordsNoOffset(PlayerPedId(), coords.x, coords.y, i * 1.0, false, false, false)
                Wait(5)
                found, z = GetGroundZFor_3dCoord(coords.x, coords.y, i * 1.0, false)
                if found then break end
            end
            if found then
                SetEntityCoordsNoOffset(PlayerPedId(), coords.x, coords.y, z + 1.0, false, false, false)
            else
                SetEntityCoordsNoOffset(PlayerPedId(), coords.x, coords.y, 300.0, false, false, false)
            end
        else
            TriggerEvent('esx_adminsystem:menu:notification', 'error', 'No waypoint set')
        end
    end
    cb({})
end)
RegisterNUICallback('sendAnnouncement', function(data, cb)
    local msg = data.text or data.message
    if msg then TriggerServerEvent('esx_adminsystem:menu:announce', msg) end
    cb({})
end)
RegisterNUICallback('adminAction', function(data, cb)
    local action = data.action
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if not AdminSystem.CanClientAccessMenu() then return cb({}) end
    if action == 'dvall' and perms.delete_all_vehicles then
        TriggerServerEvent('esx_adminsystem:menu:dvall')
    elseif action == 'noclip' and perms.noclip then
        TriggerEvent('esx_adminsystem:menu:toggleNoclip')
    elseif action == 'spawnvehicle' and perms.spawn_vehicle then
        SpawnAdminVehicle()
    elseif action == 'dv' and perms.manage_vehicles then
        DeleteCurrentVehicle()
    elseif action == 'fix' and perms.fix_vehicle then
        FixCurrentVehicle()
    elseif action == 'stopspectate' then
        StopSpectate()
    end
    cb({})
end)
RegisterNUICallback('playerAction', function(data, cb)
    local action = data.action
    local targetId = tonumber(data.targetId)
    if not targetId then cb({}) return end
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if action == 'goto' then TriggerServerEvent('esx_adminsystem:menu:goto', targetId)
    elseif action == 'bring' then TriggerServerEvent('esx_adminsystem:menu:bring', targetId)
    elseif action == 'spectate' and perms.spectate then StartSpectate(targetId)
    elseif action == 'heal' then TriggerServerEvent('esx_adminsystem:menu:heal', targetId)
    elseif action == 'revive' then TriggerServerEvent('esx_adminsystem:menu:revive', targetId)
    elseif action == 'kill' then TriggerServerEvent('esx_adminsystem:menu:kill', targetId)
    elseif action == 'freeze' then TriggerServerEvent('esx_adminsystem:menu:freeze', targetId)
    elseif action == 'unfreeze' then TriggerServerEvent('esx_adminsystem:menu:unfreeze', targetId)
    elseif action == 'clearinventory' then TriggerServerEvent('esx_adminsystem:menu:clearInventory', targetId)
    elseif action == 'clearweapons' then TriggerServerEvent('esx_adminsystem:menu:clearWeapons', targetId)
    elseif action == 'setjob' then TriggerServerEvent('esx_adminsystem:menu:setJob', targetId, data.job, data.grade)
    elseif action == 'setgroup' then TriggerServerEvent('esx_adminsystem:menu:setGroup', targetId, data.group)
    elseif action == 'setmoney' then TriggerServerEvent('esx_adminsystem:menu:setMoney', targetId, data.moneyType, data.amount)
    elseif action == 'removemoney' then TriggerServerEvent('esx_adminsystem:menu:removeMoney', targetId, data.moneyType, data.amount)
    elseif action == 'giveitem' then TriggerServerEvent('esx_adminsystem:menu:giveItem', targetId, data.itemName, data.itemCount)
    elseif action == 'removeitem' then TriggerServerEvent('esx_adminsystem:menu:removeItem', targetId, data.itemName, data.itemCount)
    elseif action == 'senddm' then TriggerServerEvent('esx_adminsystem:menu:sendDM', targetId, data.message)
    end
    cb({})
end)
RegisterNUICallback('takeScreenshot', function(data, cb)
    local targetId = tonumber(data.targetId)
    if not targetId then cb({}); return end
    TriggerServerEvent('esx_adminsystem:menu:requestScreenshot', targetId)
    cb({})
end)
RegisterNetEvent('esx_adminsystem:menu:captureScreenshot')
AddEventHandler('esx_adminsystem:menu:captureScreenshot', function(requesterId)
    local resource = GetResourceState('screencapture') == 'started' and 'screencapture' or (GetResourceState('screenshot-basic') == 'started' and 'screenshot-basic')
    if not resource then
        TriggerServerEvent('esx_adminsystem:menu:returnScreenshot', requesterId, nil)
        return
    end
    local ok = pcall(function()
        exports[resource]:requestScreenshot({ encoding = 'webp' }, function(data)
            TriggerServerEvent('esx_adminsystem:menu:returnScreenshot', requesterId, data)
        end)
    end)
    if not ok then TriggerServerEvent('esx_adminsystem:menu:returnScreenshot', requesterId, nil) end
end)
RegisterNetEvent('esx_adminsystem:menu:receiveScreenshot')
AddEventHandler('esx_adminsystem:menu:receiveScreenshot', function(data)
    SendNUI('receiveScreenshot', data)
end)
RegisterNUICallback('getOfflinePlayers', function(_, cb)
    local players = lib.callback.await('esx_adminsystem:menu:getOfflinePlayers', false)
    SendNUI('setOfflinePlayers', players)
    cb({})
end)
RegisterNUICallback('getOfflinePlayerData', function(data, cb)
    local playerData = lib.callback.await('esx_adminsystem:menu:getOfflinePlayerData', false, data.identifier)
    SendNUI('setSelectedOfflinePlayer', playerData)
    cb({})
end)
RegisterNUICallback('offlinePlayerAction', function(data, cb)
    local action = data.action
    local identifier = data.identifier
    if not identifier then cb({}) return end
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if action == 'setjob' and perms.offline_set_job then TriggerServerEvent('esx_adminsystem:menu:offlineSetJob', identifier, data.job, data.grade)
    elseif action == 'setgroup' and perms.offline_set_group then TriggerServerEvent('esx_adminsystem:menu:offlineSetGroup', identifier, data.group)
    elseif action == 'setmoney' and perms.offline_set_money then TriggerServerEvent('esx_adminsystem:menu:offlineSetMoney', identifier, data.moneyType, data.amount)
    elseif action == 'removemoney' and perms.offline_remove_money then TriggerServerEvent('esx_adminsystem:menu:offlineRemoveMoney', identifier, data.moneyType, data.amount)
    elseif action == 'giveitem' and perms.offline_give_item then TriggerServerEvent('esx_adminsystem:menu:offlineGiveItem', identifier, data.itemName, data.amount)
    elseif action == 'removeitem' and perms.offline_remove_item then TriggerServerEvent('esx_adminsystem:menu:offlineRemoveItem', identifier, data.item, data.count)
    elseif action == 'spawnvehicle' and perms.offline_give_vehicle then TriggerServerEvent('esx_adminsystem:menu:offlineSpawnVehicle', identifier, data.model, data.plate)
    elseif action == 'setpos' and perms.offline_set_position then TriggerServerEvent('esx_adminsystem:menu:offlineSetPos', identifier, data.coords)
    end
    cb({})
end)
RegisterNUICallback('offlineWarn', function(data, cb)
    local identifier = data.identifier
    local reason = data.reason
    if not identifier or not reason then cb({}) return end
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if perms.warn then TriggerServerEvent('esx_adminsystem:menu:offlineWarn', identifier, reason) end
    cb({})
end)
RegisterNUICallback('offlineBan', function(data, cb)
    local identifier = data.identifier
    local reason = data.reason
    local duration = data.duration
    if not identifier or not reason or not duration then cb({}) return end
    local perms = lib.callback.await('esx_adminsystem:menu:getMyPermissions', false) or {}
    if perms.ban then TriggerServerEvent('esx_adminsystem:menu:offlineBan', identifier, reason, duration) end
    cb({})
end)
RegisterNUICallback('getAdminPos', function(_, cb)
    local coords = GetEntityCoords(PlayerPedId())
    cb({ x = coords.x, y = coords.y, z = coords.z })
end)
RegisterNUICallback('getPlayers', function(_, cb)
    UpdatePlayerList()
    cb({})
end)
RegisterNUICallback('getPlayerData', function(data, cb)
    local playerData = lib.callback.await('esx_adminsystem:menu:getPlayerData', false, data.id)
    SendNUI('setSelectedPlayer', playerData)
    if playerData and data.withMugshot then
        SendNUI('setSelectedPlayerMugshot', nil)
        TriggerServerEvent('esx_adminsystem:menu:requestAppearance', data.id)
    end
    cb({})
end)
RegisterNUICallback('getPlayerInventory', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:getPlayerInventory', data.id)
    cb({})
end)
RegisterNUICallback('getPlayerBans', function(data, cb)
    local bans = lib.callback.await('esx_adminsystem:menu:getPlayerBans', false, data.targetId)
    SendNUI('setPlayerBans', bans)
    cb({})
end)
RegisterNUICallback('banPlayer', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:ban', data.targetId, data.duration, data.reason)
    cb({})
end)
RegisterNUICallback('kickPlayer', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:kick', data.targetId, data.reason)
    cb({})
end)
RegisterNUICallback('unbanPlayer', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:unban', data.banId)
    cb({})
end)
RegisterNUICallback('sendStaffChat', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:staffChat', data.text)
    cb({})
end)
RegisterNUICallback('warnPlayer', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:warn', data.targetId, data.reason)
    cb({})
end)
RegisterNUICallback('getWarnings', function(data, cb)
    local warns = lib.callback.await('esx_adminsystem:menu:getWarnings', false, data.targetId)
    SendNUI('setPlayerWarnings', warns)
    cb({})
end)
RegisterNUICallback('getLogs', function(_, cb)
    local logs = lib.callback.await('esx_adminsystem:menu:getLogs', false)
    SendNUI('setLogs', logs)
    cb({})
end)
RegisterNUICallback('getBans', function(_, cb)
    local bans = lib.callback.await('esx_adminsystem:menu:getBans', false)
    SendNUI('setBans', bans)
    cb({})
end)
RegisterNUICallback('getOnlineAdmins', function(_, cb)
    local admins = lib.callback.await('esx_adminsystem:menu:getOnlineAdmins', false)
    SendNUI('setOnlineAdmins', admins)
    cb({})
end)
RegisterNUICallback('getAllItems', function(data, cb)
    local items = lib.callback.await('esx_adminsystem:menu:getAllItems', false)
    SendNUI('setAllItems', items)
    cb({})
end)
RegisterNUICallback('getVehicles', function(_, cb)
    local vehicles = lib.callback.await('esx_adminsystem:menu:getVehicles', false)
    SendNUI('setVehicles', vehicles)
    cb({})
end)
RegisterNUICallback('removeVehicle', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:removeVehicle', data.plate)
    cb({})
end)
RegisterNUICallback('changePlate', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:changePlate', data.oldPlate, data.newPlate)
    cb({})
end)
RegisterNUICallback('getJobStats', function(_, cb)
    local stats = lib.callback.await('esx_adminsystem:menu:getJobStats', false)
    SendNUI('setJobStats', stats)
    cb({})
end)
RegisterNUICallback('getTopPlayers', function(_, cb)
    local data = lib.callback.await('esx_adminsystem:menu:getTopPlayers', false)
    SendNUI('setTopPlayers', data)
    cb({})
end)
RegisterNUICallback('getWeeklyStats', function(_, cb)
    local stats = lib.callback.await('esx_adminsystem:menu:getWeeklyStats', false)
    SendNUI('setWeeklyStats', stats)
    cb({})
end)
RegisterNUICallback('addVehicle', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:addVehicle', data.playerId, data.model, data.plate)
    cb({})
end)
function SpawnAdminVehicle()
    if not AdminSystem.CanClientAccessMenu() then return end
    local model = Config.Menu.AdminVehicle.model
    local plate = Config.Menu.AdminVehicle.plate
    Framework.SpawnVehicle(model, GetEntityCoords(PlayerPedId()), GetEntityHeading(PlayerPedId()), function(vehicle)
        if not AdminSystem.CanClientAccessMenu() then
            if vehicle and DoesEntityExist(vehicle) then DeleteVehicle(vehicle) end
            return
        end
        if vehicle then
            SetPedIntoVehicle(PlayerPedId(), vehicle, -1)
            SetVehicleNumberPlateText(vehicle, plate)
            SetEntityAsMissionEntity(vehicle, true, true)
            SetVehicleOnGroundProperly(vehicle)
            TriggerServerEvent('esx_adminsystem:menu:log', 'spawn', 'vehicle', 'Spawned admin vehicle: ' .. model)
        end
    end)
end
function DeleteCurrentVehicle()
    if not AdminSystem.CanClientAccessMenu() then return end
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 then
        local coords = GetEntityCoords(ped)
        vehicle = GetClosestVehicle(coords.x, coords.y, coords.z, 5.0, 0, 70)
    end
    if vehicle ~= 0 then
        SetEntityAsMissionEntity(vehicle, true, true)
        DeleteVehicle(vehicle)
        TriggerServerEvent('esx_adminsystem:menu:log', 'delete', 'vehicle', 'Deleted vehicle')
    end
end
function FixCurrentVehicle()
    if not AdminSystem.CanClientAccessMenu() then return end
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle ~= 0 then
        SetVehicleFixed(vehicle)
        SetVehicleEngineHealth(vehicle, 1000.0)
        SetVehicleBodyHealth(vehicle, 1000.0)
        SetVehiclePetrolTankHealth(vehicle, 1000.0)
        SetVehicleDirtLevel(vehicle, 0.0)
        TriggerServerEvent('esx_adminsystem:menu:log', 'fix', 'vehicle', 'Fixed vehicle')
    end
end
local function GetOnlinePlayerIds()
    local ids = {}
    for _, playerId in ipairs(GetActivePlayers()) do
        local sId = GetPlayerServerId(playerId)
        if sId and sId > 0 then ids[#ids+1] = sId end
    end
    table.sort(ids)
    return ids
end
local function RunSpectateLoop(targetServerId)
    Citizen.CreateThread(function()
        while isSpectating and spectateTarget == targetServerId do
            Citizen.Wait(500)
            local playerIdx = GetPlayerFromServerId(targetServerId)
            if playerIdx ~= -1 then
                local tPed = GetPlayerPed(playerIdx)
                if tPed > 0 then
                    local coords = GetEntityCoords(tPed)
                    SetEntityCoordsNoOffset(PlayerPedId(), coords.x, coords.y, coords.z - 15.0, false, false, false)
                else
                    TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('spectate_target_lost'))
                    StopSpectate()
                    break
                end
            else
                TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('player_left_server'))
                StopSpectate()
                break
            end
        end
    end)
end
function StartSpectate(targetId)
    if not AdminSystem.CanClientAccessMenu() then return end
    local targetServerId = tonumber(targetId)
    if not targetServerId then return end
    if targetServerId == GetPlayerServerId(PlayerId()) then
        TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('cannot_spectate_self'))
        return
    end
    local data = lib.callback.await('esx_adminsystem:menu:getCoords', false, targetServerId)
    if not AdminSystem.CanClientAccessMenu() then return end
    if not data or not data.coords then
        TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('could_not_get_coords'))
        return
    end
    local playerIdx = GetPlayerFromServerId(targetServerId)
    local targetPed = 0
    if playerIdx ~= -1 then targetPed = GetPlayerPed(playerIdx) end
    local myOrigCoords = spectateOrigCoords
    if not isSpectating then
        myOrigCoords = GetEntityCoords(PlayerPedId())
        spectateOrigBucket = lib.callback.await('esx_adminsystem:menu:getMyBucket', false)
    else
        NetworkSetInSpectatorMode(false, PlayerPedId())
        isSpectating = false
    end
    if targetPed == 0 or #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(targetPed)) > 50.0 then
        TriggerEvent('esx_adminsystem:menu:notification', 'warning', locale('teleporting_to_target'))
        spectateOrigCoords = myOrigCoords
        TriggerServerEvent('esx_adminsystem:menu:log', 'spectate', 'spectate', 'Teleporting to spectate player ID: ' .. targetServerId)
        if data and data.coords then
            local coords = data.coords
            TriggerServerEvent('esx_adminsystem:menu:setPlayerBucket', data.bucket or 0)
            SetEntityVisible(PlayerPedId(), false, false)
            SetEntityInvincible(PlayerPedId(), true)
            SetEntityCollision(PlayerPedId(), false, false)
            FreezeEntityPosition(PlayerPedId(), true)
            SetEntityCoords(PlayerPedId(), coords.x, coords.y, coords.z + 2.0, false, false, false, false)
            local timeout = 0
            while targetPed == 0 and timeout < 20 do
                Wait(250)
                local idx = GetPlayerFromServerId(targetServerId)
                if idx ~= -1 then targetPed = GetPlayerPed(idx) end
                timeout = timeout + 1
            end
            if targetPed == 0 then
                local idx = GetPlayerFromServerId(targetServerId)
                if idx ~= -1 then targetPed = GetPlayerPed(idx) end
                if targetPed == 0 then
                    TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('player_not_streamed'))
                    if spectateOrigCoords then SetEntityCoords(PlayerPedId(), spectateOrigCoords.x, spectateOrigCoords.y, spectateOrigCoords.z, false, false, false, false); spectateOrigCoords = nil end
                    if spectateOrigBucket ~= nil then TriggerServerEvent('esx_adminsystem:menu:setPlayerBucket', spectateOrigBucket); spectateOrigBucket = nil end
                    SetEntityVisible(PlayerPedId(), true, false); AdminSystem.ApplyDutyGodmode(PlayerPedId())
                    SetEntityCollision(PlayerPedId(), true, true); FreezeEntityPosition(PlayerPedId(), false)
                    TriggerServerEvent('esx_adminsystem:menu:endSpectate')
                    return
                end
            end
            TriggerEvent('esx_adminsystem:menu:notification', 'success', locale('spectating_player', targetServerId))
            isSpectating = true
            spectateTarget = targetServerId
            NetworkSetInSpectatorMode(true, targetPed)
            SendNUI('showControlsOverlay', { mode = 'spectate', targetId = targetServerId })
            TriggerServerEvent('esx_adminsystem:menu:log', 'spectate', 'spectate', 'Started spectating player ID: ' .. targetServerId)
            RunSpectateLoop(targetServerId)
        else
            TriggerEvent('esx_adminsystem:menu:notification', 'error', locale('could_not_get_coords'))
            if spectateOrigCoords then SetEntityCoordsNoOffset(PlayerPedId(), spectateOrigCoords.x, spectateOrigCoords.y, spectateOrigCoords.z, false, false, false); spectateOrigCoords = nil end
            if spectateOrigBucket ~= nil then TriggerServerEvent('esx_adminsystem:menu:setPlayerBucket', spectateOrigBucket); spectateOrigBucket = nil end
            SetEntityVisible(PlayerPedId(), true, false); AdminSystem.ApplyDutyGodmode(PlayerPedId())
            SetEntityCollision(PlayerPedId(), true, true); FreezeEntityPosition(PlayerPedId(), false)
            TriggerServerEvent('esx_adminsystem:menu:endSpectate')
        end
        return
    end
    if data.bucket ~= spectateOrigBucket then TriggerServerEvent('esx_adminsystem:menu:setPlayerBucket', data.bucket) end
    TriggerEvent('esx_adminsystem:menu:notification', 'success', locale('spectating_player', targetServerId))
    spectateOrigCoords = myOrigCoords
    isSpectating = true
    spectateTarget = targetServerId
    SetEntityVisible(PlayerPedId(), false, false); SetEntityInvincible(PlayerPedId(), true)
    SetEntityCollision(PlayerPedId(), false, false); FreezeEntityPosition(PlayerPedId(), true)
    NetworkSetInSpectatorMode(true, targetPed)
    SendNUI('showControlsOverlay', { mode = 'spectate', targetId = targetServerId })
    TriggerServerEvent('esx_adminsystem:menu:log', 'spectate', 'spectate', 'Started spectating player ID: ' .. targetServerId)
    RunSpectateLoop(targetServerId)
end
function StopSpectate()
    if not isSpectating then return end
    NetworkSetInSpectatorMode(false, PlayerPedId())
    SetEntityVisible(PlayerPedId(), true, false)
    AdminSystem.ApplyDutyGodmode(PlayerPedId())
    SetEntityCollision(PlayerPedId(), true, true)
    FreezeEntityPosition(PlayerPedId(), false)
    if spectateOrigCoords then
        SetEntityCoords(PlayerPedId(), spectateOrigCoords.x, spectateOrigCoords.y, spectateOrigCoords.z, false, false, false, false)
    end
    if spectateOrigBucket ~= nil then TriggerServerEvent('esx_adminsystem:menu:setPlayerBucket', spectateOrigBucket) end
    TriggerServerEvent('esx_adminsystem:menu:endSpectate')
    isSpectating = false
    spectateTarget = nil
    spectateOrigCoords = nil
    spectateOrigBucket = nil
    SendNUI('hideControlsOverlay', {})
    TriggerServerEvent('esx_adminsystem:menu:log', 'spectate', 'spectate', 'Stopped spectating')
end
local freecamActive = false
local freecamCam = nil
local freecamPos = nil
local freecamRot = nil
local FREECAM_SPEED = 0.5
local FREECAM_SPEED_FAST = 1.5
local FREECAM_SENSITIVITY = 3.0
RegisterNetEvent('esx_adminsystem:menu:toggleNoclip')
AddEventHandler('esx_adminsystem:menu:toggleNoclip', function()
    if not AdminSystem.IsClientOnDuty() then return end
    if freecamActive then StopFreecam() else StartFreecam() end
end)
function StartFreecam()
    if freecamActive or not AdminSystem.IsClientOnDuty() then return end
    freecamActive = true
    local ped = PlayerPedId()
    local pos = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)
    freecamPos = vector3(pos.x, pos.y, pos.z + 2.0)
    freecamRot = vector3(0.0, 0.0, heading)
    if adminPanelOpen then
        adminPanelOpen = false
        SendNUI('closeAdminPanel')
        SetNuiFocus(false, false)
    end
    if quickMenuOpen then
        quickMenuOpen = false
        SendNUI('closeQuickMenu')
        SetNuiFocus(false, false)
    end
    SendNUI('showControlsOverlay', { mode = 'noclip' })
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetLocalPlayerInvisibleLocally(true)
    freecamCam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', freecamPos.x, freecamPos.y, freecamPos.z, freecamRot.x, freecamRot.y, freecamRot.z, 70.0, false, 0)
    SetCamActive(freecamCam, true)
    RenderScriptCams(true, true, 500, true, false)
    Citizen.CreateThread(function()
        while freecamActive do
            Citizen.Wait(0)
            local ped2 = PlayerPedId()
            local mouseX = GetDisabledControlNormal(0, 1) * FREECAM_SENSITIVITY
            local mouseY = GetDisabledControlNormal(0, 2) * FREECAM_SENSITIVITY
            local newRotX = freecamRot.x - mouseY
            local newRotZ = freecamRot.z - mouseX
            if newRotX > 89.0 then newRotX = 89.0 end
            if newRotX < -89.0 then newRotX = -89.0 end
            freecamRot = vector3(newRotX, 0.0, newRotZ)
            local speed = FREECAM_SPEED
            if IsDisabledControlPressed(0, Config.Menu.Keybinds.freecam_speed_boost) then speed = FREECAM_SPEED_FAST end
            local radZ = math.rad(freecamRot.z)
            local radX = math.rad(freecamRot.x)
            local cosZ = math.cos(radZ)
            local sinZ = math.sin(radZ)
            local cosX = math.cos(radX)
            local forward = vector3(-sinZ * cosX, cosZ * cosX, math.sin(radX))
            local right = vector3(cosZ, sinZ, 0.0)
            local moveX, moveY, moveZ = 0.0, 0.0, 0.0
            if IsDisabledControlPressed(0, Config.Menu.Keybinds.freecam_forward) then moveX = moveX + forward.x * speed; moveY = moveY + forward.y * speed; moveZ = moveZ + forward.z * speed end
            if IsDisabledControlPressed(0, Config.Menu.Keybinds.freecam_backward) then moveX = moveX - forward.x * speed; moveY = moveY - forward.y * speed; moveZ = moveZ - forward.z * speed end
            if IsDisabledControlPressed(0, Config.Menu.Keybinds.freecam_left) then moveX = moveX - right.x * speed; moveY = moveY - right.y * speed end
            if IsDisabledControlPressed(0, Config.Menu.Keybinds.freecam_right) then moveX = moveX + right.x * speed; moveY = moveY + right.y * speed end
            if IsDisabledControlPressed(0, Config.Menu.Keybinds.freecam_down) then moveZ = moveZ - speed end
            if IsDisabledControlPressed(0, Config.Menu.Keybinds.freecam_up) then moveZ = moveZ + speed end
            freecamPos = vector3(freecamPos.x + moveX, freecamPos.y + moveY, freecamPos.z + moveZ)
            SetCamCoord(freecamCam, freecamPos.x, freecamPos.y, freecamPos.z)
            SetCamRot(freecamCam, freecamRot.x, freecamRot.y, freecamRot.z, 2)
            SetFocusPosAndVel(freecamPos.x, freecamPos.y, freecamPos.z, 0.0, 0.0, 0.0)
            SetEntityCoordsNoOffset(ped2, freecamPos.x, freecamPos.y, freecamPos.z, false, false, false)
            DisableAllControlActions(0)
            EnableControlAction(0, 1, true)
            EnableControlAction(0, 2, true)
            EnableControlAction(0, 245, true)
        end
    end)
end
function StopFreecam()
    if not freecamActive then return end
    freecamActive = false
    local ped = PlayerPedId()
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    SetLocalPlayerInvisibleLocally(false)
    local startX, startY, startZ = freecamPos.x, freecamPos.y, freecamPos.z
    local groundZ = startZ
    local found = false
    for attempt = 1, 3 do
        local ok, z = GetGroundZFor_3dCoord(startX, startY, startZ + 100.0, false)
        if ok then groundZ = z + 1.0; found = true; break end
        Wait(50)
    end
    if found and (startZ - groundZ) > 3.0 then
        SetEntityInvincible(ped, true)
        FreezeEntityPosition(ped, false)
        SetEntityHeading(ped, freecamRot.z)
        local dropZ = startZ
        local dropSpeed = 5.0
        while dropZ > groundZ + 2.0 do
            dropZ = dropZ - dropSpeed
            if dropZ < groundZ + 1.0 then dropZ = groundZ + 1.0 end
            SetEntityCoordsNoOffset(ped, startX, startY, dropZ, false, false, false)
            Wait(0)
        end
        SetEntityCoordsNoOffset(ped, startX, startY, groundZ, false, false, false)
        Wait(200)
        AdminSystem.ApplyDutyGodmode(ped)
    elseif found then
        SetEntityCoordsNoOffset(ped, startX, startY, groundZ, false, false, false)
        SetEntityHeading(ped, freecamRot.z)
        FreezeEntityPosition(ped, false)
        AdminSystem.ApplyDutyGodmode(ped)
    else
        SetEntityCoordsNoOffset(ped, startX, startY, startZ, false, false, false)
        SetEntityHeading(ped, freecamRot.z)
        FreezeEntityPosition(ped, false)
        AdminSystem.ApplyDutyGodmode(ped)
    end
    RenderScriptCams(false, true, 500, true, false)
    if freecamCam then DestroyCam(freecamCam, false); freecamCam = nil end
    ClearFocus()
    SendNUI('hideControlsOverlay', {})
end
local previousMenuAccess = false
RegisterNetEvent('esx_adminsystem:duty:state')
AddEventHandler('esx_adminsystem:duty:state', function(onDuty, canAccessMenu)
    local allowed = canAccessMenu == true
    if not onDuty or not allowed then
        CloseAdminMenus()
        if not onDuty or previousMenuAccess then
            if isSpectating then StopSpectate() end
            if freecamActive then StopFreecam() end
        end
    end
    previousMenuAccess = allowed
end)
Citizen.CreateThread(function()
    while true do
        Citizen.Wait(0)
        if isSpectating then
            DisableAllControlActions(0)
            EnableControlAction(0, 1, true)
            EnableControlAction(0, 2, true)
            EnableControlAction(0, 245, true)
            if IsDisabledControlJustPressed(0, Config.Menu.Keybinds.spectate_exit) then StopSpectate() end
            if IsDisabledControlJustPressed(0, Config.Menu.Keybinds.spectate_next) then
                local ids = GetOnlinePlayerIds()
                local myId = GetPlayerServerId(PlayerId())
                local nextId = nil
                for i, id in ipairs(ids) do if id > spectateTarget and id ~= myId then nextId = id; break end end
                if not nextId then for i, id in ipairs(ids) do if id ~= myId then nextId = id; break end end end
                if nextId then SendNUI('showControlsOverlay', { mode = 'spectate', targetId = nextId }); StartSpectate(nextId) end
            end
            if IsDisabledControlJustPressed(0, Config.Menu.Keybinds.spectate_prev) then
                local ids = GetOnlinePlayerIds()
                local myId = GetPlayerServerId(PlayerId())
                local prevId = nil
                for i = #ids, 1, -1 do if ids[i] < spectateTarget and ids[i] ~= myId then prevId = ids[i]; break end end
                if not prevId then for i = #ids, 1, -1 do if ids[i] ~= myId then prevId = ids[i]; break end end end
                if prevId then SendNUI('showControlsOverlay', { mode = 'spectate', targetId = prevId }); StartSpectate(prevId) end
            end
        end
        if freecamActive then
            DisableControlAction(0, Config.Menu.Keybinds.noclip_exit, true)
            if IsDisabledControlJustPressed(0, Config.Menu.Keybinds.noclip_exit) then StopFreecam() end
        end
        if not isSpectating and not freecamActive then Citizen.Wait(200) end
    end
end)
RegisterNUICallback('getAvailableGroups', function(data, cb)
    local groups = lib.callback.await('esx_adminsystem:menu:getAvailableGroups', false)
    SendNUI('setAvailableGroups', groups)
    cb({})
end)
RegisterNUICallback('getResources', function(data, cb)
    local resources = lib.callback.await('esx_adminsystem:menu:getResources', false)
    SendNUI('setResources', resources)
    cb({})
end)
RegisterNUICallback('manageResource', function(data, cb)
    TriggerServerEvent('esx_adminsystem:menu:manageResource', data.name, data.action)
    cb({})
end)
RegisterNUICallback('checkDuty', function(data, cb)
    local allowed = lib.callback.await('esx_adminsystem:menu:checkDuty', false) == true
    AdminSystem.SetClientMenuAccess(allowed)
    if not allowed then
        CloseAdminMenus()
        local group = GetAdminGroup()
        local message = AdminSystem.IsStaffGroup(group) and not IsAdmin(group) and 'menu_rank_required' or 'not_on_duty'
        TriggerEvent('esx_adminsystem:menu:notification', 'error', locale(message))
    end
    cb({})
end)
RegisterNetEvent('esx_adminsystem:menu:teleportTo')
AddEventHandler('esx_adminsystem:menu:teleportTo', function(coords)
    SetEntityCoords(PlayerPedId(), coords.x, coords.y, coords.z, false, false, false, false)
end)
RegisterNetEvent('esx_adminsystem:menu:freeze')
AddEventHandler('esx_adminsystem:menu:freeze', function() FreezeEntityPosition(PlayerPedId(), true) end)
RegisterNetEvent('esx_adminsystem:menu:unfreeze')
AddEventHandler('esx_adminsystem:menu:unfreeze', function() FreezeEntityPosition(PlayerPedId(), false) end)
RegisterNetEvent('esx_adminsystem:menu:heal')
AddEventHandler('esx_adminsystem:menu:heal', function()
    local ped = PlayerPedId()
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
end)
RegisterNetEvent('esx_adminsystem:menu:kill')
AddEventHandler('esx_adminsystem:menu:kill', function() SetEntityHealth(PlayerPedId(), 0) end)
RegisterNetEvent('esx_adminsystem:menu:revive')
AddEventHandler('esx_adminsystem:menu:revive', function()
    local ped = PlayerPedId()
    local coords = GetEntityCoords(ped)
    NetworkResurrectLocalPlayer(coords.x, coords.y, coords.z, GetEntityHeading(ped), true, false)
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    AdminSystem.ApplyDutyGodmode(ped)
    ClearPedBloodDamage(ped)
    ClearPedTasks(ped)
    if Framework.Name == 'esx' then
        TriggerEvent('esx_ambulancejob:revive')
        TriggerEvent('esx:onPlayerSpawn')
    elseif Framework.Name == 'qb' or Framework.Name == 'qbx' then
        TriggerEvent('hospital:client:Revive')
    end
end)
RegisterNetEvent('esx_adminsystem:menu:deleteAllVehicles')
AddEventHandler('esx_adminsystem:menu:deleteAllVehicles', function()
    local vehicles = GetGamePool('CVehicle')
    for _, vehicle in ipairs(vehicles) do
        if DoesEntityExist(vehicle) then SetEntityAsMissionEntity(vehicle, true, true); DeleteEntity(vehicle) end
    end
end)
RegisterNetEvent('esx_adminsystem:menu:receiveAnnouncement')
AddEventHandler('esx_adminsystem:menu:receiveAnnouncement', function(data)
    SendNUI('openAnnouncement', { text = data.message, admin = data.admin })
end)
RegisterNetEvent('esx_adminsystem:menu:staffChatMsg')
AddEventHandler('esx_adminsystem:menu:staffChatMsg', function(msg) SendNUI('addStaffMessage', msg) end)
RegisterNetEvent('esx_adminsystem:menu:receiveInventory')
AddEventHandler('esx_adminsystem:menu:receiveInventory', function(inventory) SendNUI('setSelectedPlayerInventory', inventory) end)
RegisterNetEvent('esx_adminsystem:menu:updateBans')
AddEventHandler('esx_adminsystem:menu:updateBans', function(bans) SendNUI('setBans', bans) end)
RegisterNetEvent('esx_adminsystem:menu:notification')
AddEventHandler('esx_adminsystem:menu:notification', function(type, text)
    SendNUI('createNotification', { type = type, text = text })
end)
local function ApplyAppearance(ped, appearance)
    if type(appearance.headBlend) == 'table' then
        local hb = appearance.headBlend
        SetPedHeadBlendData(ped, tonumber(hb.shapeFirst) or 0, tonumber(hb.shapeSecond) or 0, tonumber(hb.shapeThird) or 0, tonumber(hb.skinFirst) or 0, tonumber(hb.skinSecond) or 0, tonumber(hb.skinThird) or 0, tonumber(hb.shapeMix) or 0.0, tonumber(hb.skinMix) or 0.0, tonumber(hb.thirdMix) or 0.0, false)
    end
    if type(appearance.components) == 'table' then for id, data in pairs(appearance.components) do if type(data) == 'table' and tonumber(id) and tonumber(data.drawable) and tonumber(data.texture) then SetPedComponentVariation(ped, tonumber(id), tonumber(data.drawable), tonumber(data.texture), 0) end end end
    if type(appearance.props) == 'table' then for id, data in pairs(appearance.props) do if type(data) == 'table' and tonumber(id) and tonumber(data.drawable) and tonumber(data.texture) then if tonumber(data.drawable) == -1 then ClearPedProp(ped, tonumber(id)) else SetPedPropIndex(ped, tonumber(id), tonumber(data.drawable), tonumber(data.texture), true) end end end end
    if appearance.hairColor then SetPedHairColor(ped, tonumber(appearance.hairColor), tonumber(appearance.hairHighlightColor) or 0) end
    if appearance.eyeColor then SetPedEyeColor(ped, tonumber(appearance.eyeColor)) end
    if type(appearance.headOverlays) == 'table' then
        for id, data in pairs(appearance.headOverlays) do
            local val = type(data) == 'table' and tonumber(data.value)
            if val and tonumber(id) and val ~= 255 then
                SetPedHeadOverlay(ped, tonumber(id), val, tonumber(data.opacity) or 1.0)
                if data.colourType and tonumber(data.colourType) > 0 then SetPedHeadOverlayColor(ped, tonumber(id), tonumber(data.colourType), tonumber(data.firstColour) or 0, tonumber(data.secondColour) or 0) end
            end
        end
    end
end
RegisterNetEvent('esx_adminsystem:menu:getMyAppearance')
AddEventHandler('esx_adminsystem:menu:getMyAppearance', function(requesterId)
    local ped = PlayerPedId()
    local appearance = {}
    appearance.model = GetEntityModel(ped)
    appearance.components = {}
    for i = 0, 11 do appearance.components[i] = { drawable = GetPedDrawableVariation(ped, i), texture = GetPedTextureVariation(ped, i) } end
    appearance.props = {}
    for i = 0, 8 do appearance.props[i] = { drawable = GetPedPropIndex(ped, i), texture = GetPedPropTextureIndex(ped, i) } end
    pcall(function()
        local success, shapeFirst, shapeSecond, shapeThird, skinFirst, skinSecond, skinThird, shapeMix, skinMix, thirdMix = GetPedHeadBlendData(ped)
        if shapeFirst ~= nil then
            appearance.headBlend = { shapeFirst = shapeFirst or 0, shapeSecond = shapeSecond or 0, shapeThird = shapeThird or 0, skinFirst = skinFirst or 0, skinSecond = skinSecond or 0, skinThird = skinThird or 0, shapeMix = tonumber(shapeMix) or 0.0, skinMix = tonumber(skinMix) or 0.0, thirdMix = tonumber(thirdMix) or 0.0 }
        end
    end)
    appearance.hairColor = GetPedHairColor(ped)
    pcall(function() appearance.hairHighlightColor = GetPedHairHighlightColor(ped) end)
    pcall(function() appearance.eyeColor = GetPedEyeColor(ped) end)
    appearance.headOverlays = {}
    for i = 0, 12 do
        pcall(function()
            local ret, value, colourType, firstColour, secondColour, opacity = GetPedHeadOverlayData(ped, i)
            appearance.headOverlays[i] = { value = value or 255, opacity = opacity or 1.0, firstColour = firstColour or 0, secondColour = secondColour or 0, colourType = colourType or 0 }
        end)
    end
    TriggerServerEvent('esx_adminsystem:menu:returnAppearance', requesterId, appearance)
end)
RegisterNetEvent('esx_adminsystem:menu:receiveAppearance')
AddEventHandler('esx_adminsystem:menu:receiveAppearance', function(appearance)
    CreateThread(function()
        if not appearance or not appearance.model then SendNUI('setSelectedPlayerMugshot', false); return end
        local modelHash = appearance.model
        RequestModel(modelHash)
        local timeout = 0
        while not HasModelLoaded(modelHash) and timeout < 100 do Wait(50); timeout = timeout + 1 end
        if not HasModelLoaded(modelHash) then SendNUI('setSelectedPlayerMugshot', false); return end
        local myCoords = GetEntityCoords(PlayerPedId())
        local tempPed = CreatePed(26, modelHash, myCoords.x, myCoords.y, myCoords.z - 50.0, 0.0, false, false)
        SetEntityVisible(tempPed, true, false); SetEntityAlpha(tempPed, 255, false)
        FreezeEntityPosition(tempPed, true); SetEntityCollision(tempPed, false, false); SetEntityInvincible(tempPed, true)
        ApplyAppearance(tempPed, appearance)
        Wait(500)
        local handle = RegisterPedheadshotTransparent(tempPed)
        timeout = 0
        while not IsPedheadshotReady(handle) and timeout < 100 do Wait(50); timeout = timeout + 1 end
        if IsPedheadshotReady(handle) then
            local txd = GetPedheadshotTxdString(handle)
            SendNUI('setSelectedPlayerMugshot', 'https://nui-img/' .. txd .. '/' .. txd .. '?v=' .. GetGameTimer())
            UnregisterPedheadshot(handle)
        else
            UnregisterPedheadshot(handle)
            SendNUI('setSelectedPlayerMugshot', false)
        end
        DeleteEntity(tempPed)
        SetModelAsNoLongerNeeded(modelHash)
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:receiveWarn')
AddEventHandler('esx_adminsystem:menu:receiveWarn', function(reason, adminName)
    SendNUI('openWarn', { reason = reason, admin = adminName })
    SetNuiFocus(true, true)
    PlaySoundFrontend(-1, "Background_Loop", "Money_Loop_Soundset", 0)
end)
RegisterNetEvent('esx_adminsystem:menu:receiveDM')
AddEventHandler('esx_adminsystem:menu:receiveDM', function(adminName, message)
    SendNUI('openDM', { admin = adminName, message = message })
    SetNuiFocus(true, true)
    PlaySoundFrontend(-1, "DELETE", "HUD_DEATHMATCH_SOUNDSET", 1)
end)
RegisterNUICallback('executeClientCode', function(data, cb)
    local code = data.code
    if type(code) ~= 'string' or #code > 4000 then return cb({}) end
    if not lib.callback.await('esx_adminsystem:menu:canExecuteClientCode', false) or not AdminSystem.CanClientAccessMenu() then return cb({}) end
    TriggerServerEvent('esx_adminsystem:menu:log', 'execute_client', 'system', 'Executed client-side code:\n```lua\n' .. code .. '\n```')
    local output = {}
    local env = setmetatable({}, { __index = _G })
    env.print = function(...)
        local args = {...}
        local str = ''
        for i, v in ipairs(args) do str = str .. tostring(v) .. '\t' end
        table.insert(output, str)
    end
    local func, err = load(code, "ClientExecutor", "t", env)
    if func then
        local ok, result = pcall(func)
        if not ok then table.insert(output, 'Error: ' .. tostring(result))
        else
            if result ~= nil then table.insert(output, 'Result: ' .. tostring(result))
            else table.insert(output, 'Code executed successfully.') end
        end
    else table.insert(output, 'Syntax Error: ' .. tostring(err)) end
    for _, line in ipairs(output) do SendNUI('addConsoleLog', line) end
    cb({})
end)
if Framework.Name == 'esx' then
    RegisterNetEvent('esx:playerLoaded')
    AddEventHandler('esx:playerLoaded', function() TriggerServerEvent('esx_adminsystem:menu:fetchMyAvatar') end)
elseif Framework.Name == 'qb' or Framework.Name == 'qbx' then
    RegisterNetEvent('QBCore:Client:OnPlayerLoaded')
    AddEventHandler('QBCore:Client:OnPlayerLoaded', function() TriggerServerEvent('esx_adminsystem:menu:fetchMyAvatar') end)
else
    RegisterNetEvent('playerSpawned')
    AddEventHandler('playerSpawned', function() TriggerServerEvent('esx_adminsystem:menu:fetchMyAvatar') end)
end
CreateThread(function()
    Wait(2000)
    TriggerServerEvent('esx_adminsystem:menu:fetchMyAvatar')
end)
