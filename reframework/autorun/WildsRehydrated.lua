-- Settings and persistence --------------------------------------------------
local NAME = "Wilds Rehydrated"
local VERSION = "6.0.0-preview.20"
local settings = require("WildsRehydrated/settings")
local preset_files = require("WildsRehydrated/preset_files")
local persistence = require("WildsRehydrated/persistence")
local menu = require("WildsRehydrated/menu")
menu.init_title_font()
local custom = require("WildsRehydrated/custom_luts")
local reported = {}
local function fail(key, err)
    local message = key .. ": " .. tostring(err)
    if not reported[key] then
        reported[key] = true
        log.error("[" .. NAME .. "] " .. message)
    end
end

local catalog = require("WildsRehydrated/lut_catalog")(fail)
local cfg = persistence.load("settings", settings.sanitize, fail)
local scene = {}
local ready, lut = pcall(function() return require("WildsRehydrated/lut")(catalog, scene) end)
local view = {scene_cache = scene, ready = ready, entries = {}, indexed = {}, history = "No LUT paths observed."}
if ready then view.lut = lut else view.error = tostring(lut) end
local refresh, configure, diagnose = true, true, false
local checks, selection_changed
local actions = {}
local status = view
if not ready then fail("Load LUT adapter",view.error) end

-- Visual controls -----------------------------------------------------------
local effective=cfg
local caps={}
view.caps=caps
local failures={}
local function recovered(key)
    if failures[key] then
        failures[key]=nil
        local remaining=next(failures)
        view.effect_error=remaining and failures[remaining]
    end
end
local function feature_error(key,err)
    local message=tostring(err)
    if failures[key]~=message then
        failures[key]=message
        view.effect_error=message
        fail(key,err)
    end
end
local function load_effect(name)
    local ok,api=pcall(function()
        return require("WildsRehydrated/"..name)(cfg,view,feature_error,effective,recovered)
    end)
    if not ok then
        feature_error("Load "..name,api)
        return {tick=function() end,reset=function() end,refresh_status=function() end}
    end
    for key,value in pairs(api.caps or api) do
        if type(value)=="boolean" then caps[key]=value end
    end
    return api
end
local exposure=load_effect("exposure")
local display=load_effect("display")
local render_properties=load_effect("render_properties")
local visibility=load_effect("visibility")
local shadows=load_effect("shadows")
local materials=load_effect("materials")
local function run(key,fn)
    local ok,err=pcall(fn)
    if ok then recovered(key) else feature_error(key,err) end
    return ok
end

-- Recompute the idle gate on edits, including whole presets. Let each owner
-- finish its own deferred restores before putting the render callback to sleep.
local function active()
    if not cfg.enabled then return false end
    if cfg.lut_enabled then return true end
    for key,value in pairs(cfg) do
        if value==true and (key:find("^custom_") or key:find("^disable_")) then return true end
    end
    return false
end
local armed=active()
local running=armed
local function pending(module)
    return module.pending and module.pending()
end
local function render()
    view.visibility_inventory=false
    if not running then return end
    if ready then lut.tick() end
    exposure.tick()
    -- The exposure hook and both render updates share one camera decision.
    scene.checked=false
    display.tick()
    local properties_ok=run("Render properties",render_properties.tick)
    -- Characters, lights and meshes take turns querying the scene.
    local visibility_ok=run("Visibility",visibility.tick)
    local shadows_ok=run("Shadows",shadows.tick)
    local materials_ok=run("Materials",materials.tick)
    if not armed then
        running=not (properties_ok and visibility_ok and shadows_ok and materials_ok)
            or (ready and pending(lut)) or pending(exposure) or pending(display) or pending(render_properties)
            or pending(visibility) or pending(shadows) or pending(materials)
    end
end

local settings_save = persistence.deferred(function()
    local ok, err = persistence.save("settings", cfg)
    view.save_error = not ok
    if not ok then fail("Save settings", err) end
    return ok
end)
local catalog_interval = require("WildsRehydrated/interval")(1)

local PRESETS = "WildsRehydrated/presets.json"
local function serialize_slots(candidate)
    local serializable={}
    for i=1,settings.preset_slots do if candidate[i] then serializable[tostring(i)]=candidate[i] end end
    return serializable
end
local slots = persistence.load("presets", settings.sanitize_slots, fail)
local function write_slots(candidate, operation)
    local serializable=serialize_slots(candidate)
    local ok,result=pcall(json.dump_file,PRESETS,serializable)
    if not ok or result~=true then
        fail(operation or "Save presets",result);status.notice="Could not save presets. Please check the REFramework log.";status.notice_error=true;return false
    end
    slots=candidate
    return true
