local placing = nil
local gangBlip = nil
local playerHasGang = false
local gangInfoReceived = false

local ESX = nil

local function loadESX()
    if ESX then return ESX end
    if GetResourceState('es_extended') == 'started' then
        local ok, obj = pcall(function()
            return exports['es_extended']:getSharedObject()
        end)
        if ok and obj then ESX = obj end
    end
    return ESX
end

loadESX()

local function showEsxNotification(text, notifyType)
    if not text then return end
    local esxType = notifyType or 'inform'
    if esxType == 'info' then esxType = 'inform' end
    local esx = loadESX()
    if esx and esx.ShowNotification then
        pcall(function()
            esx.ShowNotification(text, esxType, 4000)
        end)
        return
    end
    if lib and lib.notify then
        lib.notify({
            title = 'Gang',
            description = text,
            type = esxType,
            duration = 4000
        })
    end
end

local function removeGangBlip()
    if gangBlip then
        RemoveBlip(gangBlip)
        gangBlip = nil
    end
end

local function openUI(gangId, adminData)
    adminData = adminData or {}
    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'open',
        gangId = gangId,
        adminName = adminData.name,
        adminGroup = adminData.group
    })
    TriggerServerEvent('fxgangs:server:getGangs')
end

local function closeUI()
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

RegisterNetEvent('fxgangs:client:openUI', function(data)
    openUI(nil, data)
end)

RegisterNetEvent('fxgangs:client:receiveGangs', function(gangs)
    SendNUIMessage({ action = 'gangs', gangs = gangs or {} })
end)

RegisterNetEvent('fxgangs:client:gangCreated', function(gang)
    SendNUIMessage({ action = 'gangCreated', gang = gang })
end)

RegisterNetEvent('fxgangs:client:notify', function(data)
    if data then
        showEsxNotification(data.text, data.type)
    end

    SendNUIMessage({ action = 'notify', data = data })
end)

RegisterNetEvent('fxgangs:client:setBlip', function(data)
    removeGangBlip()
    gangInfoReceived = true
    if data then playerHasGang = true end
    if data and data.x and data.y and data.z then
        local blipConfig = Config.Blip or {}
        gangBlip = AddBlipForCoord(data.x + 0.0, data.y + 0.0, data.z + 0.0)
        SetBlipSprite(gangBlip, blipConfig.sprite or 66)
        SetBlipDisplay(gangBlip, 2)
        SetBlipScale(gangBlip, blipConfig.scale or 0.9)
        SetBlipColour(gangBlip, blipConfig.colour or 27)
        SetBlipAsShortRange(gangBlip, false)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(data.name or 'Gang')
        EndTextCommandSetBlipName(gangBlip)
    end
end)

local memberBlips = {}
local memberNames = {}
local memberLabels = {}
local memberNetIds = {}
local memberCoords = {}

local function removeMemberBlip(serverId)
    local blip = memberBlips[serverId]
    if blip then
        RemoveBlip(blip)
        memberBlips[serverId] = nil
    end
end

