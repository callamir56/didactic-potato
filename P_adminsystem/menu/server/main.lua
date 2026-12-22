lib.locale(Config.Locale)
local function IsAdmin(source)
    return AdminSystem.IsMenuAllowed(source)
end
local function HasPermission(source, permission)
    if not IsAdmin(source) then return false end
    local group = Framework.GetGroup(source)
    return AdminSystem.GetMenuPermissions(group, GetPlayerIdentifiers(source) or {})[permission] == true
end
local function validTarget(targetId)
    local id = tonumber(targetId)
    return id and id > 0 and Framework.GetPlayer(id) ~= nil and id or nil
end
local SendNotification
-- Harmful actions are not allowed against staff of equal or higher rank.
local function canActOn(source, targetId)
    if source == targetId or AdminSystem.CanModerate(Framework.GetGroup(source), Framework.GetGroup(targetId)) then return true end
    SendNotification(source, 'error', locale('cannot_manage_hierarchy'))
    return false
end
-- Highest rank an offline player holds: database group, stored rank or configured identifier.
local function offlineGroup(identifier, dbGroup)
    local license = AdminSystem.LicenseIdentifier(identifier)
    local group = dbGroup or 'user'
    local other = { Config.Menu.AdminIdentifiers[license], AdminSystem.GetStoredGroup({ license }) }
    for _, candidate in pairs(other) do
        if (AdminSystem.GetGroupRank(candidate) or 1) > (AdminSystem.GetGroupRank(group) or 1) then group = candidate end
    end
    return group
end
local function canActOnOffline(source, identifier)
    local dbGroup
    if Framework.Name == 'esx' then
        local row = MySQL.single.await('SELECT `group` FROM users WHERE identifier = ?', { identifier })
        dbGroup = row and row['group']
    end
    if AdminSystem.CanModerate(Framework.GetGroup(source), offlineGroup(identifier, dbGroup)) then return true end
    SendNotification(source, 'error', locale('cannot_manage_hierarchy'))
    return false
end
local function requiresPlayerData(source)
    if Framework.HasPlayerData() then return false end
    SendNotification(source, 'error', locale('framework_required'))
    return true
end
local function validText(value, maxLength)
    if type(value) ~= 'string' then return nil end
    value = value:match('^%s*(.-)%s*$')
    if value == '' or #value > (maxLength or 1000) then return nil end
    return value
end
local function positiveAmount(value)
    local number = tonumber(value)
    if not number or number < 1 or number > 1000000000 or number ~= math.floor(number) then return nil end
    return number
end
local function validAccount(account)
    return account == 'money' or account == 'bank' or account == 'black_money'
end
local function validJob(job, grade)
    grade = tonumber(grade)
    if type(job) ~= 'string' or not job:match('^[%w_-]+$') or not grade or grade < 0 or grade ~= math.floor(grade) then return nil end
    if Framework.Name == 'standalone' then return nil end
    if ESX.DoesJobExist and not ESX.DoesJobExist(job, grade) then return nil end
    return job, grade
end
local function validPlate(plate)
    if type(plate) ~= 'string' then return nil end
    -- ESX plates often contain a space ("ABC 123"), so only trim the ends.
    plate = plate:upper():gsub('[^A-Z0-9 ]', ''):match('^%s*(.-)%s*$')
    if #plate < 2 or #plate > 8 then return nil end
    return plate
end
local function validModel(model)
    if type(model) ~= 'string' or not model:match('^[%w_]+$') or #model > 64 then return nil end
    return model:lower()
end
local function getBanIdentifier(source)
    local ids = GetPlayerIdentifiers(source) or {}
    for _, id in ipairs(ids) do if id:match('^license:') then return id end end
    for _, id in ipairs(ids) do if id:match('^license2:') then return id end end
    for _, id in ipairs(ids) do if id:match('^steam:') then return id end end
    return Framework.GetIdentifier(source) or ids[1]
end
local function isOnlineIdentifier(identifier)
    for _, player in pairs(Framework.GetAllPlayers()) do
        local src = Framework.GetPlayerSource(player)
        if Framework.GetIdentifier(src) == identifier or getBanIdentifier(src) == identifier then return true end
    end
    return false
end
local function offlineBanIdentifier(identifier)
    return AdminSystem.LicenseIdentifier(identifier)
end
local function banIsActive(ban)
    if not ban or (ban.unbanned_by ~= nil and ban.unbanned_by ~= '') then return false end
    local expire = ban.expire
    if expire == nil or expire == '' or expire == 0 or expire == '0' or expire == '0000-00-00 00:00:00' then return true end
    local number = tonumber(expire)
    if number then
        if number > 4102444800 then number = math.floor(number / 1000) end
        return number > os.time()
    end
    return tostring(expire) > os.date('%Y-%m-%d %H:%M:%S')
end
local function notifyBans()
    MySQL.Async.fetchAll('SELECT * FROM admin_bans ORDER BY id DESC', {}, function(bans)
        for _, player in pairs(Framework.GetAllPlayers()) do
            local src = Framework.GetPlayerSource(player)
            if HasPermission(src, 'ban') then TriggerClientEvent('esx_adminsystem:menu:updateBans', src, bans or {}) end
        end
    end)
end
local function GetFormattedName(source)
    local steamName = GetPlayerName(source) or 'Unknown'
    local charName = Framework.GetCharacterName(source)
    if Framework.Name == 'standalone' and charName == steamName then return steamName end
    return steamName .. ' (' .. charName .. ')'
end
local function LogAction(admin, adminName, action, category, details, target, targetName, adminSource, targetSource)
    if not Config.AdminLogging then return end
    if Config.AdminLogDB ~= false then
        MySQL.Async.execute('INSERT INTO admin_logs (admin, admin_name, action, category, details, target, target_name) VALUES (?, ?, ?, ?, ?, ?, ?)', {
            admin or 'unknown', adminName or 'Unknown', action, category, details, target or '', targetName or ''
        })
    end
    if Config.AdminLogConsole ~= false then
        print(('[esx_adminsystem] Menu %s by %s: %s'):format(tostring(action), tostring(adminName), tostring(details)))
    end
    if AdminSystem.LogMenuAction then AdminSystem.LogMenuAction(adminSource, action, category, details, target, targetName) end
end
function SendNotification(source, type, text)
    if Config.Menu.NotificationSystem == 'nui' then
        TriggerClientEvent('esx_adminsystem:menu:notification', source, type, text)
    elseif Config.Menu.NotificationSystem == 'esx' then
        if Framework.Name == 'esx' then
            TriggerClientEvent('esx:showNotification', source, text)
        elseif Framework.Name == 'qb' or Framework.Name == 'qbx' then
            TriggerClientEvent('QBCore:Notify', source, text, type)
        else
            TriggerClientEvent('esx_adminsystem:menu:notification', source, type, text)
        end
    elseif Config.Menu.NotificationSystem == 'ox_lib' then
        TriggerClientEvent('ox_lib:notify', source, { type = type, description = text })
    end
end
local SteamAvatars = {}
local function GetSteamAvatar(source, cb)
    local identifiers = GetPlayerIdentifiers(source) or {}
    local steamid = nil
    local steamHex = nil
    for _, id in ipairs(identifiers) do
        if string.find(id, "steam:") then
            steamHex = id
            steamid = tonumber(string.sub(id, 7), 16)
            break
        end
    end
    if not steamid or not Config.Menu.SteamWebApiKey or Config.Menu.SteamWebApiKey == '' then
        if cb then cb(nil) end
        return nil
    end
    if SteamAvatars[steamHex] then
        if cb then cb(SteamAvatars[steamHex]) end
        return SteamAvatars[steamHex]
    end
    PerformHttpRequest("https://api.steampowered.com/ISteamUser/GetPlayerSummaries/v0002/?key=" .. Config.Menu.SteamWebApiKey .. "&steamids=" .. steamid, function(err, text, headers)
        local avatar = nil
        if err == 200 then
            local ok, data = pcall(json.decode, text)
            if ok and data and data.response and data.response.players and data.response.players[1] then
                avatar = data.response.players[1].avatarfull
                SteamAvatars[steamHex] = avatar
            end
        end
        if cb then cb(avatar) end
    end, "GET", "")
    return nil
