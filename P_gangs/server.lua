local ESX = nil

local function loadESX()
    if ESX then return ESX end
    local state = GetResourceState('es_extended')
    if state == 'started' or state == 'starting' then
        local ok, obj = pcall(function()
            return exports['es_extended']:getSharedObject()
        end)
        if ok and obj then ESX = obj end
    end
    return ESX
end

loadESX()

local function getPlayerObject(src)
    loadESX()
    if not ESX or not src then return nil end
    local ok, xPlayer = pcall(ESX.GetPlayerFromId, src)
    if ok then return xPlayer end
    return nil
end

local hasCitizenidColumn = false
local hasUsersIdColumn = false

local function trim(s)
    return tostring(s or ''):match('^%s*(.-)%s*$') or ''
end

local function getGroup(xPlayer)
    if not xPlayer then return nil end
    if xPlayer.group then return tostring(xPlayer.group) end
    if xPlayer.getGroup then
        local ok, group = pcall(xPlayer.getGroup, xPlayer)
        if ok and group then return tostring(group) end
    end
    if xPlayer.get then
        local ok, group = pcall(xPlayer.get, 'group')
        if ok and group then return tostring(group) end
    end
    return nil
end

local function playerIdentifier(xPlayer)
    if not xPlayer then return nil end
    if xPlayer.identifier then return xPlayer.identifier end
    if xPlayer.getIdentifier then
        local ok, identifier = pcall(xPlayer.getIdentifier, xPlayer)
        if ok and identifier then return identifier end
    end
    if xPlayer.citizenid then return xPlayer.citizenid end
    if xPlayer.get then
        local ok, value = pcall(xPlayer.get, 'citizenid')
        if ok and value then return value end
        local ok2, value2 = pcall(xPlayer.get, 'identifier')
        if ok2 and value2 then return value2 end
    end
    return nil
end

local function normalizeIdentifier(identifier)
    if not identifier then return nil end
    local stripped = tostring(identifier):match('^[^:]+:(.+)$')
    return stripped or tostring(identifier)
end

local function sameIdentifier(a, b)
    if not a or not b then return false end
    return a == b or normalizeIdentifier(a) == normalizeIdentifier(b)
end

local function playerName(xPlayer)
    if xPlayer and xPlayer.getName then
        local ok, name = pcall(xPlayer.getName, xPlayer)
        if ok and name and trim(name) ~= '' then return name end
    end
    return nil
end

local function identifierForSource(src)
    local identifier = playerIdentifier(getPlayerObject(src))
    if identifier then return identifier end
    local ok, licenseId = pcall(function()
        return GetPlayerIdentifierByType(src, 'license')
    end)
    if ok and licenseId then return licenseId end
    local okIds, ids = pcall(function()
        return GetPlayerIdentifiers(src)
    end)
    if okIds and type(ids) == 'table' then
        for _, value in ipairs(ids) do
            if type(value) == 'string' and value:sub(1, 8) == 'license:' then return value end
        end
        return ids[1]
    end
    return nil
end

local function nameForSource(src)
    local name = playerName(getPlayerObject(src))
    if name then return name end
    local ok, nativeName = pcall(function()
        return GetPlayerName(src)
    end)
    if ok then return nativeName end
    return nil
end

local dbAdmins = {}

local function refreshDbAdmins()
    local tableName = Config.AdminDBTable
    local columnName = Config.AdminDBIdentifierColumn
    if not tableName or tableName == '' or not columnName or columnName == '' then return end
    if not tableName:match('^[%w_]+$') or not columnName:match('^[%w_]+$') then return end
    MySQL.query(('SELECT %s AS idf FROM %s'):format(columnName, tableName), {}, function(rows)
        if not rows then return end
        local fresh = {}
        for i = 1, #rows do
            local value = rows[i].idf
            if value then
                fresh[tostring(value)] = true
                fresh[normalizeIdentifier(value)] = true
            end
        end
        dbAdmins = fresh
    end)
end

CreateThread(function()
    while true do
        refreshDbAdmins()
        Wait(60000)
    end
end)

local function isAdminGroup(group)
    if not group then return false end
    local wanted = string.lower(trim(tostring(group)))
    if wanted == '' then return false end
    local groups = Config.AdminGroups
    if type(groups) ~= 'table' then return false end
    if groups[wanted] == true then return true end
    for _, value in ipairs(groups) do
        if type(value) == 'string' and string.lower(trim(value)) == wanted then return true end
    end
    return false
end

-- Ranks granted through the admin system (e.g. /addadmin) are not always the ESX group.
local function adminSystemGroup(src)
    for _, resource in ipairs(Config.AdminResources or {}) do
        if GetResourceState(resource) == 'started' then
            local ok, group = pcall(function() return exports[resource]:GetPlayerGroup(src) end)
            if ok and type(group) == 'string' then return group end
        end
    end
    return nil
end

local function isAdmin(src)
    local adminAces = { 'fxgangs.admin', 'admin', 'command', 'command.add_ace', 'command.add_principal' }
    for _, ace in ipairs(adminAces) do
        local ok, allowed = pcall(IsPlayerAceAllowed, src, ace)
        if ok and allowed then return true end
    end
    local identifier = identifierForSource(src)
    if identifier and Config.AdminIdentifiers then
        for _, adminId in ipairs(Config.AdminIdentifiers) do
            if sameIdentifier(identifier, adminId) then return true end
        end
    end
    if identifier and dbAdmins[identifier] then return true end
    if identifier and dbAdmins[normalizeIdentifier(identifier)] then return true end
    if isAdminGroup(adminSystemGroup(src)) then return true end
    local xPlayer = getPlayerObject(src)
    if not xPlayer then return false end
    local group = getGroup(xPlayer)
    return isAdminGroup(group)
end

local function notify(src, text, notifyType)
    TriggerClientEvent('fxgangs:client:notify', src, {
        text = text,
        type = notifyType or 'info'
    })
end

local function decodeSpots(raw)
    if not raw or raw == '' then return {} end
    if type(raw) == 'table' then return raw end
    local ok, decoded = pcall(json.decode, raw)
    if ok and type(decoded) == 'table' then return decoded end
    return {}
end

