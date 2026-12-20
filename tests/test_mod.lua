local sim = dofile("tests/lut_host.lua")
local host, calls, entry, color = sim.state, sim.calls, sim.entry, sim.color
local day, custom = sim.day, sim.custom
local settings = require("WildsRehydrated/settings")
local function check(label, fn)
    fn()
    print("PASS " .. label)
end

check("autorun preserves selection on reset and disables replacement after failed restoration", function()
    local frame, render, reset
    local saved = {lut_enabled = true, replacement_lut = entry.id}
    json = {load_file = function(path) if path:find("settings", 1, true) then return saved end end,
        dump_file = function(path, value) if path:find("settings", 1, true) then saved = settings.sanitize(value) end; return true end}
    fs = {glob = function() return {"stm/wilds_rehydrated/custom_lut/test.tex.241106027"} end}
    local open = io.open
    io.open = function()
        return {read = function() return TEX_HEADER end, seek = function() return TEX_LENGTH end, close = function() end}
    end
    log = {error = function() end}
    re = {on_frame = function(fn) if frame then host.install_frame = fn else frame = fn end end,
        on_pre_application_entry = function(_,fn) render = fn end, on_draw_ui = function() end,
        on_script_reset = function(fn) reset = fn end, on_config_save = function() end}
    local function boot()
        frame = nil
        assert(load(AUTORUN))()
        frame(); frame()
        host.install_frame(); host.install_frame(); render()
        assert(color.slots[0] == custom)
    end
    boot()
    reset()
    assert(color.slots[0] == day and saved.lut_enabled and saved.replacement_lut == entry.id)
    boot()
    host.reject_set = 0
    reset()
    assert(not saved.lut_enabled and saved.replacement_lut == entry.id)
    host.reject_set = false
    reset()
    io.open = open
    assert(color.slots[0] == day and calls.pins == calls.releases)
end)

check("only startup and Refresh custom LUTs scan the LUT folder", function()
    local menu=require("WildsRehydrated/menu")
    local original=menu.draw
    for _,key in ipairs({"lut_enabled","enabled","slot"}) do
        local frame,draw,reset,actions,cfg,view
        local scans,shared=0,0
        local saved={enabled=key~="enabled",lut_enabled=key=="enabled"}
        json.load_file=function(path)
            if path=="WildsRehydrated/settings.json" then return saved end
            if path=="WildsRehydrated/presets.json" then
                return {["1"]={name="Custom",settings={lut_enabled=true,replacement_lut=entry.id}}}
            end
        end
        fs.glob=function(_,where)
            if not where then shared=shared+1;return {} end
            assert(where=="$natives")
            scans=scans+1
            return {"stm/wilds_rehydrated/custom_lut/test.tex.241106027"}
        end
        re.on_frame=function(fn) if not frame then frame=fn end end
        re.on_draw_ui=function(fn) draw=fn end
        re.on_script_reset=function(fn) reset=fn end
        menu.draw=function(c,v,a) cfg,view,actions=c,v,a end
        assert(load(AUTORUN))()
        assert(scans==0,key)
        frame();draw()
        assert(scans==1 and view.scanned and view.indexed[entry.id],key)
        for i=1,2 do
            if key=="slot" then actions.load_slot(1) else actions.change(key,true) end
            assert(cfg.enabled and cfg.lut_enabled,key)
            frame();frame()
            actions.change(key=="enabled" and "enabled" or "lut_enabled",false)
            frame()
            assert(scans==1,key)
        end
        actions.refresh_preset_files();frame()
        assert(shared==1 and scans==1,key)
        actions.refresh_custom_luts()
        if key=="slot" then actions.load_slot(1) end
        assert(scans==1,key)
        frame();frame()
        assert(scans==2 and view.indexed[entry.id],key)
        reset()
    end
    menu.draw=original
end)

