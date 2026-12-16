local persistence = require("WildsRehydrated/persistence")

local path_key = require("WildsRehydrated/settings").lut_path

local function capitalize(value)
    return (value:gsub("^%l", string.upper))
end

local function classify(path)
    local map, folders = path:match("^art/light/lut/stage/(st%d+)/(.+)/[^/]+$")
    if map then
        local names = {}
        for folder in folders:gmatch("[^/]+") do names[#names+1] = folder end
        names[1] = ({fertility = "Plenty", devastate = "Fallow", abnormal = "Inclemency"})[names[1]] or names[1]
        for i = 2,#names do names[i] = capitalize(names[i]) end
        return "Map " .. map, table.concat(names, " / ")
    end
    if path:match("^art/light/lut/event/") then
        return "Events", path:match("^art/light/lut/event/([^/]+)/") or "Filters"
    end
    if path:match("^art/library/") then return "Shared", path:match("([^/]+)/[^/]+$") end
    return "Other resources", "Other"
end

local MAX = 512
local full_message = "LUT catalog is full; existing choices remain available."

return function(fail)
    local api = {full_message = full_message}
    local count, dirty, cached = 0, false, nil
    local paths = persistence.load("lut_catalog", function(data)
        local result = {}
        if type(data) ~= "table" then return result end
        -- Sort before truncating so a full catalog keeps the same paths on every load.
        local keys = {}
        for path in pairs(data) do
            if type(path) == "string" then keys[#keys+1] = path end
        end
        table.sort(keys)
        for _, raw in ipairs(keys) do
            local key, slots = path_key(raw), data[raw]
            if key and (slots == 1 or slots == 2 or slots == 3) then
                if result[key] then
                    result[key] = result[key] | slots
                elseif count < MAX then
                    result[key], count = slots, count + 1
                end
            end
        end
        return result
    end, function(_, err)
        if fail then fail("Load LUT catalog", err) end
        api.error = "Could not load the LUT catalog. Visit scenes to rediscover their LUTs. Check the REFramework log."
    end)

    api.paths = paths
    function api.observe(path, slot)
        local key = path_key(path)
        if not key then return end
        local previous = paths[key]
        if not previous then
            if count >= MAX then
                api.full = true
                api.error = api.error or full_message
                return
            end
            count = count + 1
            previous = 0
        end
        local bits = previous | (1 << slot)
        if bits ~= previous then
            paths[key], dirty, cached = bits, true, nil
        end
    end

    function api.entries()
        if not cached then
            cached = {}
            for path, bits in pairs(paths) do
                local group, variant = classify(path)
                cached[#cached+1] = {path = path, group = group, variant = variant, bits = bits,
                    filename = path:match("([^/]+)$")}
            end
            table.sort(cached, function(a,b)
                if a.group ~= b.group then return a.group < b.group end
                if a.variant ~= b.variant then return a.variant < b.variant end
                return a.path < b.path
            end)
        end
        return cached
    end

    function api.count() return count end
    function api.pending() return dirty end
    function api.save()
        if not dirty then return true end
        local ok, err = persistence.save("lut_catalog", paths)
        if ok then
            dirty, api.error = false, api.full and full_message or nil
        else
            if fail then fail("Save LUT catalog", err) end
            api.error = "Could not save the LUT catalog. Retrying automatically. Check the REFramework log."
        end
        return ok, err
    end
    return api
end