local function clearAllMemberBlips()
    local ids = {}
    for serverId in pairs(memberBlips) do ids[#ids + 1] = serverId end
    for _, serverId in ipairs(ids) do removeMemberBlip(serverId) end
    for serverId in pairs(memberNames) do memberNames[serverId] = nil end
    for serverId in pairs(memberCoords) do memberCoords[serverId] = nil end
    for serverId in pairs(memberLabels) do memberLabels[serverId] = nil end
    for serverId in pairs(memberNetIds) do memberNetIds[serverId] = nil end
    playerHasGang = false
end

local function trimLabel(value)
    return tostring(value or ''):match('^%s*(.-)%s*$') or ''
end

local function memberLabel(name, rank)
    name = trimLabel(name)
    rank = trimLabel(rank)
    if name == '' then name = 'Gang Member' end
    if rank ~= '' then return ('%s | %s'):format(name, rank) end
    return name
end

local function applyMemberBlipName(serverId)
    local blip = memberBlips[serverId]
    if not blip then return end
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(memberLabels[serverId] or memberNames[serverId] or 'Gang Member')
    EndTextCommandSetBlipName(blip)
end

local function createMemberBlip(serverId)
    if memberBlips[serverId] then return end

    local coords = memberCoords[serverId]
    local blip = 0
    local netId = memberNetIds[serverId]
    local netPed = netId and netId ~= 0 and NetworkGetEntityFromNetworkId(netId) or 0
    if netPed ~= 0 and DoesEntityExist(netPed) then
        local netCoords = GetEntityCoords(netPed)
        memberCoords[serverId] = { x = netCoords.x, y = netCoords.y, z = netCoords.z }
        blip = AddBlipForEntity(netPed)
    elseif coords then
        blip = AddBlipForCoord(coords.x + 0.0, coords.y + 0.0, coords.z + 0.0)
    else
        local pid = GetPlayerFromServerId(serverId)
        if pid == -1 then return end
        local ped = GetPlayerPed(pid)
        if ped == 0 or not DoesEntityExist(ped) then return end
        local pedCoords = GetEntityCoords(ped)
        memberCoords[serverId] = { x = pedCoords.x, y = pedCoords.y, z = pedCoords.z }
        blip = AddBlipForEntity(ped)
    end
    if not blip or blip == 0 then return end

    SetBlipSprite(blip, 1)
    SetBlipColour(blip, 40)
    SetBlipDisplay(blip, 2)
    SetBlipAsShortRange(blip, false)
    SetBlipScale(blip, 1.3)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(memberLabels[serverId] or memberNames[serverId] or 'Gang Member')
    EndTextCommandSetBlipName(blip)
    memberBlips[serverId] = blip
end

local function updateMemberBlipFromPed(serverId)
    local blip = memberBlips[serverId]
    if not blip then return end
    local pid = GetPlayerFromServerId(serverId)
    if pid == -1 then return end
    local ped = GetPlayerPed(pid)
    if ped == 0 or not DoesEntityExist(ped) then return end
    local coords = GetEntityCoords(ped)
    memberCoords[serverId] = { x = coords.x, y = coords.y, z = coords.z }
    SetBlipCoords(blip, coords.x + 0.0, coords.y + 0.0, coords.z + 0.0)
end

RegisterNetEvent('fxgangs:client:gangMembersOnline', function(members)
    local keep = {}
    local myId = GetPlayerServerId(PlayerId())
    playerHasGang = members ~= nil and #members > 0
    local showSelf = Config.MemberBlipsShowSelf == true
    if members then
        for _, member in ipairs(members) do
            local serverId = tonumber(member.serverId)
            if serverId and (serverId ~= myId or showSelf) then
                keep[serverId] = true
                memberNames[serverId] = member.name
                memberLabels[serverId] = memberLabel(member.name, member.rank)
                memberNetIds[serverId] = tonumber(member.netId)
                createMemberBlip(serverId)
                applyMemberBlipName(serverId)
            end
        end
    end
    for serverId in pairs(memberBlips) do
        if not keep[serverId] then removeMemberBlip(serverId) end
    end
    for serverId in pairs(memberNames) do
        if not keep[serverId] then memberNames[serverId] = nil end
    end
    for serverId in pairs(memberCoords) do
        if not keep[serverId] then memberCoords[serverId] = nil end
    end
    for serverId in pairs(memberLabels) do
        if not keep[serverId] then memberLabels[serverId] = nil end
    end
    for serverId in pairs(memberNetIds) do
        if not keep[serverId] then memberNetIds[serverId] = nil end
    end

    if playerHasGang then
        local own = GetEntityCoords(PlayerPedId())
        TriggerServerEvent('fxgangs:server:memberCoords', own.x, own.y, own.z)
    end
end)

RegisterNetEvent('fxgangs:client:memberCoords', function(data)
    if not data then return end
    local serverId = tonumber(data.serverId)
    local x = tonumber(data.x)
    local y = tonumber(data.y)
    local z = tonumber(data.z)
    if not serverId or not x or not y or not z then return end
    if serverId == GetPlayerServerId(PlayerId()) then return end

    memberNames[serverId] = data.name or memberNames[serverId]
    memberLabels[serverId] = memberLabel(memberNames[serverId], data.rank)
    memberNetIds[serverId] = tonumber(data.netId) or memberNetIds[serverId]
    memberCoords[serverId] = { x = x, y = y, z = z }
    createMemberBlip(serverId)
    applyMemberBlipName(serverId)
    local blip = memberBlips[serverId]
    if blip then
        SetBlipCoords(blip, x + 0.0, y + 0.0, z + 0.0)
    end
end)

CreateThread(function()
    while true do
        Wait(500)
        for serverId in pairs(memberNames) do
            if not memberBlips[serverId] then
                createMemberBlip(serverId)
            else
                updateMemberBlipFromPed(serverId)
            end
        end
    end
end)

CreateThread(function()
    while true do
        Wait(1000)
        if playerHasGang then
            local coords = GetEntityCoords(PlayerPedId())
            TriggerServerEvent('fxgangs:server:memberCoords', coords.x, coords.y, coords.z)
        end
    end
end)

CreateThread(function()
    while true do
        Wait(5000)
        if not gangInfoReceived then
            TriggerServerEvent('fxgangs:server:requestGangInfo')
        end
    end
end)

AddEventHandler('playerSpawned', function()
    CreateThread(function()
        Wait(1000)
        TriggerServerEvent('fxgangs:server:requestGangInfo')
    end)
end)

AddEventHandler('onClientResourceStart', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    CreateThread(function()
        Wait(1000)
        TriggerServerEvent('fxgangs:server:requestGangInfo')
    end)
end)

RegisterNetEvent('fxgangs:client:spotSaved', function(gangId)
    placing = nil
    SendNUIMessage({ action = 'placingEnd' })
    openUI(gangId)
end)

local function startPlacing(data)
    placing = {
        gangId = data.gangId,
        key = data.key,
        label = data.label,
        gangName = data.gangName
    }
    closeUI()
    SendNUIMessage({
        action = 'placing',
        label = data.label,
        gangName = data.gangName
    })
end

CreateThread(function()
    while true do
        Wait(0)

        if placing then
            local ped = PlayerPedId()
            local coords = GetEntityCoords(ped)

            DrawMarker(
                28, coords.x, coords.y, coords.z - 1.0,
                0.0, 0.0, 0.0,
                0.0, 0.0, 0.0,
                1.0, 1.0, 1.0,
                109, 92, 255, 140,
                false, true, 2, false, false, false, false
            )

            if IsControlJustPressed(0, 38) then
                local current = placing
                placing = nil
                SendNUIMessage({ action = 'placingEnd' })
                TriggerServerEvent('fxgangs:server:setSpot', current.gangId, current.key, {
                    x = coords.x,
                    y = coords.y,
                    z = coords.z
                }, GetEntityHeading(ped))
            elseif IsControlJustPressed(0, 177) then
                local gangId = placing.gangId
                placing = nil
                SendNUIMessage({ action = 'placingEnd' })
                showEsxNotification('Location setting cancelled.', 'inform')
                openUI(gangId)
            end
        else
            Wait(500)
        end
    end
end)

local spotLabels = {
    boss = 'Boss Menu',
    locker = 'Locker',
    cloakroom = 'Cloakroom',
    stash = 'Stash',
    craft = 'Craft',
    garage = 'Garage'
}

local spotIcons = {
    boss = 'fa-solid fa-crown',
    locker = 'fa-solid fa-box',
    cloakroom = 'fa-solid fa-shirt',
    stash = 'fa-solid fa-box-archive',
    craft = 'fa-solid fa-hammer',
    garage = 'fa-solid fa-car'
}

local targetZoneIds = {}

local function removeGangZones()
    for _, zoneId in ipairs(targetZoneIds) do
        pcall(function()
            exports.ox_target:removeZone(zoneId)
        end)
    end
    targetZoneIds = {}
end

local function setupGangZones(data)
    removeGangZones()

    if not data or not data.spots then return end
    if GetResourceState('ox_target') ~= 'started' then return end

    local gangName = data.name or ''

    for key, spot in pairs(data.spots) do
        local label = spotLabels[key]

        if label and type(spot) == 'table' and spot.x and spot.y and spot.z and (key ~= 'boss' or data.isBoss == true) then
            local spotKey = key
            local spotLabel = label

            local ok, zoneId = pcall(function()
                return exports.ox_target:addSphereZone({
                    coords = vector3(spot.x + 0.0, spot.y + 0.0, spot.z + 0.0),
                    radius = 2.0,
                    debug = false,
                    drawSprite = true,
                    spriteColor = { r = 109, g = 92, b = 255, a = 150 },
                    options = {
                        {
                            name = 'fxgangs_' .. spotKey,
                            label = ('%s - %s'):format(spotLabel, gangName),
                            icon = spotIcons[spotKey],
                            onSelect = function()
                                TriggerEvent('fxgangs:client:openSpot', spotKey, gangName)
                            end
                        }
                    }
                })
            end)

            if ok and zoneId then
                targetZoneIds[#targetZoneIds + 1] = zoneId
            end
        end
    end
end

RegisterNetEvent('fxgangs:client:gangSpots', function(data)
    gangInfoReceived = true
    playerHasGang = data ~= nil
    setupGangZones(data)
    if not data then

        clearAllMemberBlips()
    end
end)

AddEventHandler('fxgangs:client:openSpot', function(key, gangName)
    if key == 'boss' then
        TriggerServerEvent('fxgangs:server:bossOpen')
    elseif key == 'locker' then
        TriggerServerEvent('fxgangs:server:lockerOpen')
    elseif key == 'garage' then
        TriggerServerEvent('fxgangs:server:garageOpen')
    elseif key == 'cloakroom' then
        TriggerServerEvent('fxgangs:server:cloakroomOpen')
    elseif key == 'stash' then
        TriggerServerEvent('fxgangs:server:stashOpen')
    elseif key == 'craft' then
        TriggerServerEvent('fxgangs:server:craftOpen')
    else
        showEsxNotification(('%s - %s'):format(spotLabels[key] or key, gangName or ''), 'inform')
    end
end)

RegisterNetEvent('fxgangs:client:bossData', function(data)
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'bossData', data = data })

    TriggerServerEvent('fxgangs:server:bossOutfits')
end)