-- Exercise the actual frame callback, including frames where the mod is asleep.
local function library(saved,run)
    local menu=require("WildsRehydrated/menu")
    local original,open,glob,load_json,dump_json=menu.draw,io.open,fs.glob,json.load_file,json.dump_file
    local h={opened={},closed=0}
    local dir="stm/wilds_rehydrated/custom_lut/"
    fs.glob=function()
        if h.scan_error then error("scan failed") end
        local files={}
        for _,id in ipairs({"test","night","sun","unused"}) do
            files[#files+1]=dir..id..".tex"..settings.suffix
        end
        return files
    end
    io.open=function(path,mode)
        assert(mode=="rb" and path:find("$natives/STM/",1,true)==1)
        h.opened[#h.opened+1]=path:match("/([^/]+)%.tex%.%d+$")
        if h.failure=="open" then error("unreadable") end
        if h.failure=="missing" then return nil end
        return {
            read=function(_,n)
                assert(n==108)
                if h.failure=="read" then error("bad read") end
                if h.failure=="short" then return nil end
                if h.failure=="boundary" then return TEX_HEADER:sub(1,76)..string.pack("<I4",0)..TEX_HEADER:sub(81) end
                if h.failure=="tiles" then return TEX_HEADER:sub(1,66).."\0\0"..TEX_HEADER:sub(69) end
                return h.failure=="header" and "BAD!"..TEX_HEADER:sub(5) or TEX_HEADER
            end,
            seek=function(_,where) assert(where=="end")
                if h.failure=="seek" then return nil end
                if h.failure=="short" then return 0 end
                return h.failure=="length" and TEX_LENGTH-4 or TEX_LENGTH
            end,
            close=function()
                h.closed=h.closed+1
                if h.failure=="close" then error("bad close") end
                return true
            end,
        }
    end
    json.load_file=function(path)
        if path=="WildsRehydrated/settings.json" then return saved end
        if path=="WildsRehydrated/presets.json" then
            return {["1"]={name="Only test",settings={lut_enabled=true,replacement_lut=entry.id}}}
        end
    end
    json.dump_file=function() return true end
    re.on_frame=function(fn) if h.frame then host.install_frame=fn else h.frame=fn end end
    re.on_pre_application_entry=function(_,fn) h.render=fn end
    re.on_draw_ui=function(fn) h.draw=fn end
    re.on_script_reset=function(fn) h.reset=fn end
    menu.draw=function(c,v,a) h.cfg,h.view,h.actions=c,v,a end
    assert(load(AUTORUN))()
    h.draw()
    assert(#h.opened==0)
    run(h,h.actions)
    h.reset()
    menu.draw,io.open,fs.glob,json.load_file,json.dump_file=original,open,glob,load_json,dump_json
end

check("a choice made while replacement is off is checked before the next activation",function()
    library({enabled=true,lut_enabled=false,replacement_lut="neutral",use_lut_overrides=true,lut_overrides={}},function(h,a)
        h.frame();h.frame();assert(#h.opened==0)
        a.change("replacement_lut",entry.id);h.frame()
        assert(#h.opened==1,"global choice not checked while off: "..#h.opened)
        a.change("lut_overrides",{["p.tex"]="custom:sun.tex"});h.frame()
        assert(#h.opened==2,"override not checked while off: "..#h.opened)
        a.change("lut_enabled",true);h.frame()
        assert(#h.opened==2,"activation read a file")
    end)
end)

check("missing custom LUT APIs and bad TEX headers explain how to recover",function()
    local message="Custom LUTs need a newer REFramework build. Update REFramework to use them."
    for _,pair in ipairs({{fs,"glob"},{io,"open"}}) do
        library({enabled=true},function(h)
            pair[1][pair[2]]=nil
            h.frame()
            assert(h.view.library_unsupported and h.view.library_error==message and not h.view.scanned)
        end)
    end
    library({lut_enabled=true,replacement_lut=entry.id},function(h)
        h.failure="header"
        h.frame();h.frame()
        assert(h.view.lut.unavailable[entry.id]=="Unsupported LUT format. Export as Monster Hunter Wilds in ReShade LUT Baker. Then press Refresh custom LUTs.")
    end)
end)

check("saved choices warm one file per frame with both switches off",function()
    local cfg={enabled=false,replacement_lut=entry.id,use_lut_overrides=false,
        lut_overrides={["a.tex"]=entry.id,["b.tex"]="custom:night.tex",["c.tex"]="custom:sun.tex",
            ["d.tex"]="custom:sun.tex",["e.tex"]="neutral",["f.tex"]="vanilla",["g.tex"]="custom:absent.tex"}}
    library(cfg,function(h,a)
        local pins=calls.pins
        for pass=1,2 do
            if pass==2 then a.refresh_custom_luts() end
            local base=#h.opened
            h.frame();assert(#h.opened==base and h.view.scanned)
            for i=1,3 do h.frame();assert(#h.opened==base+i and h.closed==base+i) end
            assert(h.opened[base+1]=="test")
            local last={h.opened[base+2],h.opened[base+3]}
            table.sort(last);assert(table.concat(last,",")=="night,sun")
            for i=1,3 do h.frame() end
            assert(#h.opened==base+3 and calls.pins==pins)
        end
        a.change("enabled",true);h.frame()
        for i=1,3 do
            a.change("lut_enabled",true);h.frame()
            host.install_frame();host.install_frame();h.render()
            assert(color.slots[0]==custom and not next(h.view.lut.unavailable))
            a.change("lut_enabled",false);h.frame()
            assert(color.slots[0]==day and #h.opened==6)
        end
        a.load_slot(1);h.frame()
        a.change("enabled",false);h.frame()
        a.change("enabled",true);h.frame()
        assert(#h.opened==6)
    end)
end)

check("an active replacement waits for selected overrides without a burst of reads",function()
    local cfg={lut_enabled=true,replacement_lut=entry.id,use_lut_overrides=true,
        lut_overrides={["a.tex"]="custom:sun.tex",["b.tex"]="custom:night.tex"}}
    library(cfg,function(h,a)
        h.failure="header"
        h.frame();assert(#h.opened==0)
        for i=1,3 do h.frame();assert(#h.opened==i) end
        local errors=h.view.lut.unavailable
        assert(errors[entry.id] and errors["custom:sun.tex"] and errors["custom:night.tex"])
        a.refresh_custom_luts();h.frame()
        assert(#h.opened==3)
        h.frame();assert(#h.opened==4)
        a.load_slot(1);h.frame();h.frame()
        assert(#h.opened==4 and h.view.lut.unavailable[entry.id])
    end)
end)

check("turning off during refresh restores the game before remaining checks",function()
    library({lut_enabled=true,replacement_lut=entry.id},function(h,a)
        h.frame();h.frame();host.install_frame();host.install_frame();h.render()
        assert(color.slots[0]==custom)
        a.change("lut_overrides",{["p.tex"]="custom:sun.tex",["q.tex"]="custom:night.tex"})
        a.refresh_custom_luts();h.frame()
        assert(#h.opened==1)
        a.change("lut_enabled",false);h.frame()
        assert(#h.opened==2 and color.slots[0]==day)
        a.apply_builtin("Vanilla");h.frame();h.frame()
        assert(#h.opened==2)
    end)
end)

check("short files, size mismatches and invalid tiles report an incomplete export",function()
    for _,failure in ipairs({"short","length","tiles","boundary"}) do
        library({lut_enabled=true,replacement_lut=entry.id},function(h)
            h.failure=failure
            h.frame();h.frame()
            assert(h.view.lut.unavailable[entry.id]=="Invalid LUT file length. Expected a complete 33 x 33 x 33 export. Then press Refresh custom LUTs.",failure)
        end)
    end
end)

check("read, seek and close failures report an unreadable LUT",function()
    for _,failure in ipairs({"read","seek","close"}) do
        library({lut_enabled=true,replacement_lut=entry.id},function(h)
            h.failure=failure
            h.frame();h.frame()
            assert(h.closed==1 and h.view.lut.unavailable[entry.id]=="Could not read the LUT file. Then press Refresh custom LUTs.",failure)
        end)
    end
end)

check("success and failures stay cached until a successful library refresh",function()
    for _,failure in ipairs({"header","missing","open","read","close"}) do
        library({lut_enabled=true},function(h,a)
            h.frame();h.frame()
            assert(#h.opened==0)
            h.failure=failure
            a.change("replacement_lut",entry.id)
            assert(#h.opened==0)
            h.frame();assert(#h.opened==1)
            local reason=h.view.lut.unavailable[entry.id]
            assert(reason and not h.view.lut.error)
            assert(h.closed==((failure=="missing" or failure=="open") and 0 or 1))
            host.install_frame();host.install_frame();h.render()
            assert(color.slots[0]==sim.neutral and h.cfg.replacement_lut==entry.id)
            h.failure=nil
            a.change("lut_enabled",false);h.frame()
            a.change("lut_enabled",true);h.frame()
            assert(#h.opened==1 and h.view.lut.unavailable[entry.id]==reason)
            h.scan_error=true;a.refresh_custom_luts();h.frame();h.frame()
            assert(h.view.library_error and #h.opened==1 and h.view.lut.unavailable[entry.id]==reason)
            h.scan_error=false;a.refresh_custom_luts();h.frame();h.frame();h.render()
            assert(not h.view.library_error and #h.opened==2 and color.slots[0]==custom)
            a.change("replacement_lut","neutral");h.frame()
            a.change("replacement_lut",entry.id);h.frame()
            assert(#h.opened==2 and not next(h.view.lut.unavailable))
        end)
    end
end)

check("load exceptions reach the log and failed catalog saves stay visible until retry", function()
    local menu = require("WildsRehydrated/menu")
    local original, clock, oldlog = menu.draw, os.clock, log.error
    local load_file, dump_file = json.load_file, json.dump_file
    local key = "WildsRehydrated/lut"
    local adapter = package.loaded[key]
    local now, writes, logs = 0, 0, {}
    local frame, draw, reset, catalog, view, cfg
    os.clock = function() return now end
    log.error = function(msg) logs[msg]=(logs[msg] or 0)+1 end
    json.load_file = function() error("unreadable",0) end
    json.dump_file = function(path, data)
        assert(path=="WildsRehydrated/lut_catalog.json" and data["field.tex"]==1)
        writes=writes+1
        if writes<3 then error("disk full",0) end
        return true
    end
    package.loaded[key] = function(c)
        catalog=c
        return {writes=0,restores=0,configure=function() end,stop=function() return true end}
    end
    menu.draw = function(c,v) cfg,view=c,v end
    re.on_frame = function(fn) frame=fn end
    re.on_draw_ui = function(fn) draw=fn end
    re.on_script_reset = function(fn) reset=fn end
    assert(load(AUTORUN))()
    frame();draw()
    assert(cfg.enabled and not cfg.lut_enabled and not next(view.slots))
    for _, name in ipairs({"settings","presets","LUT catalog"}) do
        assert(logs["[Wilds Rehydrated] Load "..name..": unreadable"]==1,name)
    end
    assert(view.catalog_error:find("Could not load",1,true))
    catalog.observe("field.tex",0)
    frame();draw()
    assert(writes==1 and catalog.pending() and view.catalog_error:find("Could not save",1,true))
    local reason=catalog.error
    for i=1,512 do catalog.observe(("x%03d.tex"):format(i),0) end
    draw()
    assert(catalog.full and catalog.error==reason)
    assert(view.catalog_error==reason and not view.catalog_full)
    now=.5;frame();assert(writes==1)
    now=1;frame();draw();assert(writes==2 and view.catalog_error)
    now=2;frame();draw()
    assert(writes==3 and not catalog.pending() and view.catalog_full and view.catalog_error==catalog.full_message)
    assert(logs["[Wilds Rehydrated] Save LUT catalog: disk full"]==1)
    reset()
    logs={}
    json.load_file = function() return nil end
    assert(load(AUTORUN))()
    frame();draw()
    assert(not next(logs) and not view.catalog_error)
    reset()
    package.loaded[key], menu.draw, os.clock, log.error = adapter, original, clock, oldlog
    json.load_file, json.dump_file = load_file, dump_file
end)

check("live settings save, retry and preset actions", function()
    local now,frame,draw,reset,actions,cfg,view,logged=0
    local data={}
    local save,slot_result,reads,writes=nil,true,0,0
    local shared="WildsRehydrated/shared_presets/Mist.json"
    local presets="WildsRehydrated/presets.json"
    local clock=os.clock
    os.clock=function() return now end
    local fail_save=true
    log.error=function(msg) logged=msg end
    json.load_file=function(path)
        if path==shared then reads=reads+1 end
        return data[path]
    end
    json.dump_file=function(path,value)
        if fail_save and path:find("settings") then error("disk full") end
        if path==presets then
            writes=writes+1
            if not slot_result then return slot_result end
        end
        data[path]=value
        return true
    end
    fs.glob=function(_,where) return not where and data[shared] and {shared} or {} end
    re.on_config_save=function(fn) save=fn end
    re.on_frame=function(fn) frame=fn end
    re.on_draw_ui=function(fn) draw=fn end
    re.on_script_reset=function(fn) reset=fn end
    local menu=require("WildsRehydrated/menu")
    local original=menu.draw
    menu.draw=function(c,v,a) cfg,view,actions=c,v,a end
    assert(load(AUTORUN))()
    frame();draw()
    actions.change("replacement_lut",entry.id)
    now=.4;frame()
    assert(view.save_error and logged:find("disk full") and not view.error)
    fail_save=false
    now=1.5;frame()
    assert(not view.save_error and data["WildsRehydrated/settings.json"].replacement_lut==entry.id)
    actions.save_slot(5," Mist ");draw()
    assert(view.slots[5].name=="Mist" and data[presets]["5"].name=="Mist" and view.notice)
    actions.change("replacement_lut","neutral")
    assert(not view.notice and not view.notice_error)
    actions.load_slot(5)
    assert(cfg.replacement_lut==entry.id)
    actions.export_slot(5);frame()
    assert(data[shared].settings.replacement_lut==entry.id)
    assert(view.preset_files.ready and view.preset_files.files[1].file=="Mist.json")
    slot_result=false
    actions.delete_slot(5);draw()
    assert(view.notice_error and view.slots[5] and data[presets]["5"])
    slot_result=nil
    actions.save_slot(5,"Bad");draw()
    assert(view.notice_error and view.slots[5].name=="Mist" and data[presets]["5"].name=="Mist")
    slot_result=true
    actions.save_slot(4,"Rain")
    actions.delete_slot(5);draw()
    assert(not view.slots[5] and not data[presets]["5"] and data[presets]["4"].name=="Rain")
    for _,index in ipairs({0,6,1.5,"1"}) do
        local before_reads,before_writes=reads,writes
        actions.import_file(index,"Mist.json");frame()
        assert(reads==before_reads and writes==before_writes,index)
    end
    actions.import_file(2,"Mist.json");frame();draw()
    assert(view.slots[2] and view.slots[2].name=="Mist")
    actions.change("custom_local_exposure",true)
    actions.change("local_exposure_method","legacy")
    actions.change("custom_exposure",true)
    save()
    data["WildsRehydrated/settings.json"]=nil
    actions.apply_builtin("Vanilla");draw();save()
    assert(view.notice=="Vanilla applied.")
    for key,v in pairs(settings.defaults()) do
        local stored=data["WildsRehydrated/settings.json"][key]
        if type(v)=="table" then assert(not next(cfg[key]) and not next(stored))
        else assert(cfg[key]==v and stored==v,key) end
    end
    for _,flush in ipairs({save,reset}) do
        data[shared]=nil
        actions.export_slot(2)
        assert(not data[shared])
        flush()
        assert(data[shared] and data[shared].settings.replacement_lut==entry.id)
    end
    menu.draw=original
    os.clock=clock
end)

check("LUT load and runtime errors log once without reconfiguring on image edits",function()
    local key="WildsRehydrated/lut"
    local prev,oldlog=package.loaded[key],log.error
    local seen,frame,configured={},nil,0
    log.error=function(msg) seen[msg]=(seen[msg] or 0)+1 end
    re.on_frame=function(fn) frame=fn end
    package.loaded[key]=function() error("missing adapter",0) end
    assert(load(AUTORUN))()
    assert(seen["[Wilds Rehydrated] Load LUT adapter: missing adapter"]==1)
    local stub={writes=0,restores=0,configure=function() configured=configured+1 end}
    package.loaded[key]=function() return stub end
    local menu=require("WildsRehydrated/menu")
    local previous,draw,actions=menu.draw
    menu.draw=function(_,_,a) actions=a end
    re.on_draw_ui=function(fn) draw=fn end
    assert(load(AUTORUN))()
    frame();draw()
    local before=configured
    actions.change("contrast",.51)
    stub.error="invalid LUT";frame()
    stub.error=nil;frame()
    stub.error="invalid LUT";frame()
    assert(configured==before and seen["[Wilds Rehydrated] LUT replacement: invalid LUT"]==1)
    menu.draw,package.loaded[key],log.error=previous,prev,oldlog
end)

check("entry reset, brightness edits and independent error recovery",function()
    local old,restored={},{}
    local frame,draw,reset,view,actions,cfg
    local prev=package.loaded["WildsRehydrated/lut"]
    package.loaded["WildsRehydrated/lut"]=function()
        return {tick=function() end,stop=function() return true end,configure=function() end}
    end
    for _,name in ipairs({"exposure","display","render_properties","visibility","shadows","materials"}) do
        local key="WildsRehydrated/"..name
        old[key]=package.loaded[key]
        package.loaded[key]=function(_,_,fail,_,recover)
            return {tick=function() end,reset=function() restored[name]=true end,
                refresh_status=function() end,report=fail,clear=recover}
        end
    end
    local menu=require("WildsRehydrated/menu")
    local original=menu.draw
    menu.draw=function(c,v,a) cfg,view,actions=c,v,a end
    re.on_pre_application_entry=function(_,fn) frame=fn end
    re.on_draw_ui=function(fn) draw=fn end
    re.on_script_reset=function(fn) reset=fn end
    local bad=true
    local key="WildsRehydrated/render_properties"
    local init=package.loaded[key]
    package.loaded[key]=function(...)
        local api=init(...)
        api.tick=function() if bad then error("temporary") end end
        return api
    end
    assert(load(AUTORUN))()
    draw()
    actions.change("custom_contrast",true)
    actions.change("sdr_max_brightness",.4)
    actions.change("sdr_min_brightness",.7)
    assert(cfg.sdr_min_brightness==0 and cfg.sdr_max_brightness==.4)
    frame();assert(view.effect_error:find("temporary"))
    bad=false;frame();assert(not view.effect_error)
    reset();assert(restored.exposure and restored.display and restored.render_properties
        and restored.visibility and restored.shadows and restored.materials)
    menu.draw=original
    package.loaded["WildsRehydrated/lut"]=prev
    for _,name in ipairs({"exposure","display","render_properties","visibility","shadows","materials"}) do
        local k="WildsRehydrated/"..name
        package.loaded[k]=old[k]
    end
end)
check("render dispatch, inventory boundaries, idle and reset",function()
    local keys={"lut","exposure","display","render_properties","visibility","shadows","materials"}
    local previous,counts,resets={},{},{}
    local draw,render,frame,reset,view,actions
    local wait=0
    local function update(name)
        counts[name]=counts[name]+1
        if name=="visibility" then
            assert(view.visibility_inventory==false)
            view.visibility_inventory=true
        elseif name=="materials" then
            assert(view.visibility_inventory)
            if wait>0 then wait=wait-1 end
        end
    end
    for _,name in ipairs(keys) do
        local key="WildsRehydrated/"..name
        previous[key]=package.loaded[key]
        counts[name],resets[name]=0,0
        package.loaded[key]=function(cfg,v)
            if name=="lut" then previous.scene=v
            else assert(v.scene_cache==previous.scene and v.scene_cache) end
            local function restore() resets[name]=resets[name]+1;return true end
            return {tick=function() update(name) end,reset=restore,stop=restore,
                pending=function() return name=="materials" and wait>0 end,
                configure=function() end,writes=0,restores=0,
                original=function(key) return name.."."..key end}
        end
    end
    local menu=require("WildsRehydrated/menu")
    local original=menu.draw
    menu.draw=function(_,v,a) view,actions=v,a end
    re.on_pre_application_entry=function(key,fn) assert(key=="BeginRendering");render=fn end
    re.on_frame=function(fn) frame=fn end
    re.on_draw_ui=function(fn) draw=fn end
    re.on_script_reset=function(fn) reset=fn end
    json.load_file=function() end
    json.dump_file=function() return true end
    assert(load(AUTORUN))()
    draw();frame()
    for _,key in ipairs({"sdr_gamma","sdr_min_brightness","sdr_max_brightness"}) do
        assert(actions.original(key)=="display."..key)
    end
    assert(actions.original("contrast")=="render_properties.contrast")
    for i=1,5 do render();frame() end
    for _,key in ipairs(keys) do assert(counts[key]==0,key) end
    actions.change("disable_height_fog",true)
    for i=1,3 do
        view.visibility_inventory=true
        view.scene_cache.checked=true
        render();frame()
        assert(not view.scene_cache.checked)
        assert(not view.effect_error,view.effect_error)
        for _,key in ipairs(keys) do assert(counts[key]==i,key) end
    end
    wait=2
    actions.change("enabled",false)
    for i=1,5 do render();frame() end
    assert(wait==0 and view.visibility_inventory==false)
    reset()
    for _,name in ipairs(keys) do
        assert(counts[name]==5 and resets[name]==1,name)
        package.loaded["WildsRehydrated/"..name]=previous[name]
    end
    menu.draw=original
end)

check("scene protection is shared until the next render",function()
    local shared,reads,event={},0,false
    local function bind(_,name)
        if name=="get_IsEventCamera()" then return function() reads=reads+1;return event end end
        return function() return "ingame" end
    end
    local function make()
        return require("WildsRehydrated/scene_protection")(bind,require("WildsRehydrated/managed"),shared)
    end
    local first,second=make(),make()
    assert(not first() and not second() and reads==1)
    event=true;shared.checked=false
    assert(second() and first() and reads==2)
    event=nil;shared.checked=false
    assert(first() and second() and reads==3)
end)

check("every boolean setting has a known role in the idle gate",function()
    local options={enabled=true,lut_enabled=true,use_lut_overrides=true,hunter_fade_self_only=true,
        allow_scenery_fade_in_combat=true,vignette_strength_global_enabled=true}
    for key,v in pairs(settings.defaults()) do
        if type(v)=="boolean" then
            assert(options[key] or key:match("^preserve_cinematic_") or key:match("^custom_")
                or key:match("^disable_"),"Unclassified setting: "..key)
        end
    end
end)

check("the real LUT adapter keeps rendering until a rejected restoration succeeds",function()
    local clock,now=os.clock,0
    os.clock=function() return now end
    local frame,draw,render,reset,actions,view
    local menu=require("WildsRehydrated/menu")
    local original=menu.draw
    menu.draw=function(_,v,a) actions,view=a,v end
    json.load_file=function(path)
        if path:find("settings") then return {lut_enabled=true,replacement_lut="neutral"} end
    end
    fs.glob=function() return {} end
    re.on_frame=function(fn) if frame then host.install_frame=fn else frame=fn end end
    re.on_draw_ui=function(fn) draw=fn end
    re.on_pre_application_entry=function(_,fn) render=fn end
    re.on_script_reset=function(fn) reset=fn end
    assert(load(AUTORUN))()
    draw();frame();host.install_frame();host.install_frame();render()
    assert(color.slots[0]==sim.neutral)
    host.reject_set=0
    actions.change("enabled",false);frame();render()
    assert(view.lut.restoration_failed and color.slots[0]==sim.neutral)
    host.reject_set=false
    now=2;render()
    assert(not view.lut.restoration_failed and color.slots[0]==day)
    reset()
    menu.draw,os.clock=original,clock
end)

check("the entry forwards live changes and drains real exposure retries",function()
    local h=dofile("tests/render_host.lua")()
    local menu=require("WildsRehydrated/menu")
    local original=menu.draw
    local draw,render,reset,actions
    menu.draw=function(_,_,a) actions=a end
    json.load_file=function() end
    re.on_draw_ui=function(fn) draw=fn end
    re.on_pre_application_entry=function(_,fn) render=fn end
    re.on_script_reset=function(fn) reset=fn end
    re.on_config_save=function() end
    assert(load(AUTORUN))()
    draw();render()
    actions.change("custom_contrast",true);actions.change("contrast",.4);render()
    assert(h.tone.Contrast==.4)
    actions.change("contrast",.5);render();assert(h.tone.Contrast==.5)
    actions.change("custom_contrast",false);actions.change("custom_exposure",true)
    actions.change("exposure",1);actions.change("preserve_cinematic_exposure",false)
    render();h.run();assert(h.tone.EV==3 and h.tone.Contrast==.3)
    h.reject="EV";actions.change("enabled",false);render()
    assert(h.tone.EV==3)
    h.reject=nil;render();assert(h.tone.EV==2)
    reset();menu.draw=original
end)