end
-- Shared preset requests ----------------------------------------------------
local preset_view={available=type(fs and fs.glob)=="function",ready=false,
    files={},invalid={},missing_luts=preset_files.missing_luts}
local preset_pending=false
local refresh_requested,export_request,import_request

local function preset_notice(message,is_error)
    status.notice=message;status.notice_error=is_error
end

local function process_preset_files()
    preset_pending=false
    local refresh,export,import=refresh_requested,export_request,import_request
    refresh_requested,export_request,import_request=nil,nil,nil
    -- Read the selected file before an export in the same frame can overwrite it.
    if import then
        local slot,reason=preset_files.read(import.file,json.load_file)
        if not slot then
            fail("Import preset",reason=="made with a newer version of Wilds Rehydrated"
                and "Made with a newer version of Wilds Rehydrated." or reason)
        else
            local candidate={}
            for i=1,settings.preset_slots do candidate[i]=slots[i] end
            candidate[import.index]=slot
            if write_slots(candidate,"Import preset") then
                preset_notice("Imported "..slot.name.." into slot "..import.index..".",false)
            else reason="save failed" end
        end
        if reason then preset_notice("Could not import the preset. Please check the REFramework log.",true) end
    end
    if export then
        local file=preset_files.filename(export.name)
        local ok,result=pcall(json.dump_file,preset_files.path(file),preset_files.payload(export,VERSION))
        if ok and result==true then
            preset_notice("Exported "..export.name.." to shared_presets\\"..file..".",false)
            refresh=refresh or preset_view.available
        else
            fail("Export preset",result)
            preset_notice("Could not export the preset. Please check the REFramework log.",true)
        end
    end
    if refresh then
        local ok,files,invalid=pcall(preset_files.list,fs.glob,json.load_file)
        if ok then
            local labels={}
            for i,entry in ipairs(files) do labels[i]=entry.label end
            preset_view.files=files;preset_view.labels=labels;preset_view.invalid=invalid;preset_view.ready=true
            preset_view.error=nil
        else
            fail("List preset files",files)
            preset_view.error="Could not list preset files. Please check the REFramework log."
        end
    end
end

view.version, view.preset_files = VERSION, preset_view
local function changed(key,dragging)
    armed=active()
    running=armed or running
    if display.changed then display.changed(key) end
    if render_properties.changed then render_properties.changed(key) end
    if materials.density_changed then materials.density_changed(key,dragging) end
    if not key or key=="enabled" or key=="lut_enabled" or key=="use_lut_overrides"
        or key=="preserve_cinematic_lut" or key=="replacement_lut" or key=="lut_overrides" then
        configure = true
    end
    if not key or key=="replacement_lut" or key=="lut_overrides" then selection_changed=true end
    settings_save.mark()
    status.notice, status.notice_error = nil, false
end

function actions.apply_builtin(name)
    local preset=settings.builtin(name)
    if not preset then return end
    settings.apply(cfg,preset)
    changed()
    status.notice=name.." applied."
    status.notice_error=false
end
function actions.original(key)
    local display_value=key=="sdr_gamma" or key=="sdr_min_brightness" or key=="sdr_max_brightness"
    local read=(display_value and display or render_properties).original
    if not read then return end
    local ok,value=pcall(read,key)
    if ok then return value end
end
function actions.finish_density()
    if materials.finish_density then materials.finish_density() end
end
function actions.change(key,value,active)
    if not settings.change(cfg,key,value) then return end
    changed(key,active)
end
function actions.refresh_custom_luts()
    refresh, configure = true, true
end
function actions.diagnose()
    diagnose = true
end
function actions.refresh_preset_files()
    if preset_view.available then refresh_requested=true;preset_pending=true end
end
function actions.export_slot(index)
    if slots[index] then export_request=slots[index];preset_pending=true end
end
function actions.import_file(index,file)
    if preset_view.available and type(index)=="number" and index%1==0
        and index>=1 and index<=settings.preset_slots and preset_files.path(file) then
        import_request={index=index,file=file};preset_pending=true
    end
end
function actions.save_slot(index,name)
    if index<1 or index>settings.preset_slots then return end
    local candidate=settings.sanitize_slots(slots)
    candidate[index]={name=settings.clean_name(name),settings=settings.preset_snapshot(cfg)}
    if write_slots(candidate) then status.notice="Saved "..candidate[index].name..".";status.notice_error=false end
end
function actions.load_slot(index)
    if not slots[index] then return end
    settings.apply_preset(cfg,slots[index].settings);changed()
    status.notice=slots[index].name.." applied."
    status.notice_error=false
end
function actions.delete_slot(index)
    if not slots[index] then return end
    local candidate=settings.sanitize_slots(slots);candidate[index]=nil
    if write_slots(candidate) then status.notice="Preset slot cleared.";status.notice_error=false end