RegisterNetEvent('fxgangs:client:bossOutfits', function(data)
    SendNUIMessage({ action = 'bossOutfits', data = data })
end)

RegisterCommand('bossmenu', function()
    TriggerServerEvent('fxgangs:server:bossOpen')
end, false)

local f5PanelOpen = false
local f5TargetServerId = 0
local cuffedMe = false
local handsUpMe = false
local blindfoldedMe = false
local escorterId = nil

local function nearestPlayerServerId(maxDist)
    local ownCoords = GetEntityCoords(PlayerPedId())
    local bestId, bestDist = 0, maxDist or 4.0
    for _, pid in ipairs(GetActivePlayers()) do
        if pid ~= PlayerId() then
            local ped = GetPlayerPed(pid)
            if ped ~= 0 and DoesEntityExist(ped) then
                local dist = #(ownCoords - GetEntityCoords(ped))
                if dist < bestDist then
                    bestDist = dist
                    bestId = GetPlayerServerId(pid)
                end
            end
        end
    end
    return bestId
end

local function closeF5Panel()
    f5PanelOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'f5Close' })
end

local function openF5Panel()
    if not playerHasGang then
        showEsxNotification('Only gang members can use the criminal menu. F5 is for gang members.', 'error')
        return
    end
    if IsEntityDead(PlayerPedId()) then
        showEsxNotification('You cannot do this while dead.', 'error')
        return
    end
    f5TargetServerId = nearestPlayerServerId(4.0)
    f5PanelOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'f5Open', target = f5TargetServerId })
    TriggerServerEvent('fxgangs:server:f5Info', f5TargetServerId)
