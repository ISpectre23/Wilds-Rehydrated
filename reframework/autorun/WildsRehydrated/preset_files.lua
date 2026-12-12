local settings=require("WildsRehydrated/settings")
local M={}
local ROOT="WildsRehydrated/shared_presets/"
local FORMAT="WildsRehydrated.preset"
local VERSION=1
local FOREIGN="not a Wilds Rehydrated preset"
local NEWER="made with a newer version of Wilds Rehydrated"
local UNREADABLE="could not be read"

function M.filename(name)
    if type(name)~="string" or not utf8.len(name) then name="" end
    name=name:gsub('[<>:"/\\|?*%c]',"_"):gsub("[. ]+$",""):gsub("%.%.","__")
    if name=="" then name="Custom preset" end
    local stem=name:match("^[^.]+")
    stem=stem and stem:gsub(" +$",""):upper()
    if stem=="CON" or stem=="PRN" or stem=="AUX" or stem=="NUL"
        or (stem and (stem:match("^COM[1-9]$") or stem:match("^LPT[1-9]$"))) then
        name="_"..name
    end
    return name..".json"
end

function M.path(file)
    if type(file)=="string" and utf8.len(file) and file:lower():match("%.json$")
        and not file:find("..",1,true) and not file:find('[<>:"/\\|?*%c]') then
        return ROOT..file
    end
end

function M.payload(slot, version)
    return {format=FORMAT,format_version=VERSION,mod_version=version,
        name=settings.clean_name(slot.name),settings=settings.preset_snapshot(slot.settings)}
end

function M.read(file,load)
    local path=M.path(file)
    if not path then return nil,UNREADABLE end
    local ok,value=pcall(load,path)
    if not ok or value==nil then return nil,UNREADABLE end
    if type(value)~="table" or value.format~=FORMAT then return nil,FOREIGN end
    if type(value.format_version)=="number" and value.format_version>VERSION then return nil,NEWER end
    if value.format_version~=VERSION or type(value.settings)~="table" then return nil,FOREIGN end
    return {name=settings.clean_name(value.name),settings=settings.preset_snapshot(value.settings)}
end

function M.list(glob,load)
    local paths=glob([=[WildsRehydrated[\\/]shared_presets[\\/][^\\/]+\.[jJ][sS][oO][nN]]=])
    assert(type(paths)=="table","Preset file search returned an invalid list")
    local files,seen={},{}
    for _,path in ipairs(paths) do
        if type(path)=="string" then
            local file=path:gsub("\\","/"):match("^WildsRehydrated/shared_presets/([^/]+)$")
            if M.path(file) and not seen[file] then files[#files+1]=file;seen[file]=true end
        end
    end
    table.sort(files,function(a,b)
        local lower_a,lower_b=a:lower(),b:lower()
        if lower_a==lower_b then return a<b end
        return lower_a<lower_b
    end)
    local valid,invalid={},{}
    for i=1,math.min(#files,200) do
        local file=files[i]
        local slot,reason=M.read(file,load)
        if slot then
            valid[#valid+1]={file=file,label=slot.name.." ("..file:gsub("#","")..")",settings=slot.settings}
        else invalid[#invalid+1]=file..": "..reason end
    end
    return valid,invalid
end

function M.missing_luts(preset,entries)
    local installed,seen,missing={},{},{}
    for _,entry in ipairs(entries) do installed[entry.id]=true end
    local function check(id)
        id=settings.custom_lut_id(id)
        if id and not installed[id] and not seen[id] then
            seen[id]=true
            missing[#missing+1]="custom_lut\\"..id:sub(8):gsub("/","\\")..settings.suffix
        end
    end
    check(preset.replacement_lut)
    for _,id in pairs(preset.lut_overrides) do check(id) end
    table.sort(missing)
    return missing
end

return M
