Config = {}

Config.AdminGroups = {
    verify1 = true,
    verify2 = true,
    helper = true,
    supporter = true,
    admin = true,
    superadmin = true,
    headadmin = true,
    moderator = true,
    administrator = true,
    director = true,
    coordinator = true,
    gangmanager = true,
    factionmanager = true,
    manager = true,
    perm14 = true,
    perm15 = true,
    perm16 = true,
    perm17 = true,
    perm18 = true,
    perm19 = true,
    servermanager = true,
    generalmanager = true,
    founder = true,
    god = true,
    -- Alternative names used by the admin system.
    seniorhelper = true,
    headhelper = true,
    senioradmin = true,
    developer = true,
    management = true,
    managers = true,
    leaddeveloper = true,
    gamemaster = true,
    owner = true,
    coowner = true
}

-- Admin system resource(s) asked for a player's rank (export GetPlayerGroup).
Config.AdminResources = { 'P_adminsystem', 'esx_adminsystem' }

Config.AdminIdentifiers = {}

Config.AdminDBTable = ''
Config.AdminDBIdentifierColumn = 'identifier'

Config.MaxRanks = 10

Config.Blip = {
    sprite = 66,
    colour = 27,
    scale = 0.9
}

Config.Spots = {
    { key = 'boss',      label = 'Boss Menu',  en = 'BOSS MENU' },
    { key = 'locker',    label = 'Locker',     en = 'LOCKER' },
    { key = 'cloakroom', label = 'Cloakroom',  en = 'CLOAKROOM' },
    { key = 'stash',     label = 'Stash',      en = 'STASH' },
    { key = 'craft',     label = 'Craft',      en = 'CRAFT' },
    { key = 'garage',    label = 'Garage',     en = 'GARAGE' },
    { key = 'blip',      label = 'Gang Blip',  en = 'MAP BLIP (MEMBERS)' }
}

Config.SpotByKey = {}
for _, spot in ipairs(Config.Spots) do
    Config.SpotByKey[spot.key] = spot
end

Config.CraftRecipes = {
    {
        label = 'Wooden Plank',
        inputs = { { item = 'wood', count = 2 } },
        output = { item = 'plank', count = 1 }
    },
    {
        label = 'Stone Brick',
        inputs = { { item = 'stone', count = 2 } },
        output = { item = 'brick', count = 1 }
    }
}

Config.MemberBlips = true

Config.MemberBlipsShowSelf = false