end

RegisterKeyMapping('gangf5menu', 'Gang Criminal Menu (F5)', 'keyboard', 'F5')
RegisterCommand('gangf5menu', function()
    if f5PanelOpen then closeF5Panel() else openF5Panel() end
end, false)

RegisterNetEvent('fxgangs:client:f5Info', function(data)
    if data and data.target then f5TargetServerId = tonumber(data.target) or 0 end
    SendNUIMessage({ action = 'f5Info', data = data })
end)

RegisterNetEvent('fxgangs:client:f5SetCuffed', function(value)
    cuffedMe = value == true
    if cuffedMe then
        handsUpMe = false
    else
        escorterId = nil
        blindfoldedMe = false
        DetachEntity(PlayerPedId(), true, true)
        ClearPedSecondaryTask(PlayerPedId())
        SetEnableHandcuffs(PlayerPedId(), false)
    end
end)

RegisterNetEvent('fxgangs:client:f5SetHandsUp', function(value)
    handsUpMe = value == true and not cuffedMe
    if not handsUpMe then ClearPedSecondaryTask(PlayerPedId()) end
end)

RegisterNetEvent('fxgangs:client:f5SetBlindfolded', function(value)
    blindfoldedMe = value == true
end)

RegisterNetEvent('fxgangs:client:f5Escort', function(escorterSrc)
    escorterId = tonumber(escorterSrc)
    if not escorterId then
        DetachEntity(PlayerPedId(), true, true)
    end
end)

RegisterNetEvent('fxgangs:client:f5Search', function(targetSrc)
    if GetResourceState('ox_inventory') ~= 'started' then
        showEsxNotification('ox_inventory is not started.', 'error')
        return
    end
    exports.ox_inventory:openInventory('player', targetSrc)
end)

local function freePassengerSeat(vehicle)
    local maxPassengers = GetVehicleMaxNumberOfPassengers(vehicle)
    -- Rear seats first, then the front passenger seat.
    for _, seat in ipairs({ 1, 2, 0, 3, 4, 5, 6 }) do
        if seat < maxPassengers and IsVehicleSeatFree(vehicle, seat) then return seat end
    end
    return nil
end

RegisterNetEvent('fxgangs:client:f5EnterVehicle', function(netId)
    escorterId = nil
    local ped = PlayerPedId()
    CreateThread(function()
        local vehicle = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
        local waited = 0
        while vehicle == 0 and waited < 50 do
            Wait(100)
            vehicle = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
            waited = waited + 1
        end
        if vehicle ~= 0 and DoesEntityExist(vehicle) then
            local seat = freePassengerSeat(vehicle)
            if seat then
                TaskEnterVehicle(ped, vehicle, 5000, seat, 2.0, 0)
            else
                showEsxNotification('There is no free seat in that vehicle.', 'error')
            end
        end
    end)
end)