local function gangRanksOf(row)
    local ranks = {}
    local raw = decodeSpots(row and row.ranks)
    if type(raw) ~= 'table' then return ranks end
    for i = 1, #raw do
        local entry = raw[i]
        if type(entry) == 'table' and entry.name and trim(tostring(entry.name)) ~= '' then
            ranks[#ranks + 1] = { name = trim(tostring(entry.name)), is_boss = entry.is_boss == true }
        end
    end
    return ranks
end

local function saveGangRanks(gangId, ranks, done)
    MySQL.update('UPDATE gangs SET ranks = ? WHERE id = ?', { json.encode(ranks), gangId }, done)
end

local function findSourceByIdentifier(identifier)
    if not identifier then return nil end

    if ESX and ESX.GetPlayerFromIdentifier then
        local ok, xFound = pcall(ESX.GetPlayerFromIdentifier, identifier)
        if ok and xFound and xFound.source then return xFound.source end
    end

    local wanted = normalizeIdentifier(identifier)
    for _, pid in ipairs(GetPlayers()) do
        local srcId = tonumber(pid)
        local pidf = identifierForSource(srcId)
        if pidf and (pidf == identifier or normalizeIdentifier(pidf) == wanted) then
            return srcId
        end
    end
    return nil
end

local function formatGang(row, membersCount)
    local spots = decodeSpots(row.locations)
    local spotsCount = 0
    local ranks = gangRanksOf(row)
    local bossName = 'No boss yet'
    if row.boss_name and trim(tostring(row.boss_name)) ~= '' then
        bossName = row.boss_name
    elseif row.boss_identifier and trim(tostring(row.boss_identifier)) ~= '' then
        bossName = row.boss_identifier
    end
    local bossOnline = false
    if row.boss_identifier and trim(tostring(row.boss_identifier)) ~= '' then
        bossOnline = findSourceByIdentifier(row.boss_identifier) ~= nil
    end
    for _ in pairs(spots) do spotsCount = spotsCount + 1 end

    return {
        id = row.id,
        name = row.name,
        bossId = row.boss_user_id,
        bossName = bossName,
        bossIdentifier = row.boss_identifier,
        online = bossOnline,
        spots = spots,
        spotsCount = spotsCount,
        ranks = ranks,
        membersCount = membersCount or 0,
        fund = tonumber(row.fund) or 0,
        createdAt = row.created_at
    }
end

local function sendGangs(src)
    MySQL.query('SELECT * FROM gangs ORDER BY id DESC', {}, function(rows)
        local gangs = {}
        if not rows or #rows == 0 then
            TriggerClientEvent('fxgangs:client:receiveGangs', src, gangs)
            return
        end

        MySQL.query('SELECT gang_id, COUNT(*) AS members FROM gang_members GROUP BY gang_id', {}, function(memberRows)
            local counts = {}
            if memberRows then
                for i = 1, #memberRows do
                    counts[memberRows[i].gang_id] = tonumber(memberRows[i].members) or 0
                end
            end

            for i = 1, #rows do
                gangs[#gangs + 1] = formatGang(rows[i], counts[rows[i].id] or 0)
            end

            TriggerClientEvent('fxgangs:client:receiveGangs', src, gangs)
        end)
    end)
end

local function sendGangBlipTo(targetSrc, gangRow, forceClear)
    if not targetSrc or not gangRow then return end
    local spots = decodeSpots(gangRow.locations)

    local blipSpot = spots.blip or spots.boss or spots.garage or spots.locker or spots.stash or spots.cloakroom or spots.craft
    if forceClear or not blipSpot or not blipSpot.x then
        TriggerClientEvent('fxgangs:client:setBlip', targetSrc, nil)
        return
    end
    TriggerClientEvent('fxgangs:client:setBlip', targetSrc, {
        x = blipSpot.x,
        y = blipSpot.y,
        z = blipSpot.z,
        name = gangRow.name
    })
end

local sendGangSpotsTo
local findPlayerGang

local function broadcastGangBlip(gangRow, forceClear)
    if not gangRow then return end
    local identifiers = {}
    if gangRow.boss_identifier then identifiers[#identifiers + 1] = gangRow.boss_identifier end
    MySQL.query('SELECT identifier FROM gang_members WHERE gang_id = ?', { gangRow.id }, function(rows)
        if rows then
            for i = 1, #rows do identifiers[#identifiers + 1] = rows[i].identifier end
        end
        local sent = {}
        for _, identifier in ipairs(identifiers) do
            local targetSrc = findSourceByIdentifier(identifier)
            if targetSrc and not sent[targetSrc] then
                sent[targetSrc] = true
                local targetIdentifier = identifier
                local target = targetSrc
                sendGangBlipTo(target, gangRow, forceClear)
                findPlayerGang(targetIdentifier, function(foundGang, foundRank, _, foundIsBoss)
                    sendGangSpotsTo(target, foundGang or gangRow, foundIsBoss, foundRank)
                end)
            end
        end
    end)
end

local function clearGangClient(srcTarget)
    if not srcTarget then return end
    TriggerClientEvent('fxgangs:client:gangSpots', srcTarget, nil)
    TriggerClientEvent('fxgangs:client:setBlip', srcTarget, nil)
    TriggerClientEvent('fxgangs:client:gangMembersOnline', srcTarget, {})
end

local function bossRankOf(row)
    for _, rank in ipairs(gangRanksOf(row)) do
        if rank.is_boss then return rank.name end
    end
    return 'Boss'
end

findPlayerGang = function(identifier, cb)
    if not identifier then return cb(nil) end

    local wanted = trim(identifier)
    local wantedNorm = normalizeIdentifier(identifier)

    local function finishMember(memberGang)

        local bossRankName = bossRankOf(memberGang)
        local hasBossRank = string.lower(tostring(memberGang.gang_rank or '')) == string.lower(bossRankName)
        local bossIdentifier = memberGang.boss_identifier
        -- The assigned boss is the boss even if their member rank differs; without one, the boss rank decides.
        local isBoss
        if bossIdentifier and trim(tostring(bossIdentifier)) ~= '' then
            isBoss = sameIdentifier(identifier, bossIdentifier)
        else
            isBoss = hasBossRank
        end
        cb(memberGang, memberGang.gang_rank, true, isBoss)
    end

    MySQL.query('SELECT * FROM gangs ORDER BY id ASC', {}, function(rows)
        local bossGang = nil
        if rows then
            for i = 1, #rows do
                local bid = rows[i].boss_identifier
                if bid and (bid == wanted or normalizeIdentifier(bid) == wantedNorm) then
                    bossGang = rows[i]
                    break
                end
            end
        end

        local function tryMember(idf, done)
            MySQL.query([[
                SELECT g.*, m.gang_rank AS gang_rank FROM gang_members m
                INNER JOIN gangs g ON g.id = m.gang_id
                WHERE m.identifier = ? LIMIT 1
            ]], { idf }, function(memberRows)
                done(memberRows and memberRows[1] or nil)
            end)
        end

        local function tryMemberAll(done)
            tryMember(wanted, function(memberGang)
                if memberGang then return done(memberGang) end
                tryMember(wantedNorm, function(memberGang2)
                    if memberGang2 then return done(memberGang2) end
                    tryMember('license:' .. wantedNorm, function(memberGang3)
                        done(memberGang3)
                    end)
                end)
            end)
        end

        if bossGang then
            return tryMemberAll(function(memberGang)
                if memberGang then

                    return finishMember(memberGang)
                end

                return cb(bossGang, bossRankOf(bossGang), true, true)
            end)
        end

        tryMemberAll(function(memberGang)
            if memberGang then return finishMember(memberGang) end
            cb(nil)
        end)
    end)
end

local function invItemCount(src, item)
    if not src or GetResourceState('ox_inventory') ~= 'started' then return 0 end
    local ok, count = pcall(function()
        return exports.ox_inventory:GetItemCount(src, item)
    end)
    if ok then return tonumber(count) or 0 end
    return 0
end

local function getCash(src, xPlayer)
    if xPlayer and xPlayer.getAccount then
        local ok, account = pcall(xPlayer.getAccount, 'money')
        if ok and account then return tonumber(account.money) or 0 end
    end
    return invItemCount(src, 'money')
end

local function addCash(src, xPlayer, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return end
    if xPlayer and xPlayer.addAccountMoney then
        xPlayer.addAccountMoney('money', amount)
    elseif xPlayer and xPlayer.addMoney then
        xPlayer.addMoney(amount)
    elseif src and GetResourceState('ox_inventory') == 'started' then
        pcall(function()
            exports.ox_inventory:AddItem(src, 'money', amount)
        end)
    end
end

local function removeCash(src, xPlayer, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return end
    if xPlayer and xPlayer.removeAccountMoney then
        xPlayer.removeAccountMoney('money', amount)
    elseif xPlayer and xPlayer.removeMoney then
        xPlayer.removeMoney(amount)
    elseif src and GetResourceState('ox_inventory') == 'started' then
        pcall(function()
            exports.ox_inventory:RemoveItem(src, 'money', amount)
        end)
    end
end

local function registerGangStash(gangId, gangName)
    if GetResourceState('ox_inventory') ~= 'started' then return end
    pcall(function()
        exports.ox_inventory:RegisterStash(
            'gang_locker_' .. gangId,
            ('Gang Locker - %s'):format(gangName or gangId),
            50,
            100000,
            false
        )
        exports.ox_inventory:RegisterStash(
            'gang_stash_' .. gangId,
            ('Gang Stash - %s'):format(gangName or gangId),
            50,
            100000,
            false
        )
    end)
end

local stashGrants = {}

local function grantStash(src, stashId)
    stashGrants[src] = { id = stashId, expires = GetGameTimer() + 10000 }
end

-- Registered stashes have no owner, so without this any client could open any gang stash by id.
local function protectStashes()
    if GetResourceState('ox_inventory') ~= 'started' then return end
    local ok, err = pcall(function()
        exports.ox_inventory:registerHook('openInventory', function(payload)
            local grant = stashGrants[payload.source]
            if grant and grant.id == payload.inventoryId and grant.expires > GetGameTimer() then return end
            if isAdmin(payload.source) then return end
            return false
        end, { inventoryFilter = { '^gang_locker_%d+$', '^gang_stash_%d+$' } })
    end)
    if not ok then print(('[P-gang] Could not protect gang stashes: %s'):format(tostring(err))) end
end

protectStashes()
AddEventHandler('onResourceStart', function(resource)
    if resource == 'ox_inventory' then SetTimeout(1000, protectStashes) end
end)

sendGangSpotsTo = function(targetSrc, gangRow, isBoss, rank)
    if not targetSrc or not gangRow then return end
    local spots = decodeSpots(gangRow.locations)
    TriggerClientEvent('fxgangs:client:gangSpots', targetSrc, {
        name = gangRow.name,
        spots = spots,
        isBoss = isBoss == true,
        rank = rank,
        bossRank = bossRankOf(gangRow)
    })
end

local function getOnlineGangMembers(gangRow, cb)
    local identifiers = {}
    if gangRow.boss_identifier and trim(tostring(gangRow.boss_identifier)) ~= '' then
        identifiers[#identifiers + 1] = { identifier = gangRow.boss_identifier, name = gangRow.boss_name, rank = bossRankOf(gangRow) }
    end

    MySQL.query('SELECT identifier, player_name, gang_rank FROM gang_members WHERE gang_id = ?', { gangRow.id }, function(rows)
        if rows then
            for i = 1, #rows do
                identifiers[#identifiers + 1] = { identifier = rows[i].identifier, name = rows[i].player_name, rank = rows[i].gang_rank }
            end
        end

        local online = {}
        local seen = {}
        for _, entry in ipairs(identifiers) do
            local memberSrc = findSourceByIdentifier(entry.identifier)
            if memberSrc and not seen[memberSrc] then
                seen[memberSrc] = true
                local memberPed = GetPlayerPed(memberSrc)
                online[#online + 1] = {
                    serverId = memberSrc,
                    name = entry.name or entry.identifier,
                    rank = entry.rank,
                    netId = memberPed ~= 0 and NetworkGetNetworkIdFromEntity(memberPed) or 0
                }
            end
        end

        cb(online)
    end)
end

local function sendOnlineMembersToGang(gangRow)
    if not gangRow then return end
    if Config.MemberBlips == false then return end

    getOnlineGangMembers(gangRow, function(online)
        for _, member in ipairs(online) do
            TriggerClientEvent('fxgangs:client:gangMembersOnline', member.serverId, online)
        end
    end)
end

local function refreshAllGangMemberLists()
    if Config.MemberBlips == false then return end
    MySQL.query('SELECT * FROM gangs ORDER BY id ASC', {}, function(rows)
        if not rows then return end
        for i = 1, #rows do
            sendOnlineMembersToGang(rows[i])
        end
    end)
end

local lastMemberCoordsAt = {}
local memberGangCache = {}
local f5State
local f5RobCooldown

RegisterNetEvent('fxgangs:server:memberCoords', function(x, y, z)
    if Config.MemberBlips == false then return end
    local src = source

    x = tonumber(x)
    y = tonumber(y)
    z = tonumber(z)
    if not x or not y or not z then return end
    if x ~= x or y ~= y or z ~= z then return end
    if math.abs(x) > 8000 or math.abs(y) > 8000 or math.abs(z) > 3000 then return end

    local now = GetGameTimer()
    if lastMemberCoordsAt[src] and now - lastMemberCoordsAt[src] < 250 then return end
    lastMemberCoordsAt[src] = now

    local xPlayer = getPlayerObject(src)
    local identifier = identifierForSource(src)
    if not identifier then return end

    local function relayCoords(gangRow, rank)
        getOnlineGangMembers(gangRow, function(online)
            local senderName = nameForSource(src)
            if not senderName then
                for _, member in ipairs(online) do
                    if member.serverId == src then
                        senderName = member.name
                        break
                    end
                end
            end

            local senderPed = GetPlayerPed(src)
            local payload = {
                serverId = src,
                name = senderName or 'Gang Member',
                rank = rank,
                netId = senderPed ~= 0 and NetworkGetNetworkIdFromEntity(senderPed) or 0,
                x = x, y = y, z = z
            }
            for _, member in ipairs(online) do
                if member.serverId ~= src then
                    TriggerClientEvent('fxgangs:client:memberCoords', member.serverId, payload)
                end
            end
        end)
    end

    local cached = memberGangCache[src]
    if cached and cached.expires > now then
        relayCoords(cached.gangRow, cached.rank)
    else
        findPlayerGang(identifier, function(gangRow, rank)
            if not gangRow then
                memberGangCache[src] = nil
                return
            end
            memberGangCache[src] = { gangRow = gangRow, rank = rank, expires = now + 4000 }
            relayCoords(gangRow, rank)
        end)
    end
end)

local function sendPlayerGangInfo(srcTarget, identifier)
    if not srcTarget or not identifier then return end
    findPlayerGang(identifier, function(gangRow, rank, _, isBoss)
        if gangRow then
            sendGangBlipTo(srcTarget, gangRow)
            sendGangSpotsTo(srcTarget, gangRow, isBoss, rank)
            sendOnlineMembersToGang(gangRow)
        else
            clearGangClient(srcTarget)
        end
    end)
end

AddEventHandler('playerDropped', function()
    lastMemberCoordsAt[source] = nil
    memberGangCache[source] = nil
    if f5State and f5State[source] then
        f5State[source] = nil
    end
    if f5State then
        for otherSrc, otherState in pairs(f5State) do
            if otherState.escortedBy == source then
                otherState.escortedBy = nil
                TriggerClientEvent('fxgangs:client:f5Escort', otherSrc, nil)
            end
            if otherState.cuffedBy == source then
                otherState.cuffedBy = nil
            end
        end
    end
    local xPlayer = getPlayerObject(source)
    local identifier = identifierForSource(source)
    if not identifier then return end
    findPlayerGang(identifier, function(gangRow)
        if gangRow then
            sendOnlineMembersToGang(gangRow)
        end
    end)
end)

AddEventHandler('esx:playerLoaded', function(playerId, xPlayer)
    local src = tonumber(playerId) or tonumber(source)
    if not src or src == 0 then return end
    local loadedPlayer = xPlayer or getPlayerObject(src)
    local identifier = playerIdentifier(loadedPlayer) or identifierForSource(src)
    if not identifier then return end

    sendPlayerGangInfo(src, identifier)
end)

RegisterNetEvent('fxgangs:server:requestGangInfo', function()
    local src = source
    local xPlayer = getPlayerObject(src)
    local identifier = identifierForSource(src)
    if identifier then
        sendPlayerGangInfo(src, identifier)
    end
end)

AddEventHandler('onResourceStart', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    SetTimeout(1500, function()
        for _, pid in ipairs(GetPlayers()) do
            local src = tonumber(pid)
            local identifier = identifierForSource(src)
            if src and identifier then
                sendPlayerGangInfo(src, identifier)
            end
        end
    end)
end)

f5State = {}
f5RobCooldown = {}

local function f5StateOf(srcTarget)
    if not f5State[srcTarget] then
        f5State[srcTarget] = {
            cuffed = false,
            cuffedBy = nil,
            escortedBy = nil,
            blindfolded = false,
            handsUp = false
        }
    end
    return f5State[srcTarget]
end

local function f5Distance(aSrc, bSrc)
    local pedA = GetPlayerPed(aSrc)
    local pedB = GetPlayerPed(bSrc)
    if pedA == 0 or pedB == 0 then return 9999.0 end
    return #(GetEntityCoords(pedA) - GetEntityCoords(pedB))
end

local function sendF5Info(actorSrc, targetSrc, gangName)
    local payload = { target = 0, gangName = gangName or '' }
    if targetSrc and targetSrc > 0 then
        if GetPlayerPed(targetSrc) ~= 0 then
            local st = f5StateOf(targetSrc)
            local pedTarget = GetPlayerPed(targetSrc)
            payload.target = targetSrc
            payload.targetName = nameForSource(targetSrc) or 'Player'
            payload.cuffed = st.cuffed == true
            payload.escortedByMe = st.escortedBy == actorSrc
            payload.escorted = st.escortedBy ~= nil
            payload.blindfolded = st.blindfolded == true
            payload.handsUp = st.handsUp == true
            payload.inVehicle = pedTarget ~= 0 and GetVehiclePedIsIn(pedTarget, false) ~= 0
        end
    end
    TriggerClientEvent('fxgangs:client:f5Info', actorSrc, payload)
end

local function f5FindVehicleNear(coords, radius)
    local ok, vehicles = pcall(function() return GetAllVehicles() end)
    if not ok or not vehicles then return nil end

    local bestVehicle, bestDist = nil, radius
    for _, vehicle in ipairs(vehicles) do
        if DoesEntityExist(vehicle) then
            local dist = #(GetEntityCoords(vehicle) - coords)
            if dist < bestDist then
                -- Seat counts are client-only natives; the target's client picks the actual seat.
                for seat = 0, 2 do
                    if GetPedInVehicleSeat(vehicle, seat) == 0 then
                        bestVehicle, bestDist = vehicle, dist
                        break
                    end
                end
            end
        end
    end
    return bestVehicle
end

RegisterNetEvent('fxgangs:server:f5Info', function(targetSrc)
    local src = source
    targetSrc = tonumber(targetSrc) or 0

    local xPlayer = getPlayerObject(src)
    local identifier = identifierForSource(src)
    if not identifier then return end

    findPlayerGang(identifier, function(gangRow)
        if not gangRow then
            TriggerClientEvent('fxgangs:client:f5Info', src, { target = 0, gangName = '', notInGang = true })
            return
        end
        if targetSrc > 0 and targetSrc ~= src and GetPlayerPed(targetSrc) ~= 0 and f5Distance(src, targetSrc) <= 6.0 then
            sendF5Info(src, targetSrc, gangRow.name)
        else
            sendF5Info(src, 0, gangRow.name)
        end
    end)
end)

RegisterNetEvent('fxgangs:server:f5Action', function(action, targetSrc)
    local src = source
    action = tostring(action or '')
    targetSrc = tonumber(targetSrc) or 0

    -- Sent by an escorted player's client when the escorter disappears, so no gang is required.
    if action == 'escortRelease' then
        local st = f5State[src]
        if st and st.escortedBy then
            local escorter = st.escortedBy
            st.escortedBy = nil
            TriggerClientEvent('fxgangs:client:f5Escort', src, nil)
            notify(escorter, 'Your escort ended.', 'inform')
        end
        return
    end

    local xPlayer = getPlayerObject(src)
    local identifier = identifierForSource(src)
    if not identifier then return end

    findPlayerGang(identifier, function(gangRow)
        if not gangRow then
            notify(src, 'Only gang members can use the criminal menu.', 'error')
            return
        end

        if action == 'handsup' then
            local st = f5StateOf(src)
            if st.cuffed then
                notify(src, 'You are handcuffed and cannot raise your hands.', 'error')
                return
            end
            st.handsUp = not st.handsUp
            TriggerClientEvent('fxgangs:client:f5SetHandsUp', src, st.handsUp)
            notify(src, st.handsUp and 'Hands up.' or 'Hands down.', 'inform')
            return
        end

        if f5StateOf(src).cuffed then
            notify(src, 'You cannot do that while handcuffed.', 'error')
            return
        end

        if targetSrc == 0 or targetSrc == src then
            notify(src, 'No player targeted. Stand close to someone and press Refresh.', 'error')
            return
        end

        if GetPlayerPed(targetSrc) == 0 then
            notify(src, 'Target not found.', 'error')
            return
        end
        local xTarget = getPlayerObject(targetSrc)

        local pedTarget = GetPlayerPed(targetSrc)
        if pedTarget == 0 or GetEntityHealth(pedTarget) <= 0 then
            notify(src, 'Target is unavailable.', 'error')
            return
        end

        local maxDist = (action == 'search' or action == 'rob') and 2.8 or 4.0
        if f5Distance(src, targetSrc) > maxDist then
            notify(src, 'Too far away from the target.', 'error')
            return
        end

        local st = f5StateOf(targetSrc)
        local targetName = nameForSource(targetSrc) or 'Player'

        if action == 'cuff' then
            if st.cuffed then
                st.cuffed = false
                st.cuffedBy = nil
                st.escortedBy = nil
                st.blindfolded = false
                st.handsUp = false
                TriggerClientEvent('fxgangs:client:f5Escort', targetSrc, nil)
                TriggerClientEvent('fxgangs:client:f5SetBlindfolded', targetSrc, false)
                TriggerClientEvent('fxgangs:client:f5SetHandsUp', targetSrc, false)
                TriggerClientEvent('fxgangs:client:f5SetCuffed', targetSrc, false)
                notify(src, ('%s was uncuffed.'):format(targetName), 'success')
                notify(targetSrc, 'You were uncuffed.', 'inform')
            else
                st.cuffed = true
                st.cuffedBy = src
                st.handsUp = false
                TriggerClientEvent('fxgangs:client:f5SetHandsUp', targetSrc, false)
                TriggerClientEvent('fxgangs:client:f5SetCuffed', targetSrc, true)
                notify(src, ('%s was handcuffed.'):format(targetName), 'success')
                notify(targetSrc, 'You were handcuffed.', 'error')
            end

        elseif action == 'search' then
            if not (st.cuffed or st.handsUp) then
                notify(src, 'Target must be handcuffed or have their hands up.', 'error')
                return
            end
            TriggerClientEvent('fxgangs:client:f5Search', src, targetSrc)
            notify(src, ('Searching %s...'):format(targetName), 'inform')

        elseif action == 'escort' then
            if not st.cuffed then
                notify(src, 'Handcuff the target before escorting.', 'error')
                return
            end
            if st.escortedBy == src then
                st.escortedBy = nil
                TriggerClientEvent('fxgangs:client:f5Escort', targetSrc, nil)
                notify(src, ('Escort of %s released.'):format(targetName), 'inform')
            elseif st.escortedBy then
                notify(src, 'This player is already being escorted by someone else.', 'error')
                return
            else
                st.escortedBy = src
                TriggerClientEvent('fxgangs:client:f5Escort', targetSrc, src)
                notify(src, ('Escorting %s. Walk and they will follow.'):format(targetName), 'success')
            end

        elseif action == 'blindfold' then
            if not st.cuffed then
                notify(src, 'Handcuff the target before blindfolding.', 'error')
                return
            end
            st.blindfolded = not st.blindfolded
            TriggerClientEvent('fxgangs:client:f5SetBlindfolded', targetSrc, st.blindfolded)
            notify(src, st.blindfolded and ('%s was blindfolded.'):format(targetName) or ('Blindfold removed from %s.'):format(targetName), 'inform')

        elseif action == 'rob' then
            if not (st.cuffed or st.handsUp) then
                notify(src, 'Target must be handcuffed or have their hands up.', 'error')
                return
            end
            local cooldownKey = src .. ':' .. targetSrc
            local nowMs = GetGameTimer()
            if f5RobCooldown[cooldownKey] and f5RobCooldown[cooldownKey] > nowMs then
                notify(src, 'You must wait before robbing this player again.', 'error')
                return
            end
            local targetCash = getCash(targetSrc, xTarget)
            if targetCash < 1 then
                notify(src, ('%s has no cash.'):format(targetName), 'error')
                return
            end
            local amount = math.floor(targetCash * math.random(5, 15) / 100)
            if amount > 1500 then amount = 1500 end
            if amount < 1 then amount = 1 end
            if amount > targetCash then amount = targetCash end
            removeCash(targetSrc, xTarget, amount)
            addCash(src, xPlayer, amount)
            f5RobCooldown[cooldownKey] = nowMs + 45000
            notify(src, ('You robbed $%d from %s.'):format(amount, targetName), 'success')
            notify(targetSrc, ('You were robbed of $%d.'):format(amount), 'error')
            print(('[P-gang] f5 rob: player %s robbed $%d from player %s'):format(tostring(src), amount, tostring(targetSrc)))

        elseif action == 'vehicleIn' then
            if not st.cuffed then
                notify(src, 'Handcuff the target first.', 'error')
                return
            end
            if GetVehiclePedIsIn(pedTarget, false) ~= 0 then
                notify(src, 'Target is already in a vehicle.', 'error')
                return
            end
            local vehicle = f5FindVehicleNear(GetEntityCoords(pedTarget), 6.0)
            if not vehicle then
                notify(src, 'No vehicle with a free seat nearby.', 'error')
                return
            end
            st.escortedBy = nil
            TriggerClientEvent('fxgangs:client:f5Escort', targetSrc, nil)
            TriggerClientEvent('fxgangs:client:f5EnterVehicle', targetSrc, NetworkGetNetworkIdFromEntity(vehicle))
            notify(src, ('%s was put in the vehicle.'):format(targetName), 'success')

        elseif action == 'vehicleOut' then
            if not st.cuffed then
                notify(src, 'Handcuff the target first.', 'error')
                return
            end
            if GetVehiclePedIsIn(pedTarget, false) == 0 then
                notify(src, 'Target is not in a vehicle.', 'error')
                return
            end
            st.escortedBy = nil
            TriggerClientEvent('fxgangs:client:f5Escort', targetSrc, nil)
            TriggerClientEvent('fxgangs:client:f5ExitVehicle', targetSrc)
            notify(src, ('%s was taken out of the vehicle.'):format(targetName), 'success')

        else
            notify(src, 'Unknown criminal menu action.', 'error')
            return
        end

        sendF5Info(src, targetSrc, gangRow.name)
    end)
end)

local function sendBossData(src, gangId)
    MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangId }, function(rows)
        if not rows or not rows[1] then return end
        local gangRow = rows[1]

        MySQL.query('SELECT * FROM gang_members WHERE gang_id = ? ORDER BY id ASC', { gangId }, function(memberRows)
            local members = {}
            local bossIdentifier = trim(tostring(gangRow.boss_identifier or ''))
            if bossIdentifier ~= '' then
                members[1] = {
                    identifier = bossIdentifier,
                    name = gangRow.boss_name or bossIdentifier,
                    rank = bossRankOf(gangRow),
                    online = findSourceByIdentifier(bossIdentifier) ~= nil,
                    isBoss = true
                }
            end
            if memberRows then
                for i = 1, #memberRows do
                    -- The boss has a member row too and is already listed above.
                    if bossIdentifier == '' or not sameIdentifier(memberRows[i].identifier, bossIdentifier) then
                        members[#members + 1] = {
                            identifier = memberRows[i].identifier,
                            name = memberRows[i].player_name or memberRows[i].identifier,
                            rank = memberRows[i].gang_rank,
                            online = findSourceByIdentifier(memberRows[i].identifier) ~= nil,
                            isBoss = false
                        }
                    end
                end
            end

            local rankNames = {}
            for _, rank in ipairs(gangRanksOf(gangRow)) do
                rankNames[#rankNames + 1] = rank.name
            end

            MySQL.query('SELECT plate, label, `stored` FROM gang_vehicles WHERE gang_id = ? ORDER BY id ASC', { gangId }, function(vehicleRows)
                local vehicles = {}
                if vehicleRows then
                    for i = 1, #vehicleRows do
                        vehicles[#vehicles + 1] = {
                            plate = vehicleRows[i].plate,
                            label = vehicleRows[i].label or vehicleRows[i].plate,
                            stored = tonumber(vehicleRows[i].stored) == 1
                        }
                    end
                end

                TriggerClientEvent('fxgangs:client:bossData', src, {
                    gangId = gangRow.id,
                    gangName = gangRow.name,
                    fund = tonumber(gangRow.fund) or 0,
                    members = members,
                    ranks = rankNames,
                    bossRank = bossRankOf(gangRow),
                    vehicles = vehicles
                })
            end)
        end)
    end)
end

local function sendGarageData(src, gangRow)
    local spots = decodeSpots(gangRow.locations)
    MySQL.query('SELECT plate, label, `stored` FROM gang_vehicles WHERE gang_id = ? ORDER BY id ASC', { gangRow.id }, function(rows)
        local vehicles = {}
        if rows then
            for i = 1, #rows do
                vehicles[#vehicles + 1] = {
                    plate = rows[i].plate,
                    label = rows[i].label or rows[i].plate,
                    stored = tonumber(rows[i].stored) == 1
                }
            end
        end

        TriggerClientEvent('fxgangs:client:garageData', src, {
            gangId = gangRow.id,
            gangName = gangRow.name,
            garage = spots.garage,
            vehicles = vehicles
        })
    end)
end

local function ensureColumn(tableName, columnName, definition, done)
    MySQL.query("SELECT COUNT(*) AS c FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?", { tableName, columnName }, function(rows)
        if rows and rows[1] and tonumber(rows[1].c) == 0 then
            MySQL.query(('ALTER TABLE %s ADD COLUMN `%s` %s'):format(tableName, columnName, definition), {}, function()
                print(('[P-gang] %s.%s column added (schema repair).'):format(tableName, columnName))
                if done then done() end
            end)
        elseif done then
            done()
        end
    end)
end

local function ensureIndex(tableName, indexName, definition, done)
    MySQL.query("SELECT COUNT(*) AS c FROM INFORMATION_SCHEMA.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND INDEX_NAME = ?", { tableName, indexName }, function(rows)
        if rows and rows[1] and tonumber(rows[1].c) == 0 then
            MySQL.query(('ALTER TABLE %s ADD %s'):format(tableName, definition), {}, function()
                print(('[P-gang] %s index %s added (schema repair).'):format(tableName, indexName))
                if done then done() end
            end)
        elseif done then
            done()
        end
    end)
end

local function ensurePrimaryKey(tableName, columnName, done)
    MySQL.query("SELECT COUNT(*) AS c FROM INFORMATION_SCHEMA.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND INDEX_NAME = 'PRIMARY'", { tableName }, function(rows)
        if rows and rows[1] and tonumber(rows[1].c) == 0 then
            MySQL.query(('ALTER TABLE %s ADD PRIMARY KEY (%s)'):format(tableName, columnName), {}, function()
                print(('[P-gang] %s primary key (%s) added (schema repair).'):format(tableName, columnName))
                if done then done() end
            end)
        elseif done then
            done()
        end
    end)
end

local function repairTable(tableName, columns, indexes, done)
    local idx = 0
    local stepIndex
    local function stepColumn()
        idx = idx + 1
        local column = columns[idx]
        if column then
            ensureColumn(tableName, column[1], column[2], stepColumn)
            return
        end
        idx = 0
        stepIndex()
    end
    stepIndex = function()
        idx = idx + 1
        local index = indexes[idx]
        if index then
            ensureIndex(tableName, index[1], index[2], stepIndex)
            return
        end
        if done then done() end
    end
    stepColumn()
end

MySQL.ready(function()
    MySQL.query("SELECT COLUMN_NAME AS name FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'users' AND COLUMN_NAME IN ('id', 'citizenid')", {}, function(rows)
        for _, row in ipairs(rows or {}) do
            local name = string.lower(tostring(row.name))
            if name == 'citizenid' then hasCitizenidColumn = true end
            if name == 'id' then hasUsersIdColumn = true end
        end
    end)

    MySQL.query([[
        CREATE TABLE IF NOT EXISTS gangs (
            id INT NOT NULL AUTO_INCREMENT,
            name VARCHAR(60) NOT NULL,
            boss_identifier VARCHAR(80) NOT NULL,
            boss_user_id INT DEFAULT NULL,
            boss_name VARCHAR(80) DEFAULT NULL,
            locations LONGTEXT DEFAULT NULL,
            ranks LONGTEXT DEFAULT NULL,
            fund INT NOT NULL DEFAULT 0,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            KEY idx_boss_identifier (boss_identifier)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]], {}, function()
        repairTable('gangs', {
            { 'id', 'INT NOT NULL AUTO_INCREMENT, ADD KEY idx_gangs_idkey (id)' },
            { 'name', "VARCHAR(60) NOT NULL DEFAULT ''" },
            { 'boss_identifier', "VARCHAR(80) NOT NULL DEFAULT ''" },
            { 'boss_user_id', 'INT DEFAULT NULL' },
            { 'boss_name', 'VARCHAR(80) DEFAULT NULL' },
            { 'locations', 'LONGTEXT DEFAULT NULL' },
            { 'ranks', 'LONGTEXT DEFAULT NULL' },
            { 'fund', 'INT NOT NULL DEFAULT 0' },
            { 'created_at', 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP' },
        }, {
            { 'idx_boss_identifier', 'KEY idx_boss_identifier (boss_identifier)' },
        }, function()
            ensurePrimaryKey('gangs', 'id', function()
                print('[P-gang] gangs table ready.')
            end)
        end)
    end)

    CreateThread(function()
        Wait(4000)
        for _, pid in ipairs(GetPlayers()) do
            local onlineSrc = tonumber(pid)
            local onlineIdentifier = identifierForSource(onlineSrc)
            if onlineIdentifier then
                sendPlayerGangInfo(onlineSrc, onlineIdentifier)
            end
        end
    end)

    CreateThread(function()
        Wait(4000)
        if GetResourceState('ox_inventory') == 'started' then
            MySQL.query('SELECT id, name FROM gangs', {}, function(rows)
                if rows then
                    for i = 1, #rows do
                        registerGangStash(rows[i].id, rows[i].name)
                    end
                end
            end)
        end
    end)

    MySQL.query([[
        CREATE TABLE IF NOT EXISTS gang_members (
            id INT NOT NULL AUTO_INCREMENT,
            gang_id INT NOT NULL,
            identifier VARCHAR(80) NOT NULL,
            user_id INT DEFAULT NULL,
            player_name VARCHAR(80) DEFAULT NULL,
            gang_rank VARCHAR(40) NOT NULL DEFAULT '1',
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (id),
            UNIQUE KEY idx_gang_member (gang_id, identifier),
            KEY idx_member_identifier (identifier)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]], {}, function()
        repairTable('gang_members', {
            { 'id', 'INT NOT NULL AUTO_INCREMENT, ADD KEY idx_members_idkey (id)' },
            { 'gang_id', 'INT NOT NULL DEFAULT 0' },
            { 'identifier', "VARCHAR(80) NOT NULL DEFAULT ''" },
            { 'user_id', 'INT DEFAULT NULL' },
            { 'player_name', 'VARCHAR(80) DEFAULT NULL' },
            { 'gang_rank', "VARCHAR(40) NOT NULL DEFAULT '1'" },
            { 'created_at', 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP' },
        }, {}, function()
            ensurePrimaryKey('gang_members', 'id', function()
                MySQL.update('DELETE FROM gang_members WHERE gang_id = 0', {}, function()
                    MySQL.update([[
                        DELETE m1 FROM gang_members m1
                        INNER JOIN gang_members m2
                            ON m1.gang_id = m2.gang_id
                            AND m1.identifier = m2.identifier
                            AND m1.id > m2.id
                    ]], {}, function()
                        ensureIndex('gang_members', 'idx_gang_member', 'UNIQUE KEY idx_gang_member (gang_id, identifier)', function()
                            ensureIndex('gang_members', 'idx_member_identifier', 'KEY idx_member_identifier (identifier)', function()
                                print('[P-gang] gang_members table ready.')
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)

    MySQL.query([[
        CREATE TABLE IF NOT EXISTS gang_outfits (
            id INT NOT NULL AUTO_INCREMENT,
            gang_id INT NOT NULL,
            rank_name VARCHAR(40) NOT NULL DEFAULT '',
            data LONGTEXT DEFAULT NULL,
            PRIMARY KEY (id),
            UNIQUE KEY idx_gang_outfit (gang_id, rank_name),
            KEY idx_outfits_gang (gang_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]], {}, function()
        repairTable('gang_outfits', {
            { 'id', 'INT NOT NULL AUTO_INCREMENT, ADD KEY idx_outfits_idkey (id)' },
            { 'gang_id', 'INT NOT NULL DEFAULT 0' },
            { 'rank_name', "VARCHAR(40) NOT NULL DEFAULT ''" },
            { 'data', 'LONGTEXT DEFAULT NULL' },
        }, {
            { 'idx_outfits_gang', 'KEY idx_outfits_gang (gang_id)' },
        }, function()
            ensurePrimaryKey('gang_outfits', 'id', function()
                MySQL.update('DELETE FROM gang_outfits WHERE gang_id = 0', {}, function()
                    MySQL.update([[
                        DELETE o1 FROM gang_outfits o1
                        INNER JOIN gang_outfits o2
                            ON o1.gang_id = o2.gang_id
                            AND o1.rank_name = o2.rank_name
                            AND o1.id > o2.id
                    ]], {}, function()
                        ensureIndex('gang_outfits', 'idx_gang_outfit', 'UNIQUE KEY idx_gang_outfit (gang_id, rank_name)', function()
                            print('[P-gang] gang_outfits table ready.')
                        end)
                    end)
                end)
            end)
        end)
    end)

    MySQL.query([[
        CREATE TABLE IF NOT EXISTS gang_vehicles (
            id INT NOT NULL AUTO_INCREMENT,
            gang_id INT NOT NULL,
            plate VARCHAR(16) NOT NULL,
            model BIGINT NOT NULL DEFAULT 0,
            label VARCHAR(64) DEFAULT NULL,
            props LONGTEXT DEFAULT NULL,
            `stored` TINYINT NOT NULL DEFAULT 1,
            PRIMARY KEY (id),
            UNIQUE KEY idx_gang_plate (gang_id, plate),
            KEY idx_vehicles_gang (gang_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]], {}, function()
        repairTable('gang_vehicles', {
            { 'id', 'INT NOT NULL AUTO_INCREMENT, ADD KEY idx_vehicles_idkey (id)' },
            { 'gang_id', 'INT NOT NULL DEFAULT 0' },
            { 'plate', "VARCHAR(16) NOT NULL DEFAULT ''" },
            { 'model', 'BIGINT NOT NULL DEFAULT 0' },
            { 'label', 'VARCHAR(64) DEFAULT NULL' },
            { 'props', 'LONGTEXT DEFAULT NULL' },
            { 'stored', 'TINYINT NOT NULL DEFAULT 1' },
        }, {
            { 'idx_vehicles_gang', 'KEY idx_vehicles_gang (gang_id)' },
        }, function()
            ensurePrimaryKey('gang_vehicles', 'id', function()
                MySQL.update('DELETE FROM gang_vehicles WHERE gang_id = 0', {}, function()
                    MySQL.update([[
                        DELETE v1 FROM gang_vehicles v1
                        INNER JOIN gang_vehicles v2
                            ON v1.gang_id = v2.gang_id
                            AND v1.plate = v2.plate
                            AND v1.id > v2.id
                    ]], {}, function()
                        ensureIndex('gang_vehicles', 'idx_gang_plate', 'UNIQUE KEY idx_gang_plate (gang_id, plate)', function()
                            print('[P-gang] gang_vehicles table ready.')
                        end)
                    end)
                end)
            end)
        end)
    end)
end)

RegisterCommand('gangs', function(source)
    if not source or source == 0 then return end

    if not isAdmin(source) then
        local deniedGroup = adminSystemGroup(source) or getGroup(getPlayerObject(source)) or 'none'
        notify(source, ('No permission to open the gang admin panel. Your group: %s'):format(deniedGroup), 'error')
        return
    end

    local group = adminSystemGroup(source)
    if not isAdminGroup(group) then
        local xPlayer = getPlayerObject(source)
        group = (xPlayer and getGroup(xPlayer)) or 'admin'
    end
    TriggerClientEvent('fxgangs:client:openUI', source, {
        name = nameForSource(source) or 'Admin',
        group = group
    })
end, false)

RegisterNetEvent('fxgangs:server:getGangs', function()
    local src = source
    if not isAdmin(src) then return end
    sendGangs(src)
end)

local function bossNameFromRow(row)
    local fullName = trim(((row.firstname or '') .. ' ' .. (row.lastname or '')))
    if fullName ~= '' then return fullName end
    return row.identifier or row.citizenid or 'Unknown'
end

local function resolvePlayer(input, cb)
    input = trim(input)
    if input == '' then return cb(nil) end

    if not ESX then
        local sid = tonumber(input)
        if sid and GetPlayerName(sid) then
            return cb({ identifier = identifierForSource(sid), userId = nil, name = GetPlayerName(sid) })
        end
        for _, pid in ipairs(GetPlayers()) do
            local onlineSrc = tonumber(pid)
            if onlineSrc and GetPlayerName(onlineSrc) == input then
                return cb({ identifier = identifierForSource(onlineSrc), userId = nil, name = input })
            end
        end
        return cb(nil)
    end

    local function bossFromRow(row)
        return {
            identifier = row.identifier or row.citizenid,
            userId = row.id,
            name = bossNameFromRow(row)
        }
    end

    local function queryUser(where, param, done)
        MySQL.query('SELECT * FROM users WHERE ' .. where .. ' LIMIT 1', { param }, function(rows)
            if rows and rows[1] then done(bossFromRow(rows[1])) else done(nil) end
        end)
    end

    local function byIdentifier(identifier, done)
        if not identifier then return done(nil) end
        local stripped = normalizeIdentifier(identifier)
        queryUser('identifier = ?', identifier, function(boss)
            if boss then return done(boss) end
            queryUser('identifier = ?', stripped, function(boss2)
                if boss2 then return done(boss2) end
                queryUser('identifier = ?', 'license:' .. stripped, function(boss3)
                    if boss3 then return done(boss3) end
                    done(nil)
                end)
            end)
        end)
    end

    local function withOnlinePlayer(xOnline)
        local identifier = playerIdentifier(xOnline)
        if not identifier then return false end
        byIdentifier(identifier, function(boss)
            if boss then
                cb(boss)
            else
                cb({ identifier = identifier, userId = nil, name = playerName(xOnline) or identifier })
            end
        end)
        return true
    end

    local stepDbIdentifier
    local function stepDbCitizenid()
        if not hasCitizenidColumn then
            print(('[P-gang] resolvePlayer failed for input "%s"'):format(input))
            return cb(nil)
        end
        queryUser('citizenid = ?', input, function(boss)
            if boss then return cb(boss) end
            print(('[P-gang] resolvePlayer failed for input "%s"'):format(input))
            cb(nil)
        end)
    end
    stepDbIdentifier = function()
        queryUser('identifier = ?', input, function(boss)
            if boss then return cb(boss) end
            stepDbCitizenid()
        end)
    end

    local serverId = tonumber(input)
    if serverId then
        local xOnline = getPlayerObject(serverId)
        if xOnline and withOnlinePlayer(xOnline) then return end
    end

    for _, pid in ipairs(GetPlayers()) do
        local xPlayer = getPlayerObject(tonumber(pid))
        if xPlayer then
            local candidates = { tostring(pid) }
            if xPlayer.citizenid then candidates[#candidates + 1] = tostring(xPlayer.citizenid) end
            if xPlayer.dbhId then candidates[#candidates + 1] = tostring(xPlayer.dbhId) end
            if xPlayer.get then
                local ok, cid = pcall(xPlayer.get, 'citizenid')
                if ok and cid then candidates[#candidates + 1] = tostring(cid) end
                local ok2, dbid = pcall(xPlayer.get, 'id')
                if ok2 and dbid then candidates[#candidates + 1] = tostring(dbid) end
            end

            for _, candidate in ipairs(candidates) do
                if candidate == input and withOnlinePlayer(xPlayer) then return end
            end
        end
    end

    if serverId and hasUsersIdColumn then
        queryUser('id = ?', serverId, function(boss)
            if boss then return cb(boss) end
            stepDbIdentifier()
        end)
    else
        stepDbIdentifier()
    end
end

local resolveBoss = resolvePlayer

RegisterCommand('setgang', function(src, args)
    if not src or src == 0 then return end

    if not isAdmin(src) then
        notify(src, 'You do not have permission to use this command.', 'error')
        return
    end

    local targetInput = args[1]
    local gangInput = args[2]
    local rank = args[3]

    if not targetInput or not gangInput or not rank then
        notify(src, 'Usage: /setgang [playerId] [gangName] [rank] - e.g. /setgang 5 Cartel Boss', 'info')
        return
    end

    rank = trim(rank)
    if #rank > 40 then rank = rank:sub(1, 40) end

    local function applyToGang(gangRow)
        resolvePlayer(targetInput, function(target)
            if not target or not target.identifier then
                notify(src, 'Player not found. Enter a correct player ID.', 'error')
                print(('[P-gang] setgang failed: player not found for input "%s"'):format(tostring(targetInput)))
                return
            end

            local definedRanks = gangRanksOf(gangRow)
            local finalRank = rank
            if #definedRanks > 0 then
                local matched = nil
                local rankIndex = tonumber(rank)
                if rankIndex and definedRanks[rankIndex] then
                    matched = definedRanks[rankIndex].name
                else
                    for _, definedRank in ipairs(definedRanks) do
                        if string.lower(definedRank.name) == string.lower(rank) then
                            matched = definedRank.name
                            break
                        end
                    end
                end
                if not matched then
                    local names = {}
                    for _, definedRank in ipairs(definedRanks) do names[#names + 1] = definedRank.name end
                    notify(src, ('Invalid rank "%s". Valid ranks: %s'):format(rank, table.concat(names, ', ')), 'error')
                    return
                end
                finalRank = matched
            end

            local bossRankName = bossRankOf(gangRow)
            local gangHasBoss = gangRow.boss_identifier ~= nil and trim(tostring(gangRow.boss_identifier)) ~= ''
            local rankIsBossRank = #definedRanks > 0 and string.lower(finalRank) == string.lower(bossRankName)
            local becomesBoss = (not gangHasBoss) or rankIsBossRank

            if gangHasBoss and sameIdentifier(target.identifier, gangRow.boss_identifier) and not becomesBoss then
                notify(src, ('This player is already the boss of "%s".'):format(gangRow.name), 'info')
                return
            end

            MySQL.query('SELECT id FROM gangs WHERE boss_identifier = ? LIMIT 1', { target.identifier }, function(bossRows)
                if bossRows and bossRows[1] and tonumber(bossRows[1].id) ~= tonumber(gangRow.id) then
                    notify(src, 'This player is the boss of another gang.', 'error')
                    return
                end

                MySQL.update('DELETE FROM gang_members WHERE identifier = ? AND gang_id != ?', { target.identifier, gangRow.id }, function()
                    local function doUpsert()
                        if becomesBoss and #definedRanks > 0 then
                            finalRank = bossRankName
                        end
                        MySQL.query([[
                        INSERT INTO gang_members (gang_id, identifier, user_id, player_name, gang_rank)
                        VALUES (?, ?, ?, ?, ?)
                        ON DUPLICATE KEY UPDATE
                            user_id = VALUES(user_id),
                            player_name = VALUES(player_name),
                            gang_rank = VALUES(gang_rank)
                    ]], { gangRow.id, target.identifier, target.userId, target.name, finalRank }, function()
                        if becomesBoss then
                            notify(src, ('%s is now the boss of "%s" (rank: %s).'):format(target.name, gangRow.name, finalRank), 'success')
                        else
                            notify(src, ('%s added to "%s" (rank: %s).'):format(target.name, gangRow.name, finalRank), 'success')
                        end

                        local targetSrc = findSourceByIdentifier(target.identifier)
                        if targetSrc then
                            if becomesBoss then
                                notify(targetSrc, ('You are now the boss of "%s".'):format(gangRow.name), 'success')
                            else
                                notify(targetSrc, ('You joined the gang "%s" (rank: %s).'):format(gangRow.name, finalRank), 'success')
                            end
                            sendPlayerGangInfo(targetSrc, target.identifier)
                        end
                        refreshAllGangMemberLists()

                        print(('[P-gang] setgang: %s (%s) -> gang "%s" rank %s boss=%s by admin %s'):format(tostring(target.name), tostring(target.identifier), gangRow.name, finalRank, tostring(becomesBoss), tostring(src)))
                        sendGangs(src)
                        end)
                    end

                    if not becomesBoss then
                        doUpsert()
                        return
                    end

                    local previousBoss = gangHasBoss and gangRow.boss_identifier or nil
                    MySQL.update('UPDATE gangs SET boss_identifier = ?, boss_user_id = ?, boss_name = ? WHERE id = ?', { target.identifier, target.userId, target.name, gangRow.id }, function()
                        if previousBoss and not sameIdentifier(previousBoss, target.identifier) then
                            local demoteRank = '1'
                            for _, definedRank in ipairs(definedRanks) do
                                if not definedRank.is_boss then
                                    demoteRank = definedRank.name
                                    break
                                end
                            end
                            MySQL.update('UPDATE gang_members SET gang_rank = ? WHERE gang_id = ? AND identifier = ?', { demoteRank, gangRow.id, previousBoss }, function()
                                local previousSrc = findSourceByIdentifier(previousBoss)
                                if previousSrc then
                                    notify(previousSrc, ('You are no longer the boss of "%s". Your rank is now "%s".'):format(gangRow.name, demoteRank), 'info')
                                    sendPlayerGangInfo(previousSrc, previousBoss)
                                end
                                doUpsert()
                            end)
                        else
                            doUpsert()
                        end
                    end)
                end)
            end)
        end)
    end

    local function lookupByName()
        MySQL.query('SELECT * FROM gangs WHERE LOWER(name) = LOWER(?) LIMIT 1', { gangInput }, function(rows)
            if rows and rows[1] then
                applyToGang(rows[1])
            else
                notify(src, 'Gang not found. Create it first with /gangs.', 'error')
                print(('[P-gang] setgang failed: gang not found for input "%s"'):format(tostring(gangInput)))
            end
        end)
    end

    local gangIdInput = tonumber(gangInput)
    if gangIdInput then
        MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangIdInput }, function(rows)
            if rows and rows[1] then
                applyToGang(rows[1])
            else
                lookupByName()
            end
        end)
    else
        lookupByName()
    end
end, false)

RegisterNetEvent('fxgangs:server:addGangRank', function(gangId, rankName)
    local src = source
    if not isAdmin(src) then return end
    gangId = tonumber(gangId)
    rankName = trim(rankName)
    if not gangId or rankName == '' then return end
    if #rankName > 24 then rankName = rankName:sub(1, 24) end

    MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangId }, function(rows)
        if not rows or not rows[1] then
            notify(src, 'Gang not found.', 'error')
            return
        end

        local ranks = gangRanksOf(rows[1])
        if #ranks >= (Config.MaxRanks or 10) then
            notify(src, ('This gang already has the maximum of %d ranks.'):format(Config.MaxRanks or 10), 'error')
            return
        end

        for _, existing in ipairs(ranks) do
            if string.lower(existing.name) == string.lower(rankName) then
                notify(src, 'A rank with this name already exists.', 'error')
                return
            end
        end

        ranks[#ranks + 1] = { name = rankName, is_boss = false }
        saveGangRanks(gangId, ranks, function()
            notify(src, ('Rank "%s" added.'):format(rankName), 'success')
            sendGangs(src)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:removeGangRank', function(gangId, rankName)
    local src = source
    if not isAdmin(src) then return end
    gangId = tonumber(gangId)
    rankName = trim(rankName)
    if not gangId or rankName == '' then return end

    MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangId }, function(rows)
        if not rows or not rows[1] then
            notify(src, 'Gang not found.', 'error')
            return
        end

        local ranks = gangRanksOf(rows[1])
        local remaining = {}
        local removed = false
        for _, existing in ipairs(ranks) do
            if string.lower(existing.name) == string.lower(rankName) then
                removed = true
            else
                remaining[#remaining + 1] = existing
            end
        end

        if not removed then
            notify(src, 'Rank not found.', 'error')
            return
        end

        saveGangRanks(gangId, remaining, function()

            local fallback = remaining[1] and remaining[1].name or '1'
            MySQL.update('UPDATE gang_members SET gang_rank = ? WHERE gang_id = ? AND LOWER(gang_rank) = LOWER(?)', { fallback, gangId, rankName }, function()
                notify(src, ('Rank "%s" removed.'):format(rankName), 'success')
                sendGangs(src)
            end)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:setBossRank', function(gangId, rankName)
    local src = source
    if not isAdmin(src) then return end
    gangId = tonumber(gangId)
    rankName = trim(rankName)
    if not gangId or rankName == '' then return end

    MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangId }, function(rows)
        if not rows or not rows[1] then
            notify(src, 'Gang not found.', 'error')
            return
        end

        local gangRow = rows[1]
        if not gangRow.boss_identifier or trim(tostring(gangRow.boss_identifier)) == '' then
            notify(src, 'This gang has no boss yet. Set one first with /setgang.', 'error')
            return
        end

        local ranks = gangRanksOf(gangRow)
        local found = nil
        for _, existing in ipairs(ranks) do
            existing.is_boss = string.lower(existing.name) == string.lower(rankName)
            if existing.is_boss then found = existing.name end
        end

        if not found then
            notify(src, 'Rank not found.', 'error')
            return
        end

        saveGangRanks(gangId, ranks, function()

            MySQL.query([[
                INSERT INTO gang_members (gang_id, identifier, user_id, player_name, gang_rank)
                VALUES (?, ?, ?, ?, ?)
                ON DUPLICATE KEY UPDATE gang_rank = VALUES(gang_rank)
            ]], { gangId, gangRow.boss_identifier, gangRow.boss_user_id, gangRow.boss_name, found }, function()
                local bossSrc = findSourceByIdentifier(gangRow.boss_identifier)
                if bossSrc then
                    sendPlayerGangInfo(bossSrc, gangRow.boss_identifier)
                end
                notify(src, ('Rank "%s" is now recognised as the boss rank.'):format(found), 'success')
                sendGangs(src)
            end)
        end)
    end)
end)

local function createGangNoBoss(src, name)
    MySQL.query('SELECT * FROM gangs WHERE LOWER(name) = LOWER(?) LIMIT 1', { name }, function(rows)
        if rows and rows[1] then
            TriggerClientEvent('fxgangs:client:gangCreated', src, formatGang(rows[1]))
            sendGangs(src)
            notify(src, 'A gang with this name already exists — opened its configuration.', 'info')
            return
        end

        MySQL.insert(
            'INSERT INTO gangs (name, boss_identifier, boss_user_id, boss_name, locations) VALUES (?, ?, ?, ?, ?)',
            { name, '', nil, nil, '{}' },
            function()
                MySQL.query('SELECT * FROM gangs WHERE LOWER(name) = LOWER(?) ORDER BY id DESC LIMIT 1', { name }, function(backRows)
                    if not backRows or not backRows[1] then
                        notify(src, 'Database error while creating the gang. Check the server console.', 'error')
                        print(('[P-gang] createGang failed: could not read back gang "%s"'):format(name))
                        return
                    end

                    registerGangStash(backRows[1].id, backRows[1].name)
                    TriggerClientEvent('fxgangs:client:gangCreated', src, formatGang(backRows[1]))
                    sendGangs(src)
                    notify(src, ('Gang "%s" created. Set its boss with /setgang <playerId> %s <bossRank>.'):format(name, name), 'info')
                    print(('[P-gang] Gang created (no boss yet): "%s"'):format(name))
                end)
            end
        )
    end)
end

RegisterNetEvent('fxgangs:server:createGang', function(name, bossInput)
    local src = source
    if not isAdmin(src) then
        notify(src, 'You do not have permission to use the gang admin panel.', 'error')
        return
    end

    name = trim(name)
    if #name < 2 then
        notify(src, 'Gang name is too short.', 'error')
        return
    end
    if #name > 60 then
        notify(src, 'Gang name is too long (max 60 characters).', 'error')
        return
    end

    bossInput = trim(bossInput)
    if bossInput == '' then
        createGangNoBoss(src, name)
        return
    end

    resolveBoss(bossInput, function(boss)
        if not boss then
            notify(src, 'Boss not found. Enter a correct ID (online ID, database ID or identifier).', 'error')
            print(('[P-gang] createGang failed: boss not found for input "%s" (gang "%s", admin %s)'):format(tostring(bossInput), name, tostring(src)))
            return
        end

        MySQL.query('SELECT id FROM gangs WHERE LOWER(name) = LOWER(?) LIMIT 1', { name }, function(nameRows)
            if nameRows and nameRows[1] then
                MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { nameRows[1].id }, function(rows)
                    if rows and rows[1] and sameIdentifier(rows[1].boss_identifier, boss.identifier) then
                        TriggerClientEvent('fxgangs:client:gangCreated', src, formatGang(rows[1]))
                        sendGangs(src)
                        notify(src, 'This gang already exists — opened its configuration.', 'info')
                    else
                        notify(src, 'A gang with this name already exists.', 'error')
                    end
                end)
                return
            end

            MySQL.query('SELECT id FROM gangs WHERE boss_identifier = ? LIMIT 1', { boss.identifier }, function(bossRows)
                if bossRows and bossRows[1] then
                    MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { bossRows[1].id }, function(rows)
                        if rows and rows[1] then
                            TriggerClientEvent('fxgangs:client:gangCreated', src, formatGang(rows[1]))
                            sendGangs(src)
                        end
                    end)
                    notify(src, 'This boss already has a gang — opened its configuration.', 'info')
                    return
                end

                MySQL.insert(
                    'INSERT INTO gangs (name, boss_identifier, boss_user_id, boss_name, locations) VALUES (?, ?, ?, ?, ?)',
                    { name, boss.identifier, boss.userId, boss.name, '{}' },
                    function()

                        MySQL.query('SELECT * FROM gangs WHERE boss_identifier = ? ORDER BY id DESC LIMIT 1', { boss.identifier }, function(rows)
                            if not rows or not rows[1] then
                                notify(src, 'Database error while creating the gang. Check the server console.', 'error')
                                print(('[P-gang] createGang failed: could not read back gang "%s" for boss %s'):format(name, tostring(boss.identifier)))
                                return
                            end

                            local gang = formatGang(rows[1])
                            registerGangStash(rows[1].id, rows[1].name)
                            TriggerClientEvent('fxgangs:client:gangCreated', src, gang)
                            sendGangs(src)

                            local bossSrc = findSourceByIdentifier(boss.identifier)
                            if bossSrc then
                                notify(bossSrc, ('You are now the boss of "%s".'):format(name), 'success')
                                sendPlayerGangInfo(bossSrc, boss.identifier)
                            end

                            print(('[P-gang] Gang created: "%s" boss=%s (%s)'):format(name, tostring(boss.identifier), tostring(boss.name)))
                        end)
                    end
                )
            end)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:deleteGang', function(gangId)
    local src = source
    if not isAdmin(src) then return end
    gangId = tonumber(gangId)
    if not gangId then return end

    MySQL.query('SELECT boss_identifier AS identifier FROM gangs WHERE id = ? UNION SELECT identifier FROM gang_members WHERE gang_id = ?', { gangId, gangId }, function(people)
        MySQL.update('DELETE FROM gang_members WHERE gang_id = ?', { gangId }, function()
            MySQL.update('DELETE FROM gang_vehicles WHERE gang_id = ?', { gangId }, function()
                MySQL.update('DELETE FROM gang_outfits WHERE gang_id = ?', { gangId }, function()
                    MySQL.update('DELETE FROM gangs WHERE id = ?', { gangId }, function()
                        for _, person in ipairs(people or {}) do
                            local targetSrc = person.identifier ~= '' and findSourceByIdentifier(person.identifier)
                            if targetSrc then
                                memberGangCache[targetSrc] = nil
                                clearGangClient(targetSrc)
                            end
                        end
                        notify(src, 'Gang deleted.', 'success')
                        sendGangs(src)
                    end)
                end)
            end)
        end)
    end)
end)

local function round2(n)
    n = tonumber(n) or 0.0
    return math.floor(n * 100 + 0.5) / 100
end

local function updateGangSpot(src, gangId, spotKey, spotData)
    gangId = tonumber(gangId)
    if not gangId or not Config.SpotByKey[spotKey] then return end

    MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangId }, function(rows)
        if not rows or not rows[1] then
            notify(src, 'Gang not found.', 'error')
            return
        end

        local spots = decodeSpots(rows[1].locations)
        spots[spotKey] = spotData

        MySQL.update('UPDATE gangs SET locations = ? WHERE id = ?', { json.encode(spots), gangId }, function()
            local spot = Config.SpotByKey[spotKey]

            MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangId }, function(blipRows)
                if blipRows and blipRows[1] then
                    broadcastGangBlip(blipRows[1])
                end
            end)

            if spotData then
                notify(src, ('"%s" location saved for this gang.'):format(spot.label), 'success')
                sendGangs(src)

                TriggerClientEvent('fxgangs:client:spotSaved', src, gangId)
            else
                notify(src, ('"%s" location removed.'):format(spot.label), 'info')
                sendGangs(src)
            end
        end)
    end)
end

RegisterNetEvent('fxgangs:server:setSpot', function(gangId, spotKey, coords, heading)
    local src = source
    if not isAdmin(src) then return end
    if type(coords) ~= 'table' then return end

    updateGangSpot(src, gangId, spotKey, {
        x = round2(coords.x),
        y = round2(coords.y),
        z = round2(coords.z),
        h = round2(heading or 0.0)
    })
end)

RegisterNetEvent('fxgangs:server:clearSpot', function(gangId, spotKey)
    local src = source
    if not isAdmin(src) then return end
    updateGangSpot(src, gangId, spotKey, nil)
end)

local function withPlayerGang(src, cb)
    local xPlayer = getPlayerObject(src)
    local identifier = identifierForSource(src)
    if not identifier then return end
    findPlayerGang(identifier, function(gangRow, rank, isMember, isBoss)
        cb(gangRow, rank, isMember, isBoss, identifier, xPlayer)
    end)
end

RegisterNetEvent('fxgangs:server:bossOpen', function()
    local src = source
    withPlayerGang(src, function(gangRow, rank, isMember, isBoss, identifier)
        if not gangRow then
            notify(src, 'You are not in a gang.', 'error')
            return
        end
        if not isBoss then
            local bossRankName = bossRankOf(gangRow)
            if string.lower(tostring(rank or '')) == string.lower(bossRankName) then
                notify(src, ('Only the gang boss (rank "%s") can open the Boss Menu. You are not the gang boss.'):format(bossRankName), 'error')
            else
                notify(src, ('Boss Menu is locked. Only the gang boss (rank "%s") can open it.'):format(bossRankName), 'error')
            end
            return
        end
        sendBossData(src, gangRow.id)
    end)
end)

RegisterNetEvent('fxgangs:server:bossDeposit', function(amount)
    local src = source
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return end

    withPlayerGang(src, function(gangRow, rank, isMember, isBoss, identifier, xPlayer)
        if not gangRow or not isBoss then return end
        if getCash(src, xPlayer) < amount then
            notify(src, 'You do not have enough cash.', 'error')
            return
        end
        removeCash(src, xPlayer, amount)
        MySQL.update('UPDATE gangs SET fund = COALESCE(fund, 0) + ? WHERE id = ?', { amount, gangRow.id }, function()
            notify(src, ('Deposited $%d to the gang fund.'):format(amount), 'success')
            sendBossData(src, gangRow.id)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:bossWithdraw', function(amount)
    local src = source
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return end

    withPlayerGang(src, function(gangRow, rank, isMember, isBoss, identifier, xPlayer)
        if not gangRow or not isBoss then return end
        if (tonumber(gangRow.fund) or 0) < amount then
            notify(src, 'The gang fund does not have enough money.', 'error')
            return
        end
        -- The condition stops two quick withdrawals from taking the fund below zero.
        MySQL.update('UPDATE gangs SET fund = COALESCE(fund, 0) - ? WHERE id = ? AND COALESCE(fund, 0) >= ?', { amount, gangRow.id, amount }, function(affected)
            if not affected or affected == 0 then
                notify(src, 'The gang fund does not have enough money.', 'error')
                return
            end
            addCash(src, xPlayer, amount)
            notify(src, ('Withdrew $%d from the gang fund.'):format(amount), 'success')
            sendBossData(src, gangRow.id)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:bossSetRank', function(targetIdentifier, rankName)
    local src = source
    targetIdentifier = trim(targetIdentifier)
    rankName = trim(rankName)
    if targetIdentifier == '' or rankName == '' then return end

    withPlayerGang(src, function(gangRow, rank, isMember, isBoss)
        if not gangRow or not isBoss then return end
        if sameIdentifier(targetIdentifier, gangRow.boss_identifier) then return end

        local defined = gangRanksOf(gangRow)
        if #defined > 0 then
            local matched = nil
            for _, definedRank in ipairs(defined) do
                if string.lower(definedRank.name) == string.lower(rankName) then
                    matched = definedRank.name
                end
            end
            if not matched then
                notify(src, 'Invalid rank for this gang.', 'error')
                return
            end
            rankName = matched
        end

        if string.lower(rankName) == string.lower(bossRankOf(gangRow)) then
            notify(src, 'The boss rank can only be assigned by an admin with /setgang.', 'error')
            return
        end

        MySQL.update('UPDATE gang_members SET gang_rank = ? WHERE gang_id = ? AND identifier = ?', { rankName, gangRow.id, targetIdentifier }, function(affected)
            if affected and affected > 0 then
                notify(src, ('%s is now rank "%s".'):format(targetIdentifier, rankName), 'success')
                local targetSrc = findSourceByIdentifier(targetIdentifier)
                if targetSrc then
                    notify(targetSrc, ('Your gang rank is now "%s".'):format(rankName), 'success')
                end
            end

            sendOnlineMembersToGang(gangRow)
            sendBossData(src, gangRow.id)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:bossFire', function(targetIdentifier)
    local src = source
    targetIdentifier = trim(targetIdentifier)
    if targetIdentifier == '' then return end

    withPlayerGang(src, function(gangRow, rank, isMember, isBoss)
        if not gangRow or not isBoss then return end
        if sameIdentifier(targetIdentifier, gangRow.boss_identifier) then return end

        MySQL.update('DELETE FROM gang_members WHERE gang_id = ? AND identifier = ?', { gangRow.id, targetIdentifier }, function(affected)
            if affected and affected > 0 then
                notify(src, 'Member removed from the gang.', 'success')
                local targetSrc = findSourceByIdentifier(targetIdentifier)
                if targetSrc then
                    clearGangClient(targetSrc)
                    notify(targetSrc, ('You were removed from the gang "%s".'):format(gangRow.name), 'error')
                end
            end
            sendOnlineMembersToGang(gangRow)
            sendBossData(src, gangRow.id)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:lockerOpen', function()
    local src = source
    withPlayerGang(src, function(gangRow)
        if not gangRow then
            notify(src, 'You are not in a gang.', 'error')
            return
        end
        if GetResourceState('ox_inventory') ~= 'started' then
            notify(src, 'ox_inventory is not started.', 'error')
            return
        end
        registerGangStash(gangRow.id, gangRow.name)
        grantStash(src, 'gang_locker_' .. gangRow.id)
        TriggerClientEvent('fxgangs:client:openLockerInventory', src, 'gang_locker_' .. gangRow.id)
    end)
end)

local function garageSpotOf(gangRow)
    local spots = decodeSpots(gangRow.locations)
    return spots.garage
end

local function playerNearSpot(src, spot, maxDist)
    if not spot or not spot.x then return false end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local coords = GetEntityCoords(ped)
    local dx = coords.x - spot.x
    local dy = coords.y - spot.y
    local dz = coords.z - spot.z
    return math.sqrt(dx * dx + dy * dy + dz * dz) <= (maxDist or 15.0)
end

RegisterNetEvent('fxgangs:server:garageOpen', function()
    local src = source
    withPlayerGang(src, function(gangRow)
        if not gangRow then
            notify(src, 'You are not in a gang.', 'error')
            return
        end
        sendGarageData(src, gangRow)
    end)
end)

RegisterNetEvent('fxgangs:server:garageStore', function(props)
    local src = source
    if type(props) ~= 'table' then return end

    local plate = trim(string.upper(tostring(props.plate or '')))
    local model = tonumber(props.model) or 0
    if plate == '' or model == 0 then return end

    withPlayerGang(src, function(gangRow)
        if not gangRow then return end

        if not playerNearSpot(src, garageSpotOf(gangRow), 15.0) then
            notify(src, 'You are not at the gang garage.', 'error')
            return
        end

        -- Take plate and model from the vehicle being driven; the client's values cannot be trusted.
        local ped = GetPlayerPed(src)
        local vehicle = GetVehiclePedIsIn(ped, false)
        if vehicle == 0 or GetPedInVehicleSeat(vehicle, -1) ~= ped then
            notify(src, 'You must be driving the vehicle.', 'error')
            return
        end
        plate = trim(string.upper(GetVehicleNumberPlateText(vehicle)))
        model = GetEntityModel(vehicle)
        props.plate, props.model = plate, model
        if plate == '' or model == 0 then return end

        MySQL.query([[
            INSERT INTO gang_vehicles (gang_id, plate, model, label, props, `stored`)
            VALUES (?, ?, ?, ?, ?, 1)
            ON DUPLICATE KEY UPDATE model = VALUES(model), label = VALUES(label), props = VALUES(props), `stored` = 1
        ]], { gangRow.id, plate, model, trim(tostring(props.label or plate)):sub(1, 64), json.encode(props) }, function()
            notify(src, ('Vehicle "%s" stored in the gang garage.'):format(plate), 'success')
            TriggerClientEvent('fxgangs:client:vehicleStored', src, plate)
            sendGarageData(src, gangRow)
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:garageRetrieve', function(plate)
    local src = source
    plate = trim(string.upper(tostring(plate or '')))
    if plate == '' then return end

    withPlayerGang(src, function(gangRow)
        if not gangRow then return end

        local spot = garageSpotOf(gangRow)
        if not spot then
            notify(src, 'The gang garage location is not set.', 'error')
            return
        end
        if not playerNearSpot(src, spot, 15.0) then
            notify(src, 'You are not at the gang garage.', 'error')
            return
        end

        MySQL.query('SELECT * FROM gang_vehicles WHERE gang_id = ? AND plate = ? LIMIT 1', { gangRow.id, plate }, function(rows)
            if not rows or not rows[1] or tonumber(rows[1].stored) ~= 1 then
                notify(src, 'This vehicle is not stored in the gang garage.', 'error')
                return
            end

            -- Only one request can take the vehicle out, even if several arrive at once.
            MySQL.update('UPDATE gang_vehicles SET `stored` = 0 WHERE gang_id = ? AND plate = ? AND `stored` = 1', { gangRow.id, plate }, function(affected)
                if not affected or affected == 0 then return end
                TriggerClientEvent('fxgangs:client:spawnVehicle', src, {
                    plate = rows[1].plate,
                    model = tonumber(rows[1].model) or 0,
                    props = decodeSpots(rows[1].props),
                    x = spot.x,
                    y = spot.y,
                    z = spot.z,
                    h = spot.h or 0.0
                })
                notify(src, ('Vehicle "%s" retrieved.'):format(plate), 'success')
                sendGarageData(src, gangRow)
            end)
        end)
    end)
end)

local function sendOutfitData(src, gangRow, rank, isBoss, eventName)
    local rankNames = {}
    for _, definedRank in ipairs(gangRanksOf(gangRow)) do
        rankNames[#rankNames + 1] = definedRank.name
    end

    MySQL.query('SELECT rank_name FROM gang_outfits WHERE gang_id = ?', { gangRow.id }, function(rows)
        local hasDefault = false
        local rankOutfits = {}
        if rows then
            for i = 1, #rows do
                if rows[i].rank_name == '' then
                    hasDefault = true
                else
                    rankOutfits[#rankOutfits + 1] = rows[i].rank_name
                end
            end
        end

        TriggerClientEvent(eventName, src, {
            gangName = gangRow.name,
            isBoss = isBoss == true,
            rank = rank,
            ranks = rankNames,
            hasDefaultOutfit = hasDefault,
            rankOutfits = rankOutfits
        })
    end)
end

RegisterNetEvent('fxgangs:server:cloakroomOpen', function()
    local src = source
    withPlayerGang(src, function(gangRow, rank, isMember, isBoss)
        if not gangRow then
            notify(src, 'You are not in a gang.', 'error')
            return
        end
        sendOutfitData(src, gangRow, rank, isBoss, 'fxgangs:client:cloakroomData')
    end)
end)

RegisterNetEvent('fxgangs:server:bossOutfits', function()
    local src = source
    withPlayerGang(src, function(gangRow, rank, isMember, isBoss)
        if not gangRow or not isBoss then return end
        sendOutfitData(src, gangRow, rank, isBoss, 'fxgangs:client:bossOutfits')
    end)
end)

RegisterNetEvent('fxgangs:server:cloakroomSaveOutfit', function(rankName, outfit)
    local src = source
    rankName = trim(tostring(rankName or ''))
    if type(outfit) ~= 'table' or type(outfit.components) ~= 'table' then
        notify(src, 'Invalid outfit data.', 'error')
        return
    end

    withPlayerGang(src, function(gangRow, rank, isMember, isBoss)
        if not gangRow then return end
        if not isBoss then
            notify(src, 'Only the gang boss can save outfits.', 'error')
            return
        end

        if rankName ~= '' then
            local matched = nil
            for _, definedRank in ipairs(gangRanksOf(gangRow)) do
                if string.lower(definedRank.name) == string.lower(rankName) then
                    matched = definedRank.name
                end
            end
            if not matched then
                notify(src, 'Invalid rank for this gang.', 'error')
                return
            end
            rankName = matched
        end

        MySQL.query([[
            INSERT INTO gang_outfits (gang_id, rank_name, data)
            VALUES (?, ?, ?)
            ON DUPLICATE KEY UPDATE data = VALUES(data)
        ]], { gangRow.id, rankName, json.encode(outfit) }, function()
            if rankName == '' then
                notify(src, 'Outfit saved for all gang members.', 'success')
            else
                notify(src, ('Outfit saved for rank "%s".'):format(rankName), 'success')
            end

            sendOutfitData(src, gangRow, rank, isBoss, 'fxgangs:client:bossOutfits')
        end)
    end)
end)

RegisterNetEvent('fxgangs:server:cloakroomApply', function()
    local src = source
    withPlayerGang(src, function(gangRow, rank)
        if not gangRow then return end

        local sendOutfit
        sendOutfit = function(rankKey)
            MySQL.query('SELECT data FROM gang_outfits WHERE gang_id = ? AND rank_name = ? LIMIT 1', { gangRow.id, rankKey }, function(rows)
                if rows and rows[1] then
                    TriggerClientEvent('fxgangs:client:applyOutfit', src, decodeSpots(rows[1].data))
                elseif rankKey ~= '' then
                    sendOutfit('')
                else
                    notify(src, 'No gang outfit has been set yet. Ask your boss.', 'error')
                end
            end)
        end

        sendOutfit(rank or '')
    end)
end)

local function bossShiftRank(src, targetIdentifier, delta)
    withPlayerGang(src, function(gangRow, rank, isMember, isBoss)
        if not gangRow or not isBoss then return end
        if sameIdentifier(targetIdentifier, gangRow.boss_identifier) then return end

        MySQL.query('SELECT gang_rank FROM gang_members WHERE gang_id = ? AND identifier = ? LIMIT 1', { gangRow.id, targetIdentifier }, function(rows)
            if not rows or not rows[1] then
                notify(src, 'Member not found.', 'error')
                return
            end

            local defined = gangRanksOf(gangRow)
            local idx = nil
            for i, definedRank in ipairs(defined) do
                if string.lower(definedRank.name) == string.lower(tostring(rows[1].gang_rank or '')) then
                    idx = i
                end
            end

            if not idx then
                notify(src, 'This member has no defined rank to change.', 'error')
                return
            end

            local newIdx = idx + delta
            if newIdx < 1 then
                notify(src, 'Already at the highest rank.', 'error')
                return
            end
            if newIdx > #defined then
                notify(src, 'Already at the lowest rank.', 'error')
                return
            end

            local newRank = defined[newIdx].name
            if defined[newIdx].is_boss then
                notify(src, 'The boss rank cannot be assigned from the Boss Menu. Use /setgang as admin.', 'error')
                return
            end

            MySQL.update('UPDATE gang_members SET gang_rank = ? WHERE gang_id = ? AND identifier = ?', { newRank, gangRow.id, targetIdentifier }, function()
                notify(src, ('Rank changed to "%s".'):format(newRank), 'success')
                local targetSrc = findSourceByIdentifier(targetIdentifier)
                if targetSrc then
                    notify(targetSrc, ('Your gang rank is now "%s".'):format(newRank), 'success')
                end
                sendOnlineMembersToGang(gangRow)
                sendBossData(src, gangRow.id)
            end)
        end)
    end)
end

RegisterNetEvent('fxgangs:server:bossRankUp', function(targetIdentifier)
    bossShiftRank(source, trim(targetIdentifier), -1)
end)

RegisterNetEvent('fxgangs:server:bossRankDown', function(targetIdentifier)
    bossShiftRank(source, trim(targetIdentifier), 1)
end)

RegisterNetEvent('fxgangs:server:bossRespawnVehicle', function(plate)
    local src = source
    plate = trim(string.upper(tostring(plate or '')))
    if plate == '' then return end

    withPlayerGang(src, function(gangRow, rank, isMember, isBoss, identifier, xPlayer)
        if not gangRow or not isBoss then return end

        MySQL.query('SELECT `stored` FROM gang_vehicles WHERE gang_id = ? AND plate = ? LIMIT 1', { gangRow.id, plate }, function(rows)
            if not rows or not rows[1] then
                notify(src, 'Vehicle not found.', 'error')
                return
            end
            if tonumber(rows[1].stored) == 1 then
                notify(src, 'This vehicle is already in the garage.', 'error')
                return
            end
            if getCash(src, xPlayer) < 500 then
                notify(src, 'You need $500 to respawn this vehicle.', 'error')
                return
            end

            local foundVehicle = nil
            local ok, allVehicles = pcall(function() return GetAllVehicles() end)
            if ok and type(allVehicles) == 'table' then
                for _, vehicle in ipairs(allVehicles) do
                    if trim(string.upper(GetVehicleNumberPlateText(vehicle))) == plate then
                        foundVehicle = vehicle
                        break
                    end
                end
            end

            if foundVehicle then
                local occupied = false
                for seat = -1, 10 do
                    local ped = GetPedInVehicleSeat(foundVehicle, seat)
                    if ped and ped ~= 0 then
                        occupied = true
                        break
                    end
                end
                if occupied then
                    notify(src, 'Respawn failed: someone is inside this vehicle.', 'error')
                    return
                end
                DeleteEntity(foundVehicle)
            end

            MySQL.update('UPDATE gang_vehicles SET `stored` = 1 WHERE gang_id = ? AND plate = ? AND `stored` = 0', { gangRow.id, plate }, function(affected)
                if not affected or affected == 0 then return end
                removeCash(src, xPlayer, 500)
                notify(src, ('Vehicle "%s" respawned to the garage ($500).'):format(plate), 'success')
                sendBossData(src, gangRow.id)
            end)
        end)
    end)
end)

RegisterCommand('setgangcar', function(src, args)
    if not src or src == 0 then return end
    if not isAdmin(src) then
        notify(src, 'You do not have permission to use this command.', 'error')
        return
    end

    local gangInput = args[1]
    if not gangInput then
        notify(src, 'Usage: /setgangcar [gangName]', 'info')
        return
    end

    TriggerClientEvent('fxgangs:client:captureGangVehicle', src, gangInput)
end, false)

RegisterNetEvent('fxgangs:server:setGangCar', function(gangInput, props)
    local src = source
    if not isAdmin(src) then return end
    if type(props) ~= 'table' then return end

    local plate = trim(string.upper(tostring(props.plate or '')))
    local model = tonumber(props.model) or 0
    if plate == '' or model == 0 then
        notify(src, 'Could not read this vehicle.', 'error')
        return
    end

    local function applyToGang(gangRow)
        local spot = garageSpotOf(gangRow)
        local insideGarage = false

        local adminPed = GetPlayerPed(src)
        local vehicle = adminPed and GetVehiclePedIsIn(adminPed, false) or 0
        if spot and vehicle and vehicle ~= 0 then
            local coords = GetEntityCoords(vehicle)
            local dx = coords.x - spot.x
            local dy = coords.y - spot.y
            local dz = coords.z - spot.z
            insideGarage = math.sqrt(dx * dx + dy * dy + dz * dz) <= 12.0
        end

        local stored = insideGarage and 1 or 0
        MySQL.query([[
            INSERT INTO gang_vehicles (gang_id, plate, model, label, props, `stored`)
            VALUES (?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE model = VALUES(model), label = VALUES(label), props = VALUES(props), `stored` = VALUES(`stored`)
        ]], { gangRow.id, plate, model, trim(tostring(props.label or plate)):sub(1, 64), json.encode(props), stored }, function()
            if insideGarage then
                TriggerClientEvent('fxgangs:client:vehicleStored', src, plate)
                notify(src, ('Vehicle "%s" added to the "%s" garage.'):format(plate, gangRow.name), 'success')
            else
                notify(src, ('Vehicle "%s" set to gang "%s" - it is OUTSIDE the garage.'):format(plate, gangRow.name), 'info')
            end
            print(('[P-gang] setgangcar: vehicle %s -> gang "%s" stored=%s by admin %s'):format(plate, gangRow.name, tostring(stored), tostring(src)))
        end)
    end

    local gangIdInput = tonumber(gangInput)
    if gangIdInput then
        MySQL.query('SELECT * FROM gangs WHERE id = ? LIMIT 1', { gangIdInput }, function(rows)
            if rows and rows[1] then
                applyToGang(rows[1])
            else
                notify(src, 'Gang not found.', 'error')
            end
        end)
    else
        MySQL.query('SELECT * FROM gangs WHERE LOWER(name) = LOWER(?) LIMIT 1', { gangInput }, function(rows)
            if rows and rows[1] then
                applyToGang(rows[1])
            else
                notify(src, 'Gang not found.', 'error')
            end
        end)
    end
end)

RegisterNetEvent('fxgangs:server:stashOpen', function()
    local src = source
    withPlayerGang(src, function(gangRow)
        if not gangRow then
            notify(src, 'You are not in a gang.', 'error')
            return
        end
        if GetResourceState('ox_inventory') ~= 'started' then
            notify(src, 'ox_inventory is not started.', 'error')
            return
        end
        registerGangStash(gangRow.id, gangRow.name)
        grantStash(src, 'gang_stash_' .. gangRow.id)
        TriggerClientEvent('fxgangs:client:openStashInventory', src, 'gang_stash_' .. gangRow.id)
    end)
end)

local function serverItemExists(itemName)
    if GetResourceState('ox_inventory') == 'started' then
        local ok, item = pcall(function() return exports.ox_inventory:Items(itemName) end)
        if ok then return item ~= nil and item ~= false end
    end
    -- ESX.Items on the shared object is a snapshot taken at start, so ask for the current list.
    local items
    if ESX and ESX.GetItems then
        local ok, result = pcall(ESX.GetItems)
        if ok then items = result end
    end
    if type(items) == 'table' and next(items) ~= nil then
        return items[itemName] ~= nil
    end
    return true
end

local function canCarry(src, xPlayer, item, count)
    if GetResourceState('ox_inventory') == 'started' then
        local ok, result = pcall(function() return exports.ox_inventory:CanCarryItem(src, item, count) end)
        if ok then return result and true or false end
    end
    if xPlayer and xPlayer.canCarryItem then
        local ok, result = pcall(xPlayer.canCarryItem, item, count)
        if ok then return result ~= false end
    end
    return true
end

local function addItem(src, xPlayer, item, count)
    if xPlayer and xPlayer.addInventoryItem then
        xPlayer.addInventoryItem(item, count)
    elseif GetResourceState('ox_inventory') == 'started' then
        pcall(function() exports.ox_inventory:AddItem(src, item, count) end)
    end
end

local function sendCraftData(src, gangRow, xPlayer)
    local inventory = {}
    if xPlayer and xPlayer.getInventory then
        local ok, inv = pcall(xPlayer.getInventory)
        if ok and type(inv) == 'table' then
            -- ox_inventory returns one entry per slot, so add the counts up.
            for _, entry in pairs(inv) do
                if type(entry) == 'table' and entry.name then
                    inventory[entry.name] = (inventory[entry.name] or 0) + (tonumber(entry.count) or 0)
                end
            end
        end
    end

    local recipes = {}
    for index, recipe in ipairs(Config.CraftRecipes or {}) do
        local inputs = {}
        local canCraft = true
        for _, input in ipairs(recipe.inputs or {}) do
            local have = inventory[input.item] or 0
            if not xPlayer then have = invItemCount(src, input.item) end
            inputs[#inputs + 1] = {
                item = input.item,
                count = tonumber(input.count) or 1,
                have = have
            }
            if have < (tonumber(input.count) or 1) then canCraft = false end
        end

        recipes[#recipes + 1] = {
            index = index,
            label = recipe.label or (recipe.output and recipe.output.item) or 'Unknown',
            inputs = inputs,
            outputItem = recipe.output and recipe.output.item or '?',
            outputCount = tonumber(recipe.output and recipe.output.count) or 1,
            canCraft = canCraft
        }
    end

    TriggerClientEvent('fxgangs:client:craftData', src, {
        gangName = gangRow.name,
        recipes = recipes
    })
end

RegisterNetEvent('fxgangs:server:craftOpen', function()
    local src = source
    withPlayerGang(src, function(gangRow, rank, isMember, isBoss, identifier, xPlayer)
        if not gangRow then
            notify(src, 'You are not in a gang.', 'error')
            return
        end
        sendCraftData(src, gangRow, xPlayer)
    end)
end)

RegisterNetEvent('fxgangs:server:craftItem', function(recipeIndex)
    local src = source
    recipeIndex = tonumber(recipeIndex)
    if not recipeIndex then return end

    local recipe = (Config.CraftRecipes or {})[recipeIndex]
    if not recipe or not recipe.output then return end

    withPlayerGang(src, function(gangRow, rank, isMember, isBoss, identifier, xPlayer)
        if not gangRow then return end

        for _, input in ipairs(recipe.inputs or {}) do
            if not serverItemExists(input.item) then
                notify(src, ('Item "%s" does not exist in this server (check Config.CraftRecipes).'):format(input.item), 'error')
                return
            end
            local haveItem = 0
            if xPlayer and xPlayer.getInventoryItem then
                local item = xPlayer.getInventoryItem(input.item)
                if item then haveItem = tonumber(item.count) or 0 end
            else
                haveItem = invItemCount(src, input.item)
            end
            if haveItem < (tonumber(input.count) or 1) then
                notify(src, ('You need %s x%d.'):format(input.item, tonumber(input.count) or 1), 'error')
                return
            end
        end

        if not serverItemExists(recipe.output.item) then
            notify(src, ('Item "%s" does not exist in this server (check Config.CraftRecipes).'):format(recipe.output.item), 'error')
            return
        end

        for _, input in ipairs(recipe.inputs or {}) do
            local removeCount = tonumber(input.count) or 1
            if xPlayer and xPlayer.removeInventoryItem then
                xPlayer.removeInventoryItem(input.item, removeCount)
            elseif GetResourceState('ox_inventory') == 'started' then
                pcall(function()
                    exports.ox_inventory:RemoveItem(src, input.item, removeCount)
                end)
            end
        end
        local outputCount = tonumber(recipe.output.count) or 1
        -- Checked after removing the inputs so that their weight is already free.
        if not canCarry(src, xPlayer, recipe.output.item, outputCount) then
            for _, input in ipairs(recipe.inputs or {}) do
                addItem(src, xPlayer, input.item, tonumber(input.count) or 1)
            end
            notify(src, 'You cannot carry the crafted item.', 'error')
            return
        end
        addItem(src, xPlayer, recipe.output.item, outputCount)

        notify(src, ('Crafted %s x%d.'):format(recipe.output.item, tonumber(recipe.output.count) or 1), 'success')
        sendCraftData(src, gangRow, xPlayer)
    end)
end)
