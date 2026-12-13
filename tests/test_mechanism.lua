local calls = {getters = 0, sets = 0, hooks = 0, pins = 0, releases = 0, scene = 0, diagnostics = 0}
local mode = {state = "ingame", hdr = false, event = false, loading = false}
local defs, methods = {}, {}
local flow, manager, renderer = {}, {}, {}
local function holder(id, path)
    return {id = id, path = path,
        add_ref = function(self) self.pinned = true end,
        release = function() error("Managed holders must never be released explicitly.") end}

end
local overlay = holder(40, "art/overlay.tex")
local day = holder(10, "art/day.tex")
local night = holder(11, "art/night.tex")
local other = holder(12, "art/other.tex")
local custom = holder(30, "wilds_rehydrated/custom_lut/test.tex")
local entry = {id = "custom:test.tex", path = custom.path}
local neutral = holder(31, "art/neutral.tex")
local settings = require("WildsRehydrated/settings")
local color = {slots = {[0] = day, night, overlay}, weight = 0, extra = 0, elements = 0, active = true}
local owner = {valid = true, active = true, color = color}
local camera = {valid = true, object = {owner = owner}}
local function method(owner_name, signature, fn)
    methods[owner_name .. "." .. signature] = {call = function(_, ...) return fn(...) end}
end
local function def(name)
    if not defs[name] then
        defs[name] = {
            get_field = function(_, field)
                return {name = field, get_data = function(self, obj) return obj[self.name] end}
            end,
            get_method = function(_, signature) return methods[name .. "." .. signature] end,
            get_size = function() return 24 end,
            is_a = function() return true end,
        }
    end
    return defs[name]
end
REManagedObject = {
    read_qword = function(object, offset) assert(offset == 16); return object.id end,
    get_type_definition = function(state)
        if type(state) == "table" then return state.definition end
        return def(state == "ingame" and "app.GameStateType.cIngame" or state)
    end,
}
reframework = {get_game_name = function() return "mhwilds" end}
local writer, before_writer
local hook_data = {}
thread = {get_hook_storage = function() return hook_data end}
local function stock(slot, value)
    color.slots[slot] = value
    if writer then
        hook_data.controller, hook_data.param = nil, nil
        writer(0)
    end
end
local reject_set, reject_hdr
local install_frame
re = {on_frame = function(fn) install_frame = fn end}
sdk = {
    find_type_definition = def,
    typeof = def,
    to_managed_object = function(value) return value end,
    get_primary_camera = function() return camera end,
    get_managed_singleton = function(name) calls.scene = calls.scene + 1; return name == "app.GameFlowManager" and flow or manager end,
    get_native_singleton = function() return renderer end,
    create_resource = function(_, path)
        local loaded = path == settings.neutral.path and neutral or custom
        assert(path == custom.path or path == settings.neutral.path)
        return {
            add_ref = function() calls.pins = calls.pins + 1 end,
            release = function() calls.releases = calls.releases + 1 end,
            create_holder = function() return loaded end,
            get_address = function() return loaded.id end,
        }
    end,
    hook = function(_, pre, post) before_writer, writer = pre, post; calls.hooks = calls.hooks + 1 end,
}
method("ace.PostEffect.cBaseColorCorrectController", "applyToComponent(ace.PostEffect.cBaseColorCorrectParam)", function() end)
method("ace.GameFlowManagerBase", "get_CurrentGameStateType()", function() return mode.state end)
method("app.GameFlowManager", "get_Loading()", function() error("Loading must not be queried") end)
method("app.CameraManager", "get_IsEventCamera()", function() return mode.event end)
method("via.render.Renderer", "get_HDRMode()", function() assert(not reject_hdr); return mode.hdr end)
method("via.Component", "get_Valid()", function(object) return object.valid end)
method("via.Component", "get_GameObject()", function(object) return object.object end)
method("via.GameObject", "getComponent(System.Type)", function(obj) return obj.owner end)
method("via.render.LDRPostProcess", "get_ColorCorrect()", function(obj) return obj.color end)
method("via.render.LDRPostProcess", "get_Enabled()", function(obj) return obj.active end)
method("via.render.LDRPath", "get_Enabled()", function(obj) return obj.active end)
method("via.ResourceHolder", "get_ResourcePath()", function(obj) return obj.path end)
local cc = "via.render.LDRColorCorrect"
method(cc, "get_ColorCube2()", function(obj) calls.diagnostics = calls.diagnostics + 1; return obj.slots[2] end)
method(cc, "getColorCubeElementCount()", function(obj) calls.diagnostics = calls.diagnostics + 1; return obj.elements end)
method(cc, "get_ColorCubeBlendRate()", function(obj) calls.diagnostics = calls.diagnostics + 1; return obj.weight end)
method(cc, "get_ColorCube2BlendRate()", function(obj) calls.diagnostics = calls.diagnostics + 1; return obj.extra end)
for slot = 0, 1 do
    method(cc, "get_ColorCube" .. slot .. "()", function(obj)
        calls.getters = calls.getters + 1
        return obj.slots[slot]
    end)
    method(cc, "set_ColorCube" .. slot .. "(via.render.TextureResourceHolder)", function(obj, texture)
        calls.sets = calls.sets + 1
        if not reject_set or (type(reject_set) == "number" and reject_set ~= slot) then obj.slots[slot] = texture end
    end)