end
lib.callback.register('esx_adminsystem:menu:getMyGroup', function(source)
    return Framework.GetGroup(source)
end)
lib.callback.register('esx_adminsystem:menu:getPlayers', function(source)
    if not IsAdmin(source) then return {} end
    local players = Framework.GetAllPlayers()
    local list = {}
    for _, playerObj in pairs(players) do
        local src = Framework.GetPlayerSource(playerObj)
        local avatar = GetSteamAvatar(src)
        local ped = GetPlayerPed(src)
        local money, bank = Framework.GetPlayerMoney(src)
        local jobName = Framework.GetPlayerJob(src)
        local job2Name = nil
        if Config.Menu.PlayerInfoFields.job2 then
            job2Name = Framework.GetPlayerJob2(src)
        end
        table.insert(list, {
            id = src,
            name = Framework.GetCharacterName(src),
            playerName = GetPlayerName(src),
            job = jobName,
            job2 = job2Name,
            group = Framework.GetGroup(src),
            money = money,
            bank = bank,
            avatar = avatar,
            health = GetEntityHealth(ped),
            armor = GetPedArmour(ped)
        })
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end)
lib.callback.register('esx_adminsystem:menu:getPlayerData', function(source, targetId)
    if not IsAdmin(source) then return nil end
    targetId = validTarget(targetId)
    if not targetId then return nil end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return nil end
    local rawIdentifiers = GetPlayerIdentifiers(targetId) or {}
    local identifiers = {}
    local canViewIp = HasPermission(source, 'view_ip')
    for _, id in ipairs(rawIdentifiers) do
        if canViewIp or not string.find(id, "^ip:") then
            table.insert(identifiers, id)
        end
    end
    local avatar = GetSteamAvatar(targetId)
    local money, bank, blackMoney = Framework.GetPlayerMoney(targetId)
    local inVehicle = false
    local ped = GetPlayerPed(targetId)
    if ped and ped ~= 0 then
        inVehicle = (GetVehiclePedIsIn(ped, false) ~= 0)
    end
    local job2Name, job2Label, job2Grade, job2GradeLabel = nil, nil, nil, nil
    if Config.Menu.PlayerInfoFields.job2 then
        job2Name, job2Label, job2Grade, job2GradeLabel = Framework.GetPlayerJob2(targetId)
    end
    local identifier = Framework.GetIdentifier(targetId)
    local uuid = Config.Menu.GetPlayerUUID and Config.Menu.GetPlayerUUID(targetId)
    local phoneNumber = 'N/A'
    local vehiclesCount = 0
    local tasks = 0
    local resultData = nil
    local phoneEnabled = Framework.HasPlayerData() and Config.Menu.PlayerInfoFields.phone and Config.Menu.PhoneNumberTable and Config.Menu.PhoneNumberTable ~= '' and Config.Menu.PhoneNumberColumn and Config.Menu.PhoneNumberColumn ~= ''
    local vehiclesEnabled = Framework.HasPlayerData() and Config.Menu.PlayerInfoFields.vehiclesOwned
    if phoneEnabled then tasks = tasks + 1 end
    if vehiclesEnabled then tasks = tasks + 1 end
    local function finishData()
        tasks = tasks - 1
        if tasks <= 0 then
            local jobName, jobLabel, jobGrade, jobGradeLabel = Framework.GetPlayerJob(targetId)
            resultData = {
                id = targetId,
                uuid = uuid,
                name = Framework.GetCharacterName(targetId),
                playerName = GetPlayerName(targetId),
                job = jobName,
                jobLabel = jobLabel,
                jobGrade = jobGrade,
                jobGradeLabel = jobGradeLabel,
                job2 = job2Name,
                job2Label = job2Label,
                job2Grade = job2Grade,
                job2GradeLabel = job2GradeLabel,
                group = Framework.GetGroup(targetId),
                money = money,
                bank = bank,
                blackMoney = blackMoney,
                identifiers = identifiers,
                avatar = avatar,
                coords = Framework.GetPlayerCoords(targetId),
                ping = GetPlayerPing(targetId) or 0,
                inVehicle = inVehicle,
                phoneNumber = phoneNumber,
                vehiclesCount = vehiclesCount,
                playerInfoFields = Config.Menu.PlayerInfoFields,
            }
        end
    end
    if phoneEnabled then
        local phoneCol = Config.Menu.PhoneNumberColumn
        local phoneTable = Config.Menu.PhoneNumberTable
        MySQL.Async.fetchAll('SELECT ' .. phoneCol .. ' FROM ' .. phoneTable .. ' WHERE ' .. Framework.GetIdentifierColumn() .. ' = ?', {identifier}, function(result)
            if result and result[1] and result[1][phoneCol] then
                phoneNumber = result[1][phoneCol]
            end
            finishData()
        end)
    end
    if vehiclesEnabled then
        local vehTable = Framework.GetVehiclesTable()
        local vehOwnerCol = Framework.GetVehicleOwnerColumn()
        MySQL.Async.fetchScalar('SELECT COUNT(*) FROM ' .. vehTable .. ' WHERE ' .. vehOwnerCol .. ' = ?', {identifier}, function(count)
            vehiclesCount = count or 0
            finishData()
        end)
    end
    if tasks == 0 then
        finishData()
    end
    local deadline = GetGameTimer() + 5000
    while resultData == nil do
        Wait(50)
        -- A failed query never calls back; answer with what we have instead of waiting forever.
        if resultData == nil and GetGameTimer() > deadline then
            tasks = 0
            finishData()
        end
    end
    return resultData
end)
lib.callback.register('esx_adminsystem:menu:getMyPermissions', function(source)
    if not IsAdmin(source) then return {} end
    return AdminSystem.GetMenuPermissions(Framework.GetGroup(source), GetPlayerIdentifiers(source) or {})
end)
lib.callback.register('esx_adminsystem:menu:canExecuteClientCode', function(source)
    return HasPermission(source, 'client_executor')
end)
lib.callback.register('esx_adminsystem:menu:getMyAvatar', function(source)
    if not IsAdmin(source) then return nil end
    local p = promise.new()
    GetSteamAvatar(source, function(avatar)
        p:resolve(avatar)
    end)
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getLogs', function(source)
    if not HasPermission(source, 'view_logs') then return {} end
    local p = promise.new()
    MySQL.Async.fetchAll('SELECT * FROM admin_logs ORDER BY id DESC LIMIT 200', {}, function(menuLogs)
        local logs = menuLogs or {}
        if Config.AdminLogDB == false then p:resolve(logs); return end
        MySQL.Async.fetchAll("SELECT id, admin_name, admin_identifier, title, message, target_name, created_at FROM prp_admin_logs WHERE category = 'adminsystem' ORDER BY id DESC LIMIT 200", {}, function(commandLogs)
            for _, row in ipairs(commandLogs or {}) do
                local action = tostring(row.title or ''):gsub('^/', '')
                logs[#logs + 1] = { id = 'cmd-' .. tostring(row.id), admin = row.admin_identifier, admin_name = row.admin_name,
                    action = action, category = 'adminsystem', details = row.message, target = '', target_name = row.target_name, timestamp = row.created_at }
            end
            table.sort(logs, function(a, b) return tostring(a.timestamp or '') > tostring(b.timestamp or '') end)
            while #logs > 200 do table.remove(logs) end
            p:resolve(logs)
        end)
    end)
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getBans', function(source)
    if not HasPermission(source, 'ban') then return {} end
    local p = promise.new()
    MySQL.Async.fetchAll('SELECT * FROM admin_bans ORDER BY id DESC', {}, function(bans)
        p:resolve(bans or {})
    end)
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getOnlineAdmins', function(source)
    if not IsAdmin(source) then return {} end
    local admins = {}
    local players = Framework.GetAllPlayers()
    for _, playerObj in pairs(players) do
        local src = Framework.GetPlayerSource(playerObj)
        local group = Framework.GetGroup(src)
        if AdminSystem.IsStaffGroup(group) then
            table.insert(admins, {
                id = src,
                name = GetPlayerName(src),
                group = group,
                duty = AdminSystem.IsOnDuty(src),
                avatar = GetSteamAvatar(src)
            })
        end
    end
    return admins
end)
lib.callback.register('esx_adminsystem:menu:getAvailableGroups', function(source)
    if not HasPermission(source, 'set_group') and not HasPermission(source, 'offline_set_group') then return {} end
    local groups = {}
    for _, group in ipairs(Config.AllowedSetGroups or {}) do
        local rank = AdminSystem.GetGroupRank(group)
        if rank then table.insert(groups, { label = group, name = group, rank = rank }) end
    end
    table.sort(groups, function(a, b) return a.rank < b.rank end)
    return groups
end)
lib.callback.register('esx_adminsystem:menu:getAllJobs', function(source)
    if not IsAdmin(source) then return {} end
    local jobs = {}
    local allJobs = Framework.GetAllJobs()
    for name, data in pairs(allJobs) do
        if Framework.Name == 'esx' then
            table.insert(jobs, { name = name, label = data.label, grades = data.grades })
        else
            local grades = {}
            if data.grades then
                for gradeLevel, gradeData in pairs(data.grades) do
                    grades[tostring(gradeLevel)] = { grade = tonumber(gradeLevel), label = gradeData.name or tostring(gradeLevel) }
                end
            end
            table.insert(jobs, { name = name, label = data.label, grades = grades })
        end
    end
    table.sort(jobs, function(a, b) return a.label < b.label end)
    return jobs
end)
local spectateSessions = {}
lib.callback.register('esx_adminsystem:menu:getCoords', function(source, targetId)
    if not HasPermission(source, 'spectate') then return nil end
    targetId = validTarget(targetId)
    if not targetId or targetId == source then return nil end
    local coords = Framework.GetPlayerCoords(targetId)
    if not coords then return nil end
    local bucket = GetPlayerRoutingBucket(targetId)
    local session = spectateSessions[source]
    if not session then
        session = { original = GetPlayerRoutingBucket(source) }
        spectateSessions[source] = session
    end
    session.target, session.bucket = targetId, bucket
    return { coords = coords, bucket = bucket }
end)
RegisterNetEvent('esx_adminsystem:menu:setPlayerBucket')
AddEventHandler('esx_adminsystem:menu:setPlayerBucket', function(bucket)
    local source = source
    local session = spectateSessions[source]
    bucket = tonumber(bucket)
    if not session or not bucket then return end
    if bucket == session.original then
        SetPlayerRoutingBucket(source, bucket)
    elseif HasPermission(source, 'spectate') and bucket == session.bucket then
        SetPlayerRoutingBucket(source, bucket)
    end
end)
lib.callback.register('esx_adminsystem:menu:getMyBucket', function(source)
    if not HasPermission(source, 'spectate') then return nil end
    return GetPlayerRoutingBucket(source)
end)
RegisterNetEvent('esx_adminsystem:menu:endSpectate')
AddEventHandler('esx_adminsystem:menu:endSpectate', function()
    local source = source
    local session = spectateSessions[source]
    if not session then return end
    SetPlayerRoutingBucket(source, session.original)
    spectateSessions[source] = nil
end)
local peakPlayers = 0
local lastPeakReset = os.time()
local adminDutySessions = {}
CreateThread(function()
    while true do
        Wait(10000)
        local count = #GetPlayers()
        if count > peakPlayers then
            peakPlayers = count
        end
        if os.time() - lastPeakReset > 86400 then
            peakPlayers = count
            lastPeakReset = os.time()
        end
    end
end)
lib.callback.register('esx_adminsystem:menu:checkDuty', function(source)
    return IsAdmin(source)
end)

local function closeDutySession(session)
    if not session or session.closed or not session.sessionId then return end
    session.closed = true
    local duration = math.floor((os.time() - session.startTime) / 60)
    MySQL.Async.execute('UPDATE admin_duty_sessions SET end_time = NOW(), duration_minutes = ? WHERE id = ?', {
        duration, session.sessionId
    })
end

local function endDutySession(source)
    local session = adminDutySessions[source]
    if not session then return end
    adminDutySessions[source] = nil
    session.ended = true
    closeDutySession(session)
end

local function startDutySession(source)
    if adminDutySessions[source] then return end
    local identifier = Framework.GetIdentifier(source)
    if not identifier then return end
    local session = { startTime = os.time() }
    adminDutySessions[source] = session
    local function insert()
        MySQL.Async.insert('INSERT INTO admin_duty_sessions (identifier, admin_name, admin_group) VALUES (?, ?, ?)', {
            identifier, GetPlayerName(source), Framework.GetGroup(source)
        }, function(insertId)
            if not insertId then
                if adminDutySessions[source] == session then adminDutySessions[source] = nil end
                return
            end
            session.sessionId = insertId
            if session.ended then closeDutySession(session) end
        end)
    end
    if AdminSystem.MenuDB and AdminSystem.MenuDB.Ready then AdminSystem.MenuDB.Ready(insert) else insert() end
end

local function endSpectateSession(source)
    local session = spectateSessions[source]
    if not session then return end
    SetPlayerRoutingBucket(source, session.original)
    spectateSessions[source] = nil
end

AddEventHandler('esx_adminsystem:duty:changed', function(source, enabled)
    if enabled then
        startDutySession(source)
    else
        endDutySession(source)
        endSpectateSession(source)
    end
end)
AddEventHandler('playerDropped', function()
    local source = tonumber(source)
    if not source then return end
    endDutySession(source)
    endSpectateSession(source)
end)
lib.callback.register('esx_adminsystem:menu:getAnalytics', function(source)
    if not IsAdmin(source) then return {} end
    local currentOnline = #GetPlayers()
    if currentOnline > peakPlayers then peakPlayers = currentOnline end
    local analytics = {
        currentPlayers = currentOnline,
        peakPlayers = peakPlayers,
        totalBans = 0, activeBans = 0, totalKicks = 0, totalWarnings = 0,
        actionsToday = 0, actions7d = 0,
        categoryBreakdown = {}, dailyCounts = {}, adminLeaderboard = {},
        adminGroups = {}, mostTargeted = {},
    }
    local pending = 9
    local p = promise.new()
    local function done()
        pending = pending - 1
        if pending == 0 then p:resolve(analytics) end
    end
    MySQL.Async.fetchAll('SELECT COUNT(*) as total, SUM(CASE WHEN unbanned_by IS NULL AND (expire IS NULL OR expire = 0 OR expire > UNIX_TIMESTAMP()) THEN 1 ELSE 0 END) as active FROM admin_bans', {}, function(result)
        if result and result[1] then
            analytics.totalBans = result[1].total or 0
            analytics.activeBans = result[1].active or 0
        end
        done()
    end)
    MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_logs WHERE action = ? AND timestamp > DATE_SUB(NOW(), INTERVAL 30 DAY)', {'kick'}, function(count)
        analytics.totalKicks = count or 0
        done()
    end)
    MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_warnings', {}, function(count)
        analytics.totalWarnings = count or 0
        done()
    end)
    MySQL.Async.fetchAll('SELECT COUNT(*) as cnt, CASE WHEN timestamp > DATE_SUB(NOW(), INTERVAL 1 DAY) THEN 1 ELSE 0 END as isToday FROM admin_logs WHERE timestamp > DATE_SUB(NOW(), INTERVAL 7 DAY) GROUP BY isToday', {}, function(results)
        for _, row in ipairs(results or {}) do
            if row.isToday == 1 then analytics.actionsToday = row.cnt end
            analytics.actions7d = analytics.actions7d + row.cnt
        end
        done()
    end)
    MySQL.Async.fetchAll('SELECT category, COUNT(*) as cnt FROM admin_logs WHERE timestamp > DATE_SUB(NOW(), INTERVAL 7 DAY) GROUP BY category ORDER BY cnt DESC LIMIT 10', {}, function(results)
        analytics.categoryBreakdown = results or {}
        done()
    end)
    MySQL.Async.fetchAll('SELECT DATE_FORMAT(timestamp, "%m-%d") as day, COUNT(*) as cnt FROM admin_logs WHERE timestamp > DATE_SUB(NOW(), INTERVAL 7 DAY) GROUP BY DATE_FORMAT(timestamp, "%m-%d") ORDER BY MIN(timestamp) ASC', {}, function(results)
        analytics.dailyCounts = results or {}
        done()
    end)
    MySQL.Async.fetchAll([[
        SELECT l.admin_name as name, COUNT(*) as actions,
            COALESCE((SELECT SUM(duration_minutes) FROM admin_duty_sessions s WHERE s.identifier = l.admin AND s.start_time > DATE_SUB(NOW(), INTERVAL 7 DAY)), 0) as duty_minutes
        FROM admin_logs l
        WHERE l.timestamp > DATE_SUB(NOW(), INTERVAL 7 DAY)
        GROUP BY l.admin, l.admin_name
        ORDER BY actions DESC
        LIMIT 10
    ]], {}, function(results)
        analytics.adminLeaderboard = results or {}
        done()
    end)
    local groups = {}
    local players = Framework.GetAllPlayers()
    for _, playerObj in pairs(players) do
        local src = Framework.GetPlayerSource(playerObj)
        local g = Framework.GetGroup(src)
        if AdminSystem.IsStaffGroup(g) then
            groups[g] = (groups[g] or 0) + 1
        end
    end
    local groupList = {}
    for g, cnt in pairs(groups) do
        table.insert(groupList, { group = g, count = cnt })
    end
    analytics.adminGroups = groupList
    done()
    MySQL.Async.fetchAll([[
        SELECT target_name as name, COUNT(*) as interactions
        FROM admin_logs
        WHERE timestamp > DATE_SUB(NOW(), INTERVAL 7 DAY) AND target_name IS NOT NULL AND target_name != ''
        GROUP BY target_name
        ORDER BY interactions DESC
        LIMIT 8
    ]], {}, function(results)
        analytics.mostTargeted = results or {}
        done()
    end)
    return Citizen.Await(p)
