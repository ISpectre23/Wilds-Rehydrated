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

local defaults = {enabled=true, lut_enabled=false, use_lut_overrides=false, preserve_cinematic_lut=false,
    custom_contrast=false,contrast=0.3,custom_exposure=false,exposure=0,
    preserve_cinematic_exposure=true,custom_local_exposure=false,local_exposure_method="blurred",
    local_detail=1.5,disable_lens_distortion=false,disable_fxaa=false,
    custom_sdr_gamma=false,sdr_gamma=1,custom_sdr_brightness=false,sdr_min_brightness=0,sdr_max_brightness=1,
    custom_bloom_intensity=false,bloom_intensity=1,custom_bloom_threshold=false,bloom_threshold=10,
    disable_volumetric_fog=false,custom_volumetric_fog_density=false,volumetric_fog_density=1,
    custom_volumetric_fog_brightness=false,volumetric_fog_brightness=1,custom_volumetric_fog_start_distance=false,volumetric_fog_start_distance=-10,
    custom_volumetric_fog_draw_distance=false,volumetric_fog_draw_distance=1,
    fur_density=1,feather_density=1,
    disable_height_fog=false,custom_height_fog_density=false,height_fog_density=1,custom_height_fog_opacity=false,height_fog_opacity=0,
    custom_height_fog_start_distance=false,height_fog_start_distance=45.86,disable_tonemapping=false,
}
M.proximity_controls={
    {key="disable_scenery_fade",cap="scenery",label="Disable scenery fade",
        description="Keep scenery fully visible when the camera gets close. Nearby rocks can block your view."},
    {key="disable_hunter_fade",cap="hunter",label="Disable hunter fade",
        description="Keep hunters and quest followers visible when the camera gets close. The game can still hide them during actions and events."},
    {key="disable_buddy_fade",cap="buddy",label="Disable buddy fade",
        description="Keep Palicos and Seikrets visible when the camera gets close. The game can still hide them during actions and events."},
    {key="disable_npc_fade",cap="npc",label="Disable NPC fade",
        description="Keep village characters (NPCs) visible when the camera gets close. The game still hides them at a distance and during events."},
    {key="disable_monster_fade",cap="monster",label="Disable monster fade",
        description="Keep monsters visible near the camera. They can block your view."},
}
M.dither_controls={
    {key="disable_hair_dithering",cap="hair",label="Disable hair dithering",
        description="Remove the shifting dot pattern on hair, eyebrows and eyelashes. Hair tips look sharper but more solid and less natural."},
    {key="disable_fur_and_feather_dithering",cap="fur",label="Disable fur and feather dithering",
        description="Remove the shifting dot pattern on fur and feathers. Long fur and some Seikret outfits keep it so their strands stay whole. Tips look sharper but less soft and natural."},
    {key="disable_shadow_cascade_dithering",cap="shadow",label="Disable shadow cascade dithering",
        description="Remove the blended band between levels of shadow detail. Shadows look sharper, but the switch between levels is easier to spot as you move."},
}
defaults.disable_gathering_glow=false
defaults.hunter_fade_self_only=false
defaults.allow_scenery_fade_in_combat=false
for _,control in ipairs(M.proximity_controls) do defaults[control.key]=false end
for _,control in ipairs(M.dither_controls) do defaults[control.key]=false end
M.ranges = {
    contrast={0.1,0.8},exposure={-5,5},local_detail={0,3},sdr_gamma={0.1,4.999},
    sdr_min_brightness={-0.999,0.999},sdr_max_brightness={0.01,4.999},
    bloom_intensity={0,2},bloom_threshold={0,20},
    volumetric_fog_density={0,2},volumetric_fog_brightness={0,2},volumetric_fog_start_distance={-10,150},volumetric_fog_draw_distance={0.1,1},
    fur_density={0,2},feather_density={0,2},
    height_fog_density={0,2},height_fog_opacity={0,1},height_fog_start_distance={0,10000},
}
local function constrain_pairs(out)
    if out.sdr_min_brightness>out.sdr_max_brightness-0.001 then out.sdr_min_brightness,out.sdr_max_brightness=0,1 end
end
function M.finite(value)
    return type(value)=="number" and value==value and math.abs(value)<math.huge
end
local function clean_scalar(key,value)
    local default=defaults[key]
    if key=="local_exposure_method" then
        if value=="legacy" or value=="off" then return value end
        return default
    end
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
    constrain_pairs(out)
    for key,clean in pairs(collection_cleaners) do out[key]=clean(input[key]) end
    return out
end
function M.defaults() return M.sanitize(nil) end
function M.builtin(name)
    if name=="Vanilla" then return M.defaults() end
end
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
    local low,high=cfg.sdr_min_brightness,cfg.sdr_max_brightness
    cfg[key]=value
    constrain_pairs(cfg)
    return previous~=cfg[key] or low~=cfg.sdr_min_brightness or high~=cfg.sdr_max_brightness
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