RegisterNetEvent('fxgangs:client:f5ExitVehicle', function()
    escorterId = nil
    DetachEntity(PlayerPedId(), true, true)
    TaskLeaveVehicle(PlayerPedId(), 0)
end)

local function playLoopAnim(dict, name)
    local ped = PlayerPedId()
    if not HasAnimDictLoaded(dict) then
        RequestAnimDict(dict)
        return
    end
    if not IsEntityPlayingAnim(ped, dict, name, 3) then
        TaskPlayAnim(ped, dict, name, 8.0, -8.0, -1, 49, 0, false, false, false)
    end
end

local function drawBlindfold()
    DrawRect(0.18, 0.5, 0.36, 1.0, 0, 0, 0, 245)
    DrawRect(0.82, 0.5, 0.36, 1.0, 0, 0, 0, 245)
    DrawRect(0.5, 0.195, 1.0, 0.39, 0, 0, 0, 245)
    DrawRect(0.5, 0.805, 1.0, 0.39, 0, 0, 0, 245)
end

local f5BlockControls = { 24, 25, 37, 140, 141, 142, 257, 263, 264 }
local escortLostSince = nil

CreateThread(function()
    while true do
        local ped = PlayerPedId()

        if escorterId then
            local escorterIndex = GetPlayerFromServerId(escorterId)
            local escorterPed = escorterIndex ~= -1 and GetPlayerPed(escorterIndex) or 0
            if escorterPed ~= 0 and DoesEntityExist(escorterPed) then
                escortLostSince = nil
                if not IsEntityAttachedToEntity(ped, escorterPed) then
                    AttachEntityToEntity(ped, escorterPed, 0, 0.0, -0.9, 0.0, 0.0, 0.0, 0.0, false, false, true, false, 2, true)
                end
            elseif not escortLostSince then
                escortLostSince = GetGameTimer()
            elseif GetGameTimer() - escortLostSince > 2000 then
                escorterId = nil
                escortLostSince = nil
                DetachEntity(ped, true, true)
                TriggerServerEvent('fxgangs:server:f5Action', 'escortRelease', 0)
            end
            for _, control in ipairs(f5BlockControls) do DisableControlAction(0, control, true) end
            if blindfoldedMe then drawBlindfold() end
            Wait(0)

        elseif cuffedMe then
            SetEnableHandcuffs(ped, true)
            playLoopAnim('mp_arresting', 'idle')
            for _, control in ipairs(f5BlockControls) do DisableControlAction(0, control, true) end
            if blindfoldedMe then drawBlindfold() end
            Wait(0)

        elseif handsUpMe then
            playLoopAnim('random@mugging', 'handsup')
            for _, control in ipairs(f5BlockControls) do DisableControlAction(0, control, true) end
            Wait(0)

        else
            Wait(250)
        end
    end
end)

RegisterNUICallback('f5Action', function(data, cb)
    TriggerServerEvent('fxgangs:server:f5Action', data and data.action or '', tonumber(data and data.target) or 0)
    cb('ok')
end)

RegisterNUICallback('f5Refresh', function(_, cb)
    f5TargetServerId = nearestPlayerServerId(4.0)
    SendNUIMessage({ action = 'f5Open', target = f5TargetServerId })
    TriggerServerEvent('fxgangs:server:f5Info', f5TargetServerId)
    cb('ok')
end)

RegisterNUICallback('f5Close', function(_, cb)
    closeF5Panel()
    cb('ok')
end)

local function oxContext(id, title, options, parentId)
    lib.registerContext({
        id = id,
        title = title,
        menu = parentId,
        options = options
    })
    lib.showContext(id)
end

local function trimPlateText(text)
    return (tostring(text or ''):gsub('^%s+', ''):gsub('%s+$', ''):upper())
end

RegisterNetEvent('fxgangs:client:openLockerInventory', function(stashId)
    if GetResourceState('ox_inventory') ~= 'started' then
        showEsxNotification('ox_inventory is not started.', 'error')
        return
    end
    exports.ox_inventory:openInventory('stash', stashId)
end)

local function vehicleLabel(model)
    local ok, label = pcall(function()
        return GetLabelText(GetDisplayNameFromVehicleModel(model))
    end)
    if ok and label and label ~= '' and label ~= 'NULL' then return label end
    return 'Vehicle'
end

