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
    local has_scene,protected=pcall(protect,bind,managed)
    local valid=method("via.Component","get_Valid()")
    local camera_object=method("via.Component","get_GameObject()")
    local component=method("via.GameObject","getComponent(System.Type)")
    local tone="via.render.ToneMapping"
    local td=sdk.find_type_definition(tone)
    local runtime=td and td.get_runtime_type and td:get_runtime_type()
    local ev=method(tone,"get_EV")
    local set_ev=method(tone,"set_EV")
    local controller="ace.PostEffect.cExposureController"
    local apply=method(controller,"applyToComponent(ace.PostEffect.cExposureParam)")
    local owner=sdk.find_type_definition(controller)
    local list=owner and owner:get_field("_ToneMappings")
    local size=owner and owner:get_field("_ToneMappingCount")
    local hookable=apply and size and list and valid and camera_object and component and runtime
        and thread and thread.get_hook_storage and sdk.hook
    caps.exposure=not not (hookable and ev and set_ev and has_scene)
    -- The dynamic curve replaces the source EV inside applyToComponent.
    -- Only its final value is a usable baseline for an additive offset.
    local hook,primary,item,stopping
    local component_pending={}
    local function restore(s)
        if not s.object then return end
        if valid:call(s.object) then
            if s.last and equal(ev:call(s.object),s.last) then
                set_ev:call(s.object,s.before+0.0)
                assert(equal(ev:call(s.object),s.before),"Exposure was not restored")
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
        if not caps.exposure or not effective.custom_ev or effective.ev==0 then return end
        if cfg.preserve_cinematic_exposure and protected() then return end
        return effective.ev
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
        if not effective.custom_ev then return end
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
            local base=ev:call(target)
            assert(finite(base),"Invalid scene exposure")
            state.before,state.last=base,base+s.wilds_delta
            set_ev:call(target,state.last+0.0)
            assert(equal(ev:call(target),state.last),"Exposure was not accepted")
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
        local wanted=not stopping and cfg.enabled and caps.exposure and effective.custom_ev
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

    -- SDR output ------------------------------------------------------------
    local display="via.render.DisplaySettings"
    local function static(name)
        local m=method(display,name)
        if m and m:is_static() then return m end
    end
    local function property(name)
        return {get=static("get_"..name),set=static("set_"..name)}
    end
    local hdr=static("get_HDRMode")
    local gamma,lower,upper=property("Gamma"),property("OutputLowerLimit"),property("OutputUpperLimit")
    local overlay=property("UseSDRBrightnessOptionForOverlay")
    local function supported(d) return d.get and d.set end
    caps.gamma=not not (hdr and supported(gamma) and supported(overlay))
    caps.brightness=not not (hdr and supported(lower) and supported(upper) and supported(overlay))
    function api.refresh_status()
        local v=hdr and hdr:call(nil)
        status.hdr=type(v)=="boolean" and (v and "HDR" or "SDR") or nil
        return status.hdr=="SDR"
    end
    local display_values={gamma=gamma,min_brightness=lower,max_brightness=upper}
    function api.original(key)
        local d=display_values[key]
        if not d or not d.get or not api.refresh_status() then return end
        local value=d.get:call(nil)
        if not finite(value) then return end
        if d.last~=nil and equal(value,d.last) then return d.before end
        return value
    end
    local function plan(d,active,value)
        local current=d.get:call(nil)
        assert(finite(current) or (d==overlay and type(current)=="boolean"),"Invalid display setting")
        if d.last~=nil and not equal(current,d.last) then d.before,d.last=nil,nil end
        d.current,d.target,d.active=current,current,active
        if active then d.target=value elseif d.last~=nil then d.target=d.before end
    end
    local function write(d)
        if not equal(d.current,d.target) then
            if d.last==nil then d.before=d.current end
            local previous=d.last
            d.last=d.target
            local value=d.target
            if d~=overlay then value=value+0.0 end
            local ok,err=pcall(d.set.call,d.set,nil,value)
            local read=d.get:call(nil)
            if not equal(read,d.target) then
                if equal(read,d.current) then d.last=previous end
                error(err or "Display setting was not accepted")
            end
            if not ok then error(err) end
        end
        if not d.active then d.before,d.last=nil,nil end
    end
    local function brightness(active)
        plan(lower,active,cfg.min_brightness)
        plan(upper,active,cfg.max_brightness)
        if lower.target>=upper.target then
            -- Never restore an inverted interval over a newer external value.
            if not lower.active and not upper.active then
                lower.before,lower.last,upper.before,upper.last=nil,nil,nil,nil
                return
            end
            error("Brightness interval is not ordered")
        end
        if lower.target>=upper.current then write(upper);write(lower)
        else write(lower);write(upper) end
    end
    local function update_display()
        local g=not stopping and cfg.enabled and caps.gamma and cfg.custom_gamma
        local b=not stopping and cfg.enabled and caps.brightness and cfg.custom_brightness
        if not g and not b and gamma.last==nil and lower.last==nil and upper.last==nil and overlay.last==nil then return end
        local ok,sdr=pcall(api.refresh_status)
        if ok then recovered("Read display mode") else status.hdr=nil;fail("Read display mode",sdr) end
        g,b=g and ok and sdr,b and ok and sdr
        if g or b then plan(overlay,true,true);write(overlay) end
        if g or gamma.last~=nil then plan(gamma,g,cfg.gamma);write(gamma) end
        if b or lower.last~=nil or upper.last~=nil then guarded("Display brightness",brightness,b) end
        if not g and not b and overlay.last~=nil then plan(overlay,false);write(overlay) end
    end
    function api.tick()
        guarded("Update exposure",update_exposure)
        guarded("Display gamma",update_display)
    end
    function api.reset()
        stopping=true
        api.tick()
    end
    return api
end
