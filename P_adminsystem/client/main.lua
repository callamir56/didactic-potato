local adminVanish = false
local PlayerData = {}
if AdminSystem.HasESX() and ESX.GetPlayerData then PlayerData = ESX.GetPlayerData() or {} end
RegisterNetEvent('esx:playerLoaded')
AddEventHandler('esx:playerLoaded', function(xPlayer)
    PlayerData = xPlayer or {}
end)

RegisterNetEvent("admin:vanish")
AddEventHandler("admin:vanish", function()
    if not AdminSystem.IsClientOnDuty() then return end
    local ped = PlayerPedId()
    local vanish = IsEntityVisible(ped)
    if vanish then
        SetEntityVisible(ped, false, false)
        ESX.ShowNotification("Character shoma ba movafaghiat ~r~Gheyb ~w~shod")
    else
        SetEntityVisible(ped, true, false)
        ESX.ShowNotification("Character shoma ba movafaghiat ~g~Zaher ~w~shod")
    end
    adminVanish = vanish
end)

RegisterNetEvent("admin:refuel")
AddEventHandler("admin:refuel", function()
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then
        local vehicle = GetVehiclePedIsIn(ped, false)
        SetVehicleFuelLevel(vehicle, 100.0)
    else
      TriggerEvent("chatMessage", "[SYSTEM]", {255, 0, 0}, "^0Shoma baraye estefade az in command bayad dakhel mashin bashid!")
    end
end)

RegisterNetEvent("admin:armorHandler")
AddEventHandler("admin:armorHandler",function(armor)
    local ped = PlayerPedId()
    SetPedArmour(ped, armor)
end)

RegisterNetEvent('esx_admin:vehRepair')
AddEventHandler('esx_admin:vehRepair', function()
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then
        local vehicle = GetVehiclePedIsIn(ped, false)
		SetVehicleFixed(vehicle)
        SetVehicleEngineHealth(vehicle, 1000.0)
        SetVehicleBodyHealth(vehicle, 1000.0)
        SetVehiclePetrolTankHealth(vehicle, 1000.0)
		SetVehicleFuelLevel(vehicle, 100.0)
		SetVehicleDirtLevel(vehicle, 0.0)
    else
        TriggerEvent("chatMessage", "[SYSTEM]", {255, 0, 0}, "^0Shoma baraye estefade az in command bayad dakhel mashin bashid!")
    end
end)

RegisterNetEvent('addDonationCar')
AddEventHandler('addDonationCar', function(newOwner, plate)
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if not vehicle or vehicle == 0 then return end
    if GetResourceState('h-vshop') ~= 'started' then
        TriggerEvent('chatMessage', '[SYSTEM]', {255, 0, 0}, '^0 Donation vehicle requires the optional h-vshop resource.')
        return
    end
    local newPlate = plate
    if not newPlate then
        if GetResourceState('esx_vehicleshop') == 'started' then
            local ok, generated = pcall(function() return exports.esx_vehicleshop:GeneratePlate() end)
            if ok then newPlate = generated end
        end
        newPlate = newPlate or GetVehicleNumberPlateText(vehicle)
    end
    if type(newPlate) ~= 'string' or newPlate == '' then return end
    if not AdminSystem.HasESX() then return end
    local vehicleProps = ESX.Game and ESX.Game.GetVehicleProperties and ESX.Game.GetVehicleProperties(vehicle)
    if not vehicleProps then return end
    vehicleProps.plate = newPlate
    SetVehicleNumberPlateText(vehicle, newPlate)
    if not ESX.TriggerServerCallback then return end
    ESX.TriggerServerCallback('h-vshop:setOwned', function(isdone)
        if isdone then
            TriggerEvent('chatMessage', '[SYSTEM]', {255, 0, 0}, '^0 car succesfully added')
        end
    end, vehicleProps, true, newOwner)
end)

AddEventHandler("onMultiplePress", function(keys)
    if keys["lshift"] and keys["e"] then
        if AdminSystem.IsClientOnDuty() then
            local WaypointHandle = GetFirstBlipInfoId(8)
            if DoesBlipExist(WaypointHandle) then
                local waypointCoords = GetBlipInfoIdCoord(WaypointHandle)

                for height = 1, 1000 do
                    SetPedCoordsKeepVehicle(PlayerPedId(), waypointCoords.x, waypointCoords.y, height + 0.0)
                    local foundGround, zPos = GetGroundZFor_3dCoord(waypointCoords.x, waypointCoords.y, height + 0.0, false)
                    if foundGround then
                        SetPedCoordsKeepVehicle(PlayerPedId(), waypointCoords.x, waypointCoords.y, height + 0.0)
                        break
                    end
                    Citizen.Wait(5)
                end

            end
        end
    end
end)