end)
RegisterNetEvent('esx_adminsystem:menu:ban')
AddEventHandler('esx_adminsystem:menu:ban', function(targetId, duration, reason)
    local source = source
    if not HasPermission(source, 'ban') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not AdminSystem.CanModerate(Framework.GetGroup(source), Framework.GetGroup(targetId)) then return SendNotification(source, 'error', locale('cannot_manage_hierarchy')) end
    reason = validText(reason, 500)
    duration = tonumber(duration)
    if not reason or not duration or duration < 0 or duration > 315360000 or duration ~= math.floor(duration) then return end
    local expire = duration > 0 and (os.time() + duration) or 0
    local targetName = GetFormattedName(targetId)
    local adminIdentifier = Framework.GetIdentifier(source) or 'unknown'
    local adminName = GetFormattedName(source)
    local tokens = {}
    for i = 0, GetNumPlayerTokens(targetId) - 1 do
        local token = GetPlayerToken(targetId, i)
        if token then tokens[#tokens + 1] = token end
    end
    local identifier = getBanIdentifier(targetId)
    if not identifier then return end
    local esxIdentifier = Framework.GetIdentifier(targetId)
    MySQL.Async.execute('INSERT INTO admin_bans (identifier, esx_identifier, name, banner, banner_name, reason, expire, tokens, ip, hwid) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)', {
        identifier, esxIdentifier, targetName, adminIdentifier, adminName, reason, expire, json.encode(tokens), GetPlayerEndpoint(targetId), tokens[1]
    }, function(affected)
        if not affected or affected == 0 then return end
        LogAction(adminIdentifier, adminName, 'ban', 'moderation', reason, esxIdentifier or identifier, targetName, source, targetId)
        SendNotification(source, 'success', locale('player_banned'))
        DropPlayer(targetId, locale('banned_reason', reason))
        notifyBans()
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:unban')
AddEventHandler('esx_adminsystem:menu:unban', function(banId)
    local source = source
    if not HasPermission(source, 'ban') then return end
    banId = positiveAmount(banId)
    if not banId then return end
    local adminName = GetFormattedName(source)
    local now = os.time()
    MySQL.Async.execute('UPDATE admin_bans SET expire = ?, unbanned_by = ?, unban_date = ? WHERE id = ? AND unbanned_by IS NULL', {
        now - 1, adminName, now, banId
    }, function(affected)
        if not affected or affected == 0 then return end
        LogAction(Framework.GetIdentifier(source), adminName, 'unban', 'moderation', 'Unbanned ban ID: ' .. banId, '', '', source, nil)
        SendNotification(source, 'success', locale('player_unbanned'))
        notifyBans()
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:warn')
AddEventHandler('esx_adminsystem:menu:warn', function(targetId, reason)
    local source = source
    if not HasPermission(source, 'warn') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not AdminSystem.CanModerate(Framework.GetGroup(source), Framework.GetGroup(targetId)) then return SendNotification(source, 'error', locale('cannot_manage_hierarchy')) end
    reason = validText(reason, 500)
    if not reason then return end
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    local identifier = Framework.GetIdentifier(targetId)
    if not identifier then return end
    MySQL.Async.execute('INSERT INTO admin_warnings (target_identifier, target_name, admin_name, reason) VALUES (?, ?, ?, ?)', {
        identifier, Framework.GetCharacterName(targetId), adminName, reason
    })
    LogAction(Framework.GetIdentifier(source), adminName, 'warn', 'moderation', reason, identifier, targetName, source, targetId)
    SendNotification(source, 'success', locale('warned_player', Framework.GetCharacterName(targetId)))
    TriggerClientEvent('esx_adminsystem:menu:receiveWarn', targetId, reason, adminName)
end)
AddEventHandler('playerConnecting', function(name, setKickReason, deferrals)
    local source = source
    local identifiers = GetPlayerIdentifiers(source) or {}
    local playerTokens = {}
    for i = 0, GetNumPlayerTokens(source) - 1 do
        table.insert(playerTokens, GetPlayerToken(source, i))
    end
    local playerIp = GetPlayerEndpoint(source)
    GetSteamAvatar(source)
    deferrals.defer()
    Citizen.Wait(0)
    deferrals.update(locale('deferral_init', Config.Menu.ServerName or 'Server'))
    deferrals.update(locale('deferral_checking_bans', Config.Menu.ServerName or 'Server'))
    if not identifiers or #identifiers == 0 then
        deferrals.done()
        return
    end
    AdminSystem.MenuDB.Ready(function()
    MySQL.Async.fetchAll('SELECT * FROM admin_bans WHERE unbanned_by IS NULL', {}, function(allBans)
        local status, err = pcall(function()
            if type(allBans) ~= 'table' then
                deferrals.done(locale('ban_technical_error', 'Could not load bans'))
                return
            end
            local activeBan = nil
            for _, ban in ipairs(allBans) do
                if banIsActive(ban) then
                    for _, candidate in ipairs({ ban.identifier, ban.esx_identifier }) do
                        if candidate then
                            local normalized = offlineBanIdentifier(candidate)
                            for _, id in ipairs(identifiers) do
                                if id == candidate or id == normalized then activeBan = ban break end
                            end
                        end
                        if activeBan then break end
                    end
                    if not activeBan and ban.tokens then
                        local ok, banTokens = pcall(json.decode, ban.tokens)
                        if ok and banTokens then
                            for _, t in ipairs(playerTokens) do
                                for _, bt in ipairs(banTokens) do
                                    if t == bt then activeBan = ban break end
                                end
                                if activeBan then break end
                            end
                        end
                    end
                    if not activeBan and Config.Menu.BanIP and ban.ip and playerIp then
                        if ban.ip == playerIp then activeBan = ban end
                    end
                    if activeBan then break end
                end
            end
            if activeBan then
                local expireStr = "PERMANENT"
                if activeBan.expire then
                    if type(activeBan.expire) == 'number' then
                        if activeBan.expire == 0 then
                            expireStr = "PERMANENT"
                        elseif activeBan.expire > 4102444800 then
                            expireStr = os.date('%d/%m/%Y %H:%M:%S', math.floor(activeBan.expire / 1000))
                        else
                            expireStr = os.date('%d/%m/%Y %H:%M:%S', activeBan.expire)
                        end
                    else
                        local s = tostring(activeBan.expire)
                        if s == '' or s == '0' then
                            expireStr = "PERMANENT"
                        else
                            local y, m, d, h, min, sec = s:match("^(%d+)-(%d+)-(%d+) (%d+):(%d+):(%d+)$")
                            if y then
                                expireStr = string.format("%02d/%02d/%s %02d:%02d:%02d", d, m, y, h, min, sec)
                            else
                                local n = tonumber(s)
                                if n and n > 0 then
                                    if n > 4102444800 then n = math.floor(n/1000) end
                                    expireStr = os.date('%d/%m/%Y %H:%M:%S', n)
                                else
                                    expireStr = s
                                end
                            end
                        end
                    end
                end
                local banId = activeBan.id or "Unknown"
                local bannedBy = activeBan.admin_name or activeBan.banner_name or "Console"
                local reason = activeBan.reason or "No reason provided."
                local serverName = Config.Menu.ServerName or 'Server'
                local banCard = {
                    type = "AdaptiveCard",
                    body = {
                        { type = "TextBlock", text = locale('ban_card_title', serverName), size = "Medium", weight = "Bolder", horizontalAlignment = "Center", color = "Light" },
                        { type = "Container", items = {
                            { type = "TextBlock", text = locale('ban_card_banned_by', tostring(bannedBy)), color = "Light", size = "Default", wrap = true, horizontalAlignment = "Center" },
                            { type = "TextBlock", text = locale('ban_card_reason', tostring(reason)), color = "Light", size = "Default", wrap = true, spacing = "Small", horizontalAlignment = "Center" },
                            { type = "TextBlock", text = (expireStr == "PERMANENT") and locale('ban_card_expires_never') or locale('ban_card_expires', expireStr), color = "Light", size = "Default", spacing = "Small", horizontalAlignment = "Center" },
                            { type = "TextBlock", text = locale('ban_card_id', tostring(banId)), color = "Light", size = "Default", spacing = "Small", weight = "Bolder", horizontalAlignment = "Center" }
                        }, style = "default", spacing = "Large" },
                        { type = "TextBlock", text = locale('ban_card_appeal'), color = "Warning", wrap = true, horizontalAlignment = "Center", size = "Small", spacing = "Large" },
                        { type = "ActionSet", actions = { { type = "Action.OpenUrl", title = locale('ban_card_discord'), url = (Config.Menu.BanAppealUrl and Config.Menu.BanAppealUrl ~= '' and Config.Menu.BanAppealUrl) or Config.Menu.DiscordUrl or "https://discord.gg/" } }, spacing = "Medium", horizontalAlignment = "Center" }
                    },
                    ["$schema"] = "http://adaptivecards.io/schemas/adaptive-card.json",
                    version = "1.3"
                }
                banCard.actions = {}
                deferrals.presentCard(banCard, function(data, rawData) end)
            else
                deferrals.done()
            end
        end)
        if not status then
            deferrals.done(locale('ban_technical_error', tostring(err)))
        end
    end)
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:kick')
AddEventHandler('esx_adminsystem:menu:kick', function(targetId, reason)
    local source = source
    if not HasPermission(source, 'kick') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not AdminSystem.CanModerate(Framework.GetGroup(source), Framework.GetGroup(targetId)) then return SendNotification(source, 'error', locale('cannot_manage_hierarchy')) end
    reason = validText(reason, 500)
    if not reason then return end
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    local targetIdentifier = Framework.GetIdentifier(targetId)
    DropPlayer(targetId, locale('kicked_reason', reason))
    LogAction(Framework.GetIdentifier(source), adminName, 'kick', 'moderation', reason, targetIdentifier, targetName, source, targetId)
    SendNotification(source, 'success', locale('player_kicked'))
end)
RegisterNetEvent('esx_adminsystem:menu:goto')
AddEventHandler('esx_adminsystem:menu:goto', function(targetId)
    local source = source
    if not HasPermission(source, 'goto_player') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    local coords = Framework.GetPlayerCoords(targetId)
    if not coords then return end
    TriggerClientEvent('esx_adminsystem:menu:teleportTo', source, coords)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'goto', 'playerstate', 'Teleported to player', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('teleported_to', Framework.GetCharacterName(targetId)))
    SendNotification(targetId, 'info', locale('admin_teleported_to_you', Framework.GetCharacterName(source)))
end)
RegisterNetEvent('esx_adminsystem:menu:bring')
AddEventHandler('esx_adminsystem:menu:bring', function(targetId)
    local source = source
    if not HasPermission(source, 'bring') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    local coords = Framework.GetPlayerCoords(source)
    if not coords then return end
    TriggerClientEvent('esx_adminsystem:menu:teleportTo', targetId, coords)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'bring', 'playerstate', 'Brought player', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('brought_player', Framework.GetCharacterName(targetId) or targetId))
    SendNotification(targetId, 'info', locale('you_were_brought', Framework.GetCharacterName(source)))
end)
RegisterNetEvent('esx_adminsystem:menu:heal')
AddEventHandler('esx_adminsystem:menu:heal', function(targetId)
    local source = source
    if not HasPermission(source, 'heal') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    TriggerClientEvent('esx_adminsystem:menu:heal', targetId)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'heal', 'playerstate', 'Healed player', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('healed_player'))
    SendNotification(targetId, 'success', locale('you_were_healed', Framework.GetCharacterName(source)))
end)
RegisterNetEvent('esx_adminsystem:menu:revive')
AddEventHandler('esx_adminsystem:menu:revive', function(targetId)
    local source = source
    if not HasPermission(source, 'revive') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    TriggerClientEvent('esx_adminsystem:menu:revive', targetId)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'revive', 'playerstate', 'Revived player', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('revived_player'))
    SendNotification(targetId, 'success', locale('you_were_revived', Framework.GetCharacterName(source)))
end)
RegisterNetEvent('esx_adminsystem:menu:kill')
AddEventHandler('esx_adminsystem:menu:kill', function(targetId)
    local source = source
    if not HasPermission(source, 'kill') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    TriggerClientEvent('esx_adminsystem:menu:kill', targetId)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'kill', 'playerstate', 'Killed player', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('killed_player'))
    SendNotification(targetId, 'error', locale('you_were_killed', Framework.GetCharacterName(source)))
end)
RegisterNetEvent('esx_adminsystem:menu:freeze')
AddEventHandler('esx_adminsystem:menu:freeze', function(targetId)
    local source = source
    if not HasPermission(source, 'freeze') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    TriggerClientEvent('esx_adminsystem:menu:freeze', targetId)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'freeze', 'playerstate', 'Froze player', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('player_frozen'))
    SendNotification(targetId, 'error', locale('you_were_frozen', Framework.GetCharacterName(source)))
end)
RegisterNetEvent('esx_adminsystem:menu:unfreeze')
AddEventHandler('esx_adminsystem:menu:unfreeze', function(targetId)
    local source = source
    if not HasPermission(source, 'freeze') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    TriggerClientEvent('esx_adminsystem:menu:unfreeze', targetId)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'unfreeze', 'playerstate', 'Unfroze player', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('player_unfrozen'))
    SendNotification(targetId, 'success', locale('you_were_unfrozen', Framework.GetCharacterName(source)))
end)
RegisterNetEvent('esx_adminsystem:menu:setJob')
AddEventHandler('esx_adminsystem:menu:setJob', function(targetId, job, grade)
    local source = source
    if not HasPermission(source, 'set_job') then return end
    if requiresPlayerData(source) then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    job, grade = validJob(job, grade or 0)
    if not job then return SendNotification(source, 'error', locale('invalid_job')) end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return SendNotification(source, 'error', locale('player_not_found')) end
    Framework.SetJob(targetId, job, grade or 0)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'setjob', 'management', 'Set job to ' .. job .. ' grade ' .. (grade or 0), tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('job_updated', job))
