local host = {}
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
host.camera = {valid = true, object = {owner = owner}}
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
re = {on_frame = function(fn) host.install_frame = fn end}
sdk = {
    find_type_definition = def,
    typeof = def,
    to_managed_object = function(value) return value end,
    get_primary_camera = function() return host.camera end,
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
method("via.render.Renderer", "get_HDRMode()", function() assert(not host.reject_hdr); return mode.hdr end)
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
        if not host.reject_set or (type(host.reject_set) == "number" and host.reject_set ~= slot) then obj.slots[slot] = texture end
    end)
end

return {
    state=host, calls=calls, mode=mode, methods=methods, stock=stock,
    overlay=overlay, day=day, night=night, other=other, custom=custom,
    entry=entry, neutral=neutral, color=color,
}
