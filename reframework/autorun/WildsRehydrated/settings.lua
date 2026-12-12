local M = {
    suffix = ".241106027",
    directory = "wilds_rehydrated/custom_lut/",
    neutral = {id = "neutral", label = "Neutral", path = "Art/Library/Light/LightPostLibrary/ColorGradingConfig/DefLUT/CommonHDR.tex"},
}

function M.lut_path(value)
    if type(value) ~= "string" or #value == 0 or #value > 512 or value:find("[%c:]") then return end
    local path = value:gsub("\\", "/"):gsub("/+", "/"):lower():gsub("^natives/stm/", ""):gsub("%.tex%.%d+$", ".tex")
    if path:sub(1,1) == "/" or not path:match("%.tex$") then return end
    for part in path:gmatch("[^/]+") do if part == "." or part == ".." then return end end
    return path
end

function M.custom_lut_id(value)
    if type(value) ~= "string" or value:sub(1,7) ~= "custom:" then return end
    local relative = M.lut_path(value:sub(8))
    if not relative or relative:find("..",1,true) or relative:find("[$<>%\"|?*#]") or not utf8.len(relative) then return end
    return "custom:" .. relative
end

M.lut_replacements = {M.neutral}
function M.lut_replacement(id)
    local included=id == "neutral" and M.neutral
    if included then return included end
    local custom=M.custom_lut_id(id)
    if custom then
        local relative=custom:sub(8)
        return {id=custom,path=M.directory..relative,custom=true,
            label="Custom - "..relative:sub(1,-5):gsub("#","")}
    end
end

local defaults = {enabled=true, lut_enabled=false, use_lut_overrides=false, pause_lut_in_events=false}
M.ranges = {}
function M.finite(value)
    return type(value)=="number" and value==value and math.abs(value)<math.huge
end
local function clean_scalar(key,value)
    local default=defaults[key]
    if type(default)=="boolean" then
        if type(value)=="boolean" then return value end
        return default
    end
    local range=M.ranges[key]
    return M.finite(value) and math.max(range[1],math.min(range[2],value)) or default
end

local function clean_lut_rules(input)
    local rules = {}
    if type(input) == "table" then
        for key, value in pairs(input) do
            local path = M.lut_path(key)
            local id = value == "vanilla" and value or value == "neutral" and value or M.custom_lut_id(value)
            if path and id then rules[path] = id end
        end
    end
    return rules
end

local function clean_replacement(value)
    return M.custom_lut_id(value) or "neutral"
end

local function reuse_equal(old,new)
    if type(old)~="table" or type(new)~="table" then return new end
    local same=true
    for key,value in pairs(new) do
        value=reuse_equal(old[key],value);new[key]=value
        if old[key]~=value then same=false end
    end
    if same then for key in pairs(old) do if new[key]==nil then same=false;break end end end
    if same then return old end
    return new
end
local collection_cleaners={lut_overrides=clean_lut_rules,replacement_lut=clean_replacement}

function M.sanitize(input)
    input=type(input)=="table" and input or {}
    local out={}
    for key in pairs(defaults) do out[key]=clean_scalar(key,input[key]) end
    for key,clean in pairs(collection_cleaners) do out[key]=clean(input[key]) end
    return out
end
function M.defaults() return M.sanitize(nil) end
function M.apply(cfg,input)
    local clean=M.sanitize(input)
    for key,value in pairs(clean) do clean[key]=reuse_equal(cfg[key],value) end
    for key in pairs(cfg) do if clean[key]==nil then cfg[key]=nil end end
    for key,value in pairs(clean) do cfg[key]=value end
    return cfg
end
-- Menu changes start from sanitized settings; loading and presets still validate the whole object.
function M.change(cfg,key,value)
    local cleaner=collection_cleaners[key]
    if cleaner then value=reuse_equal(cfg[key],cleaner(value))
    elseif defaults[key]~=nil then value=clean_scalar(key,value)
    else return false end
    local previous=cfg[key]
    cfg[key]=value
    return previous~=value
end

function M.preset_snapshot(input)
    return M.sanitize(input)
end
function M.apply_preset(cfg,input)
    return M.apply(cfg,input)
end

function M.clean_name(name)
    if type(name)~="string" then return "Custom preset" end
    name=name:gsub("[%c#]",""):match("^%s*(.-)%s*$")
    if name=="" or not utf8.len(name) then return "Custom preset" end
    name=name:sub(1,32)
    while not utf8.len(name) do name=name:sub(1,-2) end
    return name
end
M.preset_slots=5
function M.sanitize_slots(input)
    local out={}
    if type(input)~="table" then return out end
    for i=1,M.preset_slots do
        local slot=input[i] or input[tostring(i)]
        if type(slot)=="table" and type(slot.settings)=="table" then
            out[i]={name=M.clean_name(slot.name),settings=M.preset_snapshot(slot.settings)}
        end
    end
    return out
end
return M
