local sim = dofile("tests/lut_host.lua")
local host, calls, entry, color = sim.state, sim.calls, sim.entry, sim.color
local day, custom = sim.day, sim.custom
local settings = require("WildsRehydrated/settings")
local mode, methods, stock = sim.mode, sim.methods, sim.stock
local night, other, overlay, neutral = sim.night, sim.other, sim.overlay, sim.neutral
local observed = {}
local adapter = require("WildsRehydrated/lut")({
    observe = function(path, slot) observed[path] = slot end,
})
local active, protect
local indexed = {[entry.id] = entry}
local function select(value)
    active = value
    adapter.configure(settings.sanitize({lut_enabled = value ~= nil, replacement_lut = value and value.id,
        preserve_cinematic_lut = protect}), indexed, function() return true end)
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
    host.install_frame()
    adapter.tick()
    assert(color.slots[0] == day)
    host.install_frame()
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
    host.reject_hdr = true
    select(entry)
    adapter.tick()
    assert(not adapter.hdr and color.slots[0] == custom and color.slots[1] == custom)
    host.reject_hdr = false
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
    host.reject_set = true
    local applied = color.slots[0]
    local released = calls.releases
    assert(not adapter.stop())
    assert(color.slots[1] == custom and color.slots[0] == applied and calls.releases == released)
    host.reject_set = false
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
    local old_camera = host.camera
    host.camera = {valid = true, object = {owner = {valid = true, active = true, color = new_color}}}
    adapter.tick()
    assert(color.slots[1] == other and new_color.slots[0] == custom)
    assert(adapter.stop())
    assert(new_color.slots[0] == day)
    host.camera = old_camera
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
        replacement_lut = "vanilla", use_lut_overrides = "yes", preserve_cinematic_lut = 1,
        lut_overrides = {["../test.tex"] = "neutral", [day.path] = "global"}})
    assert(not cfg.lut_enabled and cfg.replacement_lut == "neutral" and not cfg.use_lut_overrides
        and not cfg.preserve_cinematic_lut and not next(cfg.lut_overrides))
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
    local cfg = settings.sanitize({lut_enabled = true, preserve_cinematic_lut = true})
    isolated.configure(cfg, {}, function() error("Neutral is native") end)
    host.install_frame(); host.install_frame(); isolated.tick()
    assert(not isolated.protection_available and color.slots[0] == day)
    cfg.preserve_cinematic_lut = false
    isolated.configure(cfg, {}, function() error("Neutral is native") end)
    host.install_frame(); host.install_frame(); isolated.tick()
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
        host.install_frame(); host.install_frame(); lut.tick()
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

check("catalog truncation is deterministic and merges normalized slot bits", function()
    local load_file = json.load_file
    local source = {[1]=true, ["0.tex"]=4, ["../a.tex"]=1, ["natives/stm/z001.tex.241106027"]=2}
    for i=540,1,-1 do source[("z%03d.tex"):format(i)] = 1 end
    json.load_file = function() return source end
    local cat = require("WildsRehydrated/lut_catalog")()
    json.load_file = load_file
    assert(cat.count()==512 and #cat.entries()==512 and cat.paths["z001.tex"]==3)
    for i=2,512 do assert(cat.paths[("z%03d.tex"):format(i)]==1) end
    assert(not cat.error)
    cat.observe("z513.tex",1)
    assert(cat.error=="LUT catalog is full; existing choices remain available.")
    assert(not cat.paths["z513.tex"] and not cat.pending())
    cat.observe("z512.tex",1)
    assert(cat.paths["z512.tex"]==3 and cat.pending())
    assert(cat.save() and cat.error=="LUT catalog is full; existing choices remain available.")
end)