RegisterNetEvent('drp-fines:Anim')
AddEventHandler('drp-fines:Anim', function()
	RequestAnimDict('mp_common')
    while not HasAnimDictLoaded('mp_common') do
        Citizen.Wait(5)
    end
    TaskPlayAnim(PlayerPedId(), "mp_common", "givetake1_a", 8.0, -8, -1, 12, 1, 0, 0, 0)
end)

local AdminsOnline = {}
local adminGodmode = false
local menuAccess = false
local godmodePed = nil

local function setPedGodmode(ped, enabled)
    if not ped or ped == 0 then return end
    if SetEntityInvincible then SetEntityInvincible(ped, enabled) end
    if SetEntityProofs then SetEntityProofs(ped, enabled, enabled, enabled, enabled, enabled, enabled, enabled, enabled) end
end

function AdminSystem.IsClientOnDuty()
    return adminGodmode
end

function AdminSystem.CanClientAccessMenu()
    return menuAccess
end

function AdminSystem.SetClientMenuAccess(allowed)
    menuAccess = allowed == true
end

function AdminSystem.ApplyDutyGodmode(ped)
    ped = ped or PlayerPedId()
    if SetPlayerInvincible then SetPlayerInvincible(PlayerId(), adminGodmode) end
    if godmodePed and godmodePed ~= ped and DoesEntityExist(godmodePed) then setPedGodmode(godmodePed, false) end
    setPedGodmode(ped, adminGodmode)
    godmodePed = adminGodmode and ped or nil
end

RegisterNetEvent('esx_adminsystem:duty:state')
AddEventHandler('esx_adminsystem:duty:state', function(onDuty, canAccessMenu)
    adminGodmode = onDuty == true
    menuAccess = canAccessMenu == true
    if not adminGodmode then
        local id = GetPlayerServerId(PlayerId())
        if id then AdminsOnline[id] = nil end
        if adminVanish then
            SetEntityVisible(PlayerPedId(), true, false)
            adminVanish = false
        end
    end
    AdminSystem.ApplyDutyGodmode()
end)

RegisterNetEvent('esx:playerLoaded')
AddEventHandler('esx:playerLoaded', function()
    TriggerServerEvent('esx_adminsystem:duty:sync')
end)
CreateThread(function()
    Wait(1000)
    TriggerServerEvent('esx_adminsystem:duty:sync')
end)

Citizen.CreateThread(function()
    while true do
        Citizen.Wait(500)
        if adminGodmode then AdminSystem.ApplyDutyGodmode() end
    end
end)

RegisterNetEvent('admin:updateAdmins')
AddEventHandler('admin:updateAdmins', function(admins)
    AdminsOnline = type(admins) == 'table' and admins or {}
end)

local RankLabels = {
    verify1         = "VERIFY 1",
    verify2         = "VERIFY 2",
    helper          = "HELPER",
    supporter       = "SUPPORTER",
    admin           = "ADMIN",
    headadmin       = "HEAD ADMIN",
    moderator       = "MODERATOR",
    administrator   = "ADMINISTRATOR",
    director        = "DIRECTOR",
    coordinator     = "COORDINATOR",
    gangmanager     = "GANG MANAGER",
    factionmanager  = "FACTION MANAGER",
    manager         = "MANAGER",
    perm14          = "",
    perm15          = "",
    perm16          = "",
    perm17          = "",
    perm18          = "",
    perm19          = "",
    servermanager   = "SERVER MANAGER",
    generalmanager  = "GENERAL MANAGER",
    founder         = "FOUNDER",

    seniorhelper    = "SUPPORTER",
    headhelper      = "MODERATOR",
    senioradmin     = "HEAD ADMIN",
    management      = "MANAGER",
    managers        = "MANAGER",
    developer       = "ADMINISTRATOR",
    leaddeveloper   = "DIRECTOR",
    gamemaster      = "FOUNDER",
    owner           = "FOUNDER",
    coowner         = "GENERAL MANAGER",
    superadmin      = "FOUNDER"
}

