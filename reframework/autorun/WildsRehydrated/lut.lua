local managed = require("WildsRehydrated/managed")
local scene_protection = require("WildsRehydrated/scene_protection")
local defer_hook = require("WildsRehydrated/hooks")
local interval = require("WildsRehydrated/interval")

local function bind(owner, signature)
    local definition = assert(sdk.find_type_definition(owner), owner)
    local method = assert(definition:get_method(signature), owner .. "." .. signature)
    local call = method.call
    return function(object, ...) return call(method, object, ...) end, method
end

local settings = require("WildsRehydrated/settings")

return function(catalog, scene)
    local api = {writes = 0, restores = 0, current = {}}
    assert(reframework:get_game_name() == "mhwilds", "Monster Hunter Wilds is required.")
    local _, apply_base = bind("ace.PostEffect.cBaseColorCorrectController",
        "applyToComponent(ace.PostEffect.cBaseColorCorrectParam)")
    local get_object = bind("via.Component", "get_GameObject()")
    local valid = bind("via.Component", "get_Valid()")
    local component = bind("via.GameObject", "getComponent(System.Type)")
    local ldr_type = assert(sdk.typeof("via.render.LDRPostProcess"))
    local get_color = bind("via.render.LDRPostProcess", "get_ColorCorrect()")
    local enabled = bind("via.render.LDRPostProcess", "get_Enabled()")
    local grading = bind("via.render.LDRPath", "get_Enabled()")
    local blend = bind("via.render.LDRColorCorrect", "get_ColorCubeBlendRate()")
    local element_count = bind("via.render.LDRColorCorrect", "getColorCubeElementCount()")
    local extra = bind("via.render.LDRColorCorrect", "get_ColorCube2BlendRate()")
    local get_path = bind("via.ResourceHolder", "get_ResourcePath()")
    local hdr_mode = bind("via.render.Renderer", "get_HDRMode()")
    local slots = {}
    for index = 0, 1 do
        slots[index] = {
            read = bind("via.render.LDRColorCorrect", "get_ColorCube" .. index .. "()"),
            write = bind("via.render.LDRColorCorrect", "set_ColorCube" .. index .. "(via.render.TextureResourceHolder)"),
        }
    end
    local cube2 = bind("via.render.LDRColorCorrect", "get_ColorCube2()")
    local holder_type = assert(sdk.find_type_definition("via.render.TextureResourceHolder"))
    local streaming_type = assert(sdk.find_type_definition("via.render.StreamingResourceHolder"))
    local resource_type = assert(sdk.find_type_definition("via.ResourceHolder"))
    assert(holder_type:get_size() == 24 and streaming_type:get_size() == 24 and resource_type:get_size() == 24
        and holder_type:is_a(streaming_type) and streaming_type:is_a(resource_type), "Unexpected texture holder layout.")
    local has_protection, protected_scene = pcall(scene_protection, bind, managed, scene)
    api.protection_available = has_protection
    local primary_camera = sdk.get_primary_camera
    local native_singleton = sdk.get_native_singleton
    local camera, owner, corrector, written_owner, written_color
    local resources, choices, global, replacing = {}, {}, nil, false
    local dirty, requested, stopped = true, false, false
    local protect, suspended
    local hook_job
    local checked_rewrites = 0
    local rate_started, previous_checked = os.clock(), 0
    local rate_zero = "Repeated writes/s: 0"
    local rate_text = rate_zero
    local find_owner, sample_hdr, retry = interval(0.25), interval(0.5), interval(1)

    -- Getters may return different holders for the same native texture.
    local function identity(holder)
        if not holder then return 0 end
        local pointer = managed.read_qword(holder, 16)
        assert(type(pointer) == "number" and pointer >= 0, "Invalid texture resource identity.")
        return pointer
    end

    local function forget(slot)
        slot.original, slot.original_id, slot.applied_id = nil, nil, nil
    end

    local function restore_slot(slot, color)
        if not slot.applied_id then return end
        if color and identity(slot.read(color)) == slot.applied_id then
            slot.write(color, slot.original)
            assert(identity(slot.read(color)) == slot.original_id, "The original LUT did not restore.")
            api.restores = api.restores + 1
        end
        forget(slot)
    end

    local function restore()
        if not written_owner then return end
        local color
        if valid(written_owner) and get_color(written_owner) == written_color then color = written_color end
        local ok0, err0 = pcall(restore_slot, slots[0], color)
        local ok1, err1 = pcall(restore_slot, slots[1], color)
        if not ok0 or not ok1 then error(err0 or err1, 0) end
        written_owner, written_color = nil, nil
    end

    local function clear_camera()
        camera, owner, corrector = nil, nil, nil
    end

    local function release()
        clear_camera()
        for index = 0, 1 do slots[index].choice, slots[index].seen_color = nil, nil end
        for id, item in pairs(resources) do
            item.resource:release()
            resources[id] = nil
        end
        api.hdr, api.custom_active = false, false
    end

    local function make_holder(resource)
        local holder = assert(resource:create_holder("via.render.TextureResourceHolder"), "Could not create the LUT holder.")
        holder:add_ref()
        local id = identity(holder)
        assert(id ~= 0 and id == resource:get_address(), "The texture holder does not match the loaded resource.")
        return holder, id
    end

    local function acquire(entry)
        local resource = assert(sdk.create_resource("via.render.TextureResource", entry.path),
            "The game could not load the LUT. Check Enable Loose File Loader for custom LUTs.")
        resource:add_ref()
        local ok, holder, id = pcall(make_holder, resource)
        if not ok then
            resource:release()
            error(holder, 0)
        end
        return {holder = holder, id = id, resource = resource, custom = entry.id ~= "neutral"}
    end

    local function update_camera()
        local current = primary_camera()
        if current ~= camera or (owner and not valid(owner)) then
            camera, owner, corrector = current, nil, nil
            find_owner.reset()
            dirty = true
        end
        if camera and not owner and find_owner.due(requested) and valid(camera) then
            local object = get_object(camera)
            local candidate = object and component(object, ldr_type)
            if candidate and valid(candidate) then owner = candidate end
        end
        local color = owner and get_color(owner)
        if color ~= corrector then
            corrector = color
            dirty = true
        end
    end

    local function process_slot(index, apply)
        local slot = slots[index]
        local before = slot.read(corrector)
        local before_id = identity(before)
        local owned = slot.applied_id and before_id == slot.applied_id
        if not owned and (slot.seen ~= before_id or slot.seen_color ~= corrector) then
            forget(slot)
            slot.seen, slot.seen_color = before_id, corrector
            slot.raw_path = before and get_path(before)
            slot.path = slot.raw_path and settings.lut_path(slot.raw_path)
            if replacing and slot.path then catalog.observe(slot.path, index) end
            slot.choice = choices[slot.path]
            if slot.choice == nil then slot.choice = global end
        end
        api.current[index] = slot.path
        local target = apply and slot.choice
        slot.custom = target and target.custom or false
        if owned then
            if apply and not target then restore_slot(slot, corrector) end
            return slot.raw_path
        end
        if target and before_id ~= target.id then
            -- The game can restore the same original every frame.
            -- This replacement was already verified on this corrector.
            local repeat_write = slot.applied_id == target.id and slot.original_id == before_id
            if not repeat_write then
                if before then before:add_ref() end
                slot.original, slot.original_id, slot.applied_id = before, before_id, target.id
            end
            written_owner, written_color = owner, corrector
            slot.write(corrector, target.holder)
            if repeat_write then checked_rewrites = checked_rewrites + 1
            else
                assert(identity(slot.read(corrector)) == target.id, "The custom LUT did not bind.")
                api.writes = api.writes + 1
            end
        end
        return slot.raw_path
    end

    local function read_hdr()
        local renderer = native_singleton("via.render.Renderer")
        return renderer ~= nil and hdr_mode(renderer) == true
    end

    local function update()
        if not requested and not replacing and not written_owner then return end
        local reason
        if replacing and protect then
            local ok, value = false, nil
            if has_protection then ok, value = pcall(protected_scene) end
            if ok then reason = value else reason = "Using the game's color grading outside gameplay." end
        end
        if reason then
            restore()
            api.current[0], api.current[1], api.custom_active = nil, nil, false
            if not suspended then clear_camera() end
        end
        if suspended and not reason then dirty = true end
        suspended = reason
        if replacing and sample_hdr.due() then
            local ok, hdr = pcall(read_hdr)
            api.hdr = ok and hdr == true
        end
        if reason and not requested then api.status = reason; return end

        update_camera()
        local usable = corrector and enabled(owner) == true and grading(corrector) == true
        if written_owner and (written_owner ~= owner or written_color ~= corrector or not usable) then restore() end
        if not usable then
            if requested then api.observation = false; requested = false end
            api.current[0], api.current[1], api.custom_active = nil, nil, false
            api.status = reason
            dirty = true
            return
        end
        local apply = replacing and not reason and hook_job.ready()
        if replacing and not reason and not apply and not requested then return end
        if apply and dirty or requested then
            local path0 = process_slot(0, apply)
            local path1 = process_slot(1, apply)
            api.custom_active = slots[0].custom or slots[1].custom
            if requested then
                local holder = cube2(corrector)
                api.observation = {path0 = path0, path1 = path1, path2 = holder and get_path(holder),
                    weight = blend(corrector), extra = extra(corrector), elements = element_count(corrector)}
            end
            dirty, requested = not apply, false
        end
        api.status = reason
    end

    local function changed_by_game(retval)
        hook_job.observe()
        if replacing then dirty = true end
        return retval
    end

    hook_job = defer_hook(function()
        sdk.hook(apply_base, nil, changed_by_game)
    end, function(err)
        api.error = tostring(err)
    end)

    function api.configure(cfg, indexed, validate)
        restore()
        stopped, replacing, protect, dirty = false, cfg.enabled and cfg.lut_enabled, cfg.preserve_cinematic_lut, true
        api.status, api.error, api.unavailable, api.custom_active, api.restoration_failed = nil, nil, {}, false, false
        api.current[0], api.current[1] = nil, nil
        for index = 0, 1 do slots[index].seen, slots[index].seen_color, slots[index].choice = nil, nil, nil end
        choices, global = {}, nil
        if not replacing then release(); return end

        local used = {}
        local function load(id)
            if used[id] ~= nil then return used[id] end
            local entry = id == "neutral" and settings.neutral or indexed[id]
            local valid, failure = entry ~= nil, "Custom LUT file was not found."
            if valid and id ~= "neutral" then valid, failure = validate(entry) end
            local item = resources[id]
            if valid and not item then
                local ok, result = pcall(acquire, entry)
                if ok then item, resources[id] = result, result
                else valid, failure = false, tostring(result) end
            end
            if not valid then
                if id == "neutral" then api.error = failure
                else api.unavailable[id] = failure end
                used[id] = false
                return false
            end
            used[id] = item
            return item
        end
        local function resolve(id)
            if id == "vanilla" then return false end
            local target = load(id)
            if not target and id ~= "neutral" then return load("neutral") end
            return target
        end
        global = resolve(cfg.replacement_lut)
        if cfg.use_lut_overrides then
            for path, id in pairs(cfg.lut_overrides) do choices[path] = resolve(id) end
        end
        for id, item in pairs(resources) do
            if not used[id] then item.resource:release(); resources[id] = nil end
        end
        hook_job.request(true)
        if hook_job.info.state == "failed" then api.error = hook_job.info.error end
        sample_hdr.reset()
    end

    function api.rewrite_status()
        local now = os.clock()
        local elapsed = now - rate_started
        if elapsed >= 1 then
            rate_text = ("Repeated writes/s: %.0f"):format((checked_rewrites - previous_checked) / elapsed)
            rate_started, previous_checked = now, checked_rewrites
        end
        return replacing and rate_text or rate_zero
    end

    function api.request_observation()
        requested = true
    end

    function api.pending()
        return api.restoration_failed or not stopped and (requested or replacing or written_owner ~= nil)
    end

    function api.tick()
        if stopped then
            if api.restoration_failed and retry.due() then api.stop() end
            return
        end
        local ok, err = pcall(update)
        if not ok then
            api.error = tostring(err)
            api.status = nil
            api.stop()
        end
    end

    function api.stop()
        stopped = true
        local ok, err = pcall(restore)
        api.restoration_failed = not ok
        if not ok then return false, err end
        replacing, choices, global = false, {}, nil
        api.current[0], api.current[1] = nil, nil
        return pcall(release)
    end

    return api
end
