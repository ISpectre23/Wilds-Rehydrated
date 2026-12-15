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
    types.tone=td("via.render.ToneMapping")
    types.volumetric_fog=td("via.render.VolumetricFogControl")
    types.fog_volume=td("via.render.VolumetricFog")
    local render_get=method(td("via.render.Renderer"),"get_RenderConfig")
    local valid_component=method(td("via.Component"),"get_Valid")
    local bloom_enabled=method(types.render,"get_BloomEnable")
    local runtime,objects={},{}
    for _,group in ipairs({"tone","bloom","height_fog","volumetric_fog","fog_volume"}) do
        if types[group] and camera_object and get_component and valid_component then
            local ok,result=pcall(types[group].get_runtime_type,types[group])
            if ok then runtime[group]=result end
        end
    end
    local controls={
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
    for _,c in ipairs(controls) do
        local suffix=(c.kind=="enum" and "" or "_")..c.property
        c.get=method(types[c.group],"get"..suffix)
        c.set=method(types[c.group],"set"..suffix)
        c.available=c.get~=nil and c.set~=nil and
            (c.group=="render" and render_get~=nil or runtime[c.group]~=nil)
            and (c.group~="bloom" or (render_get~=nil and bloom_enabled~=nil))
        c.states={}
        c.apply_key,c.restore_key="Apply "..c.id,"Restore "..c.id
        api[c.cap or c.id]=c.available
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
    local function write(c,object,value,pair)
        if not valid(c,value) then error("Invalid target for "..c.property) end
        if c.kind=="number" and c.mode~="fxaa" then value=value+0.0 end
        if c.kind=="near" then
            -- Preserve the current falloff in the second coordinate.
            pair.x=value+0.0
            c.set:call(object,pair)
        else c.set:call(object,value) end
        if not same(read(c,object),value) then error(c.property.." readback mismatch") end
    end
    local function restore(c,object,state)
        if not state.fresh and (c.group=="render" or valid_component:call(object)) then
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
        if c.mode=="scale" then return before*effective[c.key] end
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
            return
        end
        if not state then state={};c.states[object]=state end
        state.before,state.last,state.fresh=before,value,false
        local ok,err=pcall(write,c,object,value,pair)
        if not ok then
            if same(read(c,object),current) then state.last=current end
            error(err)
        end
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
        if c.key and c.mode=="absolute" then scene_controls[c.key]=c end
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
    local managed=require("WildsRehydrated/managed")
    local defer=require("WildsRehydrated/hooks")
    local check_options=require("WildsRehydrated/interval")(.25)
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
    local function handoff(c,object,state)
        local current,pair=read(c,object)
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
                            kind=c.kind,property=c.property,source_key=source.source_key}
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
    local function observe(name,prefix,...)
        local owner=td("ace.PostEffect.c"..name.."Controller")
        local apply=method(owner,"applyToComponent")
        local count=owner and owner.get_field and owner:get_field("_"..prefix.."Count")
        local list=owner and owner.get_field and owner:get_field("_"..prefix.."s")
        local items={...}
        assert(#items<=7,"Too many properties for the controller mask")
        for i,id in ipairs(items) do items[i]=by_id[id] end
        local group=items[1].group
        local job,item,wanted
        local key="Observe "..name
        local function incoming(args)
            local target=cached[group]
            if not target then return end
            local ctrl=sdk.to_managed_object(args[2])
            local n=ctrl and count:get_data(ctrl)
            if not n or n==0 then return end
            local objects=list:get_data(ctrl)
            if not objects then return end
            if not item then item=assert(managed.get_type_definition(objects):get_method("get_Item(System.Int32)")) end
            for i=0,n-1 do
                if item:call(objects,i)==target then
                    if not valid_component:call(target) then return end
                    -- Keep a single integer in the call's storage. The low byte
                    -- selects controls, followed by the component epoch and
                    -- the nesting generation, 28 bits each.
                    local storage=thread.get_hook_storage()
                    local token=(generation << 36) | (epoch[group] << 8)
                    open_calls=open_calls+1
                    local mask=0
                    for index,c in ipairs(items) do
                        if c.on then
                            mask=mask | (1 << index)
                            c.depth=(c.depth or 0)+1
                            local state=c.states[target]
                            if state and not state.fresh then
                                guarded(c.restore_key,handoff,c,target,state)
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
                or not cfg.enabled or not valid_component:call(target) then return end
            for index,c in ipairs(items) do
                if mask & (1 << index)~=0 and c.on and c.depth==0 then guarded(c.apply_key,apply_control,c,target) end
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
                if graphics then graphics_job.observe();dirty=true end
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
        if graphics_job then graphics_job.request(graphics) end
        if bloom then guarded("Read bloom",api.refresh_status) end
        working=graphics
        for _,c in ipairs(controls) do
            c.on=not reset and c.available and active(c)
            if c.on then working=true end
        end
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
        if refresh or options then configure(reset) end
        checked,go=false,nil
        objects.tone,objects.bloom,objects.height_fog,objects.render,objects.volumetric_fog=nil,nil,nil,nil,nil
        for _,c in ipairs(controls) do
            if c.group=="fog_volume" then
                if c.on or scanning or next(c.states) then
                    c.dirty=c.dirty or refresh
                    update_density(c,c.on)
                    c.dirty=false
                end
            elseif c.on or next(c.states) then
                local object
                if c.on then
                    if c.group=="render" and not refresh and not options then objects.render=c.object end
                    if objects[c.group]==nil then
                        local ok,value=pcall(discover,c.group)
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
                    if object then guarded(c.apply_key,apply_control,c,object) end
                    c.object,c.dirty=object,false
                end
            else c.object=nil end
        end
    end
    local keys={enabled=true,local_exposure_method=true}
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
