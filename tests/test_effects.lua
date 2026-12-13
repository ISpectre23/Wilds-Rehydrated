local saved={}
for _,k in ipairs({"sdk","re","thread","REManagedObject"}) do saved[k]=_G[k] end
local packageNames={"WildsRehydrated/managed","WildsRehydrated/image","WildsRehydrated/atmosphere"}
local modules={}
for _,k in ipairs(packageNames) do modules[k]=package.loaded[k];package.loaded[k]=nil end
local settings=require("WildsRehydrated/settings")
local function test(name,fn) fn();print("PASS effects: "..name) end
local function boot(missing)
    local h={hooks={},control={Enabled=true,AmbientLightRate=.8,FogCullingDistance=500,NearFadeParams={x=-10,y=10}},
        global={Enabled=true,Density=.004,VolumeType=0},box={Enabled=true,Density=.3,VolumeType=2},
        height={Enabled=true,Density=.2,VolumeType=1},inactive={Enabled=false,Density=.1,VolumeType=0},
        cfg=settings.defaults(),view={},types={},errors={},writes=0,display={HDRMode=false,
        Gamma=1,OutputLowerLimit=0,OutputUpperLimit=1,UseSDRBrightnessOptionForOverlay=false},
        render={LensDistortionSetting=0,BloomEnable=true},tone={LocalExposureType=1,EV=2,AutoExposure=0,
        Contrast=.3,TonemapEnable=true},fog={Enabled=true,Density=.5,StartDistance=20,MaxOpacity=0},
        bloom={Threshold=10,OutputRatio=.1},stage="app.GameStateType.cIngame",event=false}
    local function td(name)
        if name==missing then return end
        if h.types[name] then return h.types[name] end
        local t={name=name}
        h.types[name]=t
        function t:get_runtime_type() return name end
        function t:get_field(key) return {get_data=function(_,o) return o[key] end} end
        function t:get_method(key)
            if key==missing then return end
            return {owner=name,is_static=function() return true end,call=function(_,o,v)
                if key=="get_CurrentScene" then return h end
                if key=="findComponents(System.Type)" then return {get_elements=function() return {h.global,h.box,h.height,h.inactive} end} end
                if key=="get_Valid" or key=="get_Valid()" then
                    o.visits=(o.visits or 0)+1
                    return not o.invalid
                end
                if key=="get_GameObject()" then return h end
                if key=="getComponent(System.Type)" then
                    if v=="via.render.VolumetricFogControl" then return h.control end
                    if v=="via.render.SoftBloom" then return h.bloom end
                    if v=="via.render.Fog" then return h.fog end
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
    thread={get_hook_storage=function() return store end}
    sdk={find_type_definition=td,get_primary_camera=function() return h.camera or h end,
        get_managed_singleton=function() return h end,to_managed_object=function(o) return o end,
        hook=function(m,pre,post)
            h.hooks[m.owner]={pre,post}
            if m.owner=="ace.PostEffect.cExposureController" then h.pre,h.post=pre,post end
        end}
    re={on_frame=function(fn) h.frame=fn end}
    local managed=require("WildsRehydrated/managed")
    managed.get_type_definition=function(v) return v end
    managed.set_field=function(o,k,v) o[k]=v end
    local function fail(k,e) h.errors[k]=tostring(e) end
    h.a=require("WildsRehydrated/atmosphere")(h.cfg,h.view,fail)
    h.i=require("WildsRehydrated/image")(h.cfg,h.view,fail,h.cfg)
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
        check(p)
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
    function h.tick() h.i.tick();h.a.tick() end
    return h
end

test("only remove FXAA from the combined mode",function()
    local h=boot()
    h.cfg.disable_fxaa=true
    for _,v in ipairs({0,1,3,4}) do
        h.render.AntiAliasing=v;h.tick();assert(h.render.AntiAliasing==v)
    end
    h.render.AntiAliasing=2;h.tick();h.tick();assert(h.render.AntiAliasing==1)
    h.render.AntiAliasing=4;h.tick();h.a.reset();assert(h.render.AntiAliasing==4)
    h.render.AntiAliasing=2;h.tick();h.a.reset();assert(h.render.AntiAliasing==2)
end)
test("steady image and atmosphere updates reuse storage",function()
    local h=boot()
    h.cfg.custom_ev=true;h.cfg.ev=1
    h.cfg.disable_lens_distortion=true;h.cfg.custom_gamma=true;h.cfg.gamma=.8
    for i=1,100 do h.tick();h.run() end
    collectgarbage("stop")
    local base=collectgarbage("count")
    for i=1,1000 do h.tick();h.run() end
    local after=collectgarbage("count")
    collectgarbage("restart")
    assert(base==after and not next(h.errors))
end)
test("new controller EV wins when the offset is removed",function()
    local h=boot()
    h.cfg.custom_ev=true;h.cfg.ev=1;h.tick();h.run()
    h.tone.EV=7
    h.cfg.custom_ev=false;h.tick()
    assert(h.tone.EV==7)
end)
test("invalid components are replaced even on the same camera",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.5;h.tick()
    h.tone.invalid=true
    h.tone={Contrast=.2}
    h.tick();assert(h.tone.Contrast==.5)
    h.a.reset();assert(h.tone.Contrast==.2)
end)
test("unordered active limits report a failure and retain ownership",function()
    local h=boot()
    h.cfg.custom_brightness=true;h.cfg.min_brightness=.1;h.cfg.max_brightness=.9;h.tick()
    h.cfg.min_brightness=.95;h.tick()
    assert(h.errors["Display brightness"]:find("Brightness interval is not ordered"))
    h.i.reset()
    assert(h.display.OutputLowerLimit==0 and h.display.OutputUpperLimit==1)
end)
test("volumetric fog restores each source and scales fresh values only",function()
    local h=boot()
    local c=h.cfg
    c.custom_volumetric_density=true;c.volumetric_density=.5
    c.custom_volumetric_light=true;c.volumetric_light=2
    c.custom_volumetric_near=true;c.volumetric_near=20
    c.custom_volumetric_distance=true;c.volumetric_distance=.5
    h.tick()
    assert(h.global.Density==.002 and h.box.Density==.3)
    assert(h.control.NearFadeParams.x==20 and h.control.NearFadeParams.y==10)
    local p={Density=.006}
    local q={AmbientLightRate=.6,FogCullingDistance=400,NearFadeParams={x=5,y=40}}
    for j=1,5 do
        h.refresh(true,h.global,p,function(v) assert(v.Density==.003) end)
        h.refresh(false,h.control,q,function(v)
            assert(v.AmbientLightRate==1.2 and v.FogCullingDistance==200 and v.NearFadeParams.x==20)
        end)
        assert(p.Density==.006 and q.AmbientLightRate==.6 and q.FogCullingDistance==400 and q.NearFadeParams.x==5)
        h.tick();assert(h.global.Density==.003 and h.control.AmbientLightRate==1.2)
    end
    h.refresh(true,h.box,{Density=.3},function(v) assert(v.Density==.3) end)
    c.disable_volumetric_fog=true;h.tick()
    assert(not h.control.Enabled and h.global.Density==.006 and h.control.FogCullingDistance==400)
    assert(h.control.NearFadeParams.x==5 and h.control.NearFadeParams.y==40 and not next(h.errors))
    h.a.reset();assert(h.control.Enabled)
    assert(not boot("set_NearFadeParams").a.volumetric_near)
end)
test("Legacy ownership and newer local exposure",function()
    local h=boot()
    h.cfg.custom_local_exposure=true;h.cfg.local_exposure_method="legacy";h.tick()
    assert(h.tone.LocalExposureType==0 and h.tone.EnableLocalExposure==nil)
    h.tone.LocalExposureType=2;h.cfg.custom_local_exposure=false;h.tick()
    assert(h.tone.LocalExposureType==2)
    h.cfg.custom_local_exposure=true;h.cfg.local_exposure_method="legacy";h.tick()
    h.a.reset();assert(h.tone.LocalExposureType==2)
end)
test("lens rewrites use the latest requested value and retry failed restores",function()
    local h=boot()
    h.cfg.disable_lens_distortion=true;h.tick();assert(h.render.LensDistortionSetting==2)
    h.render.LensDistortionSetting=1;h.tick();assert(h.render.LensDistortionSetting==2)
    h.reject="LensDistortionSetting";h.cfg.disable_lens_distortion=false;h.tick()
    assert(next(h.errors) and h.render.LensDistortionSetting==2)
    h.reject=nil;h.tick();assert(h.render.LensDistortionSetting==1)
end)
test("exposure uses one fresh application and keeps game modes",function()
    local h=boot()
    h.cfg.custom_ev=true;h.cfg.ev=2
    h.tick();h.run();assert(h.tone.EV==4 and h.tone.AutoExposure==0)
    h.tick();h.tick();assert(h.tone.EV==4)
    h.run(2,15);assert(h.tone.AutoExposure==2)
    h.run(0,3);assert(h.tone.EV==5)
    h.i.reset();assert(h.tone.AutoExposure==0 and h.tone.EV==3)
end)
test("title, event, missing detection and foreign targets",function()
    local h=boot()
    h.cfg.custom_ev=true;h.cfg.ev=1;h.tick()
    h.stage="title";h.run();assert(h.tone.EV==2)
    h.stage="app.GameStateType.cIngame";h.event=true;h.run();assert(h.tone.EV==2)
    h.event=nil;h.run();assert(h.tone.EV==2)
    h.event=false;h.run();assert(h.tone.EV==3)
    h.ctrl._ToneMappingCount=2;h.run();assert(h.tone.EV==2)
    h.ctrl._ToneMappingCount=1;h.ctrl._ToneMappings[0]={};h.run();assert(h.tone.EV==2)
    assert(not boot("app.GameStateType.cIngame").i.caps.exposure)
end)
test("HDR restores a disjoint interval and adopts external brightness",function()
    local h=boot()
    local d=h.display
    h.cfg.custom_gamma=true;h.cfg.gamma=.5
    h.cfg.custom_brightness=true;h.cfg.min_brightness=.75;h.cfg.max_brightness=1.5
    d.OutputUpperLimit=.6
    h.tick();assert(d.Gamma==.5 and d.OutputLowerLimit==.75 and d.OutputUpperLimit==1.5 and d.UseSDRBrightnessOptionForOverlay)
    d.Gamma=.8;h.tick()
    d.HDRMode=true;h.tick()
    assert(d.Gamma==.8 and d.OutputLowerLimit==0 and d.OutputUpperLimit==.6 and not d.UseSDRBrightnessOptionForOverlay)
    d.HDRMode=nil;h.tick();assert(d.Gamma==.8 and not h.inverted and not next(h.errors))
end)
test("bloom scaling, graphics switch, fog and camera replacement",function()
    local h=boot()
    local c=h.cfg
    c.custom_bloom_intensity=true;c.bloom_intensity=2;c.custom_bloom_threshold=true;c.bloom_threshold=3
    c.custom_fog_density=true;c.fog_density=2;c.custom_fog_distance=true;c.fog_distance=120
    c.custom_fog_opacity=true;c.fog_opacity=.8
    h.tick();h.tick()
    assert(h.bloom.OutputRatio==.2 and h.bloom.Threshold==3 and h.fog.Density==1 and h.fog.MaxOpacity==.8 and h.fog.StartDistance==120)
    h.bloom.OutputRatio=.5;h.tick();assert(h.bloom.OutputRatio==1)
    h.render.BloomEnable=false;c.disable_fog=true;h.tick()
    assert(h.bloom.OutputRatio==.5 and h.bloom.Threshold==10 and not h.fog.Enabled and h.fog.Density==.5)
    local old=h.fog;h.camera={Valid=true};h.fog={Enabled=true};h.tick()
    assert(old.Enabled and not h.fog.Enabled)
    h.a.reset();assert(h.fog.Enabled)
    assert(not boot("set_Density").a.fog_density)
end)
test("disable and reset restore the owned settings",function()
    for _,reset in ipairs({true,false}) do
        local h=boot()
        local c=h.cfg
        c.custom_contrast=true;c.contrast=.65;c.custom_gamma=true;c.gamma=.7
        c.disable_lens_distortion=true;c.custom_local_exposure=true;c.local_exposure_method="legacy";c.custom_ev=true;c.ev=1
        h.tick();h.run()
        assert(h.tone.Contrast==.65 and h.display.Gamma==.7 and h.tone.EV==3)
        c.disable_tonemapping=true;h.tick();assert(not h.tone.TonemapEnable and h.tone.Contrast==.3)
        if reset then h.a.reset();h.i.reset() else c.enabled=false;h.tick() end
        assert(h.tone.TonemapEnable and h.tone.LocalExposureType==1 and h.render.LensDistortionSetting==0 and h.display.Gamma==1 and h.tone.EV==2)
    end
end)
test("only enabled global volumes receive density",function()
    local h=boot()
    h.cfg.custom_volumetric_density=true;h.cfg.volumetric_density=.5
    h.tick()
    assert(h.global.Density==.002 and h.inactive.Density==.1)
    assert(h.box.Density==.3 and h.height.Density==.2)
    -- Only the inventory should visit non-global volumes.
    assert(h.box.visits==1 and h.height.visits==1)
    h.global.Enabled=false;h.tick();assert(h.global.Density==.004)
end)
test("retry restoring a rejected source on the next tick",function()
    local h=boot()
    h.cfg.custom_volumetric_density=true;h.cfg.volumetric_density=.5;h.tick()
    local p={Density=.006}
    h.refresh(true,h.global,p,function() h.reject="Density" end)
    assert(p.Density==.003 and h.errors["Restore parameter volumetric_density"])
    h.reject=nil;h.tick()
    assert(p.Density==.006 and h.global.Density==.003)
end)
test("volumetric and detail defaults and bounds",function()
    local c=settings.defaults()
    for k,v in pairs({volumetric_density={1,0,2},volumetric_light={1,0,2},
        volumetric_near={-10,-10,150},volumetric_distance={1,.1,1},local_detail={1.5,0,3}}) do
        assert(c[k]==v[1] and (k=="local_detail" or c["custom_"..k]==false),k)
        assert(settings.sanitize({[k]=-500})[k]==v[2] and settings.sanitize({[k]=500})[k]==v[3],k)
    end
    assert(c.custom_local_exposure==false and c.local_exposure_method=="blurred")
end)
test("local methods restore on switch and disable",function()
    local h=boot()
    local t,c=h.tone,h.cfg
    t.DetailStrength=1.5;t.EnableLocalExposure=true
    c.custom_local_exposure=true;c.local_detail=.75;h.tick()
    assert(t.DetailStrength==.75 and t.LocalExposureType==1 and t.EnableLocalExposure)
    c.local_detail=1;h.tick();assert(t.DetailStrength==1)
    c.local_exposure_method="legacy";h.tick()
    assert(t.DetailStrength==1.5 and t.LocalExposureType==0 and t.EnableLocalExposure)
    c.local_exposure_method="off";h.tick()
    assert(t.EnableLocalExposure==false and t.LocalExposureType==1 and t.DetailStrength==1.5)
    t.EnableLocalExposure=true;h.tick();assert(not t.EnableLocalExposure)
    c.local_exposure_method="blurred";h.tick();assert(t.EnableLocalExposure and t.DetailStrength==1)
    for _,m in ipairs({"legacy","off","blurred"}) do
        c.local_exposure_method=m;c.custom_local_exposure=true;h.tick()
        c.custom_local_exposure=false;h.tick()
        assert(t.EnableLocalExposure and t.DetailStrength==1.5 and t.LocalExposureType==1)
    end
    assert(settings.sanitize({local_exposure_method="bad"}).local_exposure_method=="blurred")
end)
test("a second scaled value keeps the game baseline",function()
    local h=boot()
    h.cfg.custom_bloom_intensity=true;h.cfg.bloom_intensity=.5;h.tick()
    assert(h.bloom.OutputRatio==.05)
    h.cfg.bloom_intensity=.25;h.tick();assert(h.bloom.OutputRatio==.025)
    h.cfg.custom_bloom_intensity=false;h.tick();assert(h.bloom.OutputRatio==.1)
end)
test("live reset targets follow game values and ignore owned values",function()
    local h=boot()
    h.cfg.custom_fog_distance=true;h.cfg.fog_distance=123;h.tick()
    assert(h.a.original("fog_distance")==20)
    h.fog.StartDistance=-1000
    assert(h.a.original("fog_distance")==-1000)
    h.tick();assert(h.a.original("fog_distance")==-1000)
    h.fog.invalid=true;assert(not h.a.original("fog_distance"))
    h.cfg.custom_gamma=true;h.cfg.gamma=.5;h.tick()
    assert(h.i.original("gamma")==1)
    h.display.Gamma=.75;assert(h.i.original("gamma")==.75)
    h.display.HDRMode=true;assert(not h.i.original("gamma"))
end)
test("new and partial presets",function()
    local c=settings.defaults()
    assert(c.fixed_exposure==nil and settings.sanitize({volumetric_density=10}).volumetric_density==2)
    local v={custom_local_exposure=true,local_exposure_method="legacy",local_detail=.75,
        disable_volumetric_fog=true,custom_volumetric_density=true,volumetric_density=.5,
        custom_volumetric_light=true,volumetric_light=2,custom_volumetric_near=true,volumetric_near=10,
        custom_volumetric_distance=true,volumetric_distance=.4,custom_contrast=true,contrast=.5,custom_ev=true,ev=2,preserve_cinematic_exposure=false,
        disable_fxaa=true,disable_lens_distortion=true,custom_gamma=true,gamma=.7,custom_brightness=true,
        min_brightness=.2,max_brightness=.8,custom_bloom_threshold=true,bloom_threshold=4,custom_bloom_intensity=true,
        bloom_intensity=2,custom_fog_distance=true,fog_distance=12,custom_fog_density=true,fog_density=.5,
        custom_fog_opacity=true,fog_opacity=.8,disable_fog=true,disable_tonemapping=true}
    settings.apply_preset(c,settings.preset_snapshot(v))
    for k,value in pairs(v) do assert(c[k]==value,k) end
    settings.apply_preset(c,{enabled=true})
    for k,value in pairs(v) do assert(c[k]==settings.defaults()[k] and c[k]~=value,k) end
    assert(c.contrast==.3 and c.bloom_threshold==10 and c.preserve_cinematic_exposure)
    assert(settings.sanitize({min_brightness=.8,max_brightness=.5}).max_brightness==1)
end)

for _,k in ipairs({"sdk","re","thread","REManagedObject"}) do _G[k]=saved[k] end
for _,k in ipairs(packageNames) do package.loaded[k]=modules[k] end
