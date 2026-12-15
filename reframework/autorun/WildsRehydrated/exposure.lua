-- Exposure offset ----------------------------------------------------------
-- Local exposure is a ToneMapping row in render_properties.lua.
local managed=require("WildsRehydrated/managed")
local defer=require("WildsRehydrated/hooks")
local protect=require("WildsRehydrated/scene_protection")
local finite=require("WildsRehydrated/settings").finite
local function method(owner,name)
    local t=sdk.find_type_definition(owner)
    return t and t:get_method(name)
end
local function bind(owner,name)
    local m=assert(method(owner,name),name)
    local call=m.call
    return function(...) return call(m,...) end
end
local function equal(a,b)
    if type(a)=="number" and type(b)=="number" then
        return math.abs(a-b)<=0.000001*math.max(1,math.abs(a),math.abs(b))
    end
    return a==b
end
return function(cfg,status,fail,effective,recovered)
    recovered=recovered or function() end
    local api={caps={}}
    local caps=api.caps
    local has_scene,protected=pcall(protect,bind,managed,status.scene_cache)
    local valid=method("via.Component","get_Valid()")
    local camera_object=method("via.Component","get_GameObject()")
    local component=method("via.GameObject","getComponent(System.Type)")
    local tone="via.render.ToneMapping"
    local td=sdk.find_type_definition(tone)
    local runtime=td and td.get_runtime_type and td:get_runtime_type()
    local exposure=method(tone,"get_EV")
    local set_exposure=method(tone,"set_EV")
    local controller="ace.PostEffect.cExposureController"
    local apply=method(controller,"applyToComponent(ace.PostEffect.cExposureParam)")
    local owner=sdk.find_type_definition(controller)
    local list=owner and owner:get_field("_ToneMappings")
    local size=owner and owner:get_field("_ToneMappingCount")
    local hookable=apply and size and list and valid and camera_object and component and runtime
        and thread and thread.get_hook_storage and sdk.hook
    caps.exposure=not not (hookable and exposure and set_exposure and has_scene)
    -- The dynamic curve replaces the source EV inside applyToComponent.
    -- Only its final value is a usable baseline for an additive offset.
    local hook,primary,item,stopping
    local component_pending={}
    local function restore(s)
        if not s.object then return end
        if valid:call(s.object) then
            if s.last and equal(exposure:call(s.object),s.last) then
                set_exposure:call(s.object,s.before+0.0)
                assert(equal(exposure:call(s.object),s.before),"Exposure was not restored")
            end
        end
        s.object,s.last=nil,nil
    end
    local function guarded(key,fn,...)
        local ok,err=pcall(fn,...)
        if ok then recovered(key) else fail(key,err) end
        return ok
    end
    local function offset()
        if not caps.exposure or not effective.custom_exposure or effective.exposure==0 then return end
        if cfg.preserve_cinematic_exposure and protected() then return end
        return effective.exposure
    end
    local function before(args,s)
        local delta=offset()
        if not delta then return end
        local c=sdk.to_managed_object(args[2])
        if size:get_data(c)~=1 then return end
        local targets=list:get_data(c)
        if not targets then return end
        if not item then item=assert(managed.get_type_definition(targets):get_method("get_Item(System.Int32)")) end
        if item:call(targets,0)~=primary then return end
        s.wilds_target=primary
        s.wilds_delta=delta
    end
    local function pre(args)
        if stopping or not cfg.enabled or not primary then return end
        if not effective.custom_exposure then return end
        local s=thread.get_hook_storage()
        guarded("Prepare exposure",before,args,s)
    end
    local function after(s)
        local target=s.wilds_target
        if not target or target~=primary or not valid:call(target) then return end
        local state=component_pending
        if state.object and state.object~=target then return end
        state.object=target
        if s.wilds_delta then
            local base=exposure:call(target)
            assert(finite(base),"Invalid scene exposure")
            state.before,state.last=base,base+s.wilds_delta
            set_exposure:call(target,state.last+0.0)
            assert(equal(exposure:call(target),state.last),"Exposure was not accepted")
        end
        hook.observe()
    end
    local function post(retval)
        if not primary then return retval end
        local s=thread.get_hook_storage()
        if s.wilds_target then guarded("Apply exposure",after,s) end
        s.wilds_target,s.wilds_delta=nil,nil
        return retval
    end
    hook=defer(function() sdk.hook(apply,pre,post) end,function(err)
        caps.exposure=false
        fail("Install exposure hook",err)
    end)
    local last_camera
    local function update_exposure()
        local wanted=not stopping and cfg.enabled and caps.exposure and effective.custom_exposure
        hook.request(wanted)
        local target
        if wanted then
            local camera=sdk.get_primary_camera()
            if camera and camera==last_camera and primary and valid:call(primary) then
                target=primary
            else
                local go=camera and valid:call(camera) and camera_object:call(camera)
                if go then target=component:call(go,runtime) end
                last_camera=camera
            end
        end
        primary=target
        local state=component_pending
        if state.object and (target~=state.object
            or (state.last and not offset())) then
            guarded("Restore exposure",restore,state)
        end
    end
    function api.pending() return component_pending.object~=nil or primary~=nil end
    function api.tick()
        if not primary and not component_pending.object and (not cfg.enabled or not effective.custom_exposure) then return end
        guarded("Update exposure",update_exposure)
    end
    function api.reset()
        stopping=true
        api.tick()
    end
    return api
end