end

local observed = {}
local adapter = require("WildsRehydrated/lut")({
    observe = function(path, slot) observed[path] = slot end,
})
local active, protect
local indexed = {[entry.id] = entry}
local function select(value)
    active = value
    adapter.configure(settings.sanitize({lut_enabled = value ~= nil, replacement_lut = value and value.id,
        pause_lut_in_events = protect}), indexed, function() return true end)
end
local function set_protection(value)
    protect = value
    select(active)
    adapter.tick()
end
local function check(label, fn)
    fn()
    print("PASS " .. label)
end

check("Vanilla startup and diagnostics never write or register a hook", function()
    select(nil)
    adapter.tick()
    assert(calls.getters == 0)
    adapter.request_observation()
    adapter.tick()
    assert(adapter.observation.path0 == day.path and adapter.observation.path1 == night.path and not observed[day.path])
    assert(calls.sets == 0 and calls.hooks == 0)
end)

check("stable replacement and Vanilla have zero Lua heap delta after warmup", function()
    select(entry)
    assert(calls.hooks == 1)
    adapter.tick()
    assert(color.slots[0] == day)
    install_frame()
    adapter.tick()
    assert(color.slots[0] == day)
    install_frame()
    adapter.tick()
    assert(color.slots[0] == custom and color.slots[1] == custom)
    local function stable()
        collectgarbage("collect")
        collectgarbage("stop")
        for _ = 1, 200 do adapter.tick() end
        local heap, sets, readers, diagnostics = collectgarbage("count"), calls.sets, calls.getters, calls.diagnostics
        for _ = 1, 1000 do adapter.tick() end
        local delta = (collectgarbage("count") - heap) * 1024
        collectgarbage("restart")
        assert(delta == 0 and calls.sets == sets and calls.getters == readers and calls.diagnostics == diagnostics, delta)
    end
    local scene_reads = calls.scene
    stable()
    assert(calls.scene == scene_reads)
    set_protection(true)
    stable()
    assert(calls.scene > scene_reads)
    set_protection(false)
    select(nil)
    assert(color.slots[0] == day)
    stable()
    select(entry)
    adapter.tick()
end)

check("steady game rewrites reuse original holders on the checked path", function()
    local function frame()
        stock(0, day)
        stock(1, night)
        adapter.tick()
    end
    frame()
    local pins, releases, sets, readers, applied = calls.pins, calls.releases, calls.sets, calls.getters, adapter.writes
    for _ = 1, 1000 do frame() end
    assert(calls.pins == pins and calls.releases == releases)
    assert(calls.sets == sets + 2000 and calls.getters == readers + 2000)
    assert(adapter.writes == applied)
    readers = calls.getters
    stock(0, other)
    adapter.tick()
    assert(calls.getters == readers + 3 and adapter.writes == applied + 1)
    select(nil)
    assert(color.slots[0] == other and color.slots[1] == night)
    color.slots[0] = day
    select(entry)
    adapter.tick()
end)

