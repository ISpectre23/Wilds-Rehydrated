local files=require("WildsRehydrated/preset_files")
local settings=require("WildsRehydrated/settings")

local function test(name,fn) fn();print("PASS shared presets: "..name) end
local function equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end

test("filenames are safe on Windows and usable as relative data paths",function()
    assert(files.filename('A<>:"/\\|?*\nB.  ')=="A__________B.json")
    for _,name in ipairs({"con","PRN.backup","Aux","NuL","COM1","lpt9"}) do
        assert(files.filename(name)=="_"..name..".json",name)
    end
    assert(files.filename(" .. ")=="Custom preset.json")
    assert(files.filename(" . ")=="Custom preset.json")
    assert(files.filename("Niebla 妙")=="Niebla 妙.json")
    local dotted=files.filename("My..Look")
    assert(not dotted:find("..",1,true) and files.path(dotted))
    assert(files.path("safe.JSON")=="WildsRehydrated/shared_presets/safe.JSON")
    for _,name in ipairs({"../a.json","a..b.json","nested/a.json","nested\\a.json","C:a.json","a.txt"}) do
        assert(files.path(name)==nil,name)
    end
end)

test("preset round trip preserves every LUT setting",function()
    local input=settings.sanitize({enabled=false,lut_enabled=true,use_lut_overrides=true,
        replacement_lut="custom:sub/test.tex",preserve_cinematic_lut=true,
        lut_overrides={["art/first.tex"]="vanilla",["art/second.tex"]="custom:a.tex"}})
    local payload=files.payload({name=" Mist ",settings=input},"1.0")
    assert(payload.format=="WildsRehydrated.preset" and payload.format_version==1 and payload.mod_version=="1.0")
    local result=files.read("Mist.json",function() return payload end)
    assert(result.name=="Mist" and equal(result.settings,input))
    payload.format="RiseRehydrated.preset"
    local _,reason=files.read("Mist.json",function() return payload end)
    assert(reason=="not a Wilds Rehydrated preset")
end)

test("discovery is bounded sorted and limited to direct JSON children",function()
    local prefix="WildsRehydrated\\shared_presets\\"
    local paths={prefix.."nested\\x.json",prefix.."../x.json",prefix.."note.txt"}
    for i=205,1,-1 do paths[#paths+1]=prefix..("%03d.JSON"):format(i) end
    paths[#paths+1]=prefix.."001.JSON"
    local calls=0
    local valid,invalid=files.list(function(_,modifier) assert(modifier==nil);return paths end,function(path)
        calls=calls+1
        if path:find("002",1,true) then return {format="foreign"} end
        return files.payload({name="Mist",settings={}},"")
    end)
    assert(calls==200 and #valid==199 and #invalid==1)
    assert(valid[1].label=="Mist (001.JSON)" and valid[199].file=="200.JSON")
    assert(invalid[1]=="002.JSON: not a Wilds Rehydrated preset")
end)


test("shared file labels remove ImGui markers without changing import paths",function()
    local name="A##B.json"
    local path="WildsRehydrated/shared_presets/"..name
    local raw_name=string.rep("A",16).."##"..string.rep("B",20)
    local function load(requested)
        assert(requested==path)
        return {format="WildsRehydrated.preset",format_version=1,name=raw_name,settings={}}
    end
    local valid=files.list(function() return {path} end,load)
    local cleaned=string.rep("A",16)..string.rep("B",16)
    assert(valid[1].file==name and valid[1].label==cleaned.." (AB.json)")
    assert(files.read(valid[1].file,load).name==cleaned)
end)

test("preset validation reports the rejection reason",function()
    local function read(value) return select(2,files.read("Read.json",function() return value end)) end
    assert(read({format="WildsRehydrated.preset",format_version=2,settings={}})=="made with a newer version of Wilds Rehydrated")
    assert(read({format="WildsRehydrated.preset",format_version=1,settings=false})=="not a Wilds Rehydrated preset")
    assert(read({format="WildsRehydrated.preset",settings={}})=="not a Wilds Rehydrated preset")
    assert(read({format="WildsRehydrated.preset",format_version=0,settings={}})=="not a Wilds Rehydrated preset")
    assert(read(nil)=="could not be read")
    local _,reason=files.read("Read.json",function() error("Invalid JSON") end)
    assert(reason=="could not be read")
end)

test("missing custom LUTs are deduplicated and library refresh clears warnings",function()
    local payload=files.payload({name="Grade",settings={replacement_lut="custom:author/grade.tex",
        lut_overrides={["stage/m01/other/test.tex"]="custom:another.tex",["stage/m05/other/test.tex"]="custom:author/grade.tex"}}},"")
    local slot=files.read("Grade.json",function() return payload end)
    assert(slot.settings.replacement_lut=="custom:author/grade.tex")
    assert(slot.settings.lut_overrides["stage/m01/other/test.tex"]=="custom:another.tex")
    local missing=files.missing_luts(slot.settings,{})
    assert(#missing==2 and missing[1]=="custom_lut\\another.tex.241106027" and missing[2]=="custom_lut\\author\\grade.tex.241106027")
    assert(#files.missing_luts(slot.settings,{{id="custom:author/grade.tex"},{id="custom:another.tex"}})==0)
end)
