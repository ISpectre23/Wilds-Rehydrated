-- Directional light cascade blending ---------------------------------------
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
    caps.shadow=not not (lt and border and set_border and enabled and valid and find and current and light_start and light_field and storage and sdk.to_managed_object)
    local scan=interval(.75)
    local lights={}
    local was_on,discover,changed=false,false,false
    local function change_border(o,v)
        set_border:call(o,v)
        assert(border:call(o)==v,"The light rejected the shadow blend border.")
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
        if on and enabled:call(o) then
            local v=border:call(o)
            assert(finite(v),"Invalid shadow blend border.")
            if v~=0 then
                r.before=v
                change_border(o,0.0)
            end
        else
            if r.before then
                local v=border:call(o)
                assert(finite(v),"Invalid shadow blend border.")
                if v==0 then change_border(o,r.before) end
                r.before=nil
            end
            if not on then lights[id]=nil end
        end
    end
    local function register_light(controller)
        if controller and valid:call(controller) then
            local o=read(controller,"_Light")
            if o then remember(o);changed=true else discover=true end
        end
    end
    -- The controller has resolved its directional light when start returns.
    local starts=hooks(function(job)
        sdk.hook(light_start,function(args)
            if was_on and not stopped and cfg.enabled and job.observe() then
                storage().distance=sdk.to_managed_object(args[2])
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
        if on and not scan.due(not was_on or changed) then return end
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
        if not busy and not active("disable_shadow_cascade_dithering") then return end
        local shadows=caps.shadow and active("disable_shadow_cascade_dithering")
        if shadows and not was_on and view.visibility_inventory then
            starts.request(true)
        elseif shadows or was_on or next(lights) then guarded("shadow",update_lights,shadows)
        end
        busy=shadows or was_on or next(lights)~=nil
    end
    function api.pending() return busy end
    function api.reset() stopped=true;api.tick() end
    return api
end
