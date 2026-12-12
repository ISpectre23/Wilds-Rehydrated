-- Settings and persistence --------------------------------------------------
local NAME = "Wilds Rehydrated"
local VERSION = "0.1.0-preview.5"
local settings = require("WildsRehydrated/settings")
local preset_files = require("WildsRehydrated/preset_files")
local persistence = require("WildsRehydrated/persistence")
local menu = require("WildsRehydrated/menu")
menu.init_title_font()
local custom = require("WildsRehydrated/custom_luts")
local catalog = require("WildsRehydrated/lut_catalog")()
local cfg = persistence.load("settings", settings.sanitize)
local ready, lut = pcall(require("WildsRehydrated/lut"), catalog)
local view = {ready = ready, entries = {}, indexed = {}, history = "No LUT paths observed."}
if ready then view.lut = lut else view.error = tostring(lut) end
local refresh, configure, diagnose = cfg.enabled and cfg.lut_enabled, true, false
local actions = {}
local status = view
local reported = {}
local function fail(key, err)
    local message = key .. ": " .. tostring(err)
    if not reported[key] then
        reported[key] = true
        log.error("[" .. NAME .. "] " .. message)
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
local slots = persistence.load("presets", settings.sanitize_slots)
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
local slot_request
local refresh_requested,export_request,import_request

local function preset_notice(message,is_error)
    status.notice=message;status.notice_error=is_error
end

local function process_preset_files()
    preset_pending=false
    if slot_request then
        local request=slot_request
        slot_request=nil
        if write_slots(request.candidate) then preset_notice(request.notice,false) end
    end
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
local function changed()
    configure = true
    settings_save.mark()
    status.notice, status.notice_error = nil, false
end

function actions.change(key,value)
    if not settings.change(cfg,key,value) then return end
    if (key=="enabled" or key=="lut_enabled") and cfg.enabled and cfg.lut_enabled then refresh=true end
    changed()
end
function actions.refresh_custom_luts()
    refresh, configure = true, true
end
function actions.diagnose()
    diagnose = true
end
function actions.refresh_preset_files()
    if preset_view.available then refresh_requested=true;preset_pending=true;refresh=true end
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
    local candidate=settings.sanitize_slots(slot_request and slot_request.candidate or slots)
    candidate[index]={name=settings.clean_name(name),settings=settings.preset_snapshot(cfg)}
    slot_request={candidate=candidate,notice="Saved "..candidate[index].name.."."}
    preset_pending=true
end
function actions.load_slot(index)
    if not slots[index] then return end
    settings.apply_preset(cfg,slots[index].settings);changed()
    refresh=cfg.enabled and cfg.lut_enabled
    status.notice=slots[index].name.." applied."
    status.notice_error=false
end
function actions.delete_slot(index)
    if not slots[index] then return end
    local candidate=settings.sanitize_slots(slot_request and slot_request.candidate or slots);candidate[index]=nil
    slot_request={candidate=candidate,notice="Preset slot cleared."}
    preset_pending=true
end

local catalog_entries, last_observation, last_writes, last_restores, last_error
local grading = "Press Read active LUT to see which game LUTs are in use."
view.diagnostic = grading
function view.rewrite_status() return ready and lut.rewrite_status() or "" end

re.on_frame(function()
    if preset_pending then process_preset_files() end
    if refresh then
        refresh = false
        local ok, entries, indexed = pcall(custom.scan)
        if ok then
            view.entries, view.indexed, view.scanned, view.library_error = entries, indexed, true, nil
        else
            view.library_error = "Could not read the custom LUT folder. Press Refresh custom LUTs to retry."
        end
    end
    if configure and ready then
        configure = false
        local ok, err = pcall(lut.configure, cfg, view.indexed, custom.check)
        if not ok then
            lut.error = tostring(err)
            lut.stop()
        end
    end
    if diagnose and ready then diagnose = false; lut.request_observation() end
    if ready and (lut.observation ~= last_observation or lut.writes ~= last_writes
        or lut.restores ~= last_restores or lut.error ~= last_error) then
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
    if catalog_interval.due() then catalog.save() end
end)

local function save()
    if preset_pending then process_preset_files() end
    settings_save.flush()
    catalog.save()
end

if ready then re.on_pre_application_entry("BeginRendering", lut.tick) end
re.on_draw_ui(function()
    view.slots = slots
    menu.draw(cfg, view, actions)
end)
re.on_config_save(save)
re.on_script_reset(function()
    if ready and not lut.stop() then
        cfg.lut_enabled = false
        settings_save.mark()
        log.error("[Wilds Rehydrated] Could not restore the game's LUTs. Restart the game.")
    end
    save()
    if settings_save.pending() then log.error("[Wilds Rehydrated] Could not save settings for script reload.") end
end)
