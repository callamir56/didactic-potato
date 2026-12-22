do
    local previous = 'user'
    for _, group in ipairs(Config.AdminGroups or {}) do
        local current = string.lower(tostring(group))
        if previous then
            ExecuteCommand(('add_principal group.%s group.%s'):format(current, previous))
        end
        previous = current
    end
    for _, group in ipairs(Config.GroupHierarchy or {}) do
        local name = AdminSystem.NormalizeGroup(group)
        if name and name ~= 'user' then
            ExecuteCommand(('add_ace group.%s esx_adminsystem.%s allow'):format(name, name))
        end
    end
    for alias, canonical in pairs(AdminSystem.GroupAliases or {}) do
        if AdminSystem.IsStaffGroup(canonical) then
            ExecuteCommand(('add_principal group.%s group.%s'):format(canonical, alias))
            ExecuteCommand(('add_ace group.%s esx_adminsystem.%s allow'):format(alias, alias))
        end
    end
end