end)
RegisterNetEvent('esx_adminsystem:menu:fetchMyAvatar')
AddEventHandler('esx_adminsystem:menu:fetchMyAvatar', function()
    local source = source
    if not IsAdmin(source) then return end
    GetSteamAvatar(source)
end)
RegisterNetEvent('esx_adminsystem:menu:setGroup')
AddEventHandler('esx_adminsystem:menu:setGroup', function(targetId, group)
    local source = source
    if not HasPermission(source, 'set_group') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return SendNotification(source, 'error', locale('player_not_found')) end
    group = AdminSystem.NormalizeGroup(group)
    local allowed, reason = AdminSystem.CanManageGroup(Framework.GetGroup(source), Framework.GetGroup(targetId), group, source == targetId)
    if not allowed then return SendNotification(source, 'error', locale(reason == 'invalid_group' and 'invalid_group' or reason)) end
    if not Framework.SetGroup(targetId, group) then return SendNotification(source, 'error', locale('invalid_group')) end
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'setgroup', 'management', 'Set group to ' .. group, tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('group_updated', group))
end)
RegisterNetEvent('esx_adminsystem:menu:setMoney')
AddEventHandler('esx_adminsystem:menu:setMoney', function(targetId, moneyType, amount)
    local source = source
    if not HasPermission(source, 'set_money') then return end
    if requiresPlayerData(source) then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return SendNotification(source, 'error', locale('player_not_found')) end
    amount = positiveAmount(amount)
    if not validAccount(moneyType) or not amount then return end
    Framework.AddMoney(targetId, moneyType, amount)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'givemoney', 'management', 'Gave ' .. amount .. ' ' .. moneyType, tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('money_set', amount))
end)
RegisterNetEvent('esx_adminsystem:menu:removeMoney')
AddEventHandler('esx_adminsystem:menu:removeMoney', function(targetId, moneyType, amount)
    local source = source
    if not HasPermission(source, 'remove_money') then return end
    if requiresPlayerData(source) then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return SendNotification(source, 'error', locale('player_not_found')) end
    amount = positiveAmount(amount)
    if not validAccount(moneyType) or not amount then return end
    Framework.RemoveMoney(targetId, moneyType, amount)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'removemoney', 'management', 'Removed ' .. amount .. ' from ' .. moneyType, tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('money_removed', amount))
end)
RegisterNetEvent('esx_adminsystem:menu:giveItem')
AddEventHandler('esx_adminsystem:menu:giveItem', function(targetId, itemName, count)
    local source = source
    if not HasPermission(source, 'give_item') then return end
    if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return SendNotification(source, 'error', locale('inventory_required')) end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return SendNotification(source, 'error', locale('player_not_found')) end
    count = positiveAmount(count)
    if type(itemName) ~= 'string' or not itemName:match('^[%w_%-]+$') or not count then return end
    Framework.GiveItem(targetId, itemName, count)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'giveitem', 'management', 'Gave ' .. count .. 'x ' .. itemName, tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('gave_item', count, itemName))
end)
RegisterNetEvent('esx_adminsystem:menu:removeItem')
AddEventHandler('esx_adminsystem:menu:removeItem', function(targetId, itemName, count)
    local source = source
    if not HasPermission(source, 'remove_item') then return end
    if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return SendNotification(source, 'error', locale('inventory_required')) end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return SendNotification(source, 'error', locale('player_not_found')) end
    count = positiveAmount(count)
    if type(itemName) ~= 'string' or not itemName:match('^[%w_%-]+$') or not count then return end
    Framework.RemoveItem(targetId, itemName, count)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'removeitem', 'management', 'Removed ' .. count .. 'x ' .. itemName, tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('removed_item', count, itemName))
end)
RegisterNetEvent('esx_adminsystem:menu:getPlayerInventory')
AddEventHandler('esx_adminsystem:menu:getPlayerInventory', function(targetId)
    local source = source
    if not HasPermission(source, 'view_inventory') then return end
    targetId = validTarget(targetId)
    if not targetId then return end
    local inventory = Framework.GetPlayerInventory(targetId)
    TriggerClientEvent('esx_adminsystem:menu:receiveInventory', source, inventory)
end)
RegisterNetEvent('esx_adminsystem:menu:clearInventory')
AddEventHandler('esx_adminsystem:menu:clearInventory', function(targetId)
    local source = source
    if not HasPermission(source, 'clear_inventory') then return end
    if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return SendNotification(source, 'error', locale('inventory_required')) end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    Framework.ClearInventory(targetId)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'clearinventory', 'management', 'Cleared inventory', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('inventory_cleared'))
end)
RegisterNetEvent('esx_adminsystem:menu:clearWeapons')
AddEventHandler('esx_adminsystem:menu:clearWeapons', function(targetId)
    local source = source
    if not HasPermission(source, 'clear_inventory') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    if not canActOn(source, targetId) then return end
    Framework.ClearWeapons(targetId)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'clearweapons', 'management', 'Cleared weapons', tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('weapons_cleared'))
end)
RegisterNetEvent('esx_adminsystem:menu:requestMugshot')
AddEventHandler('esx_adminsystem:menu:requestMugshot', function(targetId)
    local source = source
    targetId = validTarget(targetId)
    if not targetId or not IsAdmin(source) then return end
    local avatar = GetSteamAvatar(targetId)
    TriggerClientEvent('esx_adminsystem:menu:receiveMugshot', source, avatar)
end)
local screenshotRequests = {}
RegisterNetEvent('esx_adminsystem:menu:requestScreenshot')
AddEventHandler('esx_adminsystem:menu:requestScreenshot', function(targetId)
    local source = source
    if not HasPermission(source, 'screenshot') then return end
    targetId = validTarget(targetId)
    if not targetId then
        TriggerClientEvent('esx_adminsystem:menu:receiveScreenshot', source, false)
        return
    end
    if GetResourceState('screencapture') ~= 'started' and GetResourceState('screenshot-basic') ~= 'started' then
        TriggerClientEvent('esx_adminsystem:menu:receiveScreenshot', source, false)
        return SendNotification(source, 'error', locale('screenshot_resource_missing'))
    end
    local request = { target = targetId, at = os.time() }
    screenshotRequests[source] = request
    TriggerClientEvent('esx_adminsystem:menu:captureScreenshot', targetId, source)
    SetTimeout(30000, function()
        if screenshotRequests[source] ~= request then return end
        screenshotRequests[source] = nil
        TriggerClientEvent('esx_adminsystem:menu:receiveScreenshot', source, false)
        SendNotification(source, 'error', locale('screenshot_failed'))
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:returnScreenshot')
AddEventHandler('esx_adminsystem:menu:returnScreenshot', function(requesterId, data)
    local source = source
    local request = screenshotRequests[requesterId]
    if not request or request.target ~= source or os.time() - request.at > 30 then return end
    screenshotRequests[requesterId] = nil
    if not HasPermission(requesterId, 'screenshot') then return end
    if type(data) == 'table' then data = data.url or data.image or data.data end
    local mime = type(data) == 'string' and data:match('^data:image/([^;]+);base64,')
    if type(data) ~= 'string' or #data > 2000000 or not (mime == 'png' or mime == 'jpeg' or mime == 'jpg' or mime == 'webp') then
        TriggerClientEvent('esx_adminsystem:menu:receiveScreenshot', requesterId, false)
        return SendNotification(requesterId, 'error', locale('screenshot_failed'))
    end
    TriggerClientEvent('esx_adminsystem:menu:receiveScreenshot', requesterId, data)
    local adminName = GetFormattedName(requesterId)
    LogAction(Framework.GetIdentifier(requesterId), adminName, 'screenshot', 'system', 'Took screenshot of player ID: ' .. source, tostring(source), GetFormattedName(source), requesterId, source)
end)
RegisterNetEvent('esx_adminsystem:menu:sendDM')
AddEventHandler('esx_adminsystem:menu:sendDM', function(targetId, message)
    local source = source
    if not HasPermission(source, 'send_dm') then return end
    targetId = validTarget(targetId)
    if not targetId then return SendNotification(source, 'error', locale('player_not_found')) end
    message = validText(message, 500)
    if not message then return end
    TriggerClientEvent('esx_adminsystem:menu:receiveDM', targetId, Framework.GetCharacterName(source), message)
    local adminName = GetFormattedName(source)
    local targetName = GetFormattedName(targetId)
    LogAction(Framework.GetIdentifier(source), adminName, 'dm', 'moderation', message, tostring(targetId), targetName, source, targetId)
    SendNotification(source, 'success', locale('dm_sent'))
end)
RegisterNetEvent('esx_adminsystem:menu:staffChat')
AddEventHandler('esx_adminsystem:menu:staffChat', function(text)
    local source = source
    if not HasPermission(source, 'staff_chat') then return end
    text = validText(text, 500)
    if not text then return end
    local group = Framework.GetGroup(source)
    local msg = {
        name = GetPlayerName(source),
        group = group,
        text = text,
        color = Config.Menu.StaffChatColors[group] or Config.Menu.StaffChatColors[AdminSystem.ResolveGroup(group)] or '#3B82F6',
        time = os.date('%H:%M'),
    }
    local allPlayers = Framework.GetAllPlayers()
    for _, playerObj in pairs(allPlayers) do
        local src = Framework.GetPlayerSource(playerObj)
        if IsAdmin(src) then
            TriggerClientEvent('esx_adminsystem:menu:staffChatMsg', src, {
                name = msg.name, group = msg.group, text = msg.text,
                color = msg.color, time = msg.time, avatar = GetSteamAvatar(source)
            })
        end
    end
end)
RegisterNetEvent('esx_adminsystem:menu:dvall')
AddEventHandler('esx_adminsystem:menu:dvall', function()
    local source = source
    if not HasPermission(source, 'delete_all_vehicles') then return end
    TriggerClientEvent('esx_adminsystem:menu:deleteAllVehicles', -1)
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'dvall', 'vehicle', 'Deleted all vehicles', '', '', source, nil)
    SendNotification(source, 'success', locale('all_vehicles_deleted'))
end)
RegisterNetEvent('esx_adminsystem:menu:log')
AddEventHandler('esx_adminsystem:menu:log', function(action, category, details)
    local source = source
    if not IsAdmin(source) then return end
    local allowed = { spawn = 'spawn_vehicle', delete = 'manage_vehicles', fix = 'fix_vehicle', spectate = 'spectate', screenshot = 'screenshot', noclip = 'noclip', execute_client = 'client_executor' }
    if type(action) ~= 'string' or not allowed[action] or not HasPermission(source, allowed[action]) then return end
    category = (action == 'spectate' and 'spectate') or (action == 'execute_client' and 'system') or (action == 'screenshot' and 'system') or 'vehicle'
    if type(details) ~= 'string' or #details > 2000 then return end
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, action, category, details, '', '', source, nil)
end)
lib.callback.register('esx_adminsystem:menu:getAllItems', function(source)
    if not IsAdmin(source) then return {} end
    return Framework.GetAllItems()
end)
lib.callback.register('esx_adminsystem:menu:getVehicles', function(source)
    if not HasPermission(source, 'manage_vehicles') then return {} end
    if not Framework.HasPlayerData() then return {} end
    local vehTable = Framework.GetVehiclesTable()
    local vehOwnerCol = Framework.GetVehicleOwnerColumn()
    local vehDataCol = Framework.GetVehicleDataColumn()
    local vehModelCol = Framework.GetVehicleModelColumn()
    local usersTable = Framework.GetUsersTable()
    local idCol = Framework.GetIdentifierColumn()
    local p = promise.new()
    local query
    if Framework.Name == 'esx' then
        query = 'SELECT ov.plate, ov.vehicle, ov.owner, u.firstname, u.lastname FROM owned_vehicles ov LEFT JOIN users u ON u.identifier = ov.owner ORDER BY ov.plate ASC LIMIT 500'
    else
        query = 'SELECT pv.plate, pv.vehicle, pv.mods, pv.citizenid, p.charinfo FROM player_vehicles pv LEFT JOIN players p ON p.citizenid = pv.citizenid ORDER BY pv.plate ASC LIMIT 500'
    end
    MySQL.Async.fetchAll(query, {}, function(vehicles)
        local list = {}
        for _, v in ipairs(vehicles or {}) do
            local modelName = ''
            if Framework.Name == 'esx' then
                if v.vehicle then
                    local ok, data = pcall(json.decode, v.vehicle)
                    if ok and data and data.model then modelName = tostring(data.model) end
                end
            else
                modelName = v.vehicle or ''
            end
            if modelName == '' then modelName = 'Unknown' end
            local ownerName = 'Unknown'
            if Framework.Name == 'esx' then
                if v.firstname and v.lastname then ownerName = v.firstname .. ' ' .. v.lastname end
            else
                if v.charinfo then
                    local ok, ci = pcall(json.decode, v.charinfo)
                    if ok and ci then ownerName = (ci.firstname or 'Unknown') .. ' ' .. (ci.lastname or '') end
                end
            end
            table.insert(list, {
                plate = v.plate, vehicle = modelName,
                owner = v[vehOwnerCol] or v.owner or v.citizenid,
                owner_name = ownerName,
            })
        end
        p:resolve(list)
    end)
    return Citizen.Await(p)
end)
RegisterNetEvent('esx_adminsystem:menu:removeVehicle')
AddEventHandler('esx_adminsystem:menu:removeVehicle', function(plate)
    local source = source
    if not HasPermission(source, 'manage_vehicles') then return end
    if requiresPlayerData(source) then return end
    plate = validPlate(plate)
    if not plate then return end
    MySQL.Async.execute('DELETE FROM ' .. Framework.GetVehiclesTable() .. ' WHERE plate = ?', { plate })
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'removevehicle', 'vehicle', 'Removed vehicle with plate: ' .. plate, '', '', source, nil)
    SendNotification(source, 'success', locale('vehicle_removed', plate))
