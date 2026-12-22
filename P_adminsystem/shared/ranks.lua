AdminSystem = AdminSystem or {}

AdminSystem.GroupAliases = {
    seniorhelper = 'supporter', headhelper = 'moderator', senioradmin = 'headadmin',
    developer = 'administrator', management = 'manager', managers = 'manager',
    leaddeveloper = 'director', gamemaster = 'founder', owner = 'founder',
    coowner = 'generalmanager', superadmin = 'founder',
}

function AdminSystem.NormalizeGroup(group)
    if group == nil then return nil end
    return string.lower(tostring(group))
end

function AdminSystem.ResolveGroup(group)
    local name = AdminSystem.NormalizeGroup(group)
    return name and (AdminSystem.GroupAliases[name] or name) or nil
end

function AdminSystem.GetGroupRank(group)
    local name = AdminSystem.ResolveGroup(group)
    if not name then return nil end
    local order = Config.GroupHierarchy or {}
    for index, entry in ipairs(order) do
        if AdminSystem.NormalizeGroup(entry) == name then return index end
    end
    return nil
end

function AdminSystem.IsStaffGroup(group)
    local rank = AdminSystem.GetGroupRank(group)
    return rank ~= nil and rank > 1
end

function AdminSystem.CanAccessMenu(group)
    local rank = AdminSystem.GetGroupRank(group)
    local minimum = AdminSystem.GetGroupRank('director')
    return rank ~= nil and minimum ~= nil and rank >= minimum
end

function AdminSystem.IsTopGroup(group)
    local rank = AdminSystem.GetGroupRank(group)
    return rank ~= nil and rank >= #(Config.GroupHierarchy or {})
end

function AdminSystem.IsAllowedSetGroup(group)
    local name = AdminSystem.ResolveGroup(group)
    if not name then return false end
    for _, entry in ipairs(Config.AllowedSetGroups or {}) do
        if AdminSystem.ResolveGroup(entry) == name then return true end
    end
    return false
end

function AdminSystem.CanManageGroup(actor, target, newGroup, samePlayer)
    if not AdminSystem.IsAllowedSetGroup(newGroup) then return false, 'invalid_group' end
    local actorRank = AdminSystem.GetGroupRank(actor)
    local targetRank = AdminSystem.GetGroupRank(target) or 1
    local newRank = AdminSystem.GetGroupRank(newGroup) or 1
    if not actorRank or actorRank <= 1 then return false, 'cannot_manage_hierarchy' end
    if newRank > actorRank then return false, 'cannot_promote_higher' end
    if samePlayer then return true end
    if targetRank >= actorRank then return false, 'cannot_manage_hierarchy' end
    if newRank == actorRank and not AdminSystem.IsTopGroup(actor) then return false, 'cannot_promote_equal' end
    return true
end

function AdminSystem.CanModerate(actor, target)
    local actorRank = AdminSystem.GetGroupRank(actor)
    if not actorRank or actorRank <= 1 then return false end
    local targetRank = AdminSystem.GetGroupRank(target)
    if not targetRank or targetRank <= 1 then return true end
    return actorRank > targetRank or AdminSystem.IsTopGroup(actor)
end

function AdminSystem.IsOwnerIdentifier(identifiers)
    if not Config.OwnerIdentifiers or #Config.OwnerIdentifiers == 0 then return true end
    local allowed = {}
    for _, identifier in ipairs(Config.OwnerIdentifiers) do allowed[string.lower(tostring(identifier))] = true end
    for _, identifier in ipairs(identifiers or {}) do
        if allowed[string.lower(tostring(identifier))] then return true end
    end
    return false
end

function AdminSystem.GetIdentifierGroup(identifiers)
    for _, identifier in ipairs(identifiers or {}) do
        local group = Config.Menu and Config.Menu.AdminIdentifiers and Config.Menu.AdminIdentifiers[identifier]
        if group and AdminSystem.IsStaffGroup(group) then return AdminSystem.ResolveGroup(group) end
    end
    return nil
end

local storedGroups = {}
local sessionGroups = {}

local function rankKey(identifier)
    return 'esx_adminsystem:rank:' .. identifier
end

function AdminSystem.GetStoredGroup(identifiers)
    for _, identifier in ipairs(identifiers or {}) do
        local group = storedGroups[identifier]
        if group == nil and type(GetResourceKvpString) == 'function' then
            local ok, value = pcall(GetResourceKvpString, rankKey(identifier))
            if ok and value and value ~= '' then group = value end
        end
        if group then
            group = AdminSystem.ResolveGroup(group)
            if AdminSystem.IsAllowedSetGroup(group) then return group end
        end
    end
end

