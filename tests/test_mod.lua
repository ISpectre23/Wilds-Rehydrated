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
        frame()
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

check("activating either switch or loading a preset scans a dormant library", function()
    local menu=require("WildsRehydrated/menu")
    local original=menu.draw
    for _,key in ipairs({"lut_enabled","enabled","slot"}) do
        local frame,draw,reset,actions,cfg,view
        local scans=0
        local saved={enabled=key~="enabled",lut_enabled=key=="enabled"}
        json.load_file=function(path)
            if path=="WildsRehydrated/settings.json" then return saved end
            if path=="WildsRehydrated/presets.json" then
                return {["1"]={name="Custom",settings={lut_enabled=true,replacement_lut=entry.id}}}
            end
        end
        fs.glob=function(_,where)
            assert(where=="$natives")
            scans=scans+1
            return {"stm/wilds_rehydrated/custom_lut/test.tex.241106027"}
        end
        re.on_frame=function(fn) if not frame then frame=fn end end
        re.on_draw_ui=function(fn) draw=fn end
        re.on_script_reset=function(fn) reset=fn end
        menu.draw=function(c,v,a) cfg,view,actions=c,v,a end
        assert(load(AUTORUN))()
        frame();draw()
        assert(scans==0 and not view.scanned,key)
        if key=="slot" then actions.load_slot(1) else actions.change(key,true) end
        assert(cfg.enabled and cfg.lut_enabled and scans==0,key)
        frame();frame()
        assert(scans==1 and view.indexed[entry.id],key)
        reset()
    end
    menu.draw=original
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
    actions.change("sdr_max_brightness",.4)
    actions.change("sdr_min_brightness",.7)
    assert(cfg.sdr_min_brightness==0 and cfg.sdr_max_brightness==1)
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