end)
RegisterNetEvent('esx_adminsystem:menu:changePlate')
AddEventHandler('esx_adminsystem:menu:changePlate', function(oldPlate, newPlate)
    local source = source
    if not HasPermission(source, 'manage_vehicles') then return end
    if requiresPlayerData(source) then return end
    oldPlate, newPlate = validPlate(oldPlate), validPlate(newPlate)
    if not oldPlate or not newPlate or oldPlate == newPlate then return end
    local vehTable = Framework.GetVehiclesTable()
    local dataCol = Framework.GetVehicleDataColumn()
    local rows = MySQL.query.await('SELECT plate, ' .. dataCol .. ' AS data FROM ' .. vehTable .. ' WHERE plate = ? OR plate = ?', { oldPlate, newPlate }) or {}
    local vehicle
    for _, row in ipairs(rows) do
        if row.plate:upper() == newPlate then return SendNotification(source, 'error', locale('plate_in_use', newPlate)) end
        vehicle = row
    end
    if not vehicle then return SendNotification(source, 'error', locale('vehicle_not_found')) end
    -- The saved vehicle properties also contain the plate.
    local data = vehicle.data
    local ok, props = pcall(json.decode, data or '')
    if ok and type(props) == 'table' and props.plate then
        props.plate = newPlate
        data = json.encode(props)
    end
    MySQL.query.await('UPDATE ' .. vehTable .. ' SET plate = ?, ' .. dataCol .. ' = ? WHERE plate = ?', { newPlate, data, vehicle.plate })
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'changeplate', 'vehicle', 'Changed plate from ' .. oldPlate .. ' to ' .. newPlate, '', '', source, nil)
    SendNotification(source, 'success', locale('plate_changed', newPlate))
end)
-- Adds an ESX vehicle as stored so that it can be taken out of a garage.
local function insertEsxVehicle(identifier, model, plate)
    if MySQL.scalar.await('SELECT 1 FROM owned_vehicles WHERE plate = ?', { plate }) then return false end
    local props = { model = GetHashKey(model), plate = plate }
    if not MySQL.insert.await('INSERT INTO owned_vehicles (owner, plate, vehicle) VALUES (?, ?, ?)', { identifier, plate, json.encode(props) }) then return false end
    -- `stored` is added by garage scripts; without the column this statement only logs an error.
    MySQL.update('UPDATE owned_vehicles SET `stored` = 1 WHERE plate = ?', { plate })
    return true
end
RegisterNetEvent('esx_adminsystem:menu:addVehicle')
AddEventHandler('esx_adminsystem:menu:addVehicle', function(playerId, model, plate)
    local source = source
    if not HasPermission(source, 'manage_vehicles') then return end
    if requiresPlayerData(source) then return end
    playerId = validTarget(playerId)
    if not playerId then return SendNotification(source, 'error', locale('player_not_found')) end
    local Player = Framework.GetPlayer(playerId)
    if not Player then return SendNotification(source, 'error', locale('player_not_found')) end
    model, plate = validModel(model), validPlate(plate)
    if not model or not plate then return end
    local identifier = Framework.GetIdentifier(playerId)
    local targetName = GetFormattedName(playerId)
    if Framework.Name == 'esx' then
        if not insertEsxVehicle(identifier, model, plate) then return SendNotification(source, 'error', locale('plate_in_use', plate)) end
    else
        local playerLicense = GetPlayerIdentifierByType(playerId, 'license')
        local licenseStr = nil
        if playerLicense then
            licenseStr = playerLicense
        end
        MySQL.Async.execute([[
            INSERT INTO player_vehicles
                (license, citizenid, vehicle, hash, mods, plate, fakeplate, garage, fuel, engine, body, state, depotprice, drivingdistance, status, balance, paymentamount, paymentsleft, financetime)
            VALUES
                (?, ?, ?, ?, ?, ?, ?, ?, 100, 1000, 1000, 1, 0, NULL, NULL, 0, 0, 0, 0)
        ]], { licenseStr, identifier, model, tostring(GetHashKey(model)), nil, plate, nil, nil })
    end
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'addvehicle', 'vehicle', 'Added vehicle ' .. model .. ' plate ' .. plate, tostring(playerId), targetName, source, playerId)
    SendNotification(source, 'success', locale('vehicle_added', model, plate))
