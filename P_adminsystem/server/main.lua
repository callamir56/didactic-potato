local currentResourceName = GetCurrentResourceName()
local pending = {}

AdminsOnline = AdminsOnline or {}
local adminDuty = {}

CreateThread(function()
    Wait(1000)
    MySQL.query([[
        CREATE TABLE IF NOT EXISTS `prp_admin_logs` (
            `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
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
            PRIMARY KEY (`id`),
            KEY `idx_category` (`category`),
            KEY `idx_created` (`created_at`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]])
    local function EnsureColumn(table, column, definition)
        local okCheck, rows = pcall(function() return MySQL.query.await(('SHOW COLUMNS FROM %s LIKE \'%s\''):format(table, column)) end)
        if not okCheck then return end
        if type(rows) == 'table' and #rows > 0 then return end
        local okAlter = pcall(function() MySQL.query.await(('ALTER TABLE %s ADD COLUMN %s %s'):format(table, column, definition)) end)
        if okAlter then
            print(('[esx_adminsystem] Migration: added missing column `%s` to %s'):format(column, table))
        end
    end
    EnsureColumn('prp_admin_logs', 'admin_src', 'INT UNSIGNED DEFAULT NULL')
    EnsureColumn('prp_admin_logs', 'target_name', 'VARCHAR(64) DEFAULT NULL')
    EnsureColumn('prp_admin_logs', 'target_steam', 'VARCHAR(64) DEFAULT NULL')
end)

local function normalizeGroup(group)
    return AdminSystem.NormalizeGroup(group)
end

local function resolvePlayerGroup(xPlayer)
    if not xPlayer then return nil end
    if xPlayer.source then return AdminSystem.GetPlayerGroup(xPlayer.source, xPlayer) end
    return normalizeGroup(xPlayer.group)
end

local function getGroupRank(group)
    return AdminSystem.GetGroupRank(group)
end

local function isAllowedPlayer(xPlayer)
    return xPlayer ~= nil and AdminSystem.IsStaffGroup(resolvePlayerGroup(xPlayer))
end

local function isTopRankPlayer(xPlayer)
    return xPlayer ~= nil and AdminSystem.IsTopGroup(resolvePlayerGroup(xPlayer))
end

local function normalizeAllowedGroups(allowedGroups)
    if type(allowedGroups) ~= "table" then
        return { allowedGroups }
    end
    return allowedGroups
end

local function getMinAllowedRank(allowedGroups)
    local minRank = nil
    for _, g in ipairs(normalizeAllowedGroups(allowedGroups)) do
        local r = getGroupRank(g)
        if r and (not minRank or r < minRank) then
            minRank = r
        end
    end
    return minRank
end

local function hasGroupAccess(xPlayer, allowedGroups)
    if not xPlayer then return false end
    local grp = resolvePlayerGroup(xPlayer)
    if not grp then return false end

    local playerRank = getGroupRank(grp) or getGroupRank("user") or 1
    local minRank = getMinAllowedRank(allowedGroups)

    if minRank then
        return playerRank >= minRank
    end

    for _, g in ipairs(normalizeAllowedGroups(allowedGroups)) do
        if normalizeGroup(g) == grp then return true end
    end
    return false
end

local function getPlayerIdentifiersMap(src)
    local ids = {}
    if not src or tonumber(src) == nil or tonumber(src) <= 0 then return ids end
    for _, id in ipairs(GetPlayerIdentifiers(src) or {}) do
        local prefix = string.match(id, '^(%w+):')
        if prefix and prefix ~= 'ip' then ids[prefix] = id end
    end
    return ids
end

local function syncPrincipal(src, oldGroup, newGroup)
    if not src or tonumber(src) == nil or tonumber(src) <= 0 then return end
    local ids = getPlayerIdentifiersMap(src)
    local function sync(action, group)
        local name = AdminSystem.ResolveGroup(group)
        if not name or not name:match('^[%w_-]+$') then return end
        for _, id in pairs(ids) do
            if id:match('^[%w:_-]+$') then
                ExecuteCommand(('%s_principal identifier.%s group.%s'):format(action, id, name))
            end
        end
    end
    if oldGroup then
        sync('remove', oldGroup)
        for _, group in ipairs(Config.GroupHierarchy or {}) do
            if group ~= 'user' and AdminSystem.ResolveGroup(group) ~= AdminSystem.ResolveGroup(oldGroup) then sync('remove', group) end
        end
        for alias, canonical in pairs(AdminSystem.GroupAliases or {}) do
            sync('remove', alias)
        end
    end
    if newGroup then sync('add', newGroup) end
end

local function getDiscordIdentifiers(src)
    local ids = (src and tonumber(src) and tonumber(src) > 0 and GetPlayerIdentifiers(src)) or {}

    local steam, license, discord, hwid, ip = "N/A", "N/A", "N/A", "N/A", "N/A"

    for _, id in ipairs(ids) do
        if id:match('^steam:') and steam == 'N/A' then steam = id:sub(7)
        elseif id:match('^discord:') and discord == 'N/A' then discord = id:sub(9)
        elseif id:match('^hwid:') and hwid == 'N/A' then hwid = id:sub(6)
        elseif id:match('^license:steam:') and steam == 'N/A' then steam = id:sub(15)
        elseif id:match('^license:discord:') and discord == 'N/A' then discord = id:sub(17)
        elseif id:match('^license:hwid:') and hwid == 'N/A' then hwid = id:sub(14)
        elseif id:match('^license:') and license == 'N/A' then license = id
        elseif id:match('^license2:') and license == 'N/A' then license = id
        elseif id:match('^ip:') and ip == 'N/A' then ip = id end
    end

    return steam, license, discord, ip, hwid
end

local function buildWebhookCandidates(baseWebhook)
    local candidates = {}
    local seen = {}

    local function push(url)
        if not url or url == "" then
            return
        end

        url = string.gsub(url, "/+$", "")
        if not seen[url] then
            seen[url] = true
            candidates[#candidates + 1] = url
        end
    end

    push(baseWebhook)

    if baseWebhook then
        local discordCom = string.gsub(baseWebhook, "https://discordapp%.com/api/webhooks/", "https://discord.com/api/webhooks/")
        local discordApp = string.gsub(baseWebhook, "https://discord%.com/api/webhooks/", "https://discordapp.com/api/webhooks/")

        push(discordCom)
        push(discordApp)
    end

    return candidates
end

local ARG_LABELS = {
    playerId      = "🎯 Target",
    target        = "🎯 Target",
    id            = "🎯 Target ID",
    group         = "🏷️ Group",
    job           = "💼 Job",
    grade         = "📈 Grade",
    account       = "💰 Account",
    amount        = "🔢 Amount",
    item          = "📦 Item",
    count         = "🔢 Quantity",
    weapon        = "🔫 Weapon",
    weaponName    = "🔫 Weapon",
    componentName = "🧩 Component",
    ammo          = "🎯 Ammo",
    reason        = "📝 Reason",
    plate         = "🚗 Plate",
    car           = "🚗 Vehicle",
    radius        = "📏 Radius",
    armor         = "🛡️ Armor",
    x = "🧭 X",
    y = "🧭 Y",
    z = "🧭 Z",
    type = "📋 Type",
    pedName = "🧍 Ped"
}

local function describeArg(v)
    if v == nil then return "None" end
    local tv = type(v)
    if tv == "table" then
        if v.getName and v.source then
            return string.format("#%s • %s", tostring(v.source), tostring(v.getName()))
        elseif v.source then
            return "#" .. tostring(v.source)
        elseif v.name then
            return tostring(v.name)
        end
        local ok, js = pcall(json.encode, v)
        if ok and js ~= nil then return js end
        return "(table)"
    end
    if tv == "boolean" then return v and "✅ true" or "❌ false" end
    return tostring(v)
end

local function stringColor(s)
    local h = 0
    for i = 1, #s do
        h = (h * 31 + string.byte(s, i)) % 16777216
    end
    return h
end

local function sendAdminCommandLog(commandName, xPlayer, args, source, menuContext)
    if not Config.AdminLogging then return end

    local name = tostring(commandName or "unknown")
    local title = menuContext and ("Menu: " .. name) or ("/" .. name)
    local src = tonumber(source or (xPlayer and xPlayer.source) or 0) or 0
    local isConsole = (src == 0)

    if not isConsole and not (xPlayer and isAllowedPlayer(xPlayer)) then
        return
    end

    local playerName = isConsole and "Server Console" or (GetPlayerName(src) or "Unknown")
    local group = isConsole and "console" or (resolvePlayerGroup(xPlayer) or "N/A")
    local steam, license, discord, ip, hwid = getDiscordIdentifiers(src)

    local fields = {
        {name = "⏰ Time", value = os.date("%Y-%m-%d %H:%M:%S"), inline = true},
        {name = "👤 Admin", value = playerName, inline = true},
        {name = "🆔 Admin ID", value = tostring(src), inline = true},
        {name = "🏷️ Group", value = group, inline = true},
    }

    if type(args) == "table" then
        local hasKeys = false
        for k in pairs(args) do
            if type(k) ~= "number" then hasKeys = true break end
        end

        if hasKeys then

            for k, v in pairs(args) do
                local label = ARG_LABELS[k] or tostring(k)
                fields[#fields + 1] = {name = label, value = describeArg(v), inline = true}
            end
        else

            for i, v in ipairs(args) do
                fields[#fields + 1] = {name = "Arg " .. i, value = tostring(v), inline = true}
            end
        end
    end

    fields[#fields + 1] = {name = "🔗 Discord", value = discord, inline = true}
    fields[#fields + 1] = {name = "🪪 License", value = license, inline = true}
    fields[#fields + 1] = {name = "🎮 Steam", value = steam, inline = true}
    fields[#fields + 1] = {name = "🌐 IP", value = ip, inline = true}
    fields[#fields + 1] = {name = "🪪 HWID", value = hwid, inline = true}

    local targetInfo = nil
    if type(args) == "table" then
        for _, key in ipairs({ "playerId", "target", "player", "id", "stateId", "input" }) do
            local t = args[key]
            if key == 'input' then t = name == 'kick' and type(t) == 'string' and t:match('^(%d+)') or nil end
            local tSrc = nil
            if type(t) == "table" and t.source then
                tSrc = tonumber(t.source)
            elseif type(t) == "number" then
                tSrc = math.floor(t)
            elseif type(t) == "string" and t:match("^%d+$") then
                tSrc = tonumber(t)
            end
            if tSrc and tSrc > 0 and tSrc ~= src and GetPlayerName(tSrc) then
                local tSteam, tLicense, tDiscord = getDiscordIdentifiers(tSrc)
                local tX = ESX.GetPlayerFromId(tSrc)
                local tName = GetPlayerName(tSrc)
                if type(t) == "table" and t.getName then
                    local okN, n = pcall(t.getName, t)
                    if okN and n and n ~= "" then tName = n end
                end
                targetInfo = {
                    src = tSrc,
                    name = tName,
                    group = tX and resolvePlayerGroup(tX) or "N/A",
                    steam = tSteam,
                    discord = tDiscord,
                }
                break
            end
        end
    end
    if not targetInfo and menuContext and type(args) == 'table' and args.targetName and args.targetName ~= '' then
        targetInfo = { name = args.targetName, src = tonumber(args.target), group = 'N/A', steam = 'N/A', discord = 'N/A' }
    end
    if targetInfo then
        fields[#fields + 1] = {name = "🎯 Target", value = targetInfo.src and string.format("**%s** (ID: %d)", targetInfo.name, targetInfo.src) or tostring(targetInfo.name), inline = true}
        fields[#fields + 1] = {name = "🎯 Target Group", value = tostring(targetInfo.group), inline = true}
        fields[#fields + 1] = {name = "🎯 Target Steam", value = tostring(targetInfo.steam), inline = true}
        fields[#fields + 1] = {name = "🎯 Target Discord", value = tostring(targetInfo.discord), inline = true}
    end

    local argSummary = ""
    if type(args) == "table" then
        local parts = {}
        for k, v in pairs(args) do
            parts[#parts + 1] = tostring(k) .. "=" .. tostring(describeArg(v))
        end
        table.sort(parts)
        argSummary = table.concat(parts, ", ")
    end
    if Config.AdminLogConsole ~= false then
        local tgtStr = targetInfo and (targetInfo.src and string.format(" → %s (ID %d, %s, steam:%s)", targetInfo.name, targetInfo.src, targetInfo.group, targetInfo.steam) or (" → " .. tostring(targetInfo.name))) or ""
        print(('[esx_adminsystem] /%s by %s (ID %d, group=%s, steam=%s, discord=%s, hwid=%s)%s args: %s'):format(
            name, playerName, src, group, steam, discord, hwid, tgtStr,
            argSummary ~= "" and argSummary or "-"))
    end
    if Config.AdminLogDB ~= false then
        pcall(function()
            MySQL.insert(
                "INSERT INTO prp_admin_logs (category, title, message, admin_name, admin_rank, admin_identifier, admin_src, target_name, target_steam, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                {
                    menuContext and "menu" or "adminsystem", title, argSummary:sub(1, 2000), tostring(playerName):sub(1, 64), group,
                    (steam ~= "N/A" and steam) or (license ~= "N/A" and license) or "console",
                    src,
                    targetInfo and tostring(targetInfo.name):sub(1, 64) or nil,
                    (targetInfo and targetInfo.steam ~= "N/A") and targetInfo.steam or nil,
                    os.date("%Y-%m-%d %H:%M:%S"),
                })
        end)
    end

    local payload = {
        content = string.format("🚨 **%s** used by **%s**", title, playerName),
        username = "AdminSystem Log",
        embeds = {{
            title = menuContext and ("Menu: " .. name) or ("Command: /" .. name),
            description = string.format("**%s** (`%s`) used **%s**", playerName, group, title),
            color = stringColor(name),
            fields = fields,
            footer = {text = "esx_adminsystem • " .. os.date("%Y-%m-%d %H:%M:%S")}
        }}
    }

    local categoryWebhook = menuContext and Config.Menu and Config.Menu.CategoryWebhooks and Config.Menu.CategoryWebhooks[menuContext.category]
    local webhook = (categoryWebhook ~= "" and categoryWebhook)
        or (Config.CommandLogs and Config.CommandLogs[name] ~= "" and Config.CommandLogs[name])
        or (Config.DiscordWebhook and Config.DiscordWebhook ~= '' and Config.DiscordWebhook)
        or (Config.AdminLogWebhook ~= "" and Config.AdminLogWebhook)
    if not webhook or webhook == "" then return end

    local webhookCandidates = buildWebhookCandidates(webhook)
    if #webhookCandidates == 0 then return end

    local function attemptWebhook(index)
        if index > #webhookCandidates then
            print(('[%s] Admin log failed after trying %d webhook URL(s)'):format(currentResourceName, #webhookCandidates))
            return
        end

        PerformHttpRequest(webhookCandidates[index], function(statusCode, response, headers)
            if statusCode == 200 or statusCode == 204 then
                return
            end

            local errorText = tostring(response or "")
            if errorText == "" then
                errorText = "No response from Discord webhook"
            end

            if index < #webhookCandidates then
                attemptWebhook(index + 1)
            else
                print(('[%s] Admin log failed: %s %s'):format(currentResourceName, tostring(statusCode), errorText))
            end
        end, 'POST', json.encode(payload), {
            ['Content-Type'] = 'application/json',
            ['User-Agent'] = 'esx_adminsystem/1.0'
        })
    end

    attemptWebhook(1)
end

local LOG_COLORS = {
    red = 15158332, pink = 15155347, green = 4437441, blue = 3443423,
    purple = 10181046, orange = 15105570, yellow = 16766720, gray = 9804964,
}
CurrentCommandSource = nil
CurrentCommandName = nil

local function adminDiscordLogFields(category, title, color, fields)
    if not Config.AdminLogging then return end

    local src = tonumber(CurrentCommandSource or 0) or 0
    local isConsole = (src == 0)
    local actorName = isConsole and "Server Console" or (GetPlayerName(src) or "Unknown")
    local xP = isConsole and nil or ESX.GetPlayerFromId(src)
    local group = isConsole and "console" or (xP and resolvePlayerGroup(xP) or "N/A")
    local steam, license, discord, ip, hwid = getDiscordIdentifiers(src)

    local outFields = {
        {name = "⏰ Time", value = os.date("%Y-%m-%d %H:%M:%S"), inline = true},
        {name = "👤 Admin", value = actorName, inline = true},
        {name = "🆔 Admin ID", value = tostring(src), inline = true},
        {name = "🏷️ Group", value = group, inline = true},
        {name = "🎮 Steam", value = steam, inline = true},
        {name = "🔗 Discord", value = discord, inline = true},
        {name = "🪪 License", value = license, inline = true},
        {name = "🪪 HWID", value = hwid, inline = true},
        {name = "🌐 IP", value = ip, inline = true},
    }
    if type(fields) == "table" then
        for _, f in ipairs(fields) do
            if type(f) == "table" and f.name then
                local value = f.value
                if value == nil then
                    value = "N/A"
                elseif type(value) ~= "string" then
                    if type(value) == "table" then
                        value = describeArg(value)
                    else
                        value = tostring(value)
                    end
                end
                outFields[#outFields + 1] = {name = tostring(f.name), value = value:sub(1, 1024), inline = (f.inline ~= false)}
            end
        end
    end

    local hex
    if type(color) == "string" then
        hex = LOG_COLORS[string.lower(color)] or 3443423
    elseif type(color) == "number" then
        hex = color
    else
        hex = 3443423
    end

    local payload = {
        content = string.format("📋 **%s** — %s", tostring(title or category or "Admin Log"), actorName),
        username = "AdminSystem Log",
        embeds = {{
            title = tostring(title or category or "Admin Log"),
            description = string.format("**%s** (`%s`) — %s", actorName, group, tostring(category or "log")),
            color = hex,
            fields = outFields,
            footer = {text = "esx_adminsystem • " .. os.date("%Y-%m-%d %H:%M:%S")}
        }}
    }

    local webhook = (Config.DiscordWebhook and Config.DiscordWebhook ~= '') and Config.DiscordWebhook or Config.AdminLogWebhook
    if not webhook or webhook == "" then return end
    local candidates = buildWebhookCandidates(webhook)
    if #candidates == 0 then return end

    local function attemptWebhook(index)
        if index > #candidates then return end
        PerformHttpRequest(candidates[index], function(statusCode)
            if statusCode == 200 or statusCode == 204 then return end
            if index < #candidates then attemptWebhook(index + 1) end
        end, 'POST', json.encode(payload), {
            ['Content-Type'] = 'application/json',
            ['User-Agent'] = 'esx_adminsystem/1.0'
        })
    end
    attemptWebhook(1)
end
AdminSystem.DiscordLogFields = adminDiscordLogFields
ESX.DiscordLogFields = adminDiscordLogFields

local adminCommandDefinitions = {}
local adminCommandOrder = {}
local originalRegisterCommand = RegisterCommand

local function logCommand(commandName, xPlayer, args, source)
    local ok, err = pcall(sendAdminCommandLog, commandName, xPlayer, args, source)
    if not ok then
        print(('[%s] Admin command log failed: %s'):format(currentResourceName, tostring(err)))
    end
end

local function invokeCommand(commandName, source, callback, ...)
    local previousSource, previousName = CurrentCommandSource, CurrentCommandName
    CurrentCommandSource, CurrentCommandName = source, commandName
    local result = table.pack(pcall(callback, ...))
    CurrentCommandSource, CurrentCommandName = previousSource, previousName
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
end

local function commandError(source, xPlayer, message)
    if source == 0 then
        print(('[^3WARNING^7] %s^7'):format(tostring(message)))
    elseif xPlayer and AdminSystem.IsCallable(xPlayer.showNotification) then
        xPlayer.showNotification(message)
    else
        AdminSystem.NotifyPlayer(source, message)
    end
end

local function registerNativeAdminCommand(commandName, handler, restricted)
    return originalRegisterCommand(commandName, function(source, args, raw)
        source = tonumber(source) or 0
        local xPlayer = source > 0 and ESX.GetPlayerFromId(source) or false
        if source > 0 and (not xPlayer or not isAllowedPlayer(xPlayer)) then
            if xPlayer then commandError(source, xPlayer, '~r~You do not have permission to use this command.') end
            return
        end
        if source > 0 and not AdminSystem.IsOnDuty(source) then
            return commandError(source, xPlayer, TranslateCap('admin_not_on_duty'))
        end
        logCommand(commandName, xPlayer, args, source)
        return invokeCommand(commandName, source, handler, source, args, raw)
    end, restricted)
end

local function grantCommandAccess(commandName, groups)
    local seen = {}
    for _, group in ipairs(groups) do
        local name = normalizeGroup(group)
        local canonical = AdminSystem.ResolveGroup(name)
        for _, entry in ipairs({ name, canonical }) do
            if entry and entry:match('^[%w_-]+$') and not seen[entry] then
                seen[entry] = true
                ExecuteCommand(('add_ace group.%s command.%s allow'):format(entry, commandName))
            end
        end
    end
end

local function itemExists(name)
    if GetResourceState('ox_inventory') == 'started' then
        local ok, item = pcall(function() return exports.ox_inventory:Items(name) end)
        if ok and item then return true end
    end
    local items = AdminSystem.IsCallable(ESX.GetItems) and ESX.GetItems() or ESX.Items
    return type(items) == 'table' and items[name] ~= nil
end

local function weaponExists(name)
    if not AdminSystem.IsCallable(ESX.GetWeapon) then return false end
    -- ESX.GetWeapon raises an error for unknown weapons.
    local ok, index = pcall(ESX.GetWeapon, name)
    return ok and index ~= nil
end

local function parseCommandArguments(source, raw, options)
    if not options then return raw, nil end
    local specs = options.arguments or {}
    if options.validate and #raw ~= #specs then
        return nil, TranslateCap('commanderror_argumentmismatch', #raw, #specs)
    end

    local parsed = {}
    for index, spec in ipairs(specs) do
        local value = raw[index]
        local kind = spec.type
        local err
        if kind == 'number' then
            local number = tonumber(value)
            if number ~= nil then parsed[spec.name] = number
            else err = TranslateCap('commanderror_argumentmismatch_number', index) end
        elseif kind == 'string' then
            if value ~= nil and tonumber(value) ~= nil then
                err = TranslateCap('commanderror_argumentmismatch_string', index)
            else parsed[spec.name] = value end
        elseif kind == 'player' or kind == 'playerId' then
            local id = value == 'me' and source or tonumber(value)
            if id and id > 0 and id == math.floor(id) then
                local player = ESX.GetPlayerFromId(id)
                if player then parsed[spec.name] = kind == 'player' and player or id
                else err = TranslateCap('commanderror_invalidplayerid') end
            else err = TranslateCap('commanderror_argumentmismatch_number', index) end
        elseif kind == 'item' then
            if not AdminSystem.HasESX() and Config.Menu.InventorySystem == 'standalone' then return nil, TranslateCap('inventory_required') end
            if value ~= nil and itemExists(value) then
                parsed[spec.name] = value
            else err = TranslateCap('commanderror_invaliditem') end
        elseif kind == 'weapon' then
            if value ~= nil and weaponExists(value) then
                parsed[spec.name] = string.upper(value)
            else err = TranslateCap('commanderror_invalidweapon') end
        elseif kind == 'coordinate' then
            local coord = tonumber(value)
            if coord == nil and type(value) == 'string' then
                local match = value:match('[-+]?%d+%.?%d*') or value:match('[-+]?%.%d+')
                coord = tonumber(match)
            end
            if coord ~= nil then parsed[spec.name] = coord
            else err = TranslateCap('commanderror_argumentmismatch_number', index) end
        elseif kind == 'merge' then
            parsed[spec.name] = table.concat(raw, ' ', index)
        elseif kind == 'any' then
            parsed[spec.name] = value
        elseif kind == nil then
            parsed[spec.name] = value
        end

        if not err and type(spec.Validator) == 'table' and type(spec.Validator.validate) == 'function' then
            local ok, valid = pcall(spec.Validator.validate, parsed[spec.name])
            if not ok or valid ~= true then err = spec.Validator.err or TranslateCap('commanderror_argumentmismatch', #raw, #specs) end
        end
        if spec.validate == false then err = nil end
        if err then return nil, err end
    end
    return parsed, nil
end

local function sendCommandSuggestion(commandName, options, target)
    if options then
        TriggerClientEvent('chat:addSuggestion', target, '/' .. commandName, options.help or '', options.arguments or {})
    else
        TriggerClientEvent('chat:removeSuggestion', target, '/' .. commandName)
    end
end

local function registerAdminCommandName(commandName, definition)
    grantCommandAccess(commandName, definition.groups)
    sendCommandSuggestion(commandName, definition.options, -1)
    return originalRegisterCommand(commandName, function(source, raw)
        source = tonumber(source) or 0
        local xPlayer = source > 0 and ESX.GetPlayerFromId(source) or false
        if source == 0 and not definition.allowConsole then
            return commandError(source, xPlayer, TranslateCap('commanderror_console'))
        end
        if source > 0 and (not xPlayer or not hasGroupAccess(xPlayer, definition.groups)) then
            if xPlayer then AdminSystem.NotifyPlayer(source, '~r~You do not have permission to use this command.') end
            return
        end
        if source > 0 and definition.requiresDuty and not AdminSystem.IsOnDuty(source) then
            return commandError(source, xPlayer, TranslateCap('admin_not_on_duty'))
        end
        if commandName == 'addadmin' and #(raw or {}) < 2 then
            return commandError(source, xPlayer, 'Usage: addadmin <player ID> <group> (e.g. founder, director, admin)')
        end

        local args, err = parseCommandArguments(source, raw or {}, definition.options)
        if err then return commandError(source, xPlayer, err) end
        logCommand(commandName, xPlayer, args, source)
        return invokeCommand(commandName, source, definition.callback, xPlayer, args, function(message)
            commandError(source, xPlayer, message)
        end)
    end, true)
end

local function registerAdminCommand(commands, groups, callback, allowConsole, options)
    local names = type(commands) == 'table' and commands or { commands }
    local allowed = normalizeAllowedGroups(groups)
    local requiresDuty = true
    for _, group in ipairs(allowed) do
        if normalizeGroup(group) == 'user' then requiresDuty = false; break end
    end
    for _, name in ipairs(names) do
        if type(name) == 'string' and name:match('^[%w_-]+$') and not adminCommandDefinitions[name] then
            local definition = { groups = allowed, callback = callback, allowConsole = allowConsole == true, options = options, requiresDuty = requiresDuty }
            adminCommandDefinitions[name] = definition
            adminCommandOrder[#adminCommandOrder + 1] = name
            registerAdminCommandName(name, definition)
        end
    end
end

AddEventHandler('esx:playerLoaded', function(a, b)
    local player = (type(b) == 'table' and b) or (type(a) == 'table' and a)
    local source = player and player.source or (type(a) == 'number' and a)
    if not source or source <= 0 then return end
    SetTimeout(1000, function()
        if not ESX.GetPlayerFromId(source) then return end
        for _, name in ipairs(adminCommandOrder) do
            sendCommandSuggestion(name, adminCommandDefinitions[name].options, source)
        end
        sendCommandSuggestion('aa', { help = 'Toggle admin duty', arguments = {} }, source)
    end)
end)

AddEventHandler('onResourceStart', function(resource)
    if resource ~= 'es_extended' then return end
    SetTimeout(1000, function()
        if GetResourceState('es_extended') ~= 'started' then return end
        AdminSystem.RefreshESX()
        ESX.DiscordLogFields = adminDiscordLogFields
        for _, name in ipairs(adminCommandOrder) do
            registerAdminCommandName(name, adminCommandDefinitions[name])
        end
    end)
end)

local function getTargetPlayer(targetId)
    local target = tonumber(targetId)
    if not target or target <= 0 or target ~= math.floor(target) then return nil end
    return ESX.GetPlayerFromId(target)
end

local function sanitizePlate(plate)
    if type(plate) ~= "string" then return nil end
    local cleaned = plate:upper():gsub("[^A-Z0-9]", "")
    if #cleaned < 2 or #cleaned > 8 then return nil end
    return cleaned
end

local function sanitizePedName(pedName)
    if type(pedName) ~= "string" then return nil end
    pedName = pedName:lower():gsub("[^%w_]", "")
    if pedName == "" or #pedName > 32 then return nil end
    return pedName
end

local function sanitizeCoords(x, y, z)
    local coordX = tonumber(x)
    local coordY = tonumber(y)
    local coordZ = tonumber(z)

    if not coordX or not coordY or not coordZ then return nil end
    if math.abs(coordX) > 10000 or math.abs(coordY) > 10000 or math.abs(coordZ) > 2000 then return nil end

    return { x = coordX, y = coordY, z = coordZ }
end

local function sanitizeArmor(value)
    local armor = tonumber(value)
    if not armor then return nil end
    if armor < 0 then armor = 0 end
    if armor > 100 then armor = 100 end
    return armor
end

local function notifyTargetPlayer(targetPlayer, message)
    if not targetPlayer then return end
    if targetPlayer.showNotification then
        targetPlayer.showNotification(message)
    elseif targetPlayer.source then
        AdminSystem.NotifyPlayer(targetPlayer.source, message)
    end
end

local function getPlayerFullName(xPlayer)
    if not xPlayer then return "Unknown" end

    local firstName = nil
    local lastName = nil

    if xPlayer.get then
        firstName = xPlayer.get("firstName") or xPlayer.get("firstname")
        lastName = xPlayer.get("lastName") or xPlayer.get("lastname")
    end

    if (not firstName or not lastName) and xPlayer.variables then
        firstName = firstName or xPlayer.variables.firstName or xPlayer.variables.firstname
        lastName = lastName or xPlayer.variables.lastName or xPlayer.variables.lastname
    end

    if firstName and lastName and firstName ~= "" and lastName ~= "" then
        return tostring(firstName) .. " " .. tostring(lastName)
    end

    local ok, rows = false, nil
    if AdminSystem.HasESX() then
        ok, rows = pcall(function()
            return MySQL.query.await("SELECT firstname, lastname FROM users WHERE identifier = ?", { xPlayer.identifier })
        end)
    end

    if ok and rows and rows[1] and rows[1].firstname and rows[1].lastname then
        return tostring(rows[1].firstname) .. " " .. tostring(rows[1].lastname)
    end

    return GetPlayerName(xPlayer.source) or "Unknown"
end

local function adminTagSnapshot()
    local snapshot = {}
    for id, entry in pairs(AdminsOnline) do snapshot[id] = entry end
    return snapshot
end

local function broadcastAdminTags()
    TriggerClientEvent('admin:updateAdmins', -1, adminTagSnapshot())
end

local function updateAdminTag(src, xPlayer)
    src = tonumber(src)
    if not src then return end
    local previous = AdminsOnline[src]
    if xPlayer and adminDuty[src] and isAllowedPlayer(xPlayer) then
        local rank = resolvePlayerGroup(xPlayer)
        if not previous or previous.rank ~= rank then
            AdminsOnline[src] = { id = tonumber(src), name = getPlayerFullName(xPlayer), rank = rank }
            broadcastAdminTags()
        end
    elseif previous then
        AdminsOnline[src] = nil
        broadcastAdminTags()
    end
end

function AdminSystem.IsOnDuty(src)
    src = tonumber(src)
    if not src or src <= 0 or not adminDuty[src] then return false end
    local player = ESX.GetPlayerFromId(src)
    if not player or not isAllowedPlayer(player) then
        AdminSystem.SetDuty(src, false)
        return false
    end
    return true
end

function AdminSystem.IsMenuAllowed(src)
    src = tonumber(src)
    if not AdminSystem.IsOnDuty(src) then return false end
    local player = ESX.GetPlayerFromId(src)
    if not player or not AdminSystem.CanAccessMenu(resolvePlayerGroup(player)) then return false end
    if type(Config.Menu.AdminDutyCheck) == 'function' then
        local ok, allowed = pcall(Config.Menu.AdminDutyCheck, src)
        return ok and allowed == true
    end
    return true
end

function AdminSystem.SetDuty(src, enabled, notify)
    src = tonumber(src)
    if not src or src <= 0 then return false end
    local player = ESX.GetPlayerFromId(src)
    if enabled and (not player or not isAllowedPlayer(player)) then return false end
    local state = enabled == true
    local changed = (adminDuty[src] == true) ~= state
    if changed then
        adminDuty[src] = state or nil
        updateAdminTag(src, state and player or nil)
        TriggerEvent('esx_adminsystem:duty:changed', src, state)
    end
    if player then
        TriggerClientEvent('esx_adminsystem:duty:state', src, state, AdminSystem.IsMenuAllowed(src))
    end
    if notify and changed and player then
        commandError(src, player, TranslateCap(state and 'admin_duty_on' or 'admin_duty_off'))
    end
    return state
end

function AdminSystem.ToggleDuty(src)
    return AdminSystem.SetDuty(src, not AdminSystem.IsOnDuty(src), true)
end

local function syncDuty(src)
    src = tonumber(src)
    if not src or src <= 0 or not ESX.GetPlayerFromId(src) then return end
    TriggerClientEvent('admin:updateAdmins', src, adminTagSnapshot())
    TriggerClientEvent('esx_adminsystem:duty:state', src, AdminSystem.IsOnDuty(src), AdminSystem.IsMenuAllowed(src))
end

originalRegisterCommand('aa', function(source)
    source = tonumber(source) or 0
    if source == 0 then return commandError(source, false, TranslateCap('commanderror_console')) end
    local player = ESX.GetPlayerFromId(source)
    if not player or not isAllowedPlayer(player) then
        if player then commandError(source, player, TranslateCap('admin_duty_staff_only')) end
        return
    end
    AdminSystem.ToggleDuty(source)
end, false)
sendCommandSuggestion('aa', { help = 'Toggle admin duty', arguments = {} }, -1)
RegisterNetEvent('esx_adminsystem:duty:sync')
AddEventHandler('esx_adminsystem:duty:sync', function()
    syncDuty(source)
end)

function AdminSystem.SetPlayerGroup(src, group)
    src = tonumber(src)
    if not src or src <= 0 or not AdminSystem.IsAllowedSetGroup(group) then return false end
    local player = ESX.GetPlayerFromId(src)
    if not player then return false end
    group = AdminSystem.ResolveGroup(group)
    local oldGroup = resolvePlayerGroup(player)
    if AdminSystem.HasESX() then
        if not AdminSystem.IsCallable(player.setGroup) then return false end
        player.setGroup(group)
        AdminSystem.SyncStoredGroup(AdminSystem.GetStableIdentifiers(src), group)
    else
        local identifiers = AdminSystem.GetStableIdentifiers(src)
        if #identifiers == 0 then return false end
        AdminSystem.SetStoredGroup(identifiers, group)
    end
    syncPrincipal(src, oldGroup, group)
    if not isAllowedPlayer(player) and adminDuty[src] then AdminSystem.SetDuty(src, false) end
    updateAdminTag(src, player)
    syncDuty(src)
    return true
end

-- Group changes made by ESX itself (/setgroup, other scripts, or SetPlayerGroup above).
AddEventHandler('esx:setGroup', function(src, group, lastGroup)
    src = tonumber(src)
    if not src or src <= 0 or not AdminSystem.HasESX() then return end
    AdminSystem.SyncStoredGroup(AdminSystem.GetStableIdentifiers(src), group)
    syncPrincipal(src, lastGroup, group)
    local player = ESX.GetPlayerFromId(src)
    if adminDuty[src] and not isAllowedPlayer(player) then AdminSystem.SetDuty(src, false) end
    updateAdminTag(src, player)
    syncDuty(src)
end)

-- Used by other resources (for example P_gangs) to recognise ranks granted here.
exports('GetPlayerGroup', function(src)
    return AdminSystem.ResolveGroup(AdminSystem.GetPlayerGroup(src))
end)

AddEventHandler('playerDropped', function()
    local src = tonumber(source)
    if not src then return end
    if adminDuty[src] then AdminSystem.SetDuty(src, false) end
    if AdminsOnline[src] then
        AdminsOnline[src] = nil
        broadcastAdminTags()
    end
end)

AddEventHandler('playerJoining', function()
    local src = tonumber(source)
    if not src or src <= 0 then return end
    SetTimeout(1000, function()
        local player = ESX.GetPlayerFromId(src)
        if not player then return end
        local group = resolvePlayerGroup(player)
        if group then syncPrincipal(src, nil, group) end
        syncDuty(src)
    end)
end)

AddEventHandler('esx:playerLoaded', function(a, b)
    local xPlayer = (type(b) == 'table' and b) or (type(a) == 'table' and a)
    local src = xPlayer and tonumber(xPlayer.source)
    if not src then return end
    if AdminSystem.HasESX() then AdminSystem.PruneStoredGroup(AdminSystem.GetStableIdentifiers(src), xPlayer.group) end
    local grp = resolvePlayerGroup(xPlayer)
    if grp then
        syncPrincipal(src, nil, grp)
    end

    updateAdminTag(src, xPlayer)
    syncDuty(src)
end)

CreateThread(function()
    Wait(2000)
    for _, src in ipairs(ESX.GetPlayers()) do
        local xPlayer = ESX.GetPlayerFromId(src)
        if xPlayer then
            syncPrincipal(src, nil, resolvePlayerGroup(xPlayer))
            updateAdminTag(src, xPlayer)
            syncDuty(src)
        end
    end
end)

-- es_extended refuses names that another resource already registered; that must not stop this script.
local registered = pcall(ESX.RegisterServerCallback, 'getOwnedVehicles', function(source, cb)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer or not isAllowedPlayer(xPlayer) or not AdminSystem.IsOnDuty(source) or not AdminSystem.HasESX() then
        cb({})
        return
    end

    MySQL.query('SELECT plate FROM owned_vehicles WHERE owner = ?', {xPlayer.identifier}, function(results)
        cb(results)
    end)
end)
if not registered then print("[esx_adminsystem] Callback 'getOwnedVehicles' is already registered by another resource.") end

RegisterServerEvent('createVehicleKey')
AddEventHandler('createVehicleKey', function(plate)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer or not isAllowedPlayer(xPlayer) or not AdminSystem.IsOnDuty(source) then return end
    if not AdminSystem.HasESX() then return AdminSystem.NotifyPlayer(source, TranslateCap('framework_required')) end

    local safePlate = sanitizePlate(plate)
    if not safePlate then
        TriggerClientEvent('esx:showNotification', source, 'Invalid vehicle plate')
        return
    end

    xPlayer.addInventoryItem('vehicle_key', 1, {plate = safePlate})
    TriggerClientEvent('esx:showNotification', source, 'Duplicate key created for vehicle plate: ' .. safePlate)
end)

function ShufflePlate(plate)
    local shuffledPlate = {}

    for i = 1, #plate do
        table.insert(shuffledPlate, plate:sub(i, i))
    end

    for i = #shuffledPlate, 2, -1 do
        local j = math.random(i)
        shuffledPlate[i], shuffledPlate[j] = shuffledPlate[j], shuffledPlate[i]
    end

    return table.concat(shuffledPlate)
end

registerNativeAdminCommand("changeped", function(source, args)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer or not isAllowedPlayer(xPlayer) then return end

    local pedName = sanitizePedName(args[1])
    local targetPlayer = getTargetPlayer(args[2])
    local targetId = targetPlayer and targetPlayer.source or source

    if not pedName then
        TriggerClientEvent('chat:addMessage', source, {
            args = { '^3Usage', '/changeped pedname [id]' }
        })
        return
    end

    TriggerClientEvent('changeped:client:setPed', targetId, pedName)
    notifyTargetPlayer(targetPlayer, '~y~An admin changed your ped model.')
end, false)

registerAdminCommand('vanish', {'headadmin','developer','management','gamemaster'}, function(xPlayer, args, showError)
	TriggerClientEvent("admin:vanish", xPlayer.source)
end, false, {
	help = "vanish ",
	validate = false,
	arguments = {}
})

registerAdminCommand("setarmor", {'admin','senioradmin','headadmin','developer','management','gamemaster'}, function(xPlayer, args, showError)
	local armor = sanitizeArmor(args.armor)
	if not armor then
		return showError('Invalid armor value')
	end
	local targetPlayer = args.playerId
	if targetPlayer and targetPlayer.source then
		TriggerClientEvent('admin:armorHandler', targetPlayer.source, armor)
		notifyTargetPlayer(targetPlayer, ('~y~An admin set your armor to %s.'):format(armor))
	end
end, false, {
	help = "slay and kill player",
	validate = true,
	arguments = {
		{ name = 'playerId', help = TranslateCap('commandgeneric_playerid'), type = 'player' },
		{ name = 'armor', help = TranslateCap('armor_num'), type = 'number' }
	}
})

local function healEvent()
    if AdminSystem.HasESX() and GetResourceState('esx_basicneeds') == 'started' then return 'esx_basicneeds:healPlayer' end
    return 'esx_adminsystem:menu:heal'
end

registerAdminCommand("healall", {'management','gamemaster'}, function(xPlayer, args, showError)
    local xPlayers = ESX.GetPlayers()

    for i=1, #xPlayers, 1 do
        TriggerClientEvent(healEvent(), tonumber(xPlayers[i]))
    end

    xPlayer.showNotification('All players have been healed.')
end, false, {help = 'Heal all players'})

registerAdminCommand("heal",{'helper'}, function(xPlayer, args, showError)
    local targetId = tonumber(args.playerId or args[1])

    if not targetId then
        showError('Invalid player ID. Usage: /heal [Player ID]')
        return
    end

    local targetPlayer = ESX.GetPlayerFromId(targetId)

    if targetPlayer and (targetPlayer.identifier or not AdminSystem.HasESX()) then
        TriggerClientEvent(healEvent(), targetPlayer.source)
        notifyTargetPlayer(targetPlayer, '~g~You were healed by an admin.')
        xPlayer.showNotification('Player ' .. targetId .. ' has been healed.')
    else
        showError('Player with ID ' .. targetId .. ' not found.')
    end
end, false, {help = 'Heal a specific player', validate = true, arguments = {{name = 'playerId', help = 'The ID of the player to heal', type = 'number'}}})

local upgrades = Config.SpawnVehMaxUpgrades and {
    plate = "ADMINCAR",
    modEngine = 0,
    modBrakes = 0,
    modTransmission = 0,
    modSuspension = 0,
    modArmor = false,
    windowTint = 0,
} or {}

registerAdminCommand(
    "car",
    {'helper'},
    function(xPlayer, args, showError)
        if not xPlayer then
            return showError("[^1ERROR^7] The xPlayer value is nil")
        end

        local playerPed = GetPlayerPed(xPlayer.source)
        local playerCoords = GetEntityCoords(playerPed)
        local playerHeading = GetEntityHeading(playerPed)
        local playerVehicle = GetVehiclePedIsIn(playerPed, false)

        if not args.car or type(args.car) ~= "string" then
            args.car = "adder"
        end

        if playerVehicle and playerVehicle ~= 0 and DoesEntityExist(playerVehicle) then
            DeleteEntity(playerVehicle)
        end

        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Spawn Car /car Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Vehicle", value = args.car, inline = true },
            })
        end

        if not AdminSystem.HasESX() then
            TriggerClientEvent('esx_adminsystem:spawnVehicle', xPlayer.source, args.car)
            return
        end
        if not ESX.OneSync or not AdminSystem.IsCallable(ESX.OneSync.SpawnVehicle) then return showError('Vehicle spawning is unavailable.') end
        ESX.OneSync.SpawnVehicle(args.car, playerCoords, playerHeading, upgrades, function(networkId)
            if networkId then
                local vehicle = NetworkGetEntityFromNetworkId(networkId)
                for _ = 1, 20 do
                    Wait(0)
                    SetPedIntoVehicle(playerPed, vehicle, -1)

                    if GetVehiclePedIsIn(playerPed, false) == vehicle then
                        break
                    end
                end
                if GetVehiclePedIsIn(playerPed, false) ~= vehicle then
                    showError("[^1ERROR^7] The player could not be seated in the vehicle")
                end
            end
        end)
    end,
    false,
    {
        help = TranslateCap("command_car"),
        validate = false,
        arguments = {
            { name = "car", validate = false, help = TranslateCap("command_car_car"), type = "string" },
        },
    }
)

registerAdminCommand("removecar", {'management','gamemaster'}, function(xPlayer, args, showError)
    if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
	local plate = (args.plate):upper()

	local vehicles = MySQL.query.await("SELECT * FROM owned_vehicles WHERE plate = ?", { plate })

	if #vehicles > 0 then
		MySQL.query('DELETE FROM owned_vehicles WHERE plate = ?', { plate })
		xPlayer.triggerEvent('esx:showNotification', '~g~Deleted!')
	end
end, false, {
	help = "remove car from a player",
	validate = true,
	arguments = {
		{ name = 'plate', help = "plate of car", type = 'string' },
	}
})

registerAdminCommand(
    { "setcoords", "tp" },
    {'helper'},
    function(xPlayer, args, showError)
        local coords = sanitizeCoords(args.x, args.y, args.z)
        if not coords then
            return showError('Invalid coordinates provided')
        end

        xPlayer.setCoords(coords)
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Set Coordinates /setcoords Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "X Coord", value = coords.x, inline = true },
                { name = "Y Coord", value = coords.y, inline = true },
                { name = "Z Coord", value = coords.z, inline = true },
            })
        end
    end,
    false,
    {
        help = TranslateCap("command_setcoords"),
        validate = true,
        arguments = {
            { name = "x", help = TranslateCap("command_setcoords_x"), type = "coordinate" },
            { name = "y", help = TranslateCap("command_setcoords_y"), type = "coordinate" },
            { name = "z", help = TranslateCap("command_setcoords_z"), type = "coordinate" },
        },
    }
)

registerAdminCommand(
    "setjob",
    {'management','gamemaster'},
    function(xPlayer, args, showError)
        if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
        if not ESX.DoesJobExist or not ESX.DoesJobExist(args.job, args.grade) then
            return showError(TranslateCap("command_setjob_invalid"))
        end

        args.playerId.setJob(args.job, args.grade)
        notifyTargetPlayer(args.playerId, ('~y~Your job was changed by an admin to %s (%s).'):format(args.job, args.grade))
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Set Job /setjob Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
                { name = "Job", value = args.job, inline = true },
                { name = "Grade", value = args.grade, inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_setjob"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
            { name = "job", help = TranslateCap("command_setjob_job"), type = "string" },
            { name = "grade", help = TranslateCap("command_setjob_grade"), type = "number" },
        },
    }
)

registerAdminCommand(
    { "cardel", "dv" },
    {'management','gamemaster'},
    function(xPlayer, args)
        local ped = GetPlayerPed(xPlayer.source)
        local pedVehicle = GetVehiclePedIsIn(ped, false)

        if DoesEntityExist(pedVehicle) then
            DeleteEntity(pedVehicle)
        end

        local coords = GetEntityCoords(ped)
        local radius = tonumber(args.radius) or 5.0
        if AdminSystem.HasESX() and ESX.OneSync and ESX.OneSync.GetVehiclesInArea then
            local Vehicles = ESX.OneSync.GetVehiclesInArea(coords, radius)
            for i = 1, #Vehicles do
                local Vehicle = NetworkGetEntityFromNetworkId(Vehicles[i])
                if DoesEntityExist(Vehicle) then DeleteEntity(Vehicle) end
            end
        elseif type(GetAllVehicles) == 'function' then
            for _, vehicle in ipairs(GetAllVehicles()) do
                local location = GetEntityCoords(vehicle)
                local dx, dy, dz = location.x - coords.x, location.y - coords.y, location.z - coords.z
                if dx * dx + dy * dy + dz * dz <= radius * radius and DoesEntityExist(vehicle) then DeleteEntity(vehicle) end
            end
        end
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Delete Vehicle /dv Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
            })
        end
    end,
    false,
    {
        help = TranslateCap("command_cardel"),
        validate = false,
        arguments = {
            { name = "radius", validate = false, help = TranslateCap("command_cardel_radius"), type = "number" },
        },
    }
)

registerAdminCommand(
    { "fix", "repair" },
    {'helper'},
    function(xPlayer, args, showError)
        local value = args.playerId or args[1]
        local xTarget = type(value) == 'table' and value or nil
        if not xTarget and value ~= nil then
            if value == 'me' then xTarget = xPlayer else xTarget = getTargetPlayer(value) end
        elseif not xTarget then
            xTarget = xPlayer
        end
        if not xTarget or not xTarget.source then return showError(TranslateCap('invalid_player_id')) end
        local ped = GetPlayerPed(xTarget.source)
        if not ped or ped == 0 or not DoesEntityExist(ped) then return showError(TranslateCap('not_in_vehicle')) end
        local pedVehicle = GetVehiclePedIsIn(ped, false)
        if not pedVehicle or pedVehicle == 0 or not DoesEntityExist(pedVehicle) or GetPedInVehicleSeat(pedVehicle, -1) ~= ped then
            return showError(TranslateCap('not_in_vehicle'))
        end
        if xTarget.triggerEvent then xTarget.triggerEvent('esx_admin:vehRepair') else TriggerClientEvent('esx_admin:vehRepair', xTarget.source) end
        if xPlayer and xPlayer.showNotification then xPlayer.showNotification(TranslateCap('command_repair_success'), true, false, 140) end
        if (not xPlayer or xPlayer.source ~= xTarget.source) and xTarget.showNotification then
            xTarget.showNotification(TranslateCap('command_repair_success_target'), true, false, 140)
        end
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Fix Vehicle /fix Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = xTarget.name or GetPlayerName(xTarget.source) or tostring(xTarget.source), inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_repair"),
        validate = false,
        arguments = {
            { name = "playerId", help = 'Optional player ID (or me); defaults to yourself', type = 'any', validate = false },
        },
    }
)

registerAdminCommand(
    "setmoney",
    {'management','gamemaster'},
    function(xPlayer, args, showError)
        if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
        if not args.playerId.getAccount or not args.playerId.getAccount(args.account) then
            return showError(TranslateCap("command_giveaccountmoney_invalid"))
        end
        args.playerId.setAccountMoney(args.account, args.amount, "Government Grant")
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Set Account Money /setaccountmoney Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
                { name = "Account", value = args.account, inline = true },
                { name = "Amount", value = args.amount, inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_setaccountmoney"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
            { name = "account", help = TranslateCap("command_giveaccountmoney_account"), type = "string" },
            { name = "amount", help = TranslateCap("command_setaccountmoney_amount"), type = "number" },
        },
    }
)

registerAdminCommand(
    "giveaccountmoney",
     {'management','gamemaster'},
    function(xPlayer, args, showError)
        if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
        if not args.playerId.getAccount or not args.playerId.getAccount(args.account) then
            return showError(TranslateCap("command_giveaccountmoney_invalid"))
        end
        args.playerId.addAccountMoney(args.account, args.amount, "Government Grant")
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Give Account Money /giveaccountmoney Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
                { name = "Account", value = args.account, inline = true },
                { name = "Amount", value = args.amount, inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_giveaccountmoney"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
            { name = "account", help = TranslateCap("command_giveaccountmoney_account"), type = "string" },
            { name = "amount", help = TranslateCap("command_giveaccountmoney_amount"), type = "number" },
        },
    }
)

registerAdminCommand(
    "removeaccountmoney",
     {'management','gamemaster'},
    function(xPlayer, args, showError)
        if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
        if not args.playerId.getAccount or not args.playerId.getAccount(args.account) then
            return showError(TranslateCap("command_removeaccountmoney_invalid"))
        end
        args.playerId.removeAccountMoney(args.account, args.amount, "Government Tax")
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Remove Account Money /removeaccountmoney Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
                { name = "Account", value = args.account, inline = true },
                { name = "Amount", value = args.amount, inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_removeaccountmoney"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
            { name = "account", help = TranslateCap("command_removeaccountmoney_account"), type = "string" },
            { name = "amount", help = TranslateCap("command_removeaccountmoney_amount"), type = "number" },
        },
    }
)

if not Config.CustomInventory then
    registerAdminCommand(
        "giveitem",
         {'developer','management','gamemaster'},
        function(xPlayer, args, showError)
            if not args.playerId.addInventoryItem then return showError(TranslateCap('inventory_required')) end
            args.playerId.addInventoryItem(args.item, args.count)
            if Config.AdminLogging then
                ESX.DiscordLogFields("UserActions", "Give Item /giveitem Triggered!", "pink", {
                    { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                    { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                    { name = "Target", value = args.playerId.name, inline = true },
                    { name = "Item", value = args.item, inline = true },
                    { name = "Quantity", value = args.count, inline = true },
                })
            end
        end,
        true,
        {
            help = TranslateCap("command_giveitem"),
            validate = true,
            arguments = {
                { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
                { name = "item", help = TranslateCap("command_giveitem_item"), type = "item" },
                { name = "count", help = TranslateCap("command_giveitem_count"), type = "number" },
            },
        }
    )

    registerAdminCommand(
        "giveammo",
        {'gamemaster'},
        function(xPlayer, args, showError)
            if not args.playerId.hasWeapon or not args.playerId.hasWeapon(args.weapon) then
                return showError(TranslateCap("command_giveammo_noweapon_found"))
            end

            args.playerId.addWeaponAmmo(args.weapon, args.ammo)

            if Config.AdminLogging then
                ESX.DiscordLogFields("UserActions", "Give Ammunition /giveammo Triggered!", "pink", {
                    { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                    { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                    { name = "Target", value = args.playerId.name, inline = true },
                    { name = "Weapon", value = args.weapon, inline = true },
                    { name = "Ammo", value = args.ammo, inline = true },
                })
            end
        end,
        true,
        {
            help = TranslateCap("command_giveweapon"),
            validate = false,
            arguments = {
                { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
                { name = "weapon", help = TranslateCap("command_giveammo_weapon"), type = "weapon" },
                { name = "ammo", help = TranslateCap("command_giveammo_ammo"), type = "number" },
            },
        }
    )

    registerAdminCommand(
        "giveweaponcomponent",
        {'senioradmin','headadmin','developer','management','gamemaster'},
        function(xPlayer, args, showError)
            if args.playerId.hasWeapon and args.playerId.hasWeapon(args.weaponName) then
                local component = ESX.GetWeaponComponent(args.weaponName, args.componentName)

                if component then
                    if args.playerId.hasWeaponComponent(args.weaponName, args.componentName) then
                        showError(TranslateCap("command_giveweaponcomponent_hasalready"))
                    else
                        args.playerId.addWeaponComponent(args.weaponName, args.componentName)

                        if Config.AdminLogging then
                            ESX.DiscordLogFields("UserActions", "Give Weapon Component /giveweaponcomponent Triggered!", "pink", {
                                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                                { name = "Target", value = args.playerId.name, inline = true },
                                { name = "Weapon", value = args.weaponName, inline = true },
                                { name = "Component", value = args.componentName, inline = true },
                            })
                        end
                    end
                else
                    showError(TranslateCap("command_giveweaponcomponent_invalid"))
                end
            else
                showError(TranslateCap("command_giveweaponcomponent_missingweapon"))
            end
        end,
        true,
        {
            help = TranslateCap("command_giveweaponcomponent"),
            validate = true,
            arguments = {
                { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
                { name = "weaponName", help = TranslateCap("command_giveweapon_weapon"), type = "weapon" },
                { name = "componentName", help = TranslateCap("command_giveweaponcomponent_component"), type = "string" },
            },
        }
    )
end

registerAdminCommand({ "clear", "cls" }, "user", function(xPlayer)
    xPlayer.triggerEvent("chat:clear")
end, false, { help = TranslateCap("command_clear") })

registerAdminCommand({ "clearall", "clsall" }, {'senioradmin','headadmin','developer','management','gamemaster'}, function(xPlayer)
    TriggerClientEvent("chat:clear", -1)
    if Config.AdminLogging then
        ESX.DiscordLogFields("UserActions", "Clear Chat /clearall Triggered!", "pink", {
            { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
            { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
        })
    end
end, true, { help = TranslateCap("command_clearall") })

registerAdminCommand("refreshjobs", {'developer'}, function(_, _, showError)
    if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
    ESX.RefreshJobs()
end, true, { help = TranslateCap("command_clearall") })

if not Config.CustomInventory then
    registerAdminCommand(
        "clearinventory",
    {'senioradmin','headadmin','developer','management','gamemaster'},
        function(xPlayer, args, showError)
            if Framework.ClearInventory(args.playerId.source) == false then return showError(TranslateCap('inventory_required')) end
            if not AdminSystem.HasESX() then return end
            TriggerEvent("esx:playerInventoryCleared", args.playerId)
            if Config.AdminLogging then
                ESX.DiscordLogFields("UserActions", "Clear Inventory /clearinventory Triggered!", "pink", {
                    { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                    { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                    { name = "Target", value = args.playerId.name, inline = true },
                })
            end
        end,
        true,
        {
            help = TranslateCap("command_clearinventory"),
            validate = true,
            arguments = {
                { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
            },
        }
    )

    registerAdminCommand(
        "clearloadout",
    {'senioradmin','headadmin','developer','management','gamemaster'},
        function(xPlayer, args)
            Framework.ClearWeapons(args.playerId.source)
            if not AdminSystem.HasESX() then return end
            TriggerEvent("esx:playerLoadoutCleared", args.playerId)
            if Config.AdminLogging then
                ESX.DiscordLogFields("UserActions", "/clearloadout Triggered!", "pink", {
                    { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                    { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                    { name = "Target", value = args.playerId.name, inline = true },
                })
            end
        end,
        true,
        {
            help = TranslateCap("command_clearloadout"),
            validate = true,
            arguments = {
                { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
            },
        }
    )
end

local function isOwnerIdentifierAllowed(src)
    return AdminSystem.IsOwnerIdentifier(GetPlayerIdentifiers(src) or {})
end

registerAdminCommand('addadmin', {'founder'}, function(xPlayer, args)

    local isConsole = (xPlayer == false or xPlayer == nil)

    local function notify(msg)
        if isConsole then
            print(('[esx_adminsystem] %s'):format((tostring(msg):gsub('~[a-z]~', ''))))
        elseif xPlayer and xPlayer.showNotification then
            xPlayer.showNotification(msg)
        end
    end

    if not isConsole and not isTopRankPlayer(xPlayer) then
        notify('~r~Only the Founder rank can use /addadmin.')
        return
    end

    if not isConsole and not isOwnerIdentifierAllowed(xPlayer.source) then
        notify('~r~You are not authorized to use /addadmin.')
        return
    end

    local targetPlayer = args.playerId
    local group = args.group

    if not targetPlayer then
        notify('~r~Invalid player (not online or wrong ID).')
        return
    end

    if not group then
        notify('~r~Invalid group.')
        return
    end

    group = AdminSystem.ResolveGroup(group)

    if not AdminSystem.IsAllowedSetGroup(group) then
        notify(('~r~Group "%s" is not allowed to be set.'):format(tostring(group)))
        return
    end

    if not isConsole then
        local allowed, reason = AdminSystem.CanManageGroup(resolvePlayerGroup(xPlayer), resolvePlayerGroup(targetPlayer), group, targetPlayer.source == xPlayer.source)
        if not allowed then notify('~r~' .. tostring(reason)); return end
    end

    local oldGroup = resolvePlayerGroup(targetPlayer)
    if not AdminSystem.SetPlayerGroup(targetPlayer.source, group) then
        notify('~r~Could not set this player group (no usable identifier or player data).')
        return
    end

    notify(string.format("~g~Set %s to group %s", targetPlayer.getName(), group))

    if isConsole or targetPlayer.source ~= xPlayer.source then
        targetPlayer.showNotification(string.format("~b~Your group was set to %s", group))
    end

    if Config.AdminLogging then
        local executorName = isConsole and "Server Console" or xPlayer.getName()
        local executorId = isConsole and "0" or tostring(xPlayer.source)
        ESX.DiscordLogFields("UserActions", "/addadmin Triggered!", "pink", {
            { name = "Executor", value = executorName, inline = true },
            { name = "Executor ID", value = executorId, inline = true },
            { name = "Target", value = targetPlayer.getName(), inline = true },
            { name = "Target ID", value = tostring(targetPlayer.source), inline = true },
            { name = "Old Group", value = oldGroup or "none", inline = true },
            { name = "New Group", value = group, inline = true },
        })
    end
end, true, {
    help = "Assign an admin rank (founder or console)",
    validate = true,
    arguments = {
        { name = "playerId", help = "The player ID", type = "player" },
        { name = "group", help = "Group name to set", type = "string" },
    }
})

registerAdminCommand(
    "save",
    {'developer'},
    function(_, args, showError)
        if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
        local target = args.playerId
        if ESX.SavePlayer then ESX.SavePlayer(target.source)
        elseif Core and Core.SavePlayer then Core.SavePlayer(target)
        else exports['es_extended']:SavePlayer(target.source) end
        print(("[^2Info^0] Saved Player - ^5%s^0"):format(args.playerId.source))
    end,
    true,
    {
        help = TranslateCap("command_save"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
        },
    }
)

registerAdminCommand("saveall",  {'developer'}, function(_, _, showError)
    if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
    if ESX.SavePlayers then
        ESX.SavePlayers()
    elseif Core and Core.SavePlayers then
        Core.SavePlayers()
    else
        for _, player in ipairs(ESX.GetPlayers()) do
            local source = tonumber(player) or (type(player) == 'table' and player.source)
            if source then exports['es_extended']:SavePlayer(source) end
        end
    end
end, true, { help = TranslateCap("command_saveall") })

registerAdminCommand("coords",{'helper'}, function(xPlayer)
    local ped = GetPlayerPed(xPlayer.source)
    local coords = GetEntityCoords(ped, false)
    local heading = GetEntityHeading(ped)
    print(("Coords - Vector3: ^5%s^0"):format(vector3(coords.x, coords.y, coords.z)))
    print(("Coords - Vector4: ^5%s^0"):format(vector4(coords.x, coords.y, coords.z, heading)))
    TriggerClientEvent('chat:addMessage', xPlayer.source, {
        args = { '^3Coords', ('vector4(%.2f, %.2f, %.2f, %.2f)'):format(coords.x, coords.y, coords.z, heading) }
    })
end, false)

registerAdminCommand("tpm", {'helper'}, function(xPlayer)
    TriggerClientEvent('esx_adminsystem:teleportToWaypoint', xPlayer.source)
    if Config.AdminLogging then
        ESX.DiscordLogFields("UserActions", "Admin Teleport /tpm Triggered!", "pink", {
            { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
            { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
        })
    end
end, false)

registerAdminCommand(
    "goto",
    {'helper'},
    function(xPlayer, args)


        local xTarget = args.playerId
        local targetCoords = xTarget.getCoords()

        xPlayer.setCoords(targetCoords)

        notifyTargetPlayer(xTarget, "~y~An admin has teleported to you.")

        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Admin Teleport /goto Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = xTarget.name, inline = true },
                { name = "Target Coords", value = targetCoords, inline = true },
            })
        end

    end,
    false,
    {
        help = TranslateCap("command_goto"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
        },
    }
)

registerAdminCommand(
    "bring",
    {'helper'},
    function(xPlayer, args)


        local targetPlayer = args.playerId
        local targetCoords = targetPlayer.getCoords()
        local playerCoords = xPlayer.getCoords()
        targetPlayer.setCoords(playerCoords)
        notifyTargetPlayer(targetPlayer, "~y~An admin has brought you to their location.")
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Admin Teleport /bring Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
                { name = "Target Coords", value = targetCoords, inline = true },
            })
        end
    end,
    false,
    {
        help = TranslateCap("command_bring"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
        },
    }
)

registerAdminCommand(
    "kill",
    {'helper'},
    function(xPlayer, args)
        args.playerId.triggerEvent("esx:killPlayer")
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Kill Command /kill Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_kill"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
        },
    }
)

registerAdminCommand(
    "freeze",
    {'helper'},
    function(xPlayer, args)
        args.playerId.triggerEvent("esx:freezePlayer", "freeze")
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Admin Freeze /freeze Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_freeze"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
        },
    }
)

registerAdminCommand(
    "unfreeze",
    {'helper'},
    function(xPlayer, args)
        args.playerId.triggerEvent("esx:freezePlayer", "unfreeze")
        if Config.AdminLogging then
            ESX.DiscordLogFields("UserActions", "Admin UnFreeze /unfreeze Triggered!", "pink", {
                { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
                { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
                { name = "Target", value = args.playerId.name, inline = true },
            })
        end
    end,
    true,
    {
        help = TranslateCap("command_unfreeze"),
        validate = true,
        arguments = {
            { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "player" },
        },
    }
)

registerAdminCommand("noclip", {'helper'}, function(xPlayer)
    xPlayer.triggerEvent("esx_adminsystem:menu:toggleNoclip")
    if Config.AdminLogging then
        ESX.DiscordLogFields("UserActions", "Admin NoClip /noclip Triggered!", "pink", {
            { name = "Player", value = xPlayer and xPlayer.name or "Server Console", inline = true },
            { name = "ID", value = xPlayer and xPlayer.source or "Unknown ID", inline = true },
        })
    end
end, false)

registerAdminCommand("players", {'developer'}, function()
    local xPlayers = ESX.GetExtendedPlayers()
    print(("^5%s^2 online player(s)^0"):format(#xPlayers))
    for i = 1, #xPlayers do
        local xPlayer = xPlayers[i]
        print(("^1[^2ID: ^5%s^0 | ^2Name : ^5%s^0 | ^2Group : ^5%s^0 | ^2Identifier : ^5%s^1]^0\n"):format(xPlayer.source, xPlayer.getName(), xPlayer.getGroup(), xPlayer.identifier))
    end
end, true)

registerAdminCommand('kick', {'helper','seniorhelper','headhelper','admin','senioradmin','headadmin','developer','management','gamemaster'}, function(xPlayer, args, showError)
    local id = args.id or args[1]
    local reason = args.reason
    if type(args.input) == 'string' then
        id, reason = args.input:match('^(%S+)%s+(.+)$')
        if not id then id = args.input:match('^(%S+)') end
    elseif type(args[1]) == 'string' and type(args[2]) == 'string' then
        reason = table.concat(args, ' ', 2)
    end
    local targetId = tonumber(id)
    if not targetId or targetId <= 0 or targetId ~= math.floor(targetId) then return showError('Invalid player ID') end
    if type(reason) ~= 'string' or reason:match('^%s*$') then return showError('A reason is required') end
    reason = reason:match('^%s*(.-)%s*$')
    if #reason > 500 then return showError('Reason must be 500 characters or fewer') end
    local zPlayer = ESX.GetPlayerFromId(targetId)
    if not zPlayer then return showError('Player not found') end
    if xPlayer and not AdminSystem.CanModerate(resolvePlayerGroup(xPlayer), resolvePlayerGroup(zPlayer)) then return showError('You cannot kick a player of equal or higher rank') end
    if zPlayer.kick then zPlayer.kick(reason) else DropPlayer(targetId, reason) end
    TriggerClientEvent('chatMessage', -1, ' ^6 Player : '.. (zPlayer.name or GetPlayerName(targetId) or tostring(targetId)) .. ' kick shod , ^7 reason : ' .. reason)
end, true, {help = 'Kick a player (ID and reason)', validate = false, arguments = {
    {name = 'input', help = 'Player ID followed by the kick reason', type = 'merge'},
}})

registerNativeAdminCommand('az', function(source)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer or not isAllowedPlayer(xPlayer) then return end
    xPlayer.setCoords(vector3(-418.87, 1147.57, 325.86))
    TriggerClientEvent('chatMessage', source, "^8[FLURY-Admin-Zone] ^2"..GetPlayerName(source).." ^5Shoma ^3Raftid ^9Be ^2Admin Zone")
end)

registerAdminCommand('pskin', {'admin','senioradmin','headadmin','developer','management','gamemaster'}, function(xPlayer, args, showError)
    local targetPlayerId = tonumber(args.playerId)

    if not targetPlayerId then
        showError('Usage: /pskin [PLAYERID]')
        return
    end

    local targetPlayer = ESX.GetPlayerFromId(targetPlayerId)

    if targetPlayer then
        if not AdminSystem.HasESX() then return showError(TranslateCap('framework_required')) end
        targetPlayer.triggerEvent('esx_skin:openSaveableMenu')
        if xPlayer and xPlayer.showNotification then xPlayer.showNotification('Opened the skin menu for player ID ' .. targetPlayerId) end
    else
        if showError then showError('Player not found with ID ' .. targetPlayerId) end
    end
end, true, {help = 'Open the skin menu for a player.', arguments = {
    {name = 'playerId', help = 'The ID of the target player', type = 'number'}
}})

registerAdminCommand('clrinv', {'admin','senioradmin','headadmin','developer','management','gamemaster'}, function(xPlayer, args, showError)
    local targetId = tonumber(args.playerId)
    if not targetId then
        if showError then showError('Invalid Player ID') end
        return
    end

    local target = ESX.GetPlayerFromId(targetId)
    if not target then
        if showError then showError('Player not found') end
        return
    end

    if Framework.ClearInventory(targetId) == false then
        if showError then showError(TranslateCap('inventory_required')) end
        return
    end

    target.showNotification('Your inventory has been cleared by an admin.')
    if xPlayer and xPlayer.showNotification then xPlayer.showNotification(('Cleared inventory of player %s'):format(target.getName())) end

    TriggerEvent('esx:playerInventoryCleared', target)

    if Config.AdminLogging then
        ESX.DiscordLogFields("UserActions", "Clear Inventory /clrinv Triggered!", "pink", {
            { name = "Executor", value = xPlayer and xPlayer.getName() or "Server Console", inline = true },
            { name = "Executor ID", value = xPlayer and xPlayer.source or "Console", inline = true },
            { name = "Target", value = target.getName(), inline = true },
            { name = "Target ID", value = target.source, inline = true },
        })
    end
end, true, {
    help = TranslateCap("command_clearinventory"),
    validate = true,
    arguments = {
        { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "number" },
    },
})

registerAdminCommand('clrlo', {'management','gamemaster'}, function(xPlayer, args, showError)
    local targetId = tonumber(args.playerId)
    if not targetId then
        if showError then showError('Invalid Player ID') end
        return
    end

    local target = ESX.GetPlayerFromId(targetId)
    if not target then
        if showError then showError('Player not found') end
        return
    end

    Framework.ClearWeapons(targetId)

    target.showNotification('Your weapons/loadout has been cleared by an admin.')
    if xPlayer and xPlayer.showNotification then xPlayer.showNotification(('Cleared loadout of player %s'):format(target.getName())) end

    TriggerEvent('esx:playerLoadoutCleared', target)

    if Config.AdminLogging then
        ESX.DiscordLogFields("UserActions", "/clrlo Triggered!", "pink", {
            { name = "Executor", value = xPlayer and xPlayer.getName() or "Server Console", inline = true },
            { name = "Executor ID", value = xPlayer and xPlayer.source or "Console", inline = true },
            { name = "Target", value = target.getName(), inline = true },
            { name = "Target ID", value = target.source, inline = true },
        })
    end
end, true, {
    help = TranslateCap("command_clearloadout"),
    validate = true,
    arguments = {
        { name = "playerId", help = TranslateCap("commandgeneric_playerid"), type = "number" },
    },
})

registerNativeAdminCommand('addcar', function(source, args)
    if not AdminSystem.HasESX() then return commandError(source, nil, TranslateCap('framework_required')) end
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return end

    if not hasGroupAccess(xPlayer, {'developer','management','gamemaster'}) then
        TriggerClientEvent('ox_lib:notify', source, {
            type = 'error',
            description = 'You are not admin.'
        })
        return
    end

    local targetId = tonumber(args[1])
    if not targetId then
        TriggerClientEvent('ox_lib:notify', source, {
            type = 'error',
            description = 'Usage: /addcar [ID]'
        })
        return
    end

    local targetPlayer = ESX.GetPlayerFromId(targetId)
    if not targetPlayer then
        TriggerClientEvent('ox_lib:notify', source, {
            type = 'error',
            description = 'Player not found.'
        })
        return
    end

    local ped = GetPlayerPed(source)
    local vehicle = GetVehiclePedIsIn(ped, false)

    if not DoesEntityExist(vehicle) then
        TriggerClientEvent('ox_lib:notify', source, {
            type = 'error',
            description = 'You must be inside a vehicle.'
        })
        return
    end

    local plate = GetVehicleNumberPlateText(vehicle)

    local exist = MySQL.single.await(
        'SELECT plate FROM owned_vehicles WHERE plate = ?',
        { plate }
    )

    if exist then
        TriggerClientEvent('ox_lib:notify', source, {
            type = 'error',
            description = 'Vehicle already exists in DB.'
        })
        return
    end

    local netId = NetworkGetNetworkIdFromEntity(vehicle)
    if not netId or netId == 0 then return end
    local ok, props = pcall(lib.callback.await, 'esx_adminsystem:getVehicleProperties', source, netId)
    if not ok or type(props) ~= 'table' then
        TriggerClientEvent('ox_lib:notify', source, { type = 'error', description = 'Could not read vehicle properties.' })
        return
    end

    MySQL.insert.await([[
        INSERT INTO owned_vehicles (owner, plate, vehicle, `stored`, type, job)
        VALUES (?, ?, ?, ?, ?, NULL)
    ]], {
        targetPlayer.identifier,
        plate,
        json.encode(props),
        1,
        'car'
    })

    TriggerClientEvent('ox_lib:notify', source, {
        type = 'success',
        description = 'Vehicle added to ID '..targetId
    })
end)

registerNativeAdminCommand("admingoto", function(source, args)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return end

    if not hasGroupAccess(xPlayer, {'admin'}) then
        return
    end

    local target = tonumber(args[1])
    if not target then return end

    local tPlayer = ESX.GetPlayerFromId(target)
    if not tPlayer then return end

    local coords = tPlayer.getCoords()
    xPlayer.setCoords(coords)

end, false)

registerNativeAdminCommand("testgroup", function(source)
    local xPlayer = ESX.GetPlayerFromId(source)
    if xPlayer then print("GROUP:", resolvePlayerGroup(xPlayer)) end
end)
registerNativeAdminCommand("playerinfo", function(source, args)

    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return end

    if not isTopRankPlayer(xPlayer) then
        print("ACCESS DENIED: "..GetPlayerName(source))
        return
    end

    local targetId = tonumber(args[1]) or source
    local target = ESX.GetPlayerFromId(targetId)

    if not target then
        print("PLAYER NOT FOUND")
        return
    end

    local identifiers = GetPlayerIdentifiers(targetId) or {}

    local steam, license, discord, ip = "N/A","N/A","N/A","N/A"

    for _,id in pairs(identifiers) do
        if string.find(id,"steam:") then steam = id end
        if string.find(id,"license:") then license = id end
        if string.find(id,"discord:") then discord = id end
        if string.find(id,"ip:") then ip = id end
    end

    local hwid = "N/A"
    for i=0,5 do
        local token = GetPlayerToken(targetId, i)
        if token then
            hwid = token
            break
        end
    end

    local name = GetPlayerName(targetId)
    local group = resolvePlayerGroup(target) or 'user'

    local jobData = target.getJob and target.getJob() or target.job or {}
    local job = jobData.name or 'unemployed'
    local jobLabel = jobData.label or job
    local gradeLabel = jobData.grade_label or tostring(jobData.grade or 0)

    local money = target.getMoney and target.getMoney() or 0
    local bankAccount = target.getAccount and target.getAccount("bank")
    local blackAccount = target.getAccount and target.getAccount("black_money")
    local bank = bankAccount and bankAccount.money or 0
    local black = blackAccount and blackAccount.money or 0

    print("========== PLAYER INFO ==========")
    print("Name: "..name)
    print("ID: "..targetId)
    print("Group: "..group)

    print("------ IDENTIFIERS ------")
    print("Steam: "..steam)
    print("License: "..license)
    print("Discord: "..discord)
    print("IP: "..ip)
    print("HWID: "..hwid)

    print("------ JOB ------")
    print("Job: "..job.." ("..jobLabel..")")
    print("Rank: "..gradeLabel)

    print("------ MONEY ------")
    print("Cash: $"..money)
    print("Bank: $"..bank)
    print("Black Money: $"..black)

    MySQL.Async.fetchAll("SELECT * FROM admin_bans WHERE (identifier = ? OR identifier = ? OR esx_identifier = ?) AND unbanned_by IS NULL AND (expire = 0 OR expire > UNIX_TIMESTAMP()) ORDER BY id DESC", {
        license, target.identifier, target.identifier
    }, function(bans)

        if bans and bans[1] then
            print("------ BAN ------")
            print("Status: BANNED")
            print("Reason: "..bans[1].reason)
            print("Expire: "..tostring(bans[1].expire))
        else
            print("------ BAN ------")
            print("Status: NOT BANNED")
        end

    end)

    MySQL.Async.fetchAll("SELECT * FROM admin_warnings WHERE target_identifier = ?", {
        target.identifier
    }, function(warns)

        print("------ WARNS ------")
        print("Total Warns: "..#(warns or {}))

    end)

    if not AdminSystem.HasESX() then return end
    MySQL.Async.fetchAll("SELECT plate, vehicle FROM owned_vehicles WHERE owner = @owner", {
        ["@owner"] = target.identifier
    }, function(vehicles)

        print("------ VEHICLES ------")

        if #vehicles == 0 then
            print("No Vehicles")
        else
            for i=1, #vehicles do
                local ok, vehicle = pcall(json.decode, vehicles[i].vehicle)
                local model = ok and type(vehicle) == "table" and vehicle.model or "UNKNOWN"

                print("Vehicle "..i..": "..model.." | Plate: "..vehicles[i].plate)
            end
        end

        print("=================================")

    end)

end, false)

registerAdminCommand(
"giveweapon",
{'headadmin','developer','management','gamemaster'},
function(xPlayer, args, showError)

    local targetPlayer = args.playerId
    if type(targetPlayer) ~= 'table' then targetPlayer = getTargetPlayer(targetPlayer) end
    if not targetPlayer then return showError(TranslateCap('invalid_player_id')) end
    if type(args.weapon) ~= 'string' then return showError('Invalid weapon') end
    local weapon = string.lower(args.weapon)
    local ammo = tonumber(args.ammo) or 250
    if ammo < 0 or ammo > 10000 or ammo ~= math.floor(ammo) then return showError('Invalid ammo amount') end
    if not weapon:match('^[%w_]+$') then return showError('Invalid weapon') end
    if not weapon:match('^weapon_') then weapon = 'weapon_' .. weapon end

    local success = false
    if GetResourceState('ox_inventory') == 'started' then
        local ok, added = pcall(function() return exports.ox_inventory:AddItem(targetPlayer.source, weapon, 1, { ammo = ammo }) end)
        success = ok and added
    elseif targetPlayer.addWeapon then
        local ok = pcall(function() targetPlayer.addWeapon(string.upper(weapon), ammo) end)
        success = ok
    end

    if not success then
        return showError("Failed to give weapon")
    end

    if Config.AdminLogging then
        ESX.DiscordLogFields("UserActions", "Give Weapon /giveweapon Triggered!", "pink", {
            { name = "Admin", value = xPlayer and xPlayer.name or "Console", inline = true },
            { name = "Admin ID", value = xPlayer and xPlayer.source or "Unknown", inline = true },
            { name = "Target", value = targetPlayer.name, inline = true },
            { name = "Weapon", value = weapon, inline = true },
            { name = "Ammo", value = ammo, inline = true },
        })
    end

end,
true,
{
    help = "Give weapon to player",
    validate = false,
    arguments = {
        { name = "playerId", help = "Player ID", type = "player" },
        { name = "weapon", help = "pistol / carbinerifle / smg", type = "string" },
        { name = "ammo", help = "Ammo (optional, default 250)", type = "number", validate = false },
    },
})

function AdminSystem.LogMenuAction(source, action, category, details, target, targetName)
    local player = ESX.GetPlayerFromId(source)
    if not player or not AdminSystem.IsStaffGroup(resolvePlayerGroup(player)) then return end
    local data = { category = category, details = details, target = target, targetName = targetName }
    local ok, err = pcall(sendAdminCommandLog, action, player, data, source, { category = category })
    if not ok then print(('[%s] Menu log failed: %s'):format(currentResourceName, tostring(err))) end
end