function AdminSystem.SetStoredGroup(identifiers, group)
    group = AdminSystem.ResolveGroup(group)
    if not AdminSystem.IsAllowedSetGroup(group) then return false end
    for _, identifier in ipairs(identifiers or {}) do
        storedGroups[identifier] = group
        if type(SetResourceKvp) == 'function' then pcall(SetResourceKvp, rankKey(identifier), group) end
    end
    if type(FlushResourceKvp) == 'function' then pcall(FlushResourceKvp) end
    return true
end

function AdminSystem.ClearStoredGroup(identifiers)
    for _, identifier in ipairs(identifiers or {}) do
        storedGroups[identifier] = nil
        if type(DeleteResourceKvp) == 'function' then pcall(DeleteResourceKvp, rankKey(identifier)) end
    end
    if type(FlushResourceKvp) == 'function' then pcall(FlushResourceKvp) end
end

-- ESX changed this player's group, so ESX is now authoritative. A demotion to 'user'
-- is remembered so that an old stored rank or ACE permission cannot bring it back.
function AdminSystem.SyncStoredGroup(identifiers, group)
    if AdminSystem.NormalizeGroup(group) == 'user' then
        AdminSystem.SetStoredGroup(identifiers, 'user')
    else
        AdminSystem.ClearStoredGroup(identifiers)
    end
end

-- A stored rank that the ESX group already covers is redundant. Removing it lets later
-- ESX changes (including database edits) take effect.
function AdminSystem.PruneStoredGroup(identifiers, esxGroup)
    local stored = AdminSystem.GetStoredGroup(identifiers)
    if stored and AdminSystem.IsStaffGroup(esxGroup) and AdminSystem.GetGroupRank(esxGroup) >= AdminSystem.GetGroupRank(stored) then
        AdminSystem.ClearStoredGroup(identifiers)
    end
end

-- ESX stores users.identifier as the license hash, optionally prefixed with 'charN:'.
function AdminSystem.LicenseIdentifier(identifier)
    if type(identifier) ~= 'string' then return nil end
    local value = identifier:match('^char%d+:(.+)$') or identifier
    if #value == 40 and value:match('^%x+$') then return 'license:' .. value end
    return value
end

function AdminSystem.SetSessionGroup(source, group)
    source = tonumber(source)
    if not source or source <= 0 or not AdminSystem.IsAllowedSetGroup(group) then return false end
    sessionGroups[source] = AdminSystem.ResolveGroup(group)
    return true
end

if IsDuplicityVersion() then
    AddEventHandler('playerDropped', function()
        local src = tonumber(source)
        if src then sessionGroups[src] = nil end
    end)
end

function AdminSystem.GetAceGroup(source)
    if type(IsPlayerAceAllowed) ~= 'function' or not AdminSystem.IsPlayerOnline(source) then return nil end
    local hierarchy = Config.GroupHierarchy or {}
    for index = #hierarchy, 2, -1 do
        local group = AdminSystem.ResolveGroup(hierarchy[index])
        if group then
            local allowed = IsPlayerAceAllowed(source, 'esx_adminsystem.' .. group) or IsPlayerAceAllowed(source, 'group.' .. group)
            if allowed then return group end
            for alias, canonical in pairs(AdminSystem.GroupAliases) do
                if canonical == group and (IsPlayerAceAllowed(source, 'esx_adminsystem.' .. alias) or IsPlayerAceAllowed(source, 'group.' .. alias)) then return group end
            end
        end
    end
    return nil
end

local function getEsxGroup(source, player)
    local framework = AdminSystem.GetESX and AdminSystem.GetESX()
    if not framework then return nil end
    if not player and AdminSystem.IsCallable(framework.GetPlayerFromId) then player = framework.GetPlayerFromId(source) end
    if not player then return nil end
    if AdminSystem.IsCallable(player.getGroup) then return AdminSystem.NormalizeGroup(player.getGroup()) end
    return AdminSystem.NormalizeGroup(player.group)
end

-- Pass the ESX player object when the caller already has it.
function AdminSystem.GetPlayerGroup(source, player)
    source = tonumber(source)
    if not source or source <= 0 or not AdminSystem.IsPlayerOnline(source) then return 'user' end
    local identifiers = type(GetPlayerIdentifiers) == 'function' and GetPlayerIdentifiers(source) or {}
    local explicit = AdminSystem.GetIdentifierGroup(identifiers)
    if explicit then return explicit end
    -- Rank granted by this resource (/addadmin, admin menu) or by ACE; a stored rank wins over ACE.
    local granted = sessionGroups[source]
        or AdminSystem.GetStoredGroup(AdminSystem.GetStableIdentifiers(source))
        or AdminSystem.GetAceGroup(source)
    local esxGroup = getEsxGroup(source, player)
    if not esxGroup then return granted or 'user' end
    -- Use whichever of the two is the higher staff rank.
    if AdminSystem.IsStaffGroup(granted) and AdminSystem.GetGroupRank(granted) > (AdminSystem.GetGroupRank(esxGroup) or 1) then
        return granted
    end
    return esxGroup
end