local function captureVehicleProps(vehicle)
    local props = nil
    local esx = loadESX()
    if esx and esx.Game and esx.Game.GetVehicleProperties then
        local ok, result = pcall(esx.Game.GetVehicleProperties, vehicle)
        if ok and type(result) == 'table' then props = result end
    end
    if not props then
        local colour1, colour2 = GetVehicleColours(vehicle)
        props = {
            model = GetEntityModel(vehicle),
            plate = GetVehicleNumberPlateText(vehicle),
            colour1 = colour1,
            colour2 = colour2
        }
    end
    props.label = vehicleLabel(props.model)
    return props
end

local function openGarageMenu(data)
    local retrieveOptions = {}
    local storedCount = 0

    for _, vehicle in ipairs(data.vehicles or {}) do
        if vehicle.stored then
            storedCount = storedCount + 1
            local plate = vehicle.plate
            retrieveOptions[#retrieveOptions + 1] = {
                title = vehicle.label or plate,
                description = plate,
                onSelect = function()
                    TriggerServerEvent('fxgangs:server:garageRetrieve', plate)
                end
            }
        end
    end

    oxContext('fxgangs_garage', ('Gang Garage - %s'):format(data.gangName or ''), {
        {
            title = 'Store Vehicle',
            icon = 'fa-solid fa-car',
            description = 'Store the vehicle you are driving',
            onSelect = function()
                local vehicle = GetVehiclePedIsIn(PlayerPedId(), false)
                if vehicle == 0 then
                    showEsxNotification('You are not driving a vehicle.', 'error')
                    return
                end
                TriggerServerEvent('fxgangs:server:garageStore', captureVehicleProps(vehicle))
            end
        },
        {
            title = 'Retrieve Vehicle',
            icon = 'fa-solid fa-key',
            description = storedCount > 0 and ('%s vehicles stored'):format(storedCount) or 'No vehicles stored',
            arrow = storedCount > 0,
            onSelect = function()
                if storedCount == 0 then
                    showEsxNotification('No vehicles are stored in this garage.', 'error')
                    return
                end
                oxContext('fxgangs_garage_retrieve', 'Retrieve Vehicle', retrieveOptions, 'fxgangs_garage')
            end
        }
    })
end

RegisterNetEvent('fxgangs:client:garageData', function(data)
    if not lib then
        showEsxNotification('ox_lib is not started.', 'error')
        return
    end
    openGarageMenu(data or {})
end)

RegisterNetEvent('fxgangs:client:vehicleStored', function(plate)
    local wanted = trimPlateText(plate)
    for _, vehicle in ipairs(GetGamePool('CVehicle')) do
        if trimPlateText(GetVehicleNumberPlateText(vehicle)) == wanted then
            DeleteEntity(vehicle)
            break
        end
    end
end)

RegisterNetEvent('fxgangs:client:spawnVehicle', function(data)
    if not data or not data.model or not data.x or not data.y or not data.z then return end
    local model = tonumber(data.model)
    if not model or not IsModelInCdimage(model) then
        showEsxNotification('Vehicle model could not be loaded.', 'error')
        return
    end

    RequestModel(model)
    local waited = 0
    while not HasModelLoaded(model) and waited < 100 do
        Wait(50)
        waited = waited + 1
    end
    if not HasModelLoaded(model) then return end

    local vehicle = CreateVehicle(model, data.x + 0.0, data.y + 0.0, data.z + 0.0, (data.h or 0.0) + 0.0, true, false)
    SetVehicleOnGroundProperly(vehicle)
    if data.plate then SetVehicleNumberPlateText(vehicle, data.plate) end

    local props = data.props or {}
    local esx = loadESX()
    if esx and esx.Game and esx.Game.SetVehicleProperties then
        pcall(esx.Game.SetVehicleProperties, vehicle, props)
    elseif props.colour1 ~= nil and props.colour2 ~= nil then
        SetVehicleColours(vehicle, props.colour1, props.colour2)
    end

    SetModelAsNoLongerNeeded(model)
    TaskWarpPedIntoVehicle(PlayerPedId(), vehicle, -1)
    showEsxNotification('Vehicle retrieved from the gang garage.', 'success')
end)

RegisterNetEvent('fxgangs:client:openStashInventory', function(stashId)
    if GetResourceState('ox_inventory') ~= 'started' then
        showEsxNotification('ox_inventory is not started.', 'error')
        return
    end
    exports.ox_inventory:openInventory('stash', stashId)
end)