check("latest game rewrite is the restoration baseline", function()
    stock(0, other)
    adapter.tick()
    assert(color.slots[0] == custom and observed[other.path] == 0)
    select(nil)
    assert(color.slots[0] == other and calls.hooks == 1)
    select(entry)
    adapter.tick()
end)

check("fractional blend and additional correction preserve custom slots and game effects", function()
    local writes, restores, reads = calls.sets, adapter.restores, calls.diagnostics
    color.weight, color.extra, color.elements = 0.25, 0.8, 3
    adapter.tick()
    assert(color.slots[0] == custom and color.slots[1] == custom and color.slots[2] == overlay)
    assert(color.weight == 0.25 and color.extra == 0.8 and color.elements == 3)
    assert(calls.sets == writes and adapter.restores == restores and calls.diagnostics == reads)
    adapter.request_observation()
    adapter.tick()
    local sample = adapter.observation
    assert(sample.path0 == other.path and sample.path1 == night.path and sample.path2 == overlay.path)
    assert(sample.weight == 0.25 and sample.extra == 0.8 and sample.elements == 3)
end)

check("event, title, loading and HDR apply by default; checkbox restores and resumes", function()
    mode.event, mode.state, mode.loading = true, "title", true
    adapter.tick()
    assert(color.slots[0] == custom and color.slots[1] == custom)
    set_protection(true)
    adapter.tick()
    assert(color.slots[0] == other and color.slots[1] == night)
    mode.event = false
    adapter.tick()
    assert(color.slots[0] == other and color.slots[1] == night)
    mode.state = "ingame"
    adapter.tick()
    assert(color.slots[0] == custom and color.slots[1] == custom)
    mode.hdr = true
    select(entry)
    adapter.tick()
    assert(adapter.hdr and color.slots[0] == custom and color.slots[1] == custom)
    set_protection(false)
    reject_hdr = true
    select(entry)
    adapter.tick()
    assert(not adapter.hdr and color.slots[0] == custom and color.slots[1] == custom)
    reject_hdr = false
    mode.hdr, mode.loading = false, false
end)

check("shared originals and repeated game writes balance all explicit references", function()
    stock(0, day)
    stock(1, day)
    adapter.tick()
    stock(0, other)
    adapter.tick()
    assert(day.pinned and other.pinned)
    stock(1, night)
    adapter.tick()
    assert(day.pinned)
    select(nil)
    assert(color.slots[0] == other and color.slots[1] == night)
    assert(calls.pins == calls.releases)
    select(entry)
    adapter.tick()
end)

check("reset preserves an intervening game writer", function()
    stock(1, other)
    local writes = calls.sets
    assert(adapter.stop())
    assert(color.slots[0] == other and color.slots[1] == other and calls.sets == writes + 1)
end)

check("restoration failures retain the resource for a later retry", function()
    select(entry)
    adapter.tick()
    reject_set = true
    local applied = color.slots[0]
    local released = calls.releases
    assert(not adapter.stop())
    assert(color.slots[1] == custom and color.slots[0] == applied and calls.releases == released)
    reject_set = false
    assert(adapter.stop())
    assert(color.slots[1] == other and calls.releases > released)
end)

check("originally empty base slots are restored independently", function()
    color.slots[0] = nil
    select(entry)
    adapter.tick()
    assert(color.slots[0] == custom and color.slots[1] == custom)
    select(nil)
    assert(color.slots[0] == nil and color.slots[1] == other)
    assert(calls.pins == calls.releases)
    color.slots[0] = other
end)

check("component replacement restores the previous owned slot", function()
    select(entry)
    adapter.tick()
    assert(color.slots[1] == custom)
    local new_color = {slots = {[0] = day, night, overlay}, weight = 0, extra = 0, elements = 0, active = true}
    local old_camera = camera
    camera = {valid = true, object = {owner = {valid = true, active = true, color = new_color}}}
    adapter.tick()
    assert(color.slots[1] == other and new_color.slots[0] == custom)
    assert(adapter.stop())
    assert(new_color.slots[0] == day)
    camera = old_camera
end)