end)
local appearanceRequests = {}
RegisterNetEvent('esx_adminsystem:menu:requestAppearance')
AddEventHandler('esx_adminsystem:menu:requestAppearance', function(targetId)
    local source = source
    if not IsAdmin(source) then return end
    targetId = validTarget(targetId)
    if not targetId then TriggerClientEvent('esx_adminsystem:menu:receiveAppearance', source, false); return end
    local Player = Framework.GetPlayer(targetId)
    if not Player then return end
    appearanceRequests[source] = { target = targetId, at = os.time() }
    TriggerClientEvent('esx_adminsystem:menu:getMyAppearance', targetId, source)
end)
RegisterNetEvent('esx_adminsystem:menu:returnAppearance')
AddEventHandler('esx_adminsystem:menu:returnAppearance', function(requesterId, appearance)
    local source = source
    local request = appearanceRequests[requesterId]
    if not request or request.target ~= source or os.time() - request.at > 15 then return end
    appearanceRequests[requesterId] = nil
    if type(appearance) ~= 'table' or type(appearance.model) ~= 'number' or appearance.model <= 0 then
        TriggerClientEvent('esx_adminsystem:menu:receiveAppearance', requesterId, false)
        return
    end
    for _, key in ipairs({'components', 'props', 'headOverlays', 'headBlend'}) do
        if appearance[key] ~= nil and type(appearance[key]) ~= 'table' then
            TriggerClientEvent('esx_adminsystem:menu:receiveAppearance', requesterId, false)
            return
        end
    end
    if IsAdmin(requesterId) then TriggerClientEvent('esx_adminsystem:menu:receiveAppearance', requesterId, appearance) end
end)
RegisterNetEvent('esx_adminsystem:menu:announce')
AddEventHandler('esx_adminsystem:menu:announce', function(message)
    local source = source
    if not HasPermission(source, 'send_announcement') then return end
    message = validText(message, 500)
    if not message then return end
    TriggerClientEvent('esx_adminsystem:menu:receiveAnnouncement', -1, { message = message, admin = GetPlayerName(source), duration = Config.Menu.AnnouncementDuration })
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'announcement', 'system', message, '', '', source, nil)
end)
lib.callback.register('esx_adminsystem:menu:getWeeklyStats', function(source)
    if not IsAdmin(source) then return {} end
    local stats = { bans = 0, kicks = 0, warns = 0 }
    local pending = 3
    local p = promise.new()
    local function done() pending = pending - 1; if pending == 0 then p:resolve(stats) end end
    MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_bans WHERE timestamp > NOW() - INTERVAL 7 DAY', {}, function(c) stats.bans = c or 0; done() end)
    MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_logs WHERE action = "kick" AND timestamp > NOW() - INTERVAL 7 DAY', {}, function(c) stats.kicks = c or 0; done() end)
    MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_warnings WHERE timestamp > NOW() - INTERVAL 7 DAY', {}, function(c) stats.warns = c or 0; done() end)
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getTopPlayers', function(source)
    if not IsAdmin(source) then return {} end
    if not Framework.HasPlayerData() then return { richest = {}, newest = {} } end
    local result = { richest = {}, newest = {} }
    local onlinePlayers = Framework.GetAllPlayers()
    local onlineDict = {}
    for _, playerObj in pairs(onlinePlayers) do
        local src = Framework.GetPlayerSource(playerObj)
        local iden = Framework.GetIdentifier(src)
        if iden then onlineDict[iden] = src end
    end
    local usersTable = Framework.GetUsersTable()
    local idCol = Framework.GetIdentifierColumn()
    local pending = 2
    local p = promise.new()
    local function done() pending = pending - 1; if pending == 0 then p:resolve(result) end end
    if Framework.Name == 'esx' then
        MySQL.Async.fetchAll('SELECT ' .. idCol .. ', firstname, lastname, accounts FROM ' .. usersTable, {}, function(users)
            local richestList = {}
            for _, u in ipairs(users or {}) do
                local money = 0
                if u.accounts then
                    local ok, accounts = pcall(json.decode, u.accounts)
                    if ok and accounts then
                        if accounts.money then money = money + (tonumber(accounts.money) or 0) end
                        if accounts.bank then money = money + (tonumber(accounts.bank) or 0) end
                    end
                end
                table.insert(richestList, { name = (u.firstname or 'Unknown') .. ' ' .. (u.lastname or ''), value = '$' .. Framework.GroupDigits(money), raw_money = money, serverId = onlineDict[u[idCol]] or nil, identifier = u[idCol] })
            end
            table.sort(richestList, function(a, b) return a.raw_money > b.raw_money end)
            for i=1, 5 do if richestList[i] then table.insert(result.richest, richestList[i]) end end
            done()
        end)
        MySQL.Async.fetchAll('SELECT ' .. idCol .. ', firstname, lastname FROM ' .. usersTable .. ' ORDER BY ' .. idCol .. ' DESC LIMIT 5', {}, function(newest)
            for _, u in ipairs(newest) do
                table.insert(result.newest, { name = (u.firstname or 'Unknown') .. ' ' .. (u.lastname or ''), serverId = onlineDict[u[idCol]] or nil, identifier = u[idCol] })
            end
            done()
        end)
    else
        MySQL.Async.fetchAll('SELECT ' .. idCol .. ', charinfo, money FROM ' .. usersTable, {}, function(users)
            local richestList = {}
            for _, u in ipairs(users or {}) do
                local money = 0
                if u.money then
                    local moneyData = u.money
                    if type(moneyData) == 'string' then local ok, parsed = pcall(json.decode, moneyData); if ok then moneyData = parsed end end
                    if type(moneyData) == 'table' then money = (tonumber(moneyData.cash) or 0) + (tonumber(moneyData.bank) or 0) end
                end
                local name = Framework.GetPlayerNameFromDB(u)
                table.insert(richestList, { name = name, value = '$' .. Framework.GroupDigits(money), raw_money = money, serverId = onlineDict[u[idCol]] or nil, identifier = u[idCol] })
            end
            table.sort(richestList, function(a, b) return a.raw_money > b.raw_money end)
            for i=1, 5 do if richestList[i] then table.insert(result.richest, richestList[i]) end end
            done()
        end)
        MySQL.Async.fetchAll('SELECT ' .. idCol .. ', charinfo FROM ' .. usersTable .. ' ORDER BY id DESC LIMIT 5', {}, function(newest)
            for _, u in ipairs(newest) do
                local name = Framework.GetPlayerNameFromDB(u)
                table.insert(result.newest, { name = name, serverId = onlineDict[u[idCol]] or nil, identifier = u[idCol] })
            end
            done()
        end)
    end
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getJobStats', function(source)
    if not IsAdmin(source) then return {} end
    if not Framework.HasPlayerData() then return {} end
    local p = promise.new()
    local allJobs = Framework.GetAllJobs()
    local usersTable = Framework.GetUsersTable()
    if Framework.Name == 'esx' then
        MySQL.Async.fetchAll('SELECT job, COUNT(*) as count FROM ' .. usersTable .. ' GROUP BY job ORDER BY count DESC', {}, function(jobs)
            local result = {}
            for _, j in ipairs(jobs or {}) do
                local label = j.job
                if allJobs and allJobs[j.job] then label = allJobs[j.job].label end
                if label then label = label:gsub("^%l", string.upper) end
                table.insert(result, { name = label or j.job, count = j.count })
            end
            p:resolve(result)
        end)
    else
        MySQL.Async.fetchAll('SELECT job FROM ' .. usersTable, {}, function(rows)
            local jobCounts = {}
            for _, r in ipairs(rows) do
                local jobData = r.job
                if type(jobData) == 'string' then local ok, parsed = pcall(json.decode, jobData); if ok then jobData = parsed end end
                local jobName = type(jobData) == 'table' and jobData.name or 'unemployed'
                jobCounts[jobName] = (jobCounts[jobName] or 0) + 1
            end
            local result = {}
            for name, count in pairs(jobCounts) do
                local label = name
                if allJobs and allJobs[name] then label = allJobs[name].label end
                if label then label = label:gsub("^%l", string.upper) end
                table.insert(result, { name = label or name, count = count })
            end
            table.sort(result, function(a, b) return a.count > b.count end)
            p:resolve(result)
        end)
    end
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getWarnings', function(source, targetId)
    if not IsAdmin(source) then return {} end
    targetId = validTarget(targetId)
    if not targetId then return {} end
    local identifier = Framework.GetIdentifier(targetId)
    if not identifier then return {} end
    local p = promise.new()
    MySQL.Async.fetchAll('SELECT id, admin_name as admin, reason, UNIX_TIMESTAMP(timestamp) as date FROM admin_warnings WHERE target_identifier = ? ORDER BY timestamp DESC', {identifier}, function(results)
        local warnings = {}
        for _, w in ipairs(results or {}) do warnings[#warnings + 1] = { id = w.id, admin_name = w.admin, reason = w.reason, timestamp = w.date } end
        p:resolve(warnings)
    end)
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getPlayerBans', function(source, targetId)
    if not IsAdmin(source) then return {} end
    targetId = validTarget(targetId)
    if not targetId then return {} end
    local identifier = Framework.GetIdentifier(targetId)
    local stable = getBanIdentifier(targetId)
    if not identifier and not stable then return {} end
    local p = promise.new()
    MySQL.Async.fetchAll('SELECT * FROM admin_bans WHERE identifier = ? OR identifier = ? OR esx_identifier = ? ORDER BY id DESC', {identifier or '', stable or '', identifier or ''}, function(results)
        local bans = {}
        for _, b in ipairs(results or {}) do
            bans[#bans + 1] = { reason = b.reason, admin = b.banner_name or b.banner, active = banIsActive(b) }
        end
        p:resolve(bans)
    end)
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getOfflinePlayers', function(source)
    if not IsAdmin(source) or not HasPermission(source, 'offline_players') then return {} end
    if not Framework.HasPlayerData() then return {} end
    local onlinePlayers = Framework.GetAllPlayers()
    local onlineIds = {}
    for _, playerObj in pairs(onlinePlayers) do
        local src = Framework.GetPlayerSource(playerObj)
        local iden = Framework.GetIdentifier(src)
        if iden then onlineIds[iden] = true end
    end
    local p = promise.new()
    local idCol = Framework.GetIdentifierColumn()
    if Framework.Name == 'esx' then
        local phoneEnabled = Config.Menu.PlayerInfoFields.phone and Config.Menu.PhoneNumberTable and Config.Menu.PhoneNumberTable ~= '' and Config.Menu.PhoneNumberColumn and Config.Menu.PhoneNumberColumn ~= ''
        local phoneCol = phoneEnabled and Config.Menu.PhoneNumberColumn or nil
        local phoneTable = phoneEnabled and Config.Menu.PhoneNumberTable or nil
        local query = 'SELECT identifier, firstname, lastname, job, job_grade, accounts, `group`'
        if Config.Menu.PlayerInfoFields.job2 then query = query .. ', job2, job2_grade' end
        if phoneEnabled and phoneTable == 'users' then query = query .. ', ' .. phoneCol end
        query = query .. ' FROM users'
        MySQL.Async.fetchAll(query, {}, function(users)
            local result = {}
            for _, u in ipairs(users or {}) do
                if not onlineIds[u.identifier] then
                    local money, bank, blackMoney = Framework.ParseOfflineAccounts(u)
                    table.insert(result, {
                        identifier = u.identifier,
                        name = (u.firstname or 'Unknown') .. ' ' .. (u.lastname or ''),
                        firstname = u.firstname or 'Unknown', lastname = u.lastname or '',
                        job = u.job or 'unemployed',
                        job2 = Config.Menu.PlayerInfoFields.job2 and (u.job2 or 'none') or nil,
                        jobGrade = u.job_grade or 0, group = u['group'] or 'user',
                        money = money, bank = bank, blackMoney = blackMoney,
                        phoneNumber = (phoneEnabled and phoneTable == 'users' and u[phoneCol]) or 'N/A',
                    })
                end
            end
            p:resolve(result)
        end)
    else
        MySQL.Async.fetchAll('SELECT citizenid, charinfo, job, money, gang FROM players', {}, function(users)
            local result = {}
            for _, u in ipairs(users or {}) do
                if not onlineIds[u.citizenid] then
                    local name = Framework.GetPlayerNameFromDB(u)
                    local money, bank, crypto = Framework.ParseOfflineAccounts(u)
                    local jobData = u.job
                    if type(jobData) == 'string' then local ok, parsed = pcall(json.decode, jobData); if ok then jobData = parsed end end
                    local jobName = type(jobData) == 'table' and jobData.name or 'unemployed'
                    local gangData = u.gang
                    if type(gangData) == 'string' then local ok, parsed = pcall(json.decode, gangData); if ok then gangData = parsed end end
                    local gangName = type(gangData) == 'table' and gangData.name or 'none'
                    table.insert(result, {
                        identifier = u.citizenid, name = name,
                        job = jobName, job2 = gangName, jobGrade = 0,
                        group = 'user', money = money, bank = bank, blackMoney = crypto,
                    })
                end
            end
            p:resolve(result)
        end)
    end
    return Citizen.Await(p)
end)
lib.callback.register('esx_adminsystem:menu:getOfflinePlayerData', function(source, identifier)
    if not IsAdmin(source) or not HasPermission(source, 'offline_players') then return nil end
    if not Framework.HasPlayerData() then return nil end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or #identifier > 255 then return nil end
    local p = promise.new()
    local result = {}
    local vehTable = Framework.GetVehiclesTable()
    local vehOwnerCol = Framework.GetVehicleOwnerColumn()
    if Framework.Name == 'esx' then
        local phoneEnabled = Config.Menu.PlayerInfoFields.phone and Config.Menu.PhoneNumberTable and Config.Menu.PhoneNumberTable ~= '' and Config.Menu.PhoneNumberColumn and Config.Menu.PhoneNumberColumn ~= ''
        local phoneCol = phoneEnabled and Config.Menu.PhoneNumberColumn or nil
        local phoneTable = phoneEnabled and Config.Menu.PhoneNumberTable or nil
        local playtimeEnabled = Config.Menu.PlayerInfoFields.playtime and Config.Menu.PlaytimeTable and Config.Menu.PlaytimeTable ~= '' and Config.Menu.PlaytimeColumn and Config.Menu.PlaytimeColumn ~= ''
        local playtimeCol = playtimeEnabled and Config.Menu.PlaytimeColumn or nil
        local playtimeTable = playtimeEnabled and Config.Menu.PlaytimeTable or nil
        local tasks = 5
        if phoneEnabled and phoneTable ~= 'users' then tasks = tasks + 1 end
        if playtimeEnabled and playtimeTable ~= 'users' then tasks = tasks + 1 end
        local function finish() tasks = tasks - 1; if tasks == 0 then p:resolve(result) end end
        MySQL.Async.fetchAll('SELECT * FROM users WHERE identifier = ?', {identifier}, function(rows)
            if not rows or not rows[1] then tasks = 0; p:resolve(nil); return end
            local u = rows[1]
            local money, bank, blackMoney = Framework.ParseOfflineAccounts(u)
            local allJobs = Framework.GetAllJobs()
            local jobLabel = u.job or 'unemployed'
            local gradeLabel = tostring(u.job_grade or 0)
            if allJobs and allJobs[u.job] then
                jobLabel = allJobs[u.job].label or jobLabel
                local grades = allJobs[u.job].grades
                if grades then for _, g in pairs(grades) do if g.grade == u.job_grade then gradeLabel = g.label or gradeLabel; break end end end
            end
            result.id = u.id; result.identifier = u.identifier; result.uuid = u.uuid or u.identifier
            result.name = (u.firstname or 'Unknown') .. ' ' .. (u.lastname or '')
            result.firstname = u.firstname or 'Unknown'; result.lastname = u.lastname or ''
            result.dateofbirth = u.dateofbirth or 'N/A'; result.sex = u.sex or 'N/A'
            result.job = u.job or 'unemployed'; result.jobLabel = jobLabel
            result.jobGrade = u.job_grade or 0; result.gradeLabel = gradeLabel
            result.group = u['group'] or 'user'
            result.money = money; result.bank = bank; result.blackMoney = blackMoney
            result.phoneNumber = (phoneEnabled and phoneTable == 'users' and u[phoneCol]) or 'N/A'
            result.playtime = (playtimeEnabled and playtimeTable == 'users' and u[playtimeCol]) or 0
            result.created_at = u.created_at or 'N/A'; result.last_seen = u.last_seen or 'N/A'
            result.playerInfoFields = Config.Menu.PlayerInfoFields
            if Config.Menu.PlayerInfoFields.job2 then
                result.job2 = u.job2 or 'none'; result.job2Grade = u.job2_grade or 0
                local job2Label = result.job2; local job2GradeLabel = tostring(result.job2Grade)
                if allJobs and allJobs[result.job2] then
                    job2Label = allJobs[result.job2].label or job2Label
                    local grades2 = allJobs[result.job2].grades
                    if grades2 then for _, g in pairs(grades2) do if g.grade == result.job2Grade then job2GradeLabel = g.label or job2GradeLabel; break end end end
                end
                result.job2Label = job2Label; result.job2GradeLabel = job2GradeLabel
            end
            if Config.Menu.PlayerInfoFields.metadata_job and u.metadata then
                local okMeta, meta = pcall(json.decode, u.metadata)
                if okMeta and meta and meta.job then
                    result.metadataJob = meta.job.name or 'none'; result.metadataJobLabel = meta.job.label or result.metadataJob
                    result.metadataJobGrade = meta.job.grade or 0; result.metadataJobGradeLabel = meta.job.grade_label or tostring(result.metadataJobGrade)
                end
            end
            result.position = nil
            if u.position then local okPos, pos = pcall(json.decode, u.position); if okPos and type(pos) == 'table' then result.position = pos end end
            local invData = {}
            if u.inventory and type(u.inventory) == 'string' and u.inventory ~= '' then
                local okInv, parsed = pcall(json.decode, u.inventory)
                if okInv and type(parsed) == 'table' then
                    for name, item in pairs(parsed) do
                        -- ESX stores { name = count }, ox_inventory stores a list of items.
                        if type(item) == 'number' then item = { name = name, count = item } end
                        if type(item) == 'table' and item.name and (tonumber(item.count) or 0) > 0 then
                            table.insert(invData, { name = item.name, label = item.label or item.name, count = item.count, slot = item.slot or 0, image = 'nui://ox_inventory/web/images/' .. item.name .. '.png' })
                        end
                    end
                end
            end
            result.inventory = invData
            finish()
        end)
        MySQL.Async.fetchScalar('SELECT COUNT(*) FROM ' .. vehTable .. ' WHERE ' .. vehOwnerCol .. ' = ?', {identifier}, function(count) result.vehiclesCount = count or 0; finish() end)
        MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_warnings WHERE target_identifier = ?', {identifier}, function(count) result.warnsCount = count or 0; finish() end)
        MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_logs WHERE target = ? AND action = "kick"', {identifier}, function(count) result.kicksCount = count or 0; finish() end)
        MySQL.Async.fetchAll('SELECT * FROM admin_bans WHERE identifier = ? OR identifier = ? OR esx_identifier = ? ORDER BY id DESC', {offlineBanIdentifier(identifier), identifier, identifier}, function(bans)
            local banList = {}
            if bans then for _, b in ipairs(bans) do table.insert(banList, { reason = b.reason, admin = b.banner_name or b.banner, active = banIsActive(b) }) end end
            result.bans = banList; result.bansCount = #banList; finish()
        end)
        if phoneEnabled and phoneTable ~= 'users' then
            MySQL.Async.fetchAll('SELECT ' .. phoneCol .. ' FROM ' .. phoneTable .. ' WHERE identifier = ?', {identifier}, function(rows)
                result.phoneNumber = (rows and rows[1] and rows[1][phoneCol]) or 'N/A'; finish()
            end)
        end
        if playtimeEnabled and playtimeTable ~= 'users' then
            MySQL.Async.fetchAll('SELECT ' .. playtimeCol .. ' FROM ' .. playtimeTable .. ' WHERE identifier = ?', {identifier}, function(rows)
                result.playtime = (rows and rows[1] and rows[1][playtimeCol]) or 0; finish()
            end)
        end
    else
        local tasks = 5
        local function finish() tasks = tasks - 1; if tasks == 0 then p:resolve(result) end end
        MySQL.Async.fetchAll('SELECT * FROM players WHERE citizenid = ?', {identifier}, function(rows)
            if not rows or not rows[1] then tasks = 0; p:resolve(nil); return end
            local u = rows[1]
            result.identifier = u.citizenid
            result.name = Framework.GetPlayerNameFromDB(u)
            local ci = u.charinfo; if type(ci) == 'string' then local ok, parsed = pcall(json.decode, ci); if ok then ci = parsed end end
            if type(ci) == 'table' then
                result.firstname = ci.firstname or 'Unknown'; result.lastname = ci.lastname or ''
                result.dateofbirth = ci.birthdate or 'N/A'; result.sex = ci.gender == 0 and 'male' or 'female'
                result.phoneNumber = ci.phone or 'N/A'
            else
                result.firstname = 'Unknown'; result.lastname = ''; result.dateofbirth = 'N/A'; result.sex = 'N/A'; result.phoneNumber = 'N/A'
            end
            local money, bank, crypto = Framework.ParseOfflineAccounts(u)
            result.money = money; result.bank = bank; result.blackMoney = crypto
            local jobData = u.job; if type(jobData) == 'string' then local ok, parsed = pcall(json.decode, jobData); if ok then jobData = parsed end end
            if type(jobData) == 'table' then
                result.job = jobData.name or 'unemployed'; result.jobLabel = jobData.label or result.job
                result.jobGrade = jobData.grade and jobData.grade.level or 0; result.gradeLabel = jobData.grade and jobData.grade.name or '0'
            else result.job = 'unemployed'; result.jobLabel = 'Unemployed'; result.jobGrade = 0; result.gradeLabel = '0' end
            local gangData = u.gang; if type(gangData) == 'string' then local ok, parsed = pcall(json.decode, gangData); if ok then gangData = parsed end end
            if type(gangData) == 'table' then
                result.job2 = gangData.name or 'none'; result.job2Label = gangData.label or result.job2
                result.job2Grade = gangData.grade and gangData.grade.level or 0; result.job2GradeLabel = gangData.grade and gangData.grade.name or '0'
            end
            result.group = 'user'; result.playerInfoFields = Config.Menu.PlayerInfoFields
            result.position = nil
            if u.position then local okPos, pos = pcall(json.decode, u.position); if okPos and type(pos) == 'table' then result.position = pos end end
            result.inventory = {}
            finish()
        end)
        MySQL.Async.fetchScalar('SELECT COUNT(*) FROM ' .. vehTable .. ' WHERE ' .. vehOwnerCol .. ' = ?', {identifier}, function(count) result.vehiclesCount = count or 0; finish() end)
        MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_warnings WHERE target_identifier = ?', {identifier}, function(count) result.warnsCount = count or 0; finish() end)
        MySQL.Async.fetchScalar('SELECT COUNT(*) FROM admin_logs WHERE target = ? AND action = "kick"', {identifier}, function(count) result.kicksCount = count or 0; finish() end)
        MySQL.Async.fetchAll('SELECT * FROM admin_bans WHERE identifier = ? OR identifier = ? OR esx_identifier = ? ORDER BY id DESC', {offlineBanIdentifier(identifier), identifier, identifier}, function(bans)
            local banList = {}
            if bans then for _, b in ipairs(bans) do table.insert(banList, { reason = b.reason, admin = b.banner_name or b.banner, active = banIsActive(b) }) end end
            result.bans = banList; result.bansCount = #banList; finish()
        end)
    end
    return Citizen.Await(p)
end)
RegisterNetEvent('esx_adminsystem:menu:offlineSetJob')
AddEventHandler('esx_adminsystem:menu:offlineSetJob', function(identifier, job, grade)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_set_job') then return end
    if requiresPlayerData(source) then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    job, grade = validJob(job, grade or 0)
    if not job then return SendNotification(source, 'error', locale('invalid_job')) end
    if not canActOnOffline(source, identifier) then return end
    if Framework.Name == 'esx' then
        MySQL.Async.execute('UPDATE users SET job = ?, job_grade = ? WHERE identifier = ?', {job, grade, identifier})
    else
        MySQL.Async.fetchAll('SELECT job FROM players WHERE citizenid = ?', {identifier}, function(rows)
            if not rows or not rows[1] then return end
            local jobData = rows[1].job
            if type(jobData) == 'string' then local ok, parsed = pcall(json.decode, jobData); if ok then jobData = parsed end end
            if type(jobData) ~= 'table' then jobData = {} end
            jobData.name = job; if jobData.grade then jobData.grade.level = grade end
            MySQL.Async.execute('UPDATE players SET job = ? WHERE citizenid = ?', {json.encode(jobData), identifier})
        end)
    end
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'set_job', 'management', 'Offline set job to ' .. job .. ' grade ' .. grade, identifier, '', source, nil)
    SendNotification(source, 'success', locale('offline_job_updated', job))
end)
RegisterNetEvent('esx_adminsystem:menu:offlineSetGroup')
AddEventHandler('esx_adminsystem:menu:offlineSetGroup', function(identifier, group)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_set_group') then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    group = AdminSystem.ResolveGroup(group)
    if not AdminSystem.IsAllowedSetGroup(group) then return SendNotification(source, 'error', locale('invalid_group')) end
    if Framework.Name == 'standalone' then
        local oldGroup = AdminSystem.GetStoredGroup({ identifier }) or 'user'
        local allowed, reason = AdminSystem.CanManageGroup(Framework.GetGroup(source), oldGroup, group, false)
        if not allowed then return SendNotification(source, 'error', locale(reason)) end
        if not AdminSystem.SetStoredGroup({ identifier }, group) then return SendNotification(source, 'error', locale('invalid_group')) end
        LogAction(Framework.GetIdentifier(source), GetFormattedName(source), 'set_group', 'management', 'Offline set group to ' .. group, identifier, '', source, nil)
        return SendNotification(source, 'success', locale('offline_group_updated', group))
    elseif Framework.Name == 'esx' then
        local usersTable = Framework.GetUsersTable()
        local idCol = Framework.GetIdentifierColumn()
        MySQL.Async.fetchAll('SELECT `group` FROM users WHERE identifier = ?', {identifier}, function(rows)
            if not rows or not rows[1] then return SendNotification(source, 'error', locale('player_not_found')) end
            local allowed, reason = AdminSystem.CanManageGroup(Framework.GetGroup(source), offlineGroup(identifier, rows[1]['group']), group, false)
            if not allowed then return SendNotification(source, 'error', locale(reason)) end
            MySQL.Async.execute('UPDATE ' .. usersTable .. ' SET `group` = ? WHERE ' .. idCol .. ' = ?', {group, identifier})
            -- Overrides any rank stored earlier; dropped again once the player loads with this group.
            AdminSystem.SetStoredGroup({ AdminSystem.LicenseIdentifier(identifier) }, group)
            local adminName = GetFormattedName(source)
            LogAction(Framework.GetIdentifier(source), adminName, 'set_group', 'management', 'Offline set group to ' .. group, identifier, '', source, nil)
            SendNotification(source, 'success', locale('offline_group_updated', group))
        end)
        return
    else
        MySQL.Async.fetchAll('SELECT license FROM players WHERE citizenid = ?', {identifier}, function(rows)
            if not rows or not rows[1] or not rows[1].license then
                print('[esx_adminsystem] ^1ERROR: Could not find license for citizenid ' .. tostring(identifier) .. '^7')
                return
            end
            local licenseHash = rows[1].license:gsub('^license:', '')
            local knownGroups = {'god', 'admin', 'owner', 'moderator', 'mod'}
            for _, oldGroup in ipairs(knownGroups) do
                ExecuteCommand(('remove_principal identifier.license:%s qbcore.%s'):format(licenseHash, oldGroup))
            end
            ExecuteCommand(('add_principal identifier.license:%s qbcore.%s'):format(licenseHash, group))
            print(('[esx_adminsystem] ^2Offline set group for license:%s to qbcore.%s^7'):format(licenseHash, group))
        end)
    end
end)
RegisterNetEvent('esx_adminsystem:menu:offlineSetMoney')
AddEventHandler('esx_adminsystem:menu:offlineSetMoney', function(identifier, moneyType, amount)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_set_money') then return end
    if requiresPlayerData(source) then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or not validAccount(moneyType) or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    amount = positiveAmount(amount)
    if not amount or not canActOnOffline(source, identifier) then return end
    local usersTable = Framework.GetUsersTable()
    local idCol = Framework.GetIdentifierColumn()
    local moneyCol = Framework.Name == 'esx' and 'accounts' or 'money'
    MySQL.Async.fetchAll('SELECT ' .. moneyCol .. ' FROM ' .. usersTable .. ' WHERE ' .. idCol .. ' = ?', {identifier}, function(rows)
        if not rows or not rows[1] then return SendNotification(source, 'error', locale('player_not_found')) end
        local ok, data = pcall(json.decode, rows[1][moneyCol])
        if not ok or not data then data = {} end
        local key = moneyType
        if Framework.Name ~= 'esx' then
            if moneyType == 'money' then key = 'cash' elseif moneyType == 'black_money' then key = 'crypto' end
        end
        data[key] = amount
        MySQL.Async.execute('UPDATE ' .. usersTable .. ' SET ' .. moneyCol .. ' = ? WHERE ' .. idCol .. ' = ?', {json.encode(data), identifier})
        local adminName = GetFormattedName(source)
        LogAction(Framework.GetIdentifier(source), adminName, 'set_money', 'management', 'Offline set ' .. moneyType .. ' to ' .. amount, identifier, '', source, nil)
        SendNotification(source, 'success', locale('offline_money_set', moneyType, amount))
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:offlineRemoveMoney')
AddEventHandler('esx_adminsystem:menu:offlineRemoveMoney', function(identifier, moneyType, amount)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_remove_money') then return end
    if requiresPlayerData(source) then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or not validAccount(moneyType) or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    amount = positiveAmount(amount)
    if not amount or not canActOnOffline(source, identifier) then return end
    local usersTable = Framework.GetUsersTable()
    local idCol = Framework.GetIdentifierColumn()
    local moneyCol = Framework.Name == 'esx' and 'accounts' or 'money'
    MySQL.Async.fetchAll('SELECT ' .. moneyCol .. ' FROM ' .. usersTable .. ' WHERE ' .. idCol .. ' = ?', {identifier}, function(rows)
        if not rows or not rows[1] then return SendNotification(source, 'error', locale('player_not_found')) end
        local ok, data = pcall(json.decode, rows[1][moneyCol])
        if not ok or not data then data = {} end
        local key = moneyType
        if Framework.Name ~= 'esx' then
            if moneyType == 'money' then key = 'cash' elseif moneyType == 'black_money' then key = 'crypto' end
        end
        local current = tonumber(data[key]) or 0
        data[key] = math.max(0, current - amount)
        MySQL.Async.execute('UPDATE ' .. usersTable .. ' SET ' .. moneyCol .. ' = ? WHERE ' .. idCol .. ' = ?', {json.encode(data), identifier})
        local adminName = GetFormattedName(source)
        LogAction(Framework.GetIdentifier(source), adminName, 'remove_money', 'management', 'Offline removed $' .. amount .. ' ' .. moneyType, identifier, '', source, nil)
        SendNotification(source, 'success', locale('offline_money_removed', amount, moneyType))
    end)
end)
-- users.inventory is a list of items with ox_inventory, or a { name = count } map with ESX.
local function isItemList(inventory)
    if next(inventory) == nil then return Config.Menu.InventorySystem == 'ox_inventory' end
    return inventory[1] ~= nil
end
RegisterNetEvent('esx_adminsystem:menu:offlineGiveItem')
AddEventHandler('esx_adminsystem:menu:offlineGiveItem', function(identifier, itemName, amount)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_give_item') then return end
    if requiresPlayerData(source) then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or type(itemName) ~= 'string' or not itemName:match('^[%w_%-]+$') or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    amount = positiveAmount(amount)
    if not amount then return end
    local usersTable = Framework.GetUsersTable()
    local idCol = Framework.GetIdentifierColumn()
    MySQL.Async.fetchAll('SELECT inventory FROM ' .. usersTable .. ' WHERE ' .. idCol .. ' = ?', {identifier}, function(rows)
        if not rows or not rows[1] then return SendNotification(source, 'error', locale('player_not_found')) end
        local inventory = {}
        if rows[1].inventory and rows[1].inventory ~= '' then
            local ok, parsed = pcall(json.decode, rows[1].inventory)
            if ok and type(parsed) == 'table' then inventory = parsed end
        end
        if not isItemList(inventory) then
            inventory[itemName] = (tonumber(inventory[itemName]) or 0) + amount
        else
            local found = false
            for i=1, #inventory do
                if inventory[i].name == itemName then inventory[i].count = (inventory[i].count or 0) + amount; found = true; break end
            end
            if not found then
                local maxSlot = 0
                for i=1, #inventory do if inventory[i].slot and inventory[i].slot > maxSlot then maxSlot = inventory[i].slot end end
                table.insert(inventory, {name = itemName, count = amount, slot = maxSlot + 1})
            end
        end
        MySQL.Async.execute('UPDATE ' .. usersTable .. ' SET inventory = ? WHERE ' .. idCol .. ' = ?', {json.encode(inventory), identifier})
        local adminName = GetFormattedName(source)
        LogAction(Framework.GetIdentifier(source), adminName, 'give_item', 'management', 'Offline gave ' .. amount .. 'x ' .. itemName, identifier, '', source, nil)
        SendNotification(source, 'success', locale('offline_item_added', amount, itemName))
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:offlineRemoveItem')
AddEventHandler('esx_adminsystem:menu:offlineRemoveItem', function(identifier, itemName, amount)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_remove_item') then return end
    if requiresPlayerData(source) then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or type(itemName) ~= 'string' or not itemName:match('^[%w_%-]+$') or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    amount = positiveAmount(amount)
    if not amount or not canActOnOffline(source, identifier) then return end
    local usersTable = Framework.GetUsersTable()
    local idCol = Framework.GetIdentifierColumn()
    MySQL.Async.fetchAll('SELECT inventory FROM ' .. usersTable .. ' WHERE ' .. idCol .. ' = ?', {identifier}, function(rows)
        if not rows or not rows[1] then return SendNotification(source, 'error', locale('player_not_found')) end
        local inventory = {}
        if rows[1].inventory and rows[1].inventory ~= '' then
            local ok, parsed = pcall(json.decode, rows[1].inventory)
            if ok and type(parsed) == 'table' then inventory = parsed end
        end
        local found = false
        if not isItemList(inventory) then
            local count = tonumber(inventory[itemName])
            if count then
                inventory[itemName] = count > amount and count - amount or nil
                found = true
            end
        else
            for i=1, #inventory do
                if inventory[i].name == itemName then
                    inventory[i].count = math.max(0, (inventory[i].count or 0) - amount)
                    if inventory[i].count == 0 then table.remove(inventory, i) end
                    found = true; break
                end
            end
        end
        if not found then return SendNotification(source, 'error', locale('offline_item_not_found')) end
        MySQL.Async.execute('UPDATE ' .. usersTable .. ' SET inventory = ? WHERE ' .. idCol .. ' = ?', {json.encode(inventory), identifier})
        local adminName = GetFormattedName(source)
        LogAction(Framework.GetIdentifier(source), adminName, 'remove_item', 'management', 'Offline removed ' .. amount .. 'x ' .. itemName, identifier, '', source, nil)
        SendNotification(source, 'success', locale('offline_item_removed', amount, itemName))
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:offlineSpawnVehicle')
AddEventHandler('esx_adminsystem:menu:offlineSpawnVehicle', function(identifier, vehicleModel, plateStr)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_give_vehicle') then return end
    if requiresPlayerData(source) then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    vehicleModel = validModel(vehicleModel)
    if not vehicleModel then return end
    local plate = plateStr
    if not plate or plate == '' then
        plate = string.upper(tostring(math.random(10, 99)) .. string.char(math.random(65, 90)) .. string.char(math.random(65, 90)) .. tostring(math.random(100, 999)))
    end
    plate = validPlate(plate)
    if not plate then return end
    if Framework.Name == 'esx' then
        if not insertEsxVehicle(identifier, vehicleModel, plate) then return SendNotification(source, 'error', locale('plate_in_use', plate)) end
    else
        MySQL.Async.fetchAll('SELECT license FROM players WHERE citizenid = ?', {identifier}, function(rows)
            local licenseStr = nil
            if rows and rows[1] and rows[1].license then
                licenseStr = rows[1].license
            end
            MySQL.Async.execute([[
                INSERT INTO player_vehicles
                    (license, citizenid, vehicle, hash, mods, plate, fakeplate, garage, fuel, engine, body, state, depotprice, drivingdistance, status, balance, paymentamount, paymentsleft, financetime)
                VALUES
                    (?, ?, ?, ?, ?, ?, ?, ?, 100, 1000, 1000, 1, 0, NULL, NULL, 0, 0, 0, 0)
            ]], { licenseStr, identifier, vehicleModel, tostring(GetHashKey(vehicleModel)), nil, plate, nil, nil })
        end)
    end
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'spawn_vehicle', 'vehicle', 'Offline gave vehicle ' .. vehicleModel .. ' (Plate: ' .. plate .. ')', identifier, '', source, nil)
    SendNotification(source, 'success', locale('offline_vehicle_added', vehicleModel))
end)
RegisterNetEvent('esx_adminsystem:menu:offlineSetPos')
AddEventHandler('esx_adminsystem:menu:offlineSetPos', function(identifier, coords)
    local source = source
    if not IsAdmin(source) or not HasPermission(source, 'offline_set_position') then return end
    if requiresPlayerData(source) then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or type(coords) ~= 'table' or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    local x, y, z = tonumber(coords.x), tonumber(coords.y), tonumber(coords.z)
    if not x or not y or not z or math.abs(x) > 10000 or math.abs(y) > 10000 or math.abs(z) > 2000 then return end
    if not canActOnOffline(source, identifier) then return end
    local posString = json.encode({ x = x, y = y, z = z })
    local usersTable = Framework.GetUsersTable()
    local idCol = Framework.GetIdentifierColumn()
    MySQL.Async.execute('UPDATE ' .. usersTable .. ' SET position = ? WHERE ' .. idCol .. ' = ?', {posString, identifier})
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'teleport', 'playerstate', 'Offline set position', identifier, '', source, nil)
    SendNotification(source, 'success', locale('offline_position_set'))
end)
RegisterNetEvent('esx_adminsystem:menu:offlineBan')
AddEventHandler('esx_adminsystem:menu:offlineBan', function(identifier, reason, duration)
    local source = source
    if not HasPermission(source, 'ban') then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    reason = validText(reason, 500)
    duration = tonumber(duration)
    if not reason or not duration or duration < 0 or duration > 315360000 or duration ~= math.floor(duration) then return end
    local adminName = GetFormattedName(source)
    if not canActOnOffline(source, identifier) then return end
    local adminIdentifier = Framework.GetIdentifier(source) or 'unknown'
    local stable = offlineBanIdentifier(identifier)
    local expire = duration > 0 and (os.time() + duration) or 0
    MySQL.Async.fetchAll('SELECT id, expire, unbanned_by FROM admin_bans WHERE identifier = ? OR identifier = ? OR esx_identifier = ?', {stable, identifier, identifier}, function(rows)
        for _, ban in ipairs(rows or {}) do if banIsActive(ban) then return SendNotification(source, 'error', locale('offline_already_banned')) end end
        MySQL.Async.execute('INSERT INTO admin_bans (identifier, esx_identifier, name, banner, banner_name, reason, expire) VALUES (?, ?, ?, ?, ?, ?, ?)', {
            stable, identifier, 'Offline Player', adminIdentifier, adminName, reason, expire
        }, function(affected)
            if not affected or affected == 0 then return end
            LogAction(adminIdentifier, adminName, 'ban', 'moderation', 'Offline banned player: ' .. reason, identifier, '', source, nil)
            SendNotification(source, 'success', locale('offline_player_banned', duration == 0 and 'Permanently' or (duration .. ' seconds')))
            notifyBans()
        end)
    end)
end)
RegisterNetEvent('esx_adminsystem:menu:offlineWarn')
AddEventHandler('esx_adminsystem:menu:offlineWarn', function(identifier, reason)
    local source = source
    if not HasPermission(source, 'warn') then return end
    if type(identifier) ~= 'string' or not identifier:match('^[%w:._%-]+$') or #identifier > 255 then return end
    if isOnlineIdentifier(identifier) then return end
    reason = validText(reason, 500)
    if not reason then return end
    if not canActOnOffline(source, identifier) then return end
    local adminName = GetFormattedName(source)
    MySQL.Async.execute('INSERT INTO admin_warnings (target_identifier, target_name, admin_name, reason) VALUES (?, ?, ?, ?)', {
        identifier, 'Offline Player', adminName, reason
    })
    LogAction(Framework.GetIdentifier(source), adminName, 'warn', 'moderation', 'Offline warned player: ' .. reason, identifier, '', source, nil)
    SendNotification(source, 'success', locale('offline_player_warned', reason))
end)
CreateThread(function()
    Wait(1000)
    if Config.Menu.SteamWebApiKey and Config.Menu.SteamWebApiKey ~= '' then
        print('^2[esx_adminsystem] Steam Web API Key configured.^7')
        for _, playerId in ipairs(GetPlayers()) do GetSteamAvatar(tonumber(playerId)) end
    else
    end
end)
lib.callback.register('esx_adminsystem:menu:getResources', function(source)
    if not HasPermission(source, 'manage_resources') then return {} end
    local resources = {}
    local count = GetNumResources()
    for i = 0, count - 1 do
        local name = GetResourceByFindIndex(i)
        if name then table.insert(resources, { name = name, state = GetResourceState(name) }) end
    end
    table.sort(resources, function(a, b) return a.name < b.name end)
    return resources
end)
RegisterNetEvent('esx_adminsystem:menu:manageResource')
AddEventHandler('esx_adminsystem:menu:manageResource', function(name, action)
    local source = source
    if not HasPermission(source, 'manage_resources') then return end
    if type(name) ~= 'string' or not name:match('^[%w_.%-]+$') or #name > 64 or GetResourceState(name) == 'missing' then return end
    if name == GetCurrentResourceName() or name == 'esx_adminsystem' or name == 'es_extended' or name == 'oxmysql' or name == 'ox_lib' then return end
    if action ~= 'start' and action ~= 'stop' and action ~= 'restart' then return end
    if action == 'start' then ExecuteCommand('start ' .. name)
    elseif action == 'stop' then ExecuteCommand('stop ' .. name)
    elseif action == 'restart' then ExecuteCommand('restart ' .. name) end
    local adminName = GetFormattedName(source)
    LogAction(Framework.GetIdentifier(source), adminName, 'resource_' .. action, 'system', 'Resource ' .. action .. ': ' .. name, '', '', source, nil)
    SendNotification(source, 'success', locale('resource_actioned', action, name))
end)
CreateThread(function()
    if Config.Menu.LogDeletionHours and Config.Menu.LogDeletionHours > 0 then
        while true do
            Wait(1800000)
            MySQL.Async.execute('DELETE FROM admin_logs WHERE timestamp < DATE_SUB(NOW(), INTERVAL ? HOUR)', { Config.Menu.LogDeletionHours }, function(rowsChanged)
                if rowsChanged > 0 then print(('[esx_adminsystem] Auto-deleted %d old log entries'):format(rowsChanged)) end
            end)
        end
    end
end)