local RankColors = {
    verify1         = { 149, 165, 166 },
    verify2         = { 127, 140, 141 },
    helper          = { 46, 204, 113 },
    supporter       = { 26, 188, 156 },
    admin           = { 52, 152, 219 },
    headadmin       = { 41, 128, 185 },
    moderator       = { 155, 89, 182 },
    administrator   = { 142, 68, 173 },
    director        = { 230, 126, 34 },
    coordinator     = { 243, 156, 18 },
    gangmanager     = { 211, 84, 0 },
    factionmanager  = { 192, 57, 43 },
    manager         = { 231, 76, 60 },
    perm14          = { 52, 73, 94 },
    perm15          = { 44, 62, 80 },
    perm16          = { 127, 140, 141 },
    perm17          = { 149, 165, 166 },
    perm18          = { 22, 160, 133 },
    perm19          = { 39, 174, 96 },
    servermanager   = { 241, 196, 15 },
    generalmanager  = { 212, 175, 55 },
    founder         = { 255, 215, 0 },

    seniorhelper    = { 26, 188, 156 },
    headhelper      = { 155, 89, 182 },
    senioradmin     = { 41, 128, 185 },
    managers        = { 231, 76, 60 },
    management      = { 231, 76, 60 },
    gamemaster      = { 255, 215, 0 },
    developer       = { 142, 68, 173 },
    leaddeveloper   = { 230, 126, 34 },
    coowner         = { 212, 175, 55 },
    owner           = { 255, 215, 0 },
    superadmin      = { 255, 215, 0 }
}

local MAX_DISTANCE = (Config and Config.TagVisibleDistance) or 30.0

local function MeasureText(text, scale)
    SetTextFont(4)
    SetTextScale(0.0, scale)
    BeginTextCommandGetWidth("STRING")
    AddTextComponentSubstringPlayerName(text)
    return EndTextCommandGetWidth(true)
end

local function DrawTextSegment(text, x, y, scale, r, g, b, a)

    SetTextFont(4)
    SetTextScale(0.0, scale)
    SetTextColour(0, 0, 0, math.floor(a * 0.65))
    SetTextCentre(false)
    BeginTextCommandDisplayText("STRING")
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(x + 0.0012, y - 0.0012)

    SetTextFont(4)
    SetTextScale(0.0, scale)
    SetTextColour(r, g, b, a)
    SetTextOutline()
    SetTextCentre(false)
    BeginTextCommandDisplayText("STRING")
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(x, y)
end

local function DrawAdminTag(x, y, z, rankLabel, playerName, color, alpha)
    local onScreen, _x, _y = World3dToScreen2d(x, y, z)
    if not onScreen then return end

    local camCoords = GetGameplayCamCoords()
    local dist = #(vector3(x, y, z) - camCoords)
    if dist <= 0.0 then dist = 0.5 end

    local scale = (1.0 / dist) * 2.0
    scale = scale * (1.0 / GetGameplayCamFov()) * 100.0
    if scale > 1.3 then scale = 1.3 end
    if scale < 0.30 then scale = 0.30 end

    local textScale = 0.30 * scale

    local label = tostring(rankLabel or "STAFF")
    local rankPart = label ~= "" and (string.upper(label) .. " | ") or ""
    local namePart = tostring(playerName or "Unknown")

    local rankW = MeasureText(rankPart, textScale)
    local nameW = MeasureText(namePart, textScale)
    local totalW = rankW + nameW
    local leftX = _x - totalW / 2.0

    DrawTextSegment(rankPart, leftX, _y, textScale, color[1], color[2], color[3], alpha)
    if rankPart == "" then

        DrawTextSegment(namePart, leftX + rankW, _y, textScale, color[1], color[2], color[3], alpha)
    else
        DrawTextSegment(namePart, leftX + rankW, _y, textScale, 255, 255, 255, alpha)
    end
end

Citizen.CreateThread(function()
    while true do
        local sleep = 1000

        local myPed = PlayerPedId()
        local myCoords = GetEntityCoords(myPed)

        for _, admin in pairs(AdminsOnline) do
            local player = GetPlayerFromServerId(admin.id)
            if player ~= -1 then
                local ped = GetPlayerPed(player)

                if DoesEntityExist(ped) then
                    local coords = GetEntityCoords(ped)
                    local dist = #(myCoords - coords)

                    if dist <= MAX_DISTANCE then
                        sleep = 0

                        local rank = string.lower(tostring(admin.rank or ""))
                        local color = RankColors[rank] or {255, 255, 255}
                        local rankLabel = RankLabels[rank]
                        if rankLabel == nil then rankLabel = admin.rank end

                        local fade = 1.0 - (dist / MAX_DISTANCE)
                        fade = fade * fade
                        local alpha = math.floor(fade * 255 + 0.5)
                        if alpha < 0 then alpha = 0 end
                        if alpha > 255 then alpha = 255 end

                        DrawAdminTag(
                            coords.x,
                            coords.y,
                            coords.z + 1.12,
                            rankLabel,
                            admin.name,
                            color,
                            alpha
                        )
                    end
                end
            end
        end

        Citizen.Wait(sleep)
    end
end)