check("container validator rejects truncated and mismatched input", function()
    local validate = require("WildsRehydrated/custom_luts").validate
    assert(validate(TEX_HEADER, TEX_LENGTH))
    assert(not validate(TEX_HEADER:sub(1, 107), TEX_LENGTH))
    assert(not validate(TEX_HEADER, TEX_LENGTH - 4))
    assert(not validate("BAD\0" .. TEX_HEADER:sub(5), TEX_LENGTH))
    assert(settings.custom_lut_id("custom:Nested/Test LUT.tex") == "custom:nested/test lut.tex")
    assert(not settings.custom_lut_id("custom:../test.tex"))
end)

check("per-route resolution preserves distinct base slots and supports Vanilla", function()
    color.slots[0], color.slots[1] = day, night
    local cfg = settings.sanitize({lut_enabled = true, replacement_lut = entry.id, use_lut_overrides = true,
        lut_overrides = {[day.path] = "vanilla", [night.path] = "neutral"}})
    adapter.configure(cfg, indexed, function() return true end)
    adapter.tick()
    assert(color.slots[0] == day and color.slots[1] == neutral)
    cfg.lut_overrides[day.path] = nil
    adapter.configure(cfg, indexed, function() return true end)
    adapter.tick()
    assert(color.slots[0] == custom and color.slots[1] == neutral)
    cfg.replacement_lut = "custom:missing.tex"
    adapter.configure(cfg, indexed, function() return true end)
    adapter.tick()
    assert(color.slots[0] == neutral and adapter.unavailable["custom:missing.tex"])
    assert(cfg.replacement_lut == "custom:missing.tex")
    cfg.lut_enabled = false
    adapter.configure(cfg, indexed, function() return true end)
    assert(color.slots[0] == day and color.slots[1] == night)
    assert(calls.pins == calls.releases)
end)

check("defaults ignore previous preview keys and invalid rules", function()
    local cfg = settings.sanitize({lut = "test.tex", use_game_grading = true, lut_enabled = 1,
        replacement_lut = "vanilla", use_lut_overrides = "yes", pause_lut_in_events = 1,
        lut_overrides = {["../test.tex"] = "neutral", [day.path] = "global"}})
    assert(not cfg.lut_enabled and cfg.replacement_lut == "neutral" and not cfg.use_lut_overrides
        and not cfg.pause_lut_in_events and not next(cfg.lut_overrides))
end)

check("scene protection fails closed and leaves base replacement available", function()
    local find = sdk.find_type_definition
    sdk.find_type_definition = function(name)
        if name == "app.GameStateType.cIngame" then return nil end
        return find(name)
    end
    local isolated = require("WildsRehydrated/lut")({observe = function() end})
    sdk.find_type_definition = find
    color.slots[0], color.slots[1] = day, night
    local cfg = settings.sanitize({lut_enabled = true, pause_lut_in_events = true})
    isolated.configure(cfg, {}, function() error("Neutral is native") end)
    install_frame(); install_frame(); isolated.tick()
    assert(not isolated.protection_available and color.slots[0] == day)
    cfg.pause_lut_in_events = false
    isolated.configure(cfg, {}, function() error("Neutral is native") end)
    install_frame(); install_frame(); isolated.tick()
    assert(color.slots[0] == neutral)
    assert(isolated.stop())
end)