local function openCraftMenu(data)
    local options = {}

    for _, recipe in ipairs(data.recipes or {}) do
        local needs = {}
        for _, input in ipairs(recipe.inputs or {}) do
            needs[#needs + 1] = ('%s x%d (%s)'):format(input.item, input.count, input.have or 0)
        end

        local recipeIndex = recipe.index
        options[#options + 1] = {
            title = recipe.label,
            icon = 'fa-solid fa-hammer',
            description = ('Needs: %s  ->  %s x%d'):format(table.concat(needs, ', '), recipe.outputItem, recipe.outputCount),
            disabled = not recipe.canCraft,
            onSelect = function()
                TriggerServerEvent('fxgangs:server:craftItem', recipeIndex)
            end
        }
    end

    if #options == 0 then
        options[#options + 1] = {
            title = 'No Recipes',
            description = 'No craft recipes are configured.',
            disabled = true
        }
    end

    oxContext('fxgangs_craft', ('Crafting - %s'):format(data.gangName or ''), options)
end

RegisterNetEvent('fxgangs:client:craftData', function(data)
    if not lib then
        showEsxNotification('ox_lib is not started.', 'error')
        return
    end
    openCraftMenu(data or {})
end)

local propSlots = { 0, 1, 2, 6, 7 }
-- Components 0 (face) and 2 (hair) belong to the character, not to an outfit.
local clothingComponents = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 11 }
local civilianOutfit = nil

local function captureOutfit(ped)
    local outfit = { components = {}, props = {} }

    for _, i in ipairs(clothingComponents) do
        outfit.components[#outfit.components + 1] = {
            component = i,
            drawable = GetPedDrawableVariation(ped, i),
            texture = GetPedTextureVariation(ped, i),
            palette = GetPedPaletteVariation(ped, i)
        }
    end

    for _, slot in ipairs(propSlots) do
        local drawable = GetPedPropIndex(ped, slot)
        if drawable ~= -1 then
            outfit.props[#outfit.props + 1] = {
                prop = slot,
                drawable = drawable,
                texture = GetPedPropTextureIndex(ped, slot)
            }
        end
    end

    return outfit
end

local function applyOutfit(ped, outfit)
    if type(outfit) ~= 'table' then return end

    for _, slot in ipairs(propSlots) do
        ClearPedProp(ped, slot)
    end

    for _, component in ipairs(outfit.components or {}) do
        -- Outfits saved earlier may still contain the face and hair.
        if component.component ~= nil and component.component ~= 0 and component.component ~= 2 then
            SetPedComponentVariation(
                ped,
                component.component,
                component.drawable or 0,
                component.texture or 0,
                component.palette or 0
            )
        end
    end

    for _, prop in ipairs(outfit.props or {}) do
        if prop.prop ~= nil and prop.drawable ~= nil then
            SetPedPropIndex(ped, prop.prop, prop.drawable, prop.texture or 0, true)
        end
    end
end

local function restoreCivilianOutfit()
    if civilianOutfit then
        applyOutfit(PlayerPedId(), civilianOutfit)
        civilianOutfit = nil
        showEsxNotification('Civilian clothes on.', 'success')
        return
    end
    -- Nothing was saved this session (e.g. after a resource restart): reload the saved skin.
    local esx = loadESX()
    if GetResourceState('esx_skin') == 'started' and esx and esx.TriggerServerCallback then
        esx.TriggerServerCallback('esx_skin:getPlayerSkin', function(skin)
            if skin then TriggerEvent('skinchanger:loadSkin', skin) end
        end)
    else
        showEsxNotification('No civilian outfit to restore.', 'error')
    end
end

local function openCloakroomMenu(data)
    local options = {}

    if data.isBoss then
        options[#options + 1] = {
            title = 'Save Outfit for All Ranks',
            icon = 'fa-solid fa-floppy-disk',
            description = data.hasDefaultOutfit and 'Overwrite the default outfit' or 'Set the default gang outfit',
            onSelect = function()
                TriggerServerEvent('fxgangs:server:cloakroomSaveOutfit', '', captureOutfit(PlayerPedId()))
            end
        }

        if data.ranks and #data.ranks > 0 then
            local rankOptions = {}
            for _, rankName in ipairs(data.ranks) do
                local capturedRank = rankName
                rankOptions[#rankOptions + 1] = {
                    title = capturedRank,
                    onSelect = function()
                        TriggerServerEvent('fxgangs:server:cloakroomSaveOutfit', capturedRank, captureOutfit(PlayerPedId()))
                    end
                }
            end

            options[#options + 1] = {
                title = 'Save Outfit for a Rank',
                icon = 'fa-solid fa-user-tag',
                description = 'Save what you are wearing now',
                arrow = true,
                onSelect = function()
                    oxContext('fxgangs_cloakroom_ranks', 'Save Outfit for Rank', rankOptions, 'fxgangs_cloakroom')
                end
            }
        end
    end

    options[#options + 1] = {
        title = 'Wear Gang Outfit',
        icon = 'fa-solid fa-shirt',
        description = 'Your rank outfit, or the default outfit',
        onSelect = function()
            TriggerServerEvent('fxgangs:server:cloakroomApply')
        end
    }

    options[#options + 1] = {
        title = 'Civilian Clothes',
        icon = 'fa-solid fa-rotate-left',
        description = 'Remove the gang outfit',
        onSelect = function()
            restoreCivilianOutfit()
        end
    }

    oxContext('fxgangs_cloakroom', ('Cloakroom - %s'):format(data.gangName or ''), options)
