-- Effect bindings -----------------------------------------------------------
return function(cfg,status,fail,effective,recovered)
    recovered=recovered or function() end
    effective=effective or cfg
    local finite=require("WildsRehydrated/settings").finite
    local api={}
    local function td(name) return sdk.find_type_definition(name) end
    local function method(t,name) return t and t:get_method(name) end
    local function same(a,b)
        if type(a)=="number" and type(b)=="number" then
            return math.abs(a-b)<=0.000001*math.max(0.000001,math.abs(a),math.abs(b))
        end
        return a==b
    end
    local retry=false
    local function guarded(key,fn,...)
        local ok,err=pcall(fn,...)
        if ok then recovered(key) else retry=true;fail(key,err) end
        return ok
    end
    local camera_object=method(td("via.Component"),"get_GameObject()")
    local get_component=method(td("via.GameObject"),"getComponent(System.Type)")
    local types={bloom=td("via.render.SoftBloom"),height_fog=td("via.render.Fog"),render=td("via.render.RenderConfig")}
    types.film=td("via.render.LDRPostProcess")
    types.tone=td("via.render.ToneMapping")
    types.volumetric_fog=td("via.render.VolumetricFogControl")
    types.fog_volume=td("via.render.VolumetricFog")
    local render_get=method(td("via.render.Renderer"),"get_RenderConfig")
    local valid_component=method(td("via.Component"),"get_Valid")
    local bloom_enabled=method(types.render,"get_BloomEnable")
    local runtime,objects={},{}
    for _,group in ipairs({"tone","film","bloom","height_fog","volumetric_fog","fog_volume"}) do
        if types[group] and camera_object and get_component and valid_component then
            local ok,result=pcall(types[group].get_runtime_type,types[group])
            if ok then runtime[group]=result end
        end
    end
    local controls={
        {id="vignette",group="tone",property="Vignetting",kind="enum",mode="constant",toggle="disable_vignette",value=2},
        {id="vignette_strength",group="tone",property="VignettingBrightness",kind="number",mode="vignette",toggle="custom_vignette_strength",ratio=1},
        {id="contrast",group="tone",property="Contrast",kind="number",mode="absolute",toggle="custom_contrast",key="contrast"},
        {id="tonemapping",group="tone",property="TonemapEnable",kind="boolean",mode="disable",toggle="disable_tonemapping"},
        {id="local_exposure",group="tone",property="EnableLocalExposure",kind="boolean",mode="disable",toggle="custom_local_exposure",method="off"},
        {id="blurred_luminance",group="tone",property="LocalExposureType",kind="enum",mode="constant",toggle="custom_local_exposure",method="legacy",value=0},
        {id="local_detail",group="tone",property="DetailStrength",kind="number",mode="absolute",toggle="custom_local_exposure",method="blurred",key="local_detail"},
        {id="fxaa",group="render",property="AntiAliasing",kind="number",mode="fxaa",toggle="disable_fxaa"},
        {id="lens_distortion",group="render",property="LensDistortionSetting",kind="enum",mode="constant",toggle="disable_lens_distortion",value=2},
        {id="bloom_intensity",group="bloom",property="OutputRatio",kind="number",mode="scale",toggle="custom_bloom_intensity",key="bloom_intensity"},
        {id="bloom_threshold",group="bloom",property="Threshold",kind="number",mode="absolute",toggle="custom_bloom_threshold",key="bloom_threshold"},
        {id="volumetric_fog",group="volumetric_fog",property="Enabled",kind="boolean",mode="disable",toggle="disable_volumetric_fog"},
        {id="volumetric_fog_density",group="fog_volume",property="Density",kind="number",mode="scale",toggle="custom_volumetric_fog_density",key="volumetric_fog_density"},
        {id="volumetric_fog_brightness",group="volumetric_fog",property="AmbientLightRate",kind="number",mode="scale",toggle="custom_volumetric_fog_brightness",key="volumetric_fog_brightness"},
        {id="volumetric_fog_start_distance",group="volumetric_fog",property="NearFadeParams",kind="near",mode="absolute",toggle="custom_volumetric_fog_start_distance",key="volumetric_fog_start_distance"},
        {id="volumetric_fog_draw_distance",group="volumetric_fog",property="FogCullingDistance",kind="number",mode="scale",toggle="custom_volumetric_fog_draw_distance",key="volumetric_fog_draw_distance"},
        {id="height_fog_enabled",group="height_fog",property="Enabled",kind="boolean",mode="disable",toggle="disable_height_fog",cap="height_fog"},
        {id="height_fog_density",group="height_fog",property="Density",kind="number",mode="scale",toggle="custom_height_fog_density",key="height_fog_density"},
        {id="height_fog_opacity",group="height_fog",property="MaxOpacity",kind="number",mode="absolute",toggle="custom_height_fog_opacity",key="height_fog_opacity"},
        {id="height_fog_start_distance",group="height_fog",property="StartDistance",kind="number",mode="absolute",toggle="custom_height_fog_start_distance",key="height_fog_start_distance"},
    }
    local grain=td("via.render.LDRFilmGrain")
    local get_grain=method(types.film,"get_FilmGrain")
    local film={
        {id="grain_amount",property="BlendRate"},
        {id="grain_strength",property="NoisePower"},
        {id="color_noise",property="NoisePowerCroma"},
        {id="grain_density",property="NoiseDensity"},
        {id="grain_contrast",property="NoiseContrast"},
        {id="grain_size",property="NoiseSize",kind="integer"},
        {id="film_grain",property="Enabled",kind="boolean",mode="constant",value=true},
    }
    for _,c in ipairs(film) do
        c.group,c.toggle="film","custom_film_grain"
        c.kind,c.mode=c.kind or "number",c.mode or "absolute"
        if c.mode=="absolute" then c.key=c.id end
        controls[#controls+1]=c
    end
    local film_ready=get_grain~=nil
    for _,c in ipairs(controls) do
        local suffix=(c.kind=="enum" and "" or "_")..c.property
        local target=types[c.group]
        if c.group=="film" then target=grain end
        c.get=method(target,"get"..suffix)
        c.set=method(target,"set"..suffix)
        c.available=c.get~=nil and c.set~=nil and
            (c.group=="render" and render_get~=nil or runtime[c.group]~=nil)
            and (c.group~="bloom" or (render_get~=nil and bloom_enabled~=nil))
        c.states={}
        c.apply_key,c.restore_key="Apply "..c.id,"Restore "..c.id
        if c.group=="film" then film_ready=film_ready and c.available
        else api[c.cap or c.id]=c.available end
    end
    api.film_grain=film_ready
    for _,c in ipairs(film) do c.available=film_ready end
    -- The controller targets LDRPostProcess, but the settings belong to
    -- its FilmGrain object. Never reuse an original across child objects.
    local film_owner,film_object
    local interval=require("WildsRehydrated/interval")
    local check_film=interval(.25)
    local function film_for(parent,force)
        if not check_film.due(force or parent~=film_owner) then return film_object end
        local child=parent and get_grain:call(parent)
        if child~=film_object then
            if child then child:add_ref() end
            film_object=child
        end
        film_owner=parent
        return child
    end
    local function valid(c,value)
        return c.kind=="boolean" and type(value)=="boolean" or c.kind~="boolean" and finite(value)
    end
    local function read(c,object)
        local value=c.get:call(object)
        local vector
        if c.kind=="near" then vector=value;value=value.x end
        if not valid(c,value) then error(c.property.." getter returned an invalid value") end
        return value,vector
    end
    local managed=require("WildsRehydrated/managed")
    local function write(c,object,value,pair)
        if not valid(c,value) then error("Invalid target for "..c.property) end
        if c.kind=="number" and c.mode~="fxaa" then value=value+0.0 end
        if c.kind=="near" then
            -- Preserve the current falloff in the second coordinate.
            pair.x=value+0.0
            if c.source_field then managed.set_field(object,c.source_field,pair)
            else c.set:call(object,pair) end
        elseif c.source_field then managed.set_field(object,c.source_field,value)
        else c.set:call(object,value) end
        local actual=read(c,object)
        if not same(actual,value) then error(c.property.." readback mismatch") end
        return actual
    end
    local function restore(c,object,state)
        if not state.fresh and (c.group=="render" or valid_component:call(state.parent or object)) then
            local current,pair=read(c,object)
            if same(current,state.last) and not same(current,state.before) then write(c,object,state.before,pair) end
        end
        c.states[object]=nil
    end
    local function active(c)
        local values=(c.group=="bloom" or c.group=="height_fog" or c.group=="fog_volume" or c.group=="volumetric_fog") and effective or cfg
        if not cfg.enabled or not values[c.toggle] then return false end
        if (c.group=="volumetric_fog" or c.group=="fog_volume") and c.mode~="disable"
            and effective.disable_volumetric_fog and api.volumetric_fog then return false end
        if c.mode=="vignette" and cfg.disable_vignette and api.vignette then return false end
        if c.group=="bloom" and status.bloom_on~=true then return false end
        if c.group=="height_fog" and c.mode~="disable" and effective.disable_height_fog and api.height_fog then return false end
        if c.method and c.method~=cfg.local_exposure_method then return false end
        if c.id=="contrast" and cfg.disable_tonemapping and api.tonemapping then return false end
        return true
    end
    function api.refresh_status()
        status.bloom_on=nil
        if render_get and bloom_enabled then
            local render=render_get:call(nil)
            if render then status.bloom_on=bloom_enabled:call(render) end
        end
    end
    local function desired(c,before)
        if c.mode=="vignette" then
            return 1-math.min(2.0,math.max(0,(1-before)*c.ratio))
        end
        if c.mode=="scale" then
            local value=before*effective[c.key]
            -- The renderer caps the absolute distance even when the scene
            -- supplies a longer base for the same multiplier.
            if c.id=="volumetric_fog_draw_distance" then return math.min(value,9986.5) end
            return value
        end
        if c.mode=="absolute" then return (c.group=="tone" and cfg or effective)[c.key] end
        if c.mode=="constant" then return c.value end
        return false
    end
    local function apply_control(c,object)
        local current,pair=read(c,object)
        local state=c.states[object]
        local before=current
        if state and not state.fresh and same(current,state.last) then before=state.before end
        local value=false
        -- Only split the combined mode. Never turn temporal AA on for other modes.
        if c.mode=="fxaa" then
            if before~=2 then c.states[object]=nil;return end
            value=1
        else value=desired(c,before) end
        if same(current,value) then
            if state then
                if same(before,value) then c.states[object]=nil else state.fresh=false end
            end
            c.actual=current
            return
        end
        if not state then state={};c.states[object]=state end
        if c.group=="film" then state.parent=film_owner end
        state.before,state.last,state.fresh=before,value,false
        local ok,actual=pcall(write,c,object,value,pair)
        if not ok then
            if same(read(c,object),current) then state.last=current end
            error(actual)
        end
        c.actual=actual
    end
    local camera,go,checked
    local epoch_mask=0x0fffffff
    local cached,epoch={},{}
    local function set_component(group,object)
        if cached[group]~=object then
            cached[group]=object
            epoch[group]=((epoch[group] or 0)+1) & epoch_mask
        end
    end
    local function discover(group)
        if group=="render" then return render_get:call(nil) end
        if not checked then
            checked=true
            local current=sdk.get_primary_camera()
            if camera~=current then
                set_component("tone",nil)
                set_component("film",nil)
                set_component("bloom",nil)
                set_component("height_fog",nil)
                set_component("volumetric_fog",nil)
                camera=current
            end
        end
        local previous=cached[group]
        if previous then
            if valid_component:call(previous) then return previous end
            set_component(group,nil)
        end
        if not go then
            if camera and valid_component:call(camera) then go=camera_object:call(camera) end
        end
        if go then
            local object=get_component:call(go,runtime[group])
            if object and valid_component:call(object) then set_component(group,object);return object end
        end
    end
    -- Menu reads must not reuse a component from the previous camera.
    local scene_controls={}
    for _,c in ipairs(controls) do
        if c.key and c.mode=="absolute" and c.group~="film" then scene_controls[c.key]=c end
    end
    function api.original(key)
        local c=scene_controls[key]
        if not c or not c.available then return end
        local cam=sdk.get_primary_camera()
        if not cam or not valid_component:call(cam) then return end
        local owner=camera_object:call(cam)
        local obj=owner and get_component:call(owner,runtime[c.group])
        if not obj or not valid_component:call(obj) then return end
        local value=read(c,obj)
        local state=c.states[obj]
        if state and not state.fresh and same(value,state.last) then return state.before end
        return value
    end
    -- Controllers can be silent for an entire scene. Apply edits immediately
    -- to live components, and intercept later controller refreshes at the source.
    local defer=require("WildsRehydrated/hooks")
    local check_options=interval(.25)
    local dirty,graphics=true,false
    local needs_inventory=false
    local current=method(td("via.SceneManager"),"get_CurrentScene")
    local find=method(td("via.Scene"),"findComponents(System.Type)")
    local kind=method(types.fog_volume,"get_VolumeType")
    local enabled=method(types.fog_volume,"get_Enabled")
    local live={}
    local scanning=false
    local function inventory()
        local scene
        if current:is_static() then scene=current:call(nil)
        else scene=current:call(sdk.get_native_singleton("via.SceneManager")) end
        local array=scene and find:call(scene,runtime.fog_volume)
        needs_inventory=not array
        if not array then return end
        local found={}
        for _,o in ipairs(array:get_elements()) do
            if valid_component:call(o) and kind:call(o)==0 then found[o]=true end
        end
        live=found
    end
    local function update_density(c,wanted)
        if wanted and (needs_inventory or not scanning) then
            if not guarded("Find global fog volumes",inventory) then needs_inventory=true end
            c.dirty=true
        end
        if scanning and not wanted then live={} end
        scanning=wanted
        for o,state in pairs(c.states) do
            if live[o]==nil then guarded(c.restore_key,restore,c,o,state) end
        end
        for o in pairs(live) do
            if not valid_component:call(o) or kind:call(o)~=0 then
                live[o]=nil
                if c.states[o] then guarded(c.restore_key,restore,c,o,c.states[o]) end
            else
                local on=enabled:call(o)
                -- The sky refreshes its density outside the camera controller.
                -- Read just the enabled globals before rendering each frame.
                if on then guarded(c.apply_key,apply_control,c,o)
                elseif not on and c.states[o] then guarded(c.restore_key,restore,c,o,c.states[o]) end
                live[o]=on
            end
        end
    end
    -- A controller can leave individual fields untouched or use their current
    -- values as inputs. Restore only values that we still own. A verified
    -- handoff makes even an unchanged result a valid new baseline.
    local function handoff(c,object,state,current)
        local pair
        if current==nil then current,pair=read(c,object) end
        if same(current,state.last) and not same(current,state.before) then
            write(c,object,state.before,pair)
        end
        state.fresh=true
    end
    local function controller(group,name,prefix)
        local owner=td("ace.PostEffect."..name.."Controller")
        local param=td("ace.PostEffect."..name.."Param")
        local apply=method(owner,"applyToComponent")
        local count=owner and owner.get_field and owner:get_field("_"..prefix.."Count")
        local list=owner and owner.get_field and owner:get_field("_"..prefix.."s")
        local fog_volume=group=="fog_volume"
        local list_item
        local items={}
        local wanted=false
        local prepare_key,finish_key="Prepare "..group,"Restore source "..group
        local job
        local function undo(e)
            local p=e.param
            local value,pair=read(e,p)
            if same(value,e.last) then write(e,p,e.before,pair) end
            e.param=nil
        end
        local function record(e)
            local c,o=e.control,e.target
            if not valid_component:call(o) then return end
            if not same(read(c,o),e.last) then c.dirty=true;return end
            if same(e.before,e.last) then
                -- A game write can agree with our override and supersede it.
                c.states[o]=nil
            else
                local state=c.states[o]
                if not state then state={};c.states[o]=state end
                state.before,state.last,state.fresh=e.before,e.last,false
            end
        end
        local function finish(e)
            while e do
                local c,next_edit=e.control,e.next
                e.next=nil
                if e.param and not guarded(e.source_key,undo,e) then c.pending=e end
                if not guarded(finish_key,record,e) then c.dirty=true end
                e.target=nil
                if not e.param then c.spare=e end
                e=next_edit
            end
            job.observe()
        end
        local function prepare(args,storage)
            local ctrl=sdk.to_managed_object(args[2])
            if not ctrl then return end
            local n=count:get_data(ctrl)
            if not n or n==0 then return end
            local targets=list:get_data(ctrl)
            if not targets then return end
            if not list_item then list_item=assert(managed.get_type_definition(targets):get_method("get_Item(System.Int32)")) end
            if n>1 then
                -- A shared parameter must not change unrelated cameras or local
                -- volumes. Reconcile only the actual recipients after the call.
                for i=0,n-1 do
                    local o=list_item:call(targets,i)
                    if o and valid_component:call(o) then
                        if fog_volume and kind:call(o)==0 and live[o]==nil then live[o]=false end
                        for _,c in ipairs(items) do
                            local state=c.states[o]
                            if state and not state.fresh then guarded(c.restore_key,handoff,c,o,state) end
                            c.dirty=true
                        end
                    end
                end
                return
            end
            local o=list_item:call(targets,0)
            if not o or not valid_component:call(o) then return end
            if fog_volume then
                if kind:call(o)~=0 or not enabled:call(o) then return end
                live[o]=true
            elseif o~=cached.volumetric_fog then return end
            local p=sdk.to_managed_object(args[3])
            if not p then return end
            for _,c in ipairs(items) do
                if active(c) and not c.pending then
                    local source=c.source
                    local original,pair=read(source,p)
                    local goal=desired(c,original)
                    local edit=not same(original,goal)
                    if edit or c.states[o] then
                        -- Reuse only completed edits. A nested call owns a separate
                        -- record until its matching post-hook has returned.
                        local e=c.spare or {control=c,get=source.get,set=source.set,
                            kind=c.kind,property=c.property,source_key=source.source_key,source_field=source.source_field}
                        c.spare=nil
                        e.target,e.before,e.last,e.next=o,original,goal,storage.wilds_fog
                        storage.wilds_fog=e
                        if edit then e.param=p;write(e,p,goal,pair) end
                    end
                end
            end
        end
        local function pre(args)
            if wanted and cfg.enabled then guarded(prepare_key,prepare,args,thread.get_hook_storage()) end
        end
        local function post(ret)
            if not wanted then return ret end
            local storage=thread.get_hook_storage()
            local edits=storage.wilds_fog
            storage.wilds_fog=nil
            if edits then finish(edits) end
            return ret
        end
        job=defer(function() sdk.hook(apply,pre,post) end,function(err) fail("Install "..group,err) end)
        for _,c in ipairs(controls) do
            if c.group==group then
                local e={property=c.property,kind=c.kind,get=method(param,"get_"..c.property),
                    set=method(param,"set_"..c.property),source_key="Restore parameter "..c.id}
                -- These parameters store plain values. The native component
                -- still receives them through the game's own controller.
                local key="_"..c.property
                if param and param.get_field and param:get_field(key) then e.source_field=key end
                c.available=not not (c.available and e.get and e.set and apply and count and list and thread
                    and thread.get_hook_storage and sdk.hook and (not fog_volume or current and find and kind and enabled))
                api[c.id]=c.available
                if c.available then
                    c.source=e
                    items[#items+1]=c
                end
            end
        end
        return function(reset)
            wanted=false
            for _,c in ipairs(items) do
                if c.pending and guarded(c.source.source_key,undo,c.pending) then c.spare,c.pending=c.pending,nil end
                if not reset and active(c) then wanted=true end
            end
            job.request(wanted)
        end
    end
    local fog_hook=controller("volumetric_fog","cVolumetricFogControl","VFogControl")
    local density_hook=controller("fog_volume","cVolumetricFog","VolumetricFog")
    -- The camera can have several writers. Only the outermost call for each
    -- property may put the override back before returning to the renderer.
    local by_id,observers={},{}
    local open_calls,generation,late_calls=0,0,0
    local function recover_observers()
        -- A missing post must not suppress the next writer. A late post can
        -- still finish its own call, but cannot unwind a newer generation.
        late_calls=open_calls
        if open_calls==0 then return end
        open_calls,generation=0,generation+1
        for _,c in ipairs(controls) do
            if c.depth and c.depth>0 then c.depth,c.dirty=0,true end
        end
    end
    for _,c in ipairs(controls) do by_id[c.id]=c end
    -- Vignette ---------------------------------------------------------------
    local vignette,strength=by_id.vignette,by_id.vignette_strength
    local vignette_pair={vignette,strength}
    local master,player=td("app.CameraManager"),td("app.PlayerCameraController")
    local player_camera=master and master.get_field and master:get_field("_MasterPlCamera")
    local owner=player and player.get_field and player:get_field("_OwnerCharacter")
    local in_tent=method(td("app.HunterCharacter"),"get_IsInAllTent")
    local function bind(name,key)
        local m=assert(method(td(name),key))
        local call=m.call
        return function(...) return call(m,...) end
    end
    local has_scene,protected=pcall(require("WildsRehydrated/scene_protection"),bind,managed,status.scene_cache)
    vignette.available=vignette.available and strength.get~=nil
    strength.available=not not (strength.available and vignette.get and player_camera and owner and in_tent and has_scene)
    api.vignette,api.vignette_strength=vignette.available,strength.available
    local manager,current_camera,hunter
    local situation,origin,start,goal
    local function context()
        if protected() then return "cinematic" end
        local m=status.scene_cache and status.scene_cache.camera_manager or sdk.get_managed_singleton("app.CameraManager")
        if m~=manager then
            if m then m:add_ref() end
            manager=m
        end
        local cam=m and player_camera:get_data(m)
        if cam~=current_camera then
            if cam then cam:add_ref() end
            current_camera=cam
        end
        local h=cam and owner:get_data(cam)
        if h~=hunter then
            if h then h:add_ref() end
            hunter=h
        end
        if not h then return "unknown" end
        return in_tent:call(h) and "tent" or "global"
    end
    local function proportion(where)
        local mode
        if where=="tent" then mode=cfg.vignette_strength_tent_mode
        elseif where=="cinematic" then mode=cfg.vignette_strength_cinematic_mode end
        if mode==1 or where=="unknown" then return 1 end
        if mode==2 then
            if where=="tent" then return cfg.vignette_strength_tent/.70 end
            return cfg.vignette_strength_cinematic/.45
        end
        return cfg.vignette_strength_global_enabled and cfg.vignette_strength_global/.30 or 1
    end
    local labels={global="Global",tent="Tent",cinematic="Title screen and cutscenes",unknown="Unknown"}
    local function ramp()
        local value=goal
        if start then
            local t=2*(os.clock()-start)
            if t>=0 and t<1 then value=origin+(goal-origin)*t else start=nil end
        end
        if strength.ratio~=value then strength.ratio=value;strength.dirty=true end
    end
    local function update_ratio()
        local where=context()
        status.vignette_situation=labels[where]
        local to=proportion(where)
        if where~=situation then
            -- Only scene changes ramp. Direct edits should follow the slider.
            start=situation and os.clock()
            origin=strength.ratio
            situation,goal=where,to
        elseif to~=goal then start,goal=nil,to end
        ramp()
    end
    local watched,expected_kind,expected_brightness
    local function check_vignette(o)
        local k,b=read(vignette,o),read(strength,o)
        if watched~=o then
            watched,expected_kind,expected_brightness=o,k,b
            status.vignette_conflict=k==0 or b==0
        elseif k~=expected_kind or not same(b,expected_brightness) then
            status.vignette_conflict=true
        end
        if status.vignette_conflict then
            -- Free camera can change the other property too. Return any
            -- untouched override and leave the pair to the external writer.
            for _,c in ipairs(vignette_pair) do
                local state=c.states[o]
                if state then guarded(c.restore_key,restore,c,o,state) end
            end
        end
        return k,b
    end
    local function remember_vignette(o,c)
        watched=o
        if c==vignette then expected_kind=c.actual else expected_kind=read(vignette,o) end
        if c==strength then expected_brightness=c.actual else expected_brightness=read(strength,o) end
    end
    local check_camera=interval(.25)
    local watched_epoch,controller_checked
    local function monitor(force)
        local o=discover("tone")
        objects.tone=o or false
        if not o then watched,status.vignette_situation=nil,nil;return end
        local changed=force or watched~=o or watched_epoch~=epoch.tone
        if check_camera.due(changed) then
            watched_epoch=epoch.tone
            if changed or not controller_checked then check_vignette(o) end
            if strength.on and not status.vignette_conflict then update_ratio() end
        elseif start and not status.vignette_conflict then ramp() end
        controller_checked=false
    end

    -- With one destination the vignette controller copies its parameter
    -- directly. Change only the selected field for the duration of the call.
    -- Other destinations must receive the game's original parameter.
    local param_type=td("ace.PostEffect.cVignetteParam")
    for _,c in ipairs(vignette_pair) do
        c.field_name="_"..c.property
        c.field=param_type and param_type.get_field and param_type:get_field(c.field_name)
    end
    local edit={}
    -- Keep the last wrappers alive while active. A pinned argument can be
    -- reused only when the hook receives its exact address again. The list
    -- and its contents still come from the controller on every call.
    local held_param,held_ctrl,held_list,vignette_job
    local ctrl_address,param_address
    local function retain(value)
        if value.add_ref then value:add_ref() end
        return value,sdk.to_ptr and sdk.to_ptr(value)
    end
    local verified_field
    local function set_source(c,p,value,verified)
        if c==strength then value=value+0.0 end
        managed.set_field(p,c.field_name,value)
        -- Check both writes on first use. Later calls still check ownership
        -- before restoring the parameter and verify the actual destination.
        if not verified and not same(c.field:get_data(p),value) then
            error(c.property.." parameter readback mismatch")
        end
    end
    local function undo_source(e)
        if e.modified and same(e.c.field:get_data(e.param),e.goal) then
            set_source(e.c,e.param,e.base,e.verified)
            if e.prepared and e.param==held_param then verified_field=e.c end
        end
        e.param=nil
    end
    local function prepare_source(c,args,token)
        if not c.field or not args[3] or edit.param then return end
        local p=args[3]==param_address and held_param or sdk.to_managed_object(args[3])
        local base=p and c.field:get_data(p)
        if not valid(c,base) then return end
        if p~=held_param then
            held_param,param_address=retain(p)
            verified_field=nil
        end
        local value=desired(c,base)
        if not valid(c,value) then return end
        edit.c,edit.token,edit.param=c,token,p
        edit.base,edit.goal,edit.modified=base,value,not same(value,base)
        edit.verified,edit.prepared=verified_field==c,false
        if edit.modified and not guarded("Set vignette parameter",set_source,c,p,value,edit.verified) then
            guarded("Restore vignette parameter",undo_source,edit)
            return
        end
        edit.prepared=true
        return edit
    end
    local function confirm_source(e,o)
        local c=e.c
        local actual=read(c,o)
        if not same(actual,e.goal) then
            -- A writer that skipped or changed the value needs the normal
            -- component path. Keep the last original if it skipped the write.
            apply_control(c,o)
            return
        end
        c.actual=actual
        local state=c.states[o]
        if e.modified then
            if not state then state=c.spare or {};c.spare=nil;c.states[o]=state end
            state.before,state.last,state.fresh=e.base,actual,false
        elseif state then c.states[o],c.spare=nil,state end
    end

    local function observe(name,prefix,...)
        local owner=td("ace.PostEffect.c"..name.."Controller")
        local apply=method(owner,"applyToComponent")
        local count=owner and owner.get_field and owner:get_field("_"..prefix.."Count")
        local plural=prefix=="LDRPostProcess" and "LDRPostProcesses" or prefix.."s"
        local list=owner and owner.get_field and owner:get_field("_"..plural)
        local items={...}
        assert(#items<=7,"Too many properties for the controller mask")
        for i,id in ipairs(items) do items[i]=by_id[id] end
        local group=items[1].group
        local job,item,wanted
        local key="Observe "..name
        local function incoming(args)
            local target=cached[group]
            if not target or name=="Vignette" and status.vignette_conflict then return end
            local ctrl=name=="Vignette" and args[2]==ctrl_address and held_ctrl or sdk.to_managed_object(args[2])
            local n=ctrl and count:get_data(ctrl)
            if not n or n==0 then return end
            local objects=list:get_data(ctrl)
            if not objects then return end
            if not item then item=assert(managed.get_type_definition(objects):get_method("get_Item(System.Int32)")) end
            for i=0,n-1 do
                if item:call(objects,i)==target then
                    if not valid_component:call(target) then return end
                    local k,b
                    if name=="Vignette" and (vignette.depth or 0)==0 and (strength.depth or 0)==0 then
                        if held_ctrl~=ctrl then held_ctrl,ctrl_address=retain(ctrl) end
                        if held_list~=objects then held_list=retain(objects) end
                        k,b=check_vignette(target)
                        controller_checked=true
                        if status.vignette_conflict then return end
                    end
                    -- The low byte selects controls, followed by the component epoch and
                    -- the nesting generation, 28 bits each.
                    if group=="film" then
                        target=film_for(target,true)
                        if not target then return end
                    end
                    local storage=thread.get_hook_storage()
                    local token=(generation << 36) | (epoch[group] << 8)
                    if k and n==1 then
                        local c=vignette.on and vignette or strength
                        local e=prepare_source(c,args,token | (c==vignette and 2 or 4))
                        if e then
                            storage.wilds_observer=e
                            open_calls=open_calls+1
                            c.depth=1
                            return
                        end
                    end
                    open_calls=open_calls+1
                    local mask=0
                    for index,c in ipairs(items) do
                        if c.on then
                            mask=mask | (1 << index)
                            c.depth=(c.depth or 0)+1
                            local state=c.states[target]
                            if state and not state.fresh then
                                guarded(c.restore_key,handoff,c,target,state,c==vignette and k or b)
                            end
                        end
                    end
                    storage.wilds_observer=token | mask
                    return
                end
            end
        end
        local function pre(args)
            if wanted and cfg.enabled then guarded(key,incoming,args) end
        end
        local function finish(token)
            local e
            if type(token)=="table" then
                e,token=token,token.token
                if e.param then guarded("Restore vignette parameter",undo_source,e) end
            end
            local mask,started=token & 0xff,token >> 36
            -- Unwind exactly what this call entered, even if a toggle changed.
            if started==(generation & epoch_mask) then
                open_calls=open_calls-1
                for index,c in ipairs(items) do
                    if mask & (1 << index)~=0 then c.depth=c.depth-1 end
                end
            elseif started==((generation-1) & epoch_mask) and late_calls>0 then
                late_calls=late_calls-1
            end
            local target=cached[group]
            if ((token >> 8) & epoch_mask)~=epoch[group] or not target or not wanted
                or not cfg.enabled or name~="Vignette" and not valid_component:call(target) then return end
            if name=="Vignette" and status.vignette_conflict then return end
            if group=="film" then
                target=film_for(target,true)
                if not target then return end
            end
            for index,c in ipairs(items) do
                if mask & (1 << index)~=0 and c.on and c.depth==0 then
                    local ok
                    if e then ok=guarded(c.apply_key,confirm_source,e,target)
                    else ok=guarded(c.apply_key,apply_control,c,target) end
                    if name=="Vignette" and ok then
                        remember_vignette(target,c)
                        c.dirty=false
                    end
                end
            end
            job.observe()
        end
        local function post(ret)
            if open_calls==0 and late_calls==0 then return ret end
            local storage=thread.get_hook_storage()
            local token=storage.wilds_observer
            if token then
                storage.wilds_observer=nil
                guarded(key,finish,token)
            end
            return ret
        end
        if apply and count and list and sdk.hook and thread and thread.get_hook_storage then
            job=defer(function() sdk.hook(apply,pre,post) end,function(err) fail(key,err) end)
            if name=="Vignette" then vignette_job=job end
        end
        observers[#observers+1]=function()
            wanted=false
            for _,c in ipairs(items) do
                if c.on then
                    wanted=true
                    if not job or job.info.state=="failed" then c.poll=true end
                end
            end
            if job then job.request(wanted) end
        end
    end
    observe("Vignette","ToneMapping","vignette","vignette_strength")
    observe("FilmGrain","LDRPostProcess","grain_amount","grain_strength","color_noise",
        "grain_density","grain_contrast","grain_size","film_grain")
    observe("Tonemap","ToneMapping","contrast","tonemapping")
    observe("ToneMapping","ToneMapping","contrast","local_exposure")
    observe("LocalExposure","ToneMapping","local_exposure")
    observe("SoftBloom","SoftBloom","bloom_intensity","bloom_threshold")
    observe("Fog","Fog","height_fog_enabled","height_fog_density","height_fog_opacity","height_fog_start_distance")

    local graphics_method=method(td("app.GraphicsManager"),"setGraphicsSettingInGame(ace.cGraphicsSetting)")
    local register=method(td("ace.PostEffect.cVolumetricFogController"),"registerComponent(via.GameObject)")
    local loaded=method(td("app.EnvironmentManager"),"evSceneLoadEnd()")
    local graphics_job,volume_job,scene_job
    -- The sky belongs to the scene and never registers with the camera.
    -- Coalesce notifications and fetch the inventory from the render update.
    if loaded and sdk.hook and runtime.fog_volume then
        scene_job=defer(function()
            sdk.hook(loaded,function()
                if not scanning then return end
                needs_inventory=true
                scene_job.observe()
            end,nil)
        end,function(err) fail("Observe fog scene loads",err) end)
    end
    if graphics_method and sdk.hook then
        graphics_job=defer(function()
            sdk.hook(graphics_method,nil,function(ret)
                if graphics or film[1].on then graphics_job.observe();dirty=true end
                return ret
            end)
        end,function(err) fail("Observe graphics settings",err) end)
    end
    if register and sdk.hook and runtime.fog_volume then
        local function add(args)
            local go=sdk.to_managed_object(args[3])
            local o=go and get_component:call(go,runtime.fog_volume)
            if o and valid_component:call(o) and kind:call(o)==0 and live[o]==nil then live[o]=false end
            volume_job.observe()
        end
        volume_job=defer(function()
            sdk.hook(register,function(args)
                if scanning then guarded("Register fog volume",add,args) end
            end,nil)
        end,function(err) fail("Observe fog volumes",err) end)
    end
    local working=false
    local function configure(reset)
        local bloom=not reset and cfg.enabled and (effective.custom_bloom_intensity or effective.custom_bloom_threshold)
        graphics=not reset and cfg.enabled and (bloom or cfg.disable_fxaa or cfg.disable_lens_distortion)
        if bloom then guarded("Read bloom",api.refresh_status) end
        working=graphics
        for _,c in ipairs(controls) do
            c.on=not reset and c.available and active(c)
            if c.on then working=true end
        end
        if graphics_job then graphics_job.request(graphics or film[1].on) end
        for _,request in ipairs(observers) do request() end
        if volume_job then volume_job.request(by_id.volumetric_fog_density.on) end
        if scene_job then scene_job.request(by_id.volumetric_fog_density.on) end
        fog_hook(reset)
        density_hook(reset)
    end
    local function update(reset)
        if open_calls>0 or late_calls>0 then recover_observers() end
        local refresh=reset or dirty or retry
        local options=not reset and graphics and check_options.due(refresh)
        dirty,retry=false,false
        if edit.param then
            -- Never reuse the record of an interrupted call. A late post
            -- still has its original token in thread storage.
            if guarded("Restore vignette parameter",undo_source,edit) then edit={} end
        end
        if refresh or options then configure(reset) end
        checked,go=false,nil
        objects.tone,objects.bloom,objects.height_fog,objects.render,objects.volumetric_fog=nil,nil,nil,nil,nil
        objects.film=nil
        if not film[1].on then film_owner,film_object=nil,nil end
        local watching=vignette.on or strength.on
        -- A game write between requesting the hook and its installation
        -- must not look like a second camera writer.
        local waiting=watching and vignette_job and vignette_job.info.state=="queued"
        local track=watching and refresh
        if not strength.on then
            manager,current_camera,hunter,situation,start=nil,nil,nil,nil,nil
            status.vignette_situation=nil
        end
        if watching and not waiting then
            if not guarded("Read vignette",monitor,refresh) then status.vignette_conflict=true end
        else
            watched,status.vignette_conflict=nil,nil
            held_param,held_ctrl,held_list=nil,nil,nil
            ctrl_address,param_address,verified_field=nil,nil,nil
        end
        for _,c in ipairs(controls) do
            if c.group=="fog_volume" then
                if c.on or scanning or next(c.states) then
                    c.dirty=c.dirty or refresh
                    update_density(c,c.on)
                    c.dirty=false
                end
            elseif c.on or next(c.states) then
                local object
                if c.on and not (waiting and (c==vignette or c==strength)) then
                    if c.group=="render" and not refresh and not options then objects.render=c.object end
                    if objects[c.group]==nil then
                        local ok,value=pcall(discover,c.group)
                        if ok and c.group=="film" then ok,value=pcall(film_for,value,refresh) end
                        if not ok then retry=true;fail(c.apply_key,value) end
                        objects[c.group]=ok and value or false
                    end
                    object=objects[c.group]
                end
                if refresh or c.poll or c.dirty or c.object~=object
                    or options and (c.group=="render" or c.group=="bloom") then
                    for old,state in pairs(c.states) do
                        if old~=object then guarded(c.restore_key,restore,c,old,state) end
                    end
                    if object and not ((c==vignette or c==strength) and status.vignette_conflict) then
                        if guarded(c.apply_key,apply_control,c,object) and (c==strength or c==vignette) then
                            track=c
                        end
                    end
                    c.object,c.dirty=object,false
                end
            else c.object=nil end
        end
        if track and not waiting and objects.tone and not status.vignette_conflict then
            guarded("Track vignette",remember_vignette,objects.tone,track)
        end
    end
    local keys={enabled=true,local_exposure_method=true,vignette_strength_global_enabled=true,
        vignette_strength_global=true,vignette_strength_tent_mode=true,vignette_strength_tent=true,
        vignette_strength_cinematic_mode=true,vignette_strength_cinematic=true}
    for _,c in ipairs(controls) do
        keys[c.toggle]=true
        if c.key then keys[c.key]=true end
    end
    function api.changed(key)
        if not key or keys[key] then dirty=true end
    end
    function api.pending() return retry or late_calls>0 end
    function api.tick()
        if working or dirty or retry then update(false) else late_calls=0 end
    end
    function api.reset() update(true) end
    return api
end