check("custom library retains subfolders and catalog groups by Wilds paths", function()
    fs = {glob = function() return {[[STM/wilds_rehydrated/custom_lut/Test/Sample.tex.241106027]],
        "stm/another/custom_lut/test.tex.241106027"} end}
    local library = require("WildsRehydrated/custom_luts").scan()
    assert(#library == 1 and library[1].label == "Custom - Test/Sample" and library[1].id == "custom:test/sample.tex")
    json = {load_file = function() end, dump_file = function() return true end}
    local catalog = require("WildsRehydrated/lut_catalog")()
    catalog.observe("art/light/lut/stage/st101/abnormal/sandstorm/test.tex", 0)
    catalog.observe("art/light/lut/event/filter.tex", 1)
    local rows = catalog.entries()
    assert(rows[1].group == "Events" and rows[1].variant == "Filters" and rows[1].bits == 2)
    assert(rows[2].group == "Map st101" and rows[2].variant == "Inclemency / Sandstorm")
end)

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
    re = {on_frame = function(fn) if frame then install_frame = fn else frame = fn end end,
        on_pre_application_entry = function(_,fn) render = fn end, on_draw_ui = function() end,
        on_script_reset = function(fn) reset = fn end, on_config_save = function() end}
    local function boot()
        frame = nil
        assert(load(AUTORUN))()
        frame()
        install_frame(); install_frame(); render()
        assert(color.slots[0] == custom)
    end
    boot()
    reset()
    assert(color.slots[0] == day and saved.lut_enabled and saved.replacement_lut == entry.id)
    boot()
    reject_set = 0
    reset()
    assert(not saved.lut_enabled and saved.replacement_lut == entry.id)
    reject_set = false
    reset()
    io.open = open
    assert(color.slots[0] == day and calls.pins == calls.releases)
end)


check("unknown states and unreadable event flags suspend replacement", function()
    local probe = require("WildsRehydrated/scene_protection")(function(name, key)
        local fn = methods[name .. "." .. key].call
        return function(obj) return fn(nil,obj) end
    end, REManagedObject)
    mode.state, mode.event = "ingame", false
    assert(not probe())
    mode.event = nil
    assert(probe())
    mode.event, mode.state = false, nil
    assert(probe())
    mode.state = "unknown"
    assert(probe())
    mode.state = "ingame"
end)

check("disabled rules, resource changes and suspension preserve the selected grade", function()
    local lut = require("WildsRehydrated/lut")({observe=function() end})
    local cfg = settings.sanitize({lut_enabled=true, replacement_lut=entry.id, lut_overrides={[day.path]="vanilla"}})
    local function update()
        lut.configure(cfg,indexed,function() return true end)
        install_frame(); install_frame(); lut.tick()
    end
    update()
    assert(color.slots[0]==custom)
    local prior=calls.releases
    cfg.replacement_lut="neutral"
    update()
    assert(calls.releases==prior+1 and color.slots[0]==neutral)
    cfg.enabled=false
    update()
    local writes=calls.sets
    stock(0,day); lut.tick()
    assert(calls.sets==writes and color.slots[0]==day and color.slots[1]==night)
    assert(cfg.lut_enabled and cfg.replacement_lut=="neutral" and cfg.lut_overrides[day.path]=="vanilla")
    cfg.enabled=true
    update()
    assert(color.slots[0]==neutral and lut.stop() and calls.pins==calls.releases)
end)

check("all three season labels are assigned by folder", function()
    local cat=require("WildsRehydrated/lut_catalog")()
    for folder,label in pairs({devastate="Fallow",fertility="Plenty",abnormal="Inclemency"}) do
        cat.observe("art/light/lut/stage/st101/"..folder.."/a.tex",0)
    end
    local rows=cat.entries()
    assert(rows[1].variant=="Fallow" and rows[2].variant=="Inclemency" and rows[3].variant=="Plenty")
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
    actions.change("custom_ev",true)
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
    for _,name in ipairs({"image","atmosphere","visibility","materials"}) do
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
    local key="WildsRehydrated/atmosphere"
    local init=package.loaded[key]
    package.loaded[key]=function(...)
        local api=init(...)
        api.tick=function() if bad then error("temporary") end end
        return api
    end
    assert(load(AUTORUN))()
    draw()
    actions.change("max_brightness",.4)
    actions.change("min_brightness",.7)
    assert(cfg.min_brightness==0 and cfg.max_brightness==1)
    frame();assert(view.effect_error:find("temporary"))
    bad=false;frame();assert(not view.effect_error)
    reset();assert(restored.image and restored.atmosphere and restored.visibility and restored.materials)
    menu.draw=original
    package.loaded["WildsRehydrated/lut"]=prev
    for _,name in ipairs({"image","atmosphere","visibility","materials"}) do
        local k="WildsRehydrated/"..name
        package.loaded[k]=old[k]
    end
end)