end

RegisterNetEvent('fxgangs:client:cloakroomData', function(data)
    if not lib then
        showEsxNotification('ox_lib is not started.', 'error')
        return
    end
    openCloakroomMenu(data or {})
end)

RegisterNetEvent('fxgangs:client:applyOutfit', function(outfit)
    civilianOutfit = civilianOutfit or captureOutfit(PlayerPedId())
    applyOutfit(PlayerPedId(), outfit)
    showEsxNotification('Gang outfit on.', 'success')
end)

RegisterNetEvent('fxgangs:client:captureGangVehicle', function(gangName)
    local vehicle = GetVehiclePedIsIn(PlayerPedId(), false)
    if vehicle == 0 then
        showEsxNotification('You must be sitting in a vehicle.', 'error')
        return
    end
    TriggerServerEvent('fxgangs:server:setGangCar', gangName, captureVehicleProps(vehicle))
end)

RegisterNUICallback('close', function(_, cb)
    closeUI()
    cb('ok')
end)

RegisterNUICallback('createGang', function(data, cb)
    TriggerServerEvent('fxgangs:server:createGang', data.name, data.bossId)
    cb('ok')
end)

RegisterNUICallback('deleteGang', function(data, cb)
    TriggerServerEvent('fxgangs:server:deleteGang', data.id)
    cb('ok')
end)

RegisterNUICallback('setSpot', function(data, cb)
    startPlacing(data)
    cb('ok')
end)

RegisterNUICallback('clearSpot', function(data, cb)
    TriggerServerEvent('fxgangs:server:clearSpot', data.gangId, data.key)
    cb('ok')
end)

RegisterNUICallback('showNotification', function(data, cb)
    showEsxNotification(data and data.text, data and data.type)
    cb('ok')
end)

RegisterNUICallback('addGangRank', function(data, cb)
    TriggerServerEvent('fxgangs:server:addGangRank', data.gangId, data.name)
    cb('ok')
end)

RegisterNUICallback('removeGangRank', function(data, cb)
    TriggerServerEvent('fxgangs:server:removeGangRank', data.gangId, data.name)
    cb('ok')
end)

RegisterNUICallback('setBossRank', function(data, cb)
    TriggerServerEvent('fxgangs:server:setBossRank', data.gangId, data.name)
    cb('ok')
end)

RegisterNUICallback('bossDeposit', function(data, cb)
    TriggerServerEvent('fxgangs:server:bossDeposit', tonumber(data and data.amount))
    cb('ok')
end)

RegisterNUICallback('bossWithdraw', function(data, cb)
    TriggerServerEvent('fxgangs:server:bossWithdraw', tonumber(data and data.amount))
    cb('ok')
end)

RegisterNUICallback('bossSetRank', function(data, cb)
    TriggerServerEvent('fxgangs:server:bossSetRank', data and data.identifier, data and data.rank)
    cb('ok')
end)

RegisterNUICallback('bossFire', function(data, cb)
    TriggerServerEvent('fxgangs:server:bossFire', data and data.identifier)
    cb('ok')
end)

RegisterNUICallback('bossRankUp', function(data, cb)
    TriggerServerEvent('fxgangs:server:bossRankUp', data and data.identifier)
    cb('ok')
end)

RegisterNUICallback('bossRankDown', function(data, cb)
    TriggerServerEvent('fxgangs:server:bossRankDown', data and data.identifier)
    cb('ok')
end)

RegisterNUICallback('bossSaveOutfit', function(data, cb)
    TriggerServerEvent('fxgangs:server:cloakroomSaveOutfit', (data and data.rank) or '', captureOutfit(PlayerPedId()))
    cb('ok')
end)

RegisterNUICallback('bossRespawnVehicle', function(data, cb)
    TriggerServerEvent('fxgangs:server:bossRespawnVehicle', data and data.plate)
    cb('ok')
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then
        SetNuiFocus(false, false)
        removeGangBlip()
        clearAllMemberBlips()
        removeGangZones()
    end
end)