end

local catalog_entries, last_observation, last_writes, last_restores, last_error
local grading = "Press Read active LUT to see which game LUTs are in use."
view.diagnostic = grading
function view.rewrite_status() return ready and lut.rewrite_status() or "" end

re.on_frame(function()
    if not running and not (configure or refresh or checks or diagnose or preset_pending or settings_save.pending()
        or catalog.pending() or not catalog_entries or ready and (lut.error~=last_error or lut.observation~=last_observation
            or lut.restores~=last_restores or lut.writes~=last_writes)) then return end
    if preset_pending then process_preset_files() end
    local scanning = refresh
    if refresh then
        refresh = false
        local ok, entries, indexed = pcall(custom.scan)
        view.library_unsupported = not ok and entries == custom.update_message
        if view.library_unsupported then
            view.library_error = custom.update_message
        elseif ok then
            view.entries, view.indexed, view.scanned, view.library_error = entries, indexed, true, nil
            selection_changed = true
        else
            view.library_error = "Could not read the custom LUT folder. Press Refresh custom LUTs to retry."
        end
    end
    if selection_changed then
        selection_changed = false
        checks = custom.pending_checks(cfg, view.indexed)
    end
    -- Keep file reads off the scan frame. Never delay turning replacement off.
    if checks and not scanning then
        custom.check(checks[checks.next])
        checks.next = checks.next + 1
        if checks.next > #checks then checks = nil end
    end
    if not ready then configure,diagnose=false,false end
    if configure and not (checks and cfg.enabled and cfg.lut_enabled) then
        configure = false
        local ok, err = pcall(lut.configure, cfg, view.indexed, custom.check)
        if not ok then
            lut.error = tostring(err)
            lut.stop()
        end
    end
    if diagnose then
        diagnose = false
        if ready then lut.request_observation(); running=true end
    end
    if ready and lut.restoration_failed then running=true end
    if ready and (lut.observation ~= last_observation or lut.writes ~= last_writes
        or lut.restores ~= last_restores or lut.error ~= last_error) then
        if lut.error then fail("LUT replacement",lut.error) end
        if lut.observation ~= last_observation then
            local sample = lut.observation
            if sample then
                grading = ("Game LUTs at last read\nBase slot 0: %s\nBase slot 1: %s\nBase blend: %s\nSlot 2: %s\nSlot 2 weight: %s\nAdditional color cube elements: %s"):format(
                    sample.path0 or "Unavailable", sample.path1 or "Unavailable", sample.weight or "Unavailable",
                    sample.path2 or "Unavailable", sample.extra or "Unavailable", sample.elements or "Unavailable")
            elseif sample == false then
                grading = "The active camera has no enabled color grading to read."
            end
        end
        last_observation, last_writes, last_restores, last_error = lut.observation, lut.writes, lut.restores, lut.error
        view.diagnostic = ("%s\nApplied %d   Restored %d%s"):format(grading, last_writes, last_restores,
            last_error and "\n" .. last_error or "")
    end
    local entries = catalog.entries()
    if entries ~= catalog_entries then
        catalog_entries, view.catalog = entries, entries
        local lines = {}
        for path in pairs(catalog.paths) do lines[#lines+1] = path end
        table.sort(lines)
        view.history = #lines > 0 and table.concat(lines, "\n") or "No LUT paths observed."
    end
    settings_save.tick()
    if catalog.pending() and catalog_interval.due() then catalog.save() end
end)

local function save()
    if preset_pending then process_preset_files() end
    settings_save.flush()
    catalog.save()
end

re.on_pre_application_entry("BeginRendering", render)
function view.read_display() run("Read display mode",display.refresh_status) end
function view.read_bloom() run("Read bloom",render_properties.refresh_status) end
re.on_draw_ui(function()
    view.slots = slots
    view.catalog_error = catalog.error
    view.catalog_full = catalog.full and catalog.error == catalog.full_message
    menu.draw(cfg, view, actions)
end)
re.on_config_save(save)
re.on_script_reset(function()
    if ready and not lut.stop() then
        cfg.lut_enabled = false
        settings_save.mark()
        log.error("[Wilds Rehydrated] Could not restore the game's LUTs. Restart the game.")
    end
    run("Restore exposure offset",exposure.reset)
    run("Restore display",display.reset)
    run("Restore render properties",render_properties.reset)
    run("Restore visibility",visibility.reset)
    run("Restore shadows",shadows.reset)
    run("Restore materials",materials.reset)
    save()
    if settings_save.pending() then log.error("[Wilds Rehydrated] Could not save settings for script reload.") end
end)