lib.callback.register('esx_adminsystem:getVehicleProperties', function(netId)
    netId = tonumber(netId)
    if not netId or netId <= 0 then return end
    local vehicle = NetworkGetEntityFromNetworkId(netId)
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return end
    if lib.getVehicleProperties then return lib.getVehicleProperties(vehicle) end
    if ESX.Game and ESX.Game.GetVehicleProperties then return ESX.Game.GetVehicleProperties(vehicle) end
end)

RegisterNetEvent('changeped:client:setPed')
AddEventHandler('changeped:client:setPed', function(pedName, targetId)

    if targetId ~= nil and targetId ~= GetPlayerServerId(PlayerId()) then
        return
    end

    local model = GetHashKey(pedName)

    if not IsModelInCdimage(model) or not IsModelValid(model) then
        TriggerEvent('chat:addMessage', {
            args = { '^1SYSTEM', 'Ped نامعتبر است' }
        })
        return
    end

    RequestModel(model)
    while not HasModelLoaded(model) do
        Wait(100)
    end

    SetPlayerModel(PlayerId(), model)
    SetModelAsNoLongerNeeded(model)
end)

RegisterNetEvent('esx_adminsystem:spawnVehicle')
AddEventHandler('esx_adminsystem:spawnVehicle', function(model)
    if type(model) ~= 'string' or not model:match('^[%w_]+$') then return end
    local coords, heading = GetEntityCoords(PlayerPedId()), GetEntityHeading(PlayerPedId())
    Framework.SpawnVehicle(model, coords, heading, function(vehicle)
        if not vehicle or vehicle == 0 then return end
        TaskWarpPedIntoVehicle(PlayerPedId(), vehicle, -1)
        SetVehicleAsNoLongerNeeded(vehicle)
    end)
end)
RegisterNetEvent('esx_adminsystem:giveWeapon')
AddEventHandler('esx_adminsystem:giveWeapon', function(name, ammo)
    if type(name) ~= 'string' then return end
    local hash = GetHashKey(name)
    if not IsWeaponValid or IsWeaponValid(hash) then GiveWeaponToPed(PlayerPedId(), hash, tonumber(ammo) or 250, false, true) end
end)
RegisterNetEvent('esx_adminsystem:removeWeapon')
AddEventHandler('esx_adminsystem:removeWeapon', function(name)
    if type(name) == 'string' then RemoveWeaponFromPed(PlayerPedId(), GetHashKey(name)) end
end)
RegisterNetEvent('esx_adminsystem:clearWeapons')
AddEventHandler('esx_adminsystem:clearWeapons', function() RemoveAllPedWeapons(PlayerPedId(), true) end)
RegisterNetEvent('esx_adminsystem:teleportToWaypoint')
AddEventHandler('esx_adminsystem:teleportToWaypoint', function()
    local waypoint = GetFirstBlipInfoId(8)
    if not DoesBlipExist(waypoint) then return AdminSystem.NotifyPlayer(nil, 'Set a waypoint on the map first.') end
    local coords = GetBlipInfoIdCoord(waypoint)
    local ped = PlayerPedId()
    local entity = IsPedInAnyVehicle(ped, false) and GetVehiclePedIsIn(ped, false) or ped
    local start = GetEntityCoords(entity)
    FreezeEntityPosition(entity, true)
    -- The ground is only known once the area around the ped has streamed in, so move there first.
    local found, z = false, 0.0
    for height = 1000, 0, -50 do
        SetPedCoordsKeepVehicle(ped, coords.x, coords.y, height + 0.0)
        RequestCollisionAtCoord(coords.x, coords.y, height + 0.0)
        local timeout = GetGameTimer() + 500
        while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do Wait(0) end
        Wait(0)
        found, z = GetGroundZFor_3dCoord(coords.x, coords.y, height + 0.0, false)
        if found then break end
    end
    FreezeEntityPosition(entity, false)
    if found then
        SetPedCoordsKeepVehicle(ped, coords.x, coords.y, z)
    else
        SetPedCoordsKeepVehicle(ped, start.x, start.y, start.z)
        AdminSystem.NotifyPlayer(nil, 'No ground found at the waypoint.')
    end
end)
