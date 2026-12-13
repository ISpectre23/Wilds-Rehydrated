-- Camera visibility ---------------------------------------------------------
local managed=require("WildsRehydrated/managed")
local hooks=require("WildsRehydrated/hooks")
local interval=require("WildsRehydrated/interval")
local read,write,address=managed.get_field,managed.set_field,managed.get_address
local finite=require("WildsRehydrated/settings").finite

return function(cfg,view,fail)
    local caps,errors={},{}
    local api={caps=caps}
    view.visibility_errors=errors
    local stopped=false
    local function problem(key,err)
        errors[key]=tostring(err)
        fail("Visibility "..key,err)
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
    -- Character transparency ----------------------------------------------
    -- The common start method finishes after the hunter's local-player flag
    -- is initialized. A scene search is only needed for existing actors.
    local manager="app.CameraManager"
    local valid=method("via.Component","get_Valid")
    local prefix="app.CameraOverlapTransparencyController"
    local base=prefix.."Base"
    local start=method(base,"start()")
    local controllers=runtime_type(base)
    local get_active=method(base,"get_ActiveTransparency")
    local set_active=method(base,"set_ActiveTransparency")
    local game_object=method("via.Component","get_GameObject()")
    local component=method("via.GameObject","getComponent(System.Type)")
    local enemy=runtime_type("app.EnemyCharacter")
    local supported=current and find and valid and get_active and set_active and start and controllers
        and storage and sdk.to_managed_object
    caps.hunter=not not (supported and runtime_type(prefix.."Hunter"))
    caps.hunter_self=not not (caps.hunter and field(prefix.."Hunter","_IsMaster"))
    caps.buddy=not not (supported and runtime_type(prefix.."Otomo") and runtime_type(prefix.."Porter"))
    caps.npc=not not (supported and runtime_type(prefix.."Npc"))
    caps.small_monster=not not (supported and runtime_type(prefix) and enemy and component and game_object)
    local families={[prefix.."Hunter"]=3,[prefix.."Otomo"]=4,[prefix.."Porter"]=4,[prefix.."Npc"]=8,[prefix]=16}
    local actors={}
    local mask,dirty,prune=0,false,false
    local function toggle(o,v)
        set_active:call(o,v)
        assert(get_active:call(o)==v,"The character rejected the fade setting.")
    end
    local function selected(o,bit)
        if not bit or mask&bit==0 then return false end
        if bit==3 and mask&2~=0 then return read(o,"_IsMaster")==true end
        if bit==16 then
            -- Other objects also use the unspecialized controller.
            local go=game_object:call(o)
            return go and component:call(go,enemy)~=nil
        end
        return true
    end
    local function visit_actor(o)
        if not o or not valid:call(o) then return end
        local bit=families[managed.get_type_definition(o):get_full_name()]
        if not selected(o,bit) then return end
        local on=get_active:call(o)
        assert(type(on)=="boolean","Could not read the character fade setting.")
        if not on then return end
        local id=address(o)
        if not actors[id] then
            o:add_ref()
            actors[id]={object=o,bit=bit}
        end
        toggle(o,false)
    end
    local function release_actor(id,r)
        local o=r.object
        if not valid:call(o) then actors[id]=nil;return end
        if selected(o,r.bit) then return end
        local v=get_active:call(o)
        assert(type(v)=="boolean","Could not restore the character fade setting.")
        if not v then toggle(o,true) end
        actors[id]=nil
    end
    local function update_actors()
        local failure
        for id,r in pairs(actors) do
            local ok,e=pcall(release_actor,id,r)
            if not ok then failure=e end
        end
        if mask~=0 then
            local array=list(controllers)
            if not array then return false end
            for j=0,array:get_size()-1 do
                local ok,e=pcall(visit_actor,array[j])
                if not ok then failure=e end
            end
        end
        if failure then error(failure) end
        dirty=false
    end
    local function prune_actors()
        for id,r in pairs(actors) do
            if not valid:call(r.object) then actors[id]=nil end
        end
        prune=false
    end
    local births=hooks(function(job)
        sdk.hook(start,function(args)
            if mask~=0 and not stopped and cfg.enabled and job.observe() then
                storage().controller=sdk.to_managed_object(args[2])
            end
        end,function(v)
            if mask~=0 and not stopped and cfg.enabled then
                local st=storage()
                local o=st.controller
                st.controller=nil
                if o then
                    prune=true
                    if not guarded("birth",visit_actor,o) then dirty=true end
                end
            end
            return v
        end)
    end,function(e) problem("birth_hook",e) end)
    local retry_actors=interval(.75)
    local function characters()
        local wanted=0
        if caps.hunter and active("disable_hunter_fade") then
            if not cfg.hunter_fade_self_only then wanted=1
            elseif caps.hunter_self then wanted=2 end
        end
        if caps.buddy and active("disable_buddy_fade") then wanted=wanted|4 end
        if caps.npc and active("disable_npc_fade") then wanted=wanted|8 end
        if caps.small_monster and active("disable_monster_fade") then wanted=wanted|16 end
        if wanted~=mask then
            mask,dirty=wanted,true
            retry_actors.reset()
            births.request(mask~=0)
        end
        if dirty then
            if mask==0 or (births.ready() and retry_actors.due()) then
                prune=false
                guarded("overlap",update_actors)
            end
        elseif prune then guarded("prune",prune_actors) end
    end

    -- One-frame requests --------------------------------------------------
    -- The camera consumes both requests itself. Stop sending them as soon
    -- as the corresponding option is turned off.
    local glow=method(manager,"requestDrawOffGimmickGlow()")
    local requested
    local depth=method(manager,"get_Dither()")
    caps.gather_glow=not not glow
    caps.scenery=not not (depth and field("app.mcCamSys_DitherDepth","_IsRequestedDisable"))
    local function request_scenery(cam)
        local o=depth:call(cam)
        if not o then return end
        if read(o,"_IsRequestedDisable")~=false then
            -- A request already present at the start of this frame belongs to the game.
            requested=nil
            return
        end
        if requested~=o then o:add_ref();requested=o end
        write(o,"_IsRequestedDisable",true)
        assert(read(o,"_IsRequestedDisable")==true,"The camera rejected the scenery fade request.")
    end
    local function restore_request()
        local cam=sdk.get_managed_singleton(manager)
        if cam and depth:call(cam)==requested and read(requested,"_IsRequestedDisable")==true then
            write(requested,"_IsRequestedDisable",false)
            assert(read(requested,"_IsRequestedDisable")==false,"Could not restore the scenery fade request.")
        end
        requested=nil
    end
    local function request_glow(cam) glow:call(cam) end
    local function requests()
        local scenery=caps.scenery and active("disable_scenery_fade")
        local highlight=caps.gather_glow and active("disable_gathering_glow")
        if not scenery and requested then guarded("scenery",restore_request) end
        if not scenery and not highlight then return end
        local cam=sdk.get_managed_singleton(manager)
        if not cam then return end
        if scenery then guarded("scenery",request_scenery,cam) end
        if highlight then guarded("glow",request_glow,cam) end
    end

    -- Persistent camera and light settings ---------------------------------
    local near,far="OverNear_Alpha_Near","OverNear_Alpha_Far"
    local collision="app.mcCam_ThirdPersonCollision.cSetting"
    caps.collision=not not (field(manager,"_MasterPlCamera") and field("app.PlayerCameraController","_MiniComponents")
        and field("app.PlayerCameraController.MINI_COMPONENT_HOLDER","AdjustCollision")
        and field("app.mcCam_ThirdPersonCollision","_SettingParam") and field(collision,near) and field(collision,far))
    caps.monster=caps.collision or caps.small_monster
    local function child(o,key) if o then return read(o,key) end end
    local camera,adjust,camera_manager
    local refresh=interval(.75)
    local function params()
        local current_manager=sdk.get_managed_singleton(manager)
        if current_manager~=camera_manager then
            if current_manager then current_manager:add_ref() end
            camera_manager=current_manager
        end
        local cam=child(current_manager,"_MasterPlCamera")
        if not cam then camera,adjust=nil,nil;return end
        if not camera or address(cam)~=address(camera) or not adjust then
            -- Only unpack the value type when a new camera takes over.
            local holder=read(cam,"_MiniComponents")
            local collision_adjust=holder and holder:get_field("AdjustCollision")
            if not collision_adjust then camera,adjust=nil,nil;return end
            cam:add_ref()
            collision_adjust:add_ref()
            camera,adjust=cam,collision_adjust
        end
        return read(adjust,"_SettingParam")
    end
    local function set(o,key,v)
        write(o,key,v)
        assert(read(o,key)==v,"Camera transparency write failed.")
    end
    local owner,original
    local function update_alpha(o,key,on)
        local v=read(o,key)
        assert(finite(v),"Invalid camera transparency.")
        if v~=1 then
            original[key]=nil
            if on then original[key]=v;set(o,key,1.0) end
        elseif not on and original[key] then
            set(o,key,original[key])
            original[key]=nil
        end
    end
    local function update_camera(on)
        local o=on and params()
        if owner and (not o or address(o)~=address(owner)) then
            update_alpha(owner,near,false)
            update_alpha(owner,far,false)
            owner,original=nil,nil
        end
        if o then
            if not owner then owner,original=o,{};o:add_ref() end
            update_alpha(o,near,true)
            update_alpha(o,far,true)
        end
    end
    local light="via.render.DirectionalLight"
    local lt=runtime_type(light)
    local border=method(light,"get_ShadowBlendBorder")
    local set_border=method(light,"set_ShadowBlendBorder")
    local enabled=method(light,"get_Enabled")
    caps.shadow=not not (lt and border and set_border and enabled and valid and find and current)
    local scan=interval(.75)
    local lights={}
    local generation=0
    local function change_border(o,v)
        set_border:call(o,v)
        assert(border:call(o)==v,"The light rejected the shadow blend border.")
    end
    local function visit(o)
        if not valid:call(o) or not enabled:call(o) then return end
        local id=address(o)
        local value=border:call(o)
        assert(finite(value),"Invalid shadow blend border.")
        local r=lights[id]
        if r then r.seen=generation end
        if value==0 then return end
        if not r then r={object=o,seen=generation};o:add_ref();lights[id]=r end
        r.before=value
        change_border(o,0.0)
    end
    local function release_light(id,r)
        local o=r.object
        if valid:call(o) then
            local v=border:call(o)
            assert(finite(v),"Invalid shadow blend border.")
            if v==0 then change_border(o,r.before) end
        end
        lights[id]=nil
    end
    local was_on=false
    local function update_lights(on)
        if on and not scan.due(not was_on) then return end
        was_on=on
        generation=generation+1
        if on then
            local array=list(lt)
            if array then
                for _,o in ipairs(array:get_elements()) do visit(o) end
            end
        end
        local failure
        for id,r in pairs(lights) do
            if r.seen~=generation then
                local ok,e=pcall(release_light,id,r)
                if not ok then failure=e end
            end
        end
        if failure then error(failure) end
    end

    function api.tick()
        characters()
        requests()
        local monsters=caps.collision and active("disable_monster_fade")
        if monsters then
            if refresh.due() then guarded("monster",update_camera,true) end
        elseif camera_manager or camera or owner or errors.monster then
            camera_manager,camera,adjust=nil,nil,nil
            refresh.reset()
            guarded("monster",update_camera,false)
        end
        local shadows=caps.shadow and active("disable_shadow_cascade_dithering")
        if shadows or was_on or next(lights) then guarded("shadow",update_lights,shadows)
        else scan.reset() end
    end
    function api.reset() stopped=true;api.tick() end
    return api
end
