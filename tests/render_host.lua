local settings=require("WildsRehydrated/settings")
local function boot(missing)
    local h={calls=0,reads={},scans=0,hooks={},control={Enabled=true,AmbientLightRate=.8,FogCullingDistance=500,NearFadeParams={x=-10,y=10}},
        global={Enabled=true,Density=.004,VolumeType=0},box={Enabled=true,Density=.3,VolumeType=2},
        height={Enabled=true,Density=.2,VolumeType=1},inactive={Enabled=false,Density=.1,VolumeType=0},
        cfg=settings.defaults(),view={},types={},errors={},writes=0,display={HDRMode=false,
        Gamma=1,OutputLowerLimit=0,OutputUpperLimit=1,UseSDRBrightnessOptionForOverlay=false},
        render={LensDistortionSetting=0,BloomEnable=true},tone={LocalExposureType=1,EV=2,AutoExposure=0,
        Contrast=.3,TonemapEnable=true},height_fog={Enabled=true,Density=.5,StartDistance=20,MaxOpacity=0},
        bloom={Threshold=10,OutputRatio=.1},stage="app.GameStateType.cIngame",event=false}
    local function held() end
    h.add_ref=held
    h._MasterPlCamera={add_ref=held,_OwnerCharacter={add_ref=held,IsInAllTent=false}}
    h.tone.Vignetting,h.tone.VignettingBrightness=4,.7
    h.film={Enabled=false,BlendRate=.5,NoisePower=.25,NoisePowerCroma=.25,NoiseSize=1,
        NoiseContrast=1,NoiseDensity=.5,RandomUVOffset=true,add_ref=held}
    h.ldr={FilmGrain=h.film}
    local function td(name)
        if name==missing then return end
        if h.types[name] then return h.types[name] end
        local t={name=name}
        h.types[name]=t
        function t:get_runtime_type() return name end
        function t:get_field(key)
            if key==missing then return end
            return {get_data=function(_,o) return o[key] end}
        end
        function t:get_method(key)
            if key==missing then return end
            return {owner=name,method=key,is_static=function() return true end,call=function(_,o,v)
                h.calls=h.calls+1
                h.reads[key]=(h.reads[key] or 0)+1
                if key=="get_CurrentScene" then return h end
                if key=="findComponents(System.Type)" then h.scans=h.scans+1;return {get_elements=function() return {h.global,h.box,h.height,h.inactive} end} end
                if key=="get_Valid" or key=="get_Valid()" then
                    assert(o.NoiseSize==nil,"Film grain is not a component")
                    o.visits=(o.visits or 0)+1
                    return not o.invalid
                end
                if key=="get_GameObject()" then return h end
                if key=="getComponent(System.Type)" then
                    if v=="via.render.VolumetricFog" then return o.volume end
                    if v=="via.render.VolumetricFogControl" then return h.control end
                    if v=="via.render.SoftBloom" then return h.bloom end
                    if v=="via.render.Fog" then return h.height_fog end
                    if v=="via.render.LDRPostProcess" then return h.ldr end
                    if v=="via.render.ToneMapping" then return h.tone end
                end
                if key=="get_CurrentGameStateType()" then return td(h.stage) end
                if key=="get_IsEventCamera()" then return h.event end
                if key=="get_RenderConfig" then return h.render end
                if key=="get_Item(System.Int32)" then return o[v] end
                local prop=key:sub(4):gsub("^_","")
                o=o or h.display
                if key:sub(1,3)=="get" then
                    if prop=="NearFadeParams" then return {x=o[prop].x,y=o[prop].y} end
                    return o[prop]
                end
                assert(key:sub(1,3)=="set",key)
                if h.reject==prop then return end
                h.writes=h.writes+1
                o[prop]=v
                if h.display.OutputLowerLimit>=h.display.OutputUpperLimit then h.inverted=true end
            end}
        end
        return t
    end
    local store={}
    function h.scope(inner)
        local parent=store
        store={}
        inner()
        assert(not store.wilds_fog)
        store=parent
    end
    thread={get_hook_storage=function() return store end}
    sdk={find_type_definition=td,get_primary_camera=function() return h.camera or h end,
        get_managed_singleton=function() return h end,to_managed_object=function(o) return o end,to_ptr=function(o) return o end,
        hook=function(m,pre,post)
            h.hooks[m.method:find("^registerComponent") and m.method or m.owner]={pre,post}
            if m.owner=="ace.PostEffect.cExposureController" then h.pre,h.post=pre,post end
        end}
    re={on_frame=function(fn)
        h.frame=fn
        if not h.delay then fn();fn() end
    end}
    local managed=require("WildsRehydrated/managed")
    managed.get_type_definition=function(v) return v end
    managed.set_field=function(o,k,v)
        local property=k:sub(2)
        if h.reject_field==k or h.reject==property then return end
        h.fields=h.fields or {}
        h.fields[k]=(h.fields[k] or 0)+1
        if k:find("^_Vignetting") then o[k]=v else o[property]=v end
    end
    local function fail(k,e) h.errors[k]=tostring(e) end
    h.properties=require("WildsRehydrated/render_properties")(h.cfg,h.view,fail)
    h.output=require("WildsRehydrated/display")(h.cfg,h.view,fail)
    h.exposure=require("WildsRehydrated/exposure")(h.cfg,h.view,fail,h.cfg)
    local list=td("list")
    list[0]=h.tone
    local c={_ToneMappingCount=1,_ToneMappings=list}
    h.ctrl=c
    function h.refresh(volume,o,p,check)
        list[0]=o
        local prefix=volume and "VolumetricFog" or "VFogControl"
        local controller={["_"..prefix.."Count"]=1,["_"..prefix.."s"]=list}
        local pair=h.hooks["ace.PostEffect.cVolumetricFog"..(volume and "" or "Control").."Controller"]
        pair[1]({[2]=controller,[3]=p})
        check(p,store.wilds_fog)
        for k,v in pairs(p) do o[k]=v end
        pair[2](0)
        assert(not store.wilds_fog)
    end
    local p={}
    local args={[2]=c,[3]=p}
    function h.run(mode,base)
        p._AutoExposure=mode or 0
        h.pre(args)
        assert(p._AutoExposure==(mode or 0))
        h.tone.AutoExposure=p._AutoExposure
        h.tone.EV=base or 2
        h.post(0)
        assert(p._AutoExposure==(mode or 0))
        assert(not store.param and not store.wilds_target)
    end
    function h.apply(name,prefix,o,values,second)
        local methods=h.hooks["ace.PostEffect.c"..name.."Controller"]
        list[0],list[1]=o,second
        local ctrl={["_"..prefix.."Count"]=second and 2 or 1,["_"..prefix.."s"]=list}
        if name=="FilmGrain" then ctrl._LDRPostProcesses=list end
        methods[1]({[2]=ctrl,[3]=values})
        for i=0,second and 1 or 0 do
            local object=name=="FilmGrain" and list[i].FilmGrain or list[i]
            for key,v in pairs(values) do object[key:gsub("^_Vignetting","Vignetting")]=v end
        end
        if methods[2] then methods[2](0) end
    end
    local previous={}
    function h.tick()
        for key,value in pairs(h.cfg) do
            if previous[key]~=value then
                h.properties.changed(key)
                h.output.changed(key)
                previous[key]=value
            end
        end
        h.exposure.tick();h.output.tick();h.properties.tick()
    end
    function h.graphics()
        h.hooks["app.GraphicsManager"][2](0)
        h.tick()
    end
    return h
end

return boot
