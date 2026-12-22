Framework = {}
Framework.Name = AdminSystem.HasESX() and 'esx' or 'standalone'
local QBCore = nil

local function detectInventory()
    if GetResourceState('ox_inventory') == 'started' then
        Config.Menu.InventorySystem = 'ox_inventory'
    elseif GetResourceState('qs-inventory') == 'started' then
        Config.Menu.InventorySystem = 'qs-inventory'
    elseif GetResourceState('core_inventory') == 'started' then
        Config.Menu.InventorySystem = 'core_inventory'
    else
        Config.Menu.InventorySystem = AdminSystem.HasESX() and 'esx' or 'standalone'
    end
end

detectInventory()
AddEventHandler('onResourceStart', function(resource)
    if resource == 'es_extended' or resource == 'ox_inventory' or resource == 'qs-inventory' or resource == 'core_inventory' then detectInventory() end
end)
AddEventHandler('onResourceStop', function(resource)
    if resource == 'es_extended' or resource == 'ox_inventory' or resource == 'qs-inventory' or resource == 'core_inventory' then detectInventory() end
end)

if IsDuplicityVersion() then
    function Framework.HasPlayerData() return Framework.Name ~= 'standalone' end

    function Framework.GetPlayer(source)
        source = tonumber(source)
        if not source or source <= 0 then return nil end
        if Framework.Name == 'esx' or Framework.Name == 'standalone' then
            return ESX.GetPlayerFromId(source)
        elseif Framework.Name == 'qb' then
            return QBCore.Functions.GetPlayer(source)
        elseif Framework.Name == 'qbx' then
            return exports.qbx_core:GetPlayer(source)
        end
        return nil
    end

    function Framework.GetIdentifier(source)
        if Framework.Name == 'esx' or Framework.Name == 'standalone' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if xPlayer then return xPlayer.identifier or (xPlayer.getIdentifier and xPlayer.getIdentifier()) end
            return nil
        else
            local Player = Framework.GetPlayer(source)
            if Player then return Player.PlayerData.citizenid end
            return nil
        end
    end

    function Framework.GetGroup(source)
        return AdminSystem.GetPlayerGroup(source)
    end

    function Framework.GetCharacterName(source)
        if Framework.Name == 'esx' or Framework.Name == 'standalone' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if xPlayer and xPlayer.getName then return xPlayer.getName() end
            return GetPlayerName(source) or 'Unknown'
        else
            local Player = Framework.GetPlayer(source)
            if Player then
                local charinfo = Player.PlayerData.charinfo
                if charinfo then
                    return (charinfo.firstname or 'Unknown') .. ' ' .. (charinfo.lastname or '')
                end
            end
            return GetPlayerName(source) or 'Unknown'
        end
    end

    function Framework.GetPlayerMoney(source)
        if Framework.Name == 'standalone' then return 0, 0, 0 end
        if Framework.Name == 'esx' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if not xPlayer then return 0, 0, 0 end
            local accounts = xPlayer.getAccounts()
            local money, bank, blackMoney = 0, 0, 0
            for key, acc in pairs(accounts or {}) do
                if type(acc) ~= 'table' then
                    if key == 'money' then money = acc elseif key == 'bank' then bank = acc elseif key == 'black_money' then blackMoney = acc end
                elseif acc.name == 'money' then money = acc.money
                elseif acc.name == 'bank' then bank = acc.money
                elseif acc.name == 'black_money' then blackMoney = acc.money
                end
            end
            return money, bank, blackMoney
        else
            local Player = Framework.GetPlayer(source)
            if not Player then return 0, 0, 0 end
            local money = Player.PlayerData.money and Player.PlayerData.money['cash'] or 0
            local bank = Player.PlayerData.money and Player.PlayerData.money['bank'] or 0
            local crypto = Player.PlayerData.money and Player.PlayerData.money['crypto'] or 0
            return money, bank, crypto
        end
    end

    function Framework.GetPlayerJob(source)
        if Framework.Name == 'standalone' then return 'unemployed', 'Unemployed', 0, '0' end
        if Framework.Name == 'esx' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if not xPlayer then return 'unemployed', 'Unemployed', 0, '0' end
            local job = xPlayer.getJob()
            if not job then return 'unemployed', 'Unemployed', 0, '0' end
            return job.name or 'unemployed', job.label or 'Unemployed', job.grade or 0, job.grade_label or tostring(job.grade or 0)
        else
            local Player = Framework.GetPlayer(source)
            if not Player then return 'unemployed', 'Unemployed', 0, '0' end
            local job = Player.PlayerData.job
            if job then
                return job.name, job.label, job.grade.level, job.grade.name or tostring(job.grade.level)
            end
            return 'unemployed', 'Unemployed', 0, '0'
        end
    end

    function Framework.GetPlayerJob2(source)
        if Framework.Name == 'standalone' then return 'none', 'None', 0, '0' end
        if Framework.Name == 'esx' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if not xPlayer then return 'none', 'None', 0, '0' end
            if xPlayer.getJob2 then
                local job2 = xPlayer.getJob2()
                if job2 then return job2.name, job2.label, job2.grade, job2.grade_label or tostring(job2.grade) end
            end
            return 'none', 'None', 0, '0'
        else
            local Player = Framework.GetPlayer(source)
            if not Player then return 'none', 'None', 0, '0' end
            local gang = Player.PlayerData.gang
            if gang then
                return gang.name, gang.label, gang.grade.level, gang.grade.name or tostring(gang.grade.level)
            end
            return 'none', 'None', 0, '0'
        end
    end

    function Framework.SetJob(source, job, grade)
        if Framework.Name == 'standalone' then return false end
        if Framework.Name == 'esx' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if xPlayer then xPlayer.setJob(job, grade or 0) end
        else
            local Player = Framework.GetPlayer(source)
            if Player then Player.Functions.SetJob(job, grade or 0) end
        end
    end

    function Framework.SetGroup(source, group)
        if Framework.Name == 'esx' or Framework.Name == 'standalone' then
            return AdminSystem.SetPlayerGroup and AdminSystem.SetPlayerGroup(source, group) or false
        else
            local license = GetPlayerIdentifierByType(source, 'license')
            if license then
                local licenseHash = license:gsub('^license:', '')
                local knownGroups = {'god', 'admin', 'owner', 'moderator', 'mod'}
                for _, oldGroup in ipairs(knownGroups) do
                    ExecuteCommand(('remove_principal identifier.license:%s qbcore.%s'):format(licenseHash, oldGroup))
                end
                ExecuteCommand(('add_principal identifier.license:%s qbcore.%s'):format(licenseHash, group))
                return true
            end
        end
        return false
    end

    function Framework.AddMoney(source, moneyType, amount)
        if Framework.Name == 'standalone' then return false end
        if Framework.Name == 'esx' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if xPlayer then xPlayer.addAccountMoney(moneyType, amount) end
        else
            local Player = Framework.GetPlayer(source)
            if Player then
                local qbType = moneyType
                if moneyType == 'money' then qbType = 'cash' end
                if moneyType == 'black_money' then qbType = 'crypto' end
                Player.Functions.AddMoney(qbType, amount)
            end
        end
    end

    function Framework.RemoveMoney(source, moneyType, amount)
        if Framework.Name == 'standalone' then return false end
        if Framework.Name == 'esx' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if xPlayer then xPlayer.removeAccountMoney(moneyType, amount) end
        else
            local Player = Framework.GetPlayer(source)
            if Player then
                local qbType = moneyType
                if moneyType == 'money' then qbType = 'cash' end
                if moneyType == 'black_money' then qbType = 'crypto' end
                Player.Functions.RemoveMoney(qbType, amount)
            end
        end
    end

    function Framework.GetAllPlayers()
        if Framework.Name == 'standalone' then return ESX.GetExtendedPlayers() end
        if Framework.Name == 'esx' then
            if AdminSystem.IsCallable(ESX.GetExtendedPlayers) then return ESX.GetExtendedPlayers() end
            local players = {}
            for _, id in ipairs(AdminSystem.GetPlayerIds()) do
                local player = ESX.GetPlayerFromId(id)
                if player then players[#players + 1] = player end
            end
            return players
        elseif Framework.Name == 'qb' then
            return QBCore.Functions.GetQBPlayers()
        elseif Framework.Name == 'qbx' then
            local players = {}
            for _, playerId in ipairs(GetPlayers()) do
                local src = tonumber(playerId)
                local Player = exports.qbx_core:GetPlayer(src)
                if Player then
                    players[src] = Player
                end
            end
            return players
        end
        return {}
    end

    function Framework.GetPlayerSource(playerObj)
        if Framework.Name == 'esx' or Framework.Name == 'standalone' then
            return playerObj.source
        else
            return playerObj.PlayerData.source
        end
    end

    function Framework.GetPlayerCoords(source)
        if Framework.Name == 'esx' or Framework.Name == 'standalone' then
            local xPlayer = ESX.GetPlayerFromId(source)
            if xPlayer and xPlayer.getCoords then return xPlayer.getCoords(true) end
        end
        local ped = GetPlayerPed(source)
        if ped and ped ~= 0 then
            return GetEntityCoords(ped)
        end
        return nil
    end

    function Framework.GetAllJobs()
        if Framework.Name == 'standalone' then return {} end
        if Framework.Name == 'esx' then
            return (ESX.GetJobs and ESX.GetJobs()) or ESX.Jobs or {}
        elseif Framework.Name == 'qb' then
            return QBCore.Shared.Jobs or {}
        elseif Framework.Name == 'qbx' then
            return exports.qbx_core:GetJobs() or {}
        end
        return {}
    end

    function Framework.GiveItem(source, itemName, count)
        if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return false end
        if Config.Menu.InventorySystem == 'ox_inventory' then
            exports.ox_inventory:AddItem(source, itemName, count)
        elseif Config.Menu.InventorySystem == 'qs-inventory' then
            exports['qs-inventory']:AddItem(source, itemName, count)
        elseif Config.Menu.InventorySystem == 'core_inventory' then
            exports.core_inventory:addItem(source, itemName, count)
        else
            if Framework.Name == 'esx' then
                local xPlayer = ESX.GetPlayerFromId(source)
                if xPlayer then xPlayer.addInventoryItem(itemName, count) end
            else
                local Player = Framework.GetPlayer(source)
                if Player then Player.Functions.AddItem(itemName, count) end
            end
        end
    end

    function Framework.RemoveItem(source, itemName, count)
        if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return false end
        if Config.Menu.InventorySystem == 'ox_inventory' then
            exports.ox_inventory:RemoveItem(source, itemName, count)
        elseif Config.Menu.InventorySystem == 'qs-inventory' then
            exports['qs-inventory']:RemoveItem(source, itemName, count)
        elseif Config.Menu.InventorySystem == 'core_inventory' then
            exports.core_inventory:removeItem(source, itemName, count)
        else
            if Framework.Name == 'esx' then
                local xPlayer = ESX.GetPlayerFromId(source)
                if xPlayer then xPlayer.removeInventoryItem(itemName, count) end
            else
                local Player = Framework.GetPlayer(source)
                if Player then Player.Functions.RemoveItem(itemName, count) end
            end
        end
    end

    function Framework.GetPlayerInventory(source)
        local inventory = {}
        if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return inventory end
        if Config.Menu.InventorySystem == 'ox_inventory' then
            if GetResourceState('ox_inventory') == 'started' then
                local ok, items = pcall(function() return exports.ox_inventory:GetInventoryItems(source) end)
                if not ok or not items then
                    ok, items = pcall(function() return exports.ox_inventory:GetInventory(source, false) end)
                end
                if ok and items then
                    for _, item in pairs(items) do
                        if item and item.count and item.count > 0 then
                            table.insert(inventory, { name = item.name, label = item.label, count = item.count, slot = item.slot, image = 'nui://ox_inventory/web/images/' .. item.name .. '.png' })
                        end
                    end
                end
            end
        elseif Config.Menu.InventorySystem == 'qs-inventory' then
            local items = exports['qs-inventory']:GetInventory(source)
            if items then
                for _, item in ipairs(items) do
                    if item.count and item.count > 0 then
                        table.insert(inventory, { name = item.name, label = item.label, count = item.count, slot = item.slot or 0, image = 'nui://qs-inventory/html/img/items/' .. item.name .. '.png' })
                    end
                end
            end
        else
            if Framework.Name == 'esx' then
                local xPlayer = ESX.GetPlayerFromId(source)
                if xPlayer then
                    local items = (xPlayer.getInventory and xPlayer.getInventory()) or {}
                    for _, item in ipairs(items) do
                        if item.count and item.count > 0 then
                            table.insert(inventory, { name = item.name, label = item.label, count = item.count, slot = item.slot or 0, image = '' })
                        end
                    end
                end
            else
                local Player = Framework.GetPlayer(source)
                if Player then
                    local items = Player.PlayerData.items
                    if items then
                        for _, item in pairs(items) do
                            if item and item.amount and item.amount > 0 then
                                table.insert(inventory, { name = item.name, label = item.label or item.name, count = item.amount, slot = item.slot or 0, image = 'nui://qb-inventory/html/images/' .. item.name .. '.png' })
                            end
                        end
                    end
                end
            end
        end
        return inventory
    end

    function Framework.ClearInventory(source)
        if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return false end
        if Config.Menu.InventorySystem == 'ox_inventory' then
            exports.ox_inventory:ClearInventory(source)
        else
            if Framework.Name == 'esx' then
                local xPlayer = ESX.GetPlayerFromId(source)
                if xPlayer then
                    local items = (xPlayer.getInventory and xPlayer.getInventory()) or {}
                    for _, item in pairs(items) do
                        if item.count and item.count > 0 then xPlayer.removeInventoryItem(item.name, item.count) end
                    end
                end
            else
                local Player = Framework.GetPlayer(source)
                if Player then Player.Functions.ClearInventory() end
            end
        end
    end

    function Framework.ClearWeapons(source)
        if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then
            TriggerClientEvent('esx_adminsystem:clearWeapons', source)
            return true
        end
        if Config.Menu.InventorySystem == 'ox_inventory' then
            local ok, inventory = pcall(function() return exports.ox_inventory:GetInventoryItems(source) end)
            if ok and inventory then
                for _, item in pairs(inventory) do
                    if string.match(string.lower(item.name), "^weapon_") then
                        exports.ox_inventory:RemoveItem(source, item.name, item.count)
                    end
                end
            end
        else
            if Framework.Name == 'esx' then
                local xPlayer = ESX.GetPlayerFromId(source)
                if xPlayer then
                    local loadout = (xPlayer.getLoadout and xPlayer.getLoadout()) or {}
                    for _, weapon in ipairs(loadout) do
                        xPlayer.removeWeapon(weapon.name)
                    end
                    local items = (xPlayer.getInventory and xPlayer.getInventory()) or {}
                    for _, item in pairs(items) do
                        if string.match(string.lower(item.name), "^weapon_") and item.count > 0 then
                            xPlayer.removeInventoryItem(item.name, item.count)
                        end
                    end
                end
            else
                local Player = Framework.GetPlayer(source)
                if Player then
                    local items = Player.PlayerData.items
                    if items then
                        for _, item in pairs(items) do
                            if item and string.match(string.lower(item.name), "^weapon_") and item.amount > 0 then
                                Player.Functions.RemoveItem(item.name, item.amount)
                            end
                        end
                    end
                end
            end
        end
    end

    function Framework.GetAllItems()
        local items = {}
        if Framework.Name == 'standalone' and Config.Menu.InventorySystem == 'standalone' then return items end
        local addedItems = {}
        local function addItem(name, label, desc, img)
            if not addedItems[name] then
                table.insert(items, { name = name, label = label, description = desc, image = img })
                addedItems[name] = true
            end
        end
        if GetResourceState('ox_inventory') == 'started' then
            local ok, oxItems = pcall(function() return exports.ox_inventory:Items() end)
            if ok and oxItems and next(oxItems) then
                for name, data in pairs(oxItems) do
                    addItem(name, data.label or name, data.description or '', 'nui://ox_inventory/web/images/' .. name .. '.png')
                end
            else
                local ok3, dbItems = pcall(function() return MySQL.Sync.fetchAll('SELECT name, label FROM items', {}) end)
                if ok3 and dbItems then
                    for _, item in ipairs(dbItems) do
                        addItem(item.name, item.label, '', 'nui://ox_inventory/web/images/' .. item.name .. '.png')
                    end
                end
            end
        elseif Config.Menu.InventorySystem == 'qs-inventory' then
            local qsItems = exports['qs-inventory']:GetItemList()
            for name, data in pairs(qsItems) do
                addItem(name, data.label, data.description, 'nui://qs-inventory/html/img/items/' .. name .. '.png')
            end
        else
            if Framework.Name == 'esx' then
                local esxItems = (ESX.GetItems and ESX.GetItems()) or {}
                for name, label in pairs(esxItems) do
                    local lbl = type(label) == 'table' and label.label or label
                    addItem(name, lbl, '', '')
                end
            else
                local sharedItems = QBCore and QBCore.Shared.Items or {}
                for name, data in pairs(sharedItems) do
                    addItem(name, data.label or name, data.description or '', 'nui://qb-inventory/html/images/' .. name .. '.png')
                end
            end
        end
        table.sort(items, function(a, b) return (a.label or a.name or ''):lower() < (b.label or b.name or ''):lower() end)
        return items
    end

    function Framework.GetUsersTable()
        if Framework.Name == 'standalone' then return nil end
        if Framework.Name == 'esx' then
            return 'users'
        else
            return 'players'
        end
    end

    function Framework.GetIdentifierColumn()
        if Framework.Name == 'standalone' then return nil end
        if Framework.Name == 'esx' then
            return 'identifier'
        else
            return 'citizenid'
        end
    end

    function Framework.GetVehiclesTable()
        if Framework.Name == 'standalone' then return nil end
        if Framework.Name == 'esx' then
            return 'owned_vehicles'
        else
            return 'player_vehicles'
        end
    end

    function Framework.GetVehicleOwnerColumn()
        if Framework.Name == 'standalone' then return nil end
        if Framework.Name == 'esx' then
            return 'owner'
        else
            return 'citizenid'
        end
    end

    function Framework.GetVehiclePlateColumn()
        return 'plate'
    end

    function Framework.GetVehicleDataColumn()
        if Framework.Name == 'standalone' then return nil end
        if Framework.Name == 'esx' then
            return 'vehicle'
        else
            return 'mods'
        end
    end

    function Framework.GetVehicleModelColumn()
        if Framework.Name == 'esx' then
            return nil
        else
            return 'vehicle'
        end
    end

    function Framework.GetPlayerNameFromDB(row)
        if Framework.Name == 'esx' then
            return (row.firstname or 'Unknown') .. ' ' .. (row.lastname or '')
        else
            local charinfo = row.charinfo
            if type(charinfo) == 'string' then
                local ok, parsed = pcall(json.decode, charinfo)
                if ok and parsed then charinfo = parsed end
            end
            if type(charinfo) == 'table' then
                return (charinfo.firstname or 'Unknown') .. ' ' .. (charinfo.lastname or '')
            end
            return row.name or 'Unknown'
        end
    end

    function Framework.ParseOfflineAccounts(row)
        if Framework.Name == 'esx' then
            local money, bank, blackMoney = 0, 0, 0
            if row.accounts then
                local accounts = row.accounts
                if type(accounts) == 'string' then
                    local ok, decoded = pcall(json.decode, accounts)
                    if ok then accounts = decoded end
                end
                if type(accounts) == 'table' then
                    money = tonumber(accounts.money) or 0
                    bank = tonumber(accounts.bank) or 0
                    blackMoney = tonumber(accounts.black_money) or 0
                    for _, account in pairs(accounts) do
                        if type(account) == 'table' then
                            if account.name == 'money' then money = tonumber(account.money) or money
                            elseif account.name == 'bank' then bank = tonumber(account.money) or bank
                            elseif account.name == 'black_money' then blackMoney = tonumber(account.money) or blackMoney end
                        end
                    end
                end
            end
            return money, bank, blackMoney
        else
            local money, bank, crypto = 0, 0, 0
            if row.money then
                local moneyData = row.money
                if type(moneyData) == 'string' then
                    local ok, parsed = pcall(json.decode, moneyData)
                    if ok and parsed then moneyData = parsed end
                end
                if type(moneyData) == 'table' then
                    money = tonumber(moneyData.cash) or 0
                    bank = tonumber(moneyData.bank) or 0
                    crypto = tonumber(moneyData.crypto) or 0
                end
            end
            return money, bank, crypto
        end
    end

    function Framework.GroupDigits(amount)
        if Framework.Name == 'esx' and ESX.Math then
            return ESX.Math.GroupDigits(amount)
        end
        local formatted = tostring(math.floor(amount))
        local k
        while true do
            formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", '%1,%2')
            if k == 0 then break end
        end
        return formatted
    end
else
    function Framework.GetPlayerData()
        if Framework.Name == 'standalone' then return {} end
        if Framework.Name == 'esx' then
            return ESX.GetPlayerData()
        elseif Framework.Name == 'qb' then
            return QBCore.Functions.GetPlayerData()
        elseif Framework.Name == 'qbx' then
            return exports.qbx_core:GetPlayerData()
        end
        return nil
    end

    function Framework.GetPlayerGroup()
        if Framework.Name == 'standalone' then
            if lib and lib.callback and lib.callback.await then return lib.callback.await('esx_adminsystem:menu:getMyGroup', false) or 'user' end
            return 'user'
        end
        local data = Framework.GetPlayerData()
        if not data then return 'user' end
        if Framework.Name == 'esx' then
            return data.group or 'user'
        else
            local perms = {'god', 'admin', 'mod'}
            for _, perm in ipairs(perms) do
                if QBCore and QBCore.Functions.HasPermission(perm) then
                    if perm == 'mod' then return 'moderator' end
                    return perm
                end
            end
            return data.group or 'user'
        end
    end

    function Framework.GetGroup() return Framework.GetPlayerGroup() end

    function Framework.SpawnVehicle(model, coords, heading, cb)
        local hash = type(model) == 'number' and model or GetHashKey(model)
        RequestModel(hash)
        local timeout = 0
        while not HasModelLoaded(hash) and timeout < 100 do
            Wait(50)
            timeout = timeout + 1
        end
        if not HasModelLoaded(hash) then
            if cb then cb(nil) end
            return
        end
        local vehicle = CreateVehicle(hash, coords.x, coords.y, coords.z, heading, true, false)
        if cb then cb(vehicle) end
    end
end
