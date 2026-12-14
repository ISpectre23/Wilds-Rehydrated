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
    local function guarded(key,fn,...)
        local ok,err=pcall(fn,...)
        if ok then recovered(key) else fail(key,err) end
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
        if c.kind=="near" then value=value.x end
        if not valid(c,value) then error(c.property.." getter returned an invalid value") end
        return value
    end
    local function write(c,object,value)
        if not valid(c,value) then error("Invalid target for "..c.property) end
        if c.kind=="number" and c.mode~="fxaa" then value=value+0.0 end
        if c.kind=="near" then
            -- Preserve the current falloff in the second coordinate.
            local pair=c.get:call(object)
            pair.x=value+0.0
            c.set:call(object,pair)
        else c.set:call(object,value) end
        if not same(read(c,object),value) then error(c.property.." readback mismatch") end
    end
    local function restore(c,object,state)
        if c.group=="render" or valid_component:call(object) then
            local current=read(c,object)
            if same(current,state.last) and not same(current,state.before) then write(c,object,state.before) end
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
        local current=read(c,object)
        local state=c.states[object]
        local before=current
        if state and same(current,state.last) then before=state.before end
        local value=false
        -- Only split the combined mode. Never turn temporal AA on for other modes.
        if c.mode=="fxaa" then
            if before~=2 then c.states[object]=nil;return end
            value=1
        else value=desired(c,before) end
        if same(current,value) then
            if state and not same(current,state.last) then c.states[object]=nil end
            return
        end
        if not state then state={};c.states[object]=state end
        state.before,state.last=before,value
        local ok,err=pcall(write,c,object,value)
        if not ok then
            if same(read(c,object),current) then state.last=current end
            error(err)
        end
    end
    local camera,go,checked
    local cached={}
    local function discover(group)
        if group=="render" then return render_get:call(nil) end
        if not checked then
            checked=true
            local current=sdk.get_primary_camera()
            if camera~=current then
                cached.tone,cached.bloom,cached.height_fog,cached.volumetric_fog=nil,nil,nil,nil
                camera=current
            end
        end
        local previous=cached[group]
        if previous and valid_component:call(previous) then return previous end
        if not go then
            if camera and valid_component:call(camera) then go=camera_object:call(camera) end
        end
        if go then
            local object=get_component:call(go,runtime[group])
            if object and valid_component:call(object) then cached[group]=object;return object end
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
        if state and same(value,state.last) then return state.before end
        return value
    end
    -- Controllers can be silent for an entire scene. Apply edits immediately
    -- to live components, and intercept later controller refreshes at the source.
    local managed=require("WildsRehydrated/managed")
    local defer=require("WildsRehydrated/hooks")
    local scan=require("WildsRehydrated/interval")(.75)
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
        local found={}
        if array then
            for _,o in ipairs(array:get_elements()) do
                if valid_component:call(o) and kind:call(o)==0 then found[o]=true end
            end
        end
        live=found
    end
    local function update_density(c,wanted)
        if wanted and scan.due(not scanning) then guarded("Find global fog volumes",inventory) end
        if scanning and not wanted then live={} end
        scanning=wanted
        for o,state in pairs(c.states) do
            if not live[o] then guarded(c.restore_key,restore,c,o,state) end
        end
        for o in pairs(live) do
            if not valid_component:call(o) or kind:call(o)~=0 then
                live[o]=nil
                if c.states[o] then guarded(c.restore_key,restore,c,o,c.states[o]) end
            elseif enabled:call(o) then guarded(c.apply_key,apply_control,c,o)
            elseif c.states[o] then guarded(c.restore_key,restore,c,o,c.states[o]) end
        end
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
            if same(read(e,p),e.last) then write(e,p,e.before) end
            e.param=nil
        end
        local function finish(s)
            for _,e in ipairs(s) do
                if e.param then
                    local c=e.control
                    local ok,err=pcall(undo,e)
                    if not ok then
                        c.pending=e
                        fail(e.source_key,err)
                    else recovered(e.source_key) end
                end
            end
            for _,e in ipairs(s) do
                local c=e.control
                if valid_component:call(e.target) and same(read(c,e.target),e.last) then
                    c.states[e.target]={before=e.before,last=e.last}
                end
            end
            job.observe()
        end
        local function prepare(args,storage)
            local ctrl=sdk.to_managed_object(args[2])
            if not ctrl or count:get_data(ctrl)~=1 then return end
            local targets=list:get_data(ctrl)
            if not targets then return end
            if not list_item then list_item=assert(managed.get_type_definition(targets):get_method("get_Item(System.Int32)")) end
            local o=list_item:call(targets,0)
            if not o or not valid_component:call(o) then return end
            if fog_volume then
                if not live[o] or kind:call(o)~=0 then return end
            elseif o~=cached.volumetric_fog then return end
            local p=sdk.to_managed_object(args[3])
            if not p then return end
            local edits
            for _,c in ipairs(items) do
                if active(c) and not c.pending then
                    local e=c.source
                    local original=read(e,p)
                    local goal=desired(c,original)
                    if not same(original,goal) then
                        if not edits then edits={};storage.wilds_fog=edits end
                        local change={param=p,target=o,control=c,before=original,last=goal,
                            get=e.get,set=e.set,kind=e.kind,property=e.property,source_key=e.source_key}
                        edits[#edits+1]=change
                        write(change,p,goal)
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
            if edits then guarded(finish_key,finish,edits) end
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
                if c.pending and guarded(c.source.source_key,undo,c.pending) then c.pending=nil end
                if not reset and active(c) then wanted=true end
            end
            job.request(wanted)
        end
    end
    local fog_hook=controller("volumetric_fog","cVolumetricFogControl","VFogControl")
    local density_hook=controller("fog_volume","cVolumetricFog","VolumetricFog")
    local function update(reset)
        fog_hook(reset)
        density_hook(reset)
        objects.volumetric_fog=nil
        checked,go=false,nil
        objects.tone,objects.bloom,objects.height_fog,objects.render=nil,nil,nil,nil
        if not reset and cfg.enabled and (effective.custom_bloom_intensity or effective.custom_bloom_threshold) then
            guarded("Read bloom",api.refresh_status)
        end
        for _,c in ipairs(controls) do
            if c.group=="fog_volume" then
                update_density(c,not reset and c.available and active(c))
            else
            local object
            if not reset and c.available and active(c) then
                if objects[c.group]==nil then
                    local ok,value=pcall(discover,c.group)
                    if not ok then fail(c.apply_key,value) end
                    objects[c.group]=ok and value or false
                end
                object=objects[c.group]
            end
            for old,state in pairs(c.states) do
                if old~=object then guarded(c.restore_key,restore,c,old,state) end
            end
            if object then guarded(c.apply_key,apply_control,c,object) end
            end
        end
    end
    function api.tick() update(false) end
    function api.reset() update(true) end
    return api
end
