-- Shadow variance and cascade blending ---------------------------------------
local managed=require("WildsRehydrated/managed")
local hooks=require("WildsRehydrated/hooks")
local interval=require("WildsRehydrated/interval")
local read,address=managed.get_field,managed.get_address
local finite=require("WildsRehydrated/settings").finite

return function(cfg,view,fail)
    local caps,errors={},{}
    local api={caps=caps}
    view.shadow_errors=errors
    local stopped=false
    local function problem(key,err)
        errors[key]=tostring(err)
        fail("Shadows "..key,err)
    end
    local function guarded(key,f,...)
        local ok,err=pcall(f,...)
        if ok then errors[key]=nil else problem(key,err) end
        return ok
    end
    local function active(key) return not stopped and cfg.enabled and cfg[key] end
    local function method(t,k)
        local def=sdk.find_type_definition(t)
        return def and def:get_method(k)
    end
    local function field(t,k)
        local def=sdk.find_type_definition(t)
        return def and def:get_field(k)
    end
    local function runtime_type(t)
        if sdk.find_type_definition(t) then return sdk.typeof(t) end
    end
    local storage=thread and thread.get_hook_storage

    local current=method("via.SceneManager","get_CurrentScene")
    local find=method("via.Scene","findComponents(System.Type)")
    local function list(t)
        local scene
        if current:is_static() then scene=current:call(nil)
        else scene=current:call(sdk.get_native_singleton("via.SceneManager")) end
        return scene and find:call(scene,t)
    end
    local valid=method("via.Component","get_Valid")

    local light="via.render.DirectionalLight"
    local lt=runtime_type(light)
    local border=method(light,"get_ShadowBlendBorder")
    local set_border=method(light,"set_ShadowBlendBorder")
    local enabled=method(light,"get_Enabled")
    local light_start=method("app.ShadowDistanceController","start()")
    local light_field=field("app.ShadowDistanceController","_Light")
    local scale=method("via.render.LightRenderer","get_ShadowVarianceScale")
    local set_scale=method("via.render.LightRenderer","set_ShadowVarianceScale")
    local settings=method("app.ShadowDistanceController","applyShadowSettings()")
    caps.shadow_variance=not not (scale and set_scale)
    caps.cascade_blend=not not (lt and border and set_border and enabled and valid and find and current and light_start and light_field and storage and sdk.to_managed_object)
    local scan,variance_retry=interval(.75),interval(.75)
    local failed_scale
    local lights={}
    local was_on,discover,changed=false,false,false
    local variance={}
    local last_blend,last_scale=nil,false
    -- Keep the actual float read back from the engine for exact ownership
    -- checks. A failed readback leaves the write pending for the next tick.
    local function assign(r,get,set,o,value)
        r.pending=value
        set:call(o,value+0.0)
        local result=get:call(o)
        assert(finite(result) and math.abs(result-value)<=1e-7*math.abs(value),"Shadow value readback mismatch.")
        r.last,r.pending=result,nil
    end
    local function adjust(r,get,set,o,target,multiply)
        if not target and not r.before then return end
        local v=get:call(o)
        assert(finite(v),"Invalid shadow value.")
        if r.pending then
            if math.abs(v-r.pending)<=1e-7*math.abs(r.pending) then r.last=v end
            r.pending=nil
        end
        if v~=r.last then r.before,r.last=nil,nil end
        local base=r.before or v
        local value=target and (multiply and base*target or target) or base
        if v~=value and math.abs(v-value)>1e-7*math.abs(value) then
            r.before=base
            assign(r,get,set,o,value)
        end
        if value==base then r.before,r.last=nil,nil end
    end
    local function remember(o)
        if not o or not valid:call(o) then return end
        local id=address(o)
        if not lights[id] then
            o:add_ref()
            lights[id]={object=o}
        end
    end
    local function refresh_light(id,r,on)
        local o=r.object
        if not valid:call(o) then lights[id]=nil;return end
        adjust(r,border,set_border,o,on and enabled:call(o) and cfg.cascade_blend)
        if not on then lights[id]=nil end
    end
    local function register_light(controller)
        if controller and valid:call(controller) then
            local o=read(controller,"_Light")
            if o then remember(o);changed=true else discover=true end
        end
    end
    -- Hand the light back before a game update. Even a write equal to our
    -- override then becomes the new baseline, while a no-op preserves it.
    local function release_light(controller)
        local o=controller and valid:call(controller) and read(controller,"_Light")
        local r=o and lights[address(o)]
        if r and valid:call(o) then adjust(r,border,set_border,o,nil) end
        changed=true
    end
    local writers=hooks(function(job)
        if not settings then return end
        sdk.hook(settings,function(args)
            if stopped or not cfg.enabled or not (was_on or last_scale) then return end
            job.observe()
            if was_on then guarded("writer",release_light,sdk.to_managed_object(args[2])) end
            if variance.before then
                guarded("variance",adjust,variance,scale,set_scale,nil,nil)
                last_scale=nil
            end
        end,nil)
    end,function(e) problem("writer",e) end)
    -- The controller has resolved its directional light when start returns.
    local starts=hooks(function(job)
        sdk.hook(light_start,function(args)
            if was_on and not stopped and cfg.enabled and job.observe() then
                local controller=sdk.to_managed_object(args[2])
                storage().distance=controller
                guarded("writer",release_light,controller)
            end
        end,function(v)
            if was_on and not stopped and cfg.enabled then
                local st=storage()
                local controller=st.distance
                st.distance=nil
                if controller and not guarded("light_start",register_light,controller) then discover=true end
            end
            return v
        end)
    end,function(e) problem("light_hook",e) end)
    local function update_lights(on)
        if on and not was_on then
            starts.request(true)
            if not starts.ready() then return end
            discover=true
        end

        last_blend=on and cfg.cascade_blend
        was_on,changed=on,false
        if on and discover then
            view.visibility_inventory=true
            local array=list(lt)
            if array then
                for i=0,array:get_size()-1 do remember(array[i]) end
                discover=false
                errors.light_start=nil
            end
        end
        -- A known light can become enabled without starting again.
        local failure
        for id,r in pairs(lights) do
            local ok,e=pcall(refresh_light,id,r,on)
            if not ok then failure=e end
        end
        if failure then error(failure) end
    end

    local busy=false
    function api.tick()
        local shadows=caps.cascade_blend and active("custom_cascade_blend")
        local value=caps.shadow_variance and active("custom_shadow_variance") and cfg.shadow_variance or false
        if not busy and not shadows and not value then return end
        if (shadows or value) and writers.info.state=="idle" then writers.request(true) end
        if value~=last_scale then
            if not errors.variance or value~=failed_scale or stopped or variance_retry.due() then
                if guarded("variance",adjust,variance,scale,set_scale,nil,value,true) then
                    last_scale,failed_scale=value,nil
                else
                    last_scale,failed_scale=nil,value
                    variance_retry.due(true)
                end
            end
        end
        if shadows and not was_on and view.visibility_inventory then
            starts.request(true)
        elseif shadows or was_on or next(lights) then
            -- A skipped retry must not clear the warning or delay a new selection.
            local force=stopped or shadows~=was_on or shadows and last_blend~=cfg.cascade_blend
            if scan.due(force or changed and not errors.shadow) then
                guarded("shadow",update_lights,shadows)
            end
        end
        busy=value~=false or last_scale~=false or variance.before~=nil or shadows or was_on or next(lights)~=nil
    end
    function api.pending() return busy end
    function api.reset() stopped=true;api.tick() end
    return api
end
