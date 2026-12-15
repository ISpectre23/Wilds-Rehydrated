local boot=dofile("tests/render_host.lua")
local settings=require("WildsRehydrated/settings")
local function test(name,fn) fn();print("PASS render_properties: "..name) end

test("only remove FXAA from the combined mode",function()
    local h=boot()
    h.cfg.disable_fxaa=true
    for _,v in ipairs({0,1,3,4}) do
        h.render.AntiAliasing=v;h.tick();h.graphics();assert(h.render.AntiAliasing==v)
    end
    h.render.AntiAliasing=2;h.tick();h.graphics();h.tick();assert(h.render.AntiAliasing==1)
    h.render.AntiAliasing=4;h.tick();h.graphics();h.properties.reset();assert(h.render.AntiAliasing==4)
    h.render.AntiAliasing=2;h.tick();h.graphics();h.properties.reset();assert(h.render.AntiAliasing==2)
end)

test("invalid components are replaced even on the same camera",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.5;h.tick()
    h.tone.invalid=true
    h.tone={Contrast=.2}
    h.tick();assert(h.tone.Contrast==.5)
    h.properties.reset();assert(h.tone.Contrast==.2)
end)

test("volumetric fog restores each source and scales fresh values only",function()
    local h=boot()
    local c=h.cfg
    c.custom_volumetric_fog_density=true;c.volumetric_fog_density=.5
    c.custom_volumetric_fog_brightness=true;c.volumetric_fog_brightness=2
    c.custom_volumetric_fog_start_distance=true;c.volumetric_fog_start_distance=20
    c.custom_volumetric_fog_draw_distance=true;c.volumetric_fog_draw_distance=.5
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
    h.properties.reset();assert(h.control.Enabled)
    assert(not boot("set_NearFadeParams").properties.volumetric_fog_start_distance)
end)
test("Legacy ownership and newer local exposure",function()
    local h=boot()
    h.cfg.custom_local_exposure=true;h.cfg.local_exposure_method="legacy";h.tick()
    assert(h.tone.LocalExposureType==0 and h.tone.EnableLocalExposure==nil)
    h.tone.LocalExposureType=2;h.cfg.custom_local_exposure=false;h.tick()
    assert(h.tone.LocalExposureType==2)
    h.cfg.custom_local_exposure=true;h.cfg.local_exposure_method="legacy";h.tick()
    h.properties.reset();assert(h.tone.LocalExposureType==2)
end)
test("lens rewrites use the latest requested value and retry failed restores",function()
    local h=boot()
    h.cfg.disable_lens_distortion=true;h.tick();assert(h.render.LensDistortionSetting==2)
    h.render.LensDistortionSetting=1;h.graphics();assert(h.render.LensDistortionSetting==2)
    h.reject="LensDistortionSetting";h.cfg.disable_lens_distortion=false;h.tick()
    assert(next(h.errors) and h.render.LensDistortionSetting==2)
    h.reject=nil;h.tick();assert(h.render.LensDistortionSetting==1)
end)

test("bloom scaling, graphics switch, fog and camera replacement",function()
    local h=boot()
    local c=h.cfg
    c.custom_bloom_intensity=true;c.bloom_intensity=2;c.custom_bloom_threshold=true;c.bloom_threshold=3
    c.custom_height_fog_density=true;c.height_fog_density=2;c.custom_height_fog_start_distance=true;c.height_fog_start_distance=120
    c.custom_height_fog_opacity=true;c.height_fog_opacity=.8
    h.tick();h.tick()
    assert(h.bloom.OutputRatio==.2 and h.bloom.Threshold==3 and h.height_fog.Density==1 and h.height_fog.MaxOpacity==.8 and h.height_fog.StartDistance==120)
    h.apply("SoftBloom","SoftBloom",h.bloom,{OutputRatio=.5,Threshold=10});h.tick();assert(h.bloom.OutputRatio==1)
    h.render.BloomEnable=false;c.disable_height_fog=true;h.tick()
    assert(h.bloom.OutputRatio==.5 and h.bloom.Threshold==10 and not h.height_fog.Enabled and h.height_fog.Density==.5)
    local old=h.height_fog;h.camera={Valid=true};h.height_fog={Enabled=true};h.tick()
    assert(old.Enabled and not h.height_fog.Enabled)
    h.properties.reset();assert(h.height_fog.Enabled)
    assert(not boot("set_Density").properties.height_fog_density)
end)
test("disable and reset restore the owned settings",function()
    for _,reset in ipairs({true,false}) do
        local h=boot()
        local c=h.cfg
        c.custom_contrast=true;c.contrast=.65;c.custom_sdr_gamma=true;c.sdr_gamma=.7
        c.disable_lens_distortion=true;c.custom_local_exposure=true;c.local_exposure_method="legacy";c.custom_exposure=true;c.exposure=1
        h.tick();h.run()
        assert(h.tone.Contrast==.65 and h.display.Gamma==.7 and h.tone.EV==3)
        c.disable_tonemapping=true;h.tick();assert(not h.tone.TonemapEnable and h.tone.Contrast==.3)
        if reset then h.exposure.reset();h.output.reset();h.properties.reset() else c.enabled=false;h.tick() end
        assert(h.tone.TonemapEnable and h.tone.LocalExposureType==1 and h.render.LensDistortionSetting==0 and h.display.Gamma==1 and h.tone.EV==2)
    end
end)
test("only enabled global volumes receive density",function()
    local h=boot()
    h.cfg.custom_volumetric_fog_density=true;h.cfg.volumetric_fog_density=.5
    h.tick()
    assert(h.global.Density==.002 and h.inactive.Density==.1)
    assert(h.box.Density==.3 and h.height.Density==.2)
    -- Only the inventory should visit non-global volumes.
    assert(h.box.visits==1 and h.height.visits==1)
    h.global.Enabled=false;h.tick();assert(h.global.Density==.004)
end)
test("retry restoring a rejected source on the next tick",function()
    local h=boot()
    h.cfg.custom_volumetric_fog_density=true;h.cfg.volumetric_fog_density=.5;h.tick()
    local p={Density=.006}
    h.refresh(true,h.global,p,function() h.reject="Density" end)
    assert(p.Density==.003 and h.errors["Restore parameter volumetric_fog_density"])
    h.reject=nil;h.tick()
    assert(p.Density==.006 and h.global.Density==.003)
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
    h.apply("LocalExposure","ToneMapping",t,{EnableLocalExposure=true});h.tick();assert(not t.EnableLocalExposure)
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
test("live height fog reset follows the original value",function()
    local h=boot()
    h.cfg.custom_height_fog_start_distance=true;h.cfg.height_fog_start_distance=123;h.tick()
    assert(h.properties.original("height_fog_start_distance")==20)
    h.height_fog.StartDistance=-1000
    assert(h.properties.original("height_fog_start_distance")==-1000)
    h.tick();assert(h.properties.original("height_fog_start_distance")==-1000)
    h.height_fog.invalid=true;assert(not h.properties.original("height_fog_start_distance"))
end)
test("idle frames make no engine calls and camera properties wait for a writer",function()
    local h=boot()
    for i=1,25 do h.tick() end
    assert(h.calls==0)
    local c=h.cfg
    c.custom_contrast=true;c.contrast=.5
    c.custom_volumetric_fog_start_distance=true;c.volumetric_fog_start_distance=9
    c.custom_bloom_intensity=true;c.bloom_intensity=2
    c.custom_height_fog_density=true;c.height_fog_density=.5
    h.tick()
    local writes=h.writes
    for _,key in ipairs({"get_Contrast","get_NearFadeParams","get_BloomEnable","get_Density","get_OutputRatio"}) do
        local n=h.reads[key]
        for i=1,10 do h.tick() end
        assert(n and n==h.reads[key],key)
    end
    assert(h.writes==writes)
    c.enabled=false;h.tick()
    local calls=h.calls
    for i=1,25 do h.tick() end
    assert(h.calls==calls)
end)

test("equal controller writes release old originals for every group",function()
    local h=boot()
    local c=h.cfg
    c.custom_contrast=true;c.contrast=.5
    h.tone.EnableLocalExposure=true;c.custom_local_exposure=true;c.local_exposure_method="off"
    c.custom_bloom_threshold=true;c.bloom_threshold=4
    c.custom_height_fog_start_distance=true;c.height_fog_start_distance=78
    c.disable_volumetric_fog=true;h.tick()
    h.apply("Tonemap","ToneMapping",h.tone,{Contrast=.5})
    h.apply("LocalExposure","ToneMapping",h.tone,{EnableLocalExposure=false})
    h.apply("SoftBloom","SoftBloom",h.bloom,{Threshold=4})
    h.apply("Fog","Fog",h.height_fog,{StartDistance=78})
    h.refresh(false,h.control,{Enabled=false},function(p) assert(p.Enabled==false) end)
    c.enabled=false;h.tick()
    assert(h.tone.Contrast==.5 and h.tone.EnableLocalExposure==false)
    assert(h.bloom.Threshold==4 and h.height_fog.StartDistance==78)
    assert(h.control.Enabled==false and not next(h.errors))
end)

test("the last controller baseline wins even when it equals the previous scaled result",function()
    local h=boot()
    local c=h.cfg
    c.custom_contrast=true;c.contrast=.6
    c.custom_bloom_intensity=true;c.bloom_intensity=2
    c.custom_height_fog_density=true;c.height_fog_density=.5
    c.custom_volumetric_fog_density=true;c.volumetric_fog_density=0
    h.tick()
    h.apply("Tonemap","ToneMapping",{},{Contrast=.6})
    h.apply("Fog","Fog",h.height_fog,{Density=.25})
    h.apply("SoftBloom","SoftBloom",{},{OutputRatio=.2},h.bloom)
    h.refresh(true,h.global,{Density=0},function(p) assert(p.Density==0) end)
    h.tick()
    assert(h.height_fog.Density==.125 and h.bloom.OutputRatio==.4)
    assert(h.properties.original("contrast")==.3)
    h.apply("ToneMapping","ToneMapping",h.tone,{Contrast=.6})
    h.tick();h.tick()
    assert(h.properties.original("contrast")==.6)
    h.properties.reset()
    assert(h.height_fog.Density==.25 and h.bloom.OutputRatio==.2 and h.global.Density==0)
    assert(h.tone.Contrast==.6 and not next(h.errors))
end)

test("new global volumes register without rescanning the scene",function()
    local clock,now=os.clock,0
    os.clock=function() return now end
    local h=boot()
    h.cfg.custom_volumetric_fog_density=true;h.cfg.volumetric_fog_density=.5;h.tick()
    local late={Enabled=true,VolumeType=0,Density=.008}
    local added=h.hooks["registerComponent(via.GameObject)"][1]
    added({[3]={volume=late}})
    added({[3]={volume=h.box}})
    now=5;h.tick()
    assert(h.scans==1 and late.Density==.004 and h.box.Density==.3)
    local other={Enabled=true,VolumeType=0,Density=.02}
    h.refresh(true,other,{Density=.02},function(p) assert(p.Density==.01) end)
    now=10;h.tick();assert(h.scans==1 and other.Density==.01)
    h.cfg.custom_volumetric_fog_density=false;h.tick()
    assert(late.Density==.008 and other.Density==.02)
    local calls=h.calls
    added({[3]={volume=late}});h.tick();assert(h.calls==calls)
    os.clock=clock
end)

test("an equal near fade keeps the new falloff and start",function()
    local h=boot()
    h.cfg.custom_volumetric_fog_start_distance=true;h.cfg.volumetric_fog_start_distance=9;h.tick()
    h.refresh(false,h.control,{NearFadeParams={x=9,y=37}},function() end)
    h.properties.reset()
    assert(h.control.NearFadeParams.x==9 and h.control.NearFadeParams.y==37)
end)
test("nested edits have independent records and reuse completed edits",function()
    local h=boot()
    h.cfg.custom_volumetric_fog_density=true;h.cfg.volumetric_fog_density=.5;h.tick()
    local inner={VolumeType=0,Density=.008,Enabled=true}
    local outer={Density=.02}
    local saved
    h.refresh(true,h.global,outer,function(p,e)
        saved=assert(e)
        h.scope(function()
            local q={Density=.008}
            h.refresh(true,inner,q,function(v,other) assert(other~=e and v.Density==.004) end)
            assert(q.Density==.008 and p.Density==.01)
        end)
    end)
    h.refresh(true,h.global,outer,function(_,e) assert(e==saved) end)
    assert(inner.Density==.004 and outer.Density==.02)
    h.properties.reset()
    assert(inner.Density==.008 and h.global.Density==.02)
end)

test("a SoftBloom call that only writes Threshold keeps bloom intensity at 2x",function()
    local h=boot();local c=h.cfg
    c.custom_bloom_intensity=true;c.bloom_intensity=2
    h.tick();h.tick();assert(h.bloom.OutputRatio==.2)
    h.apply("SoftBloom","SoftBloom",h.bloom,{Threshold=10});h.tick()
    assert(h.bloom.OutputRatio==.2,"bloom compounded to "..h.bloom.OutputRatio)
    c.custom_bloom_intensity=false;h.tick()
    assert(h.bloom.OutputRatio==.1,"restored "..h.bloom.OutputRatio)
end)
test("a Fog call that only writes StartDistance keeps height fog density at 2x",function()
    local h=boot();local c=h.cfg
    c.custom_height_fog_density=true;c.height_fog_density=2;h.tick();assert(h.height_fog.Density==1)
    h.apply("Fog","Fog",h.height_fog,{StartDistance=20});h.tick()
    assert(h.height_fog.Density==1,"density compounded to "..h.height_fog.Density)
    c.custom_height_fog_density=false;h.tick();assert(h.height_fog.Density==.5)
end)
test("a Tonemap call that only writes Contrast keeps Disable tonemapping restorable",function()
    local h=boot();local c=h.cfg
    c.disable_tonemapping=true;h.tick();assert(h.tone.TonemapEnable==false)
    h.apply("Tonemap","ToneMapping",h.tone,{Contrast=.3});h.tick()
    c.disable_tonemapping=false;h.tick()
    assert(h.tone.TonemapEnable==true,"tonemapping stayed off")
end)
test("a ToneMapping call that only writes EnableLocalExposure keeps Custom contrast restorable",function()
    local h=boot();local c=h.cfg
    c.custom_contrast=true;c.contrast=.6;h.tick();assert(h.tone.Contrast==.6)
    h.apply("ToneMapping","ToneMapping",h.tone,{EnableLocalExposure=true});h.tick()
    c.custom_contrast=false;h.tick()
    assert(h.tone.Contrast==.3,"contrast stayed "..h.tone.Contrast)
end)
test("Disable height fog is applied again after the Fog controller turns the fog on",function()
    local h=boot();local c=h.cfg
    c.disable_height_fog=true;h.tick();assert(h.height_fog.Enabled==false)
    assert(h.hooks["ace.PostEffect.cFogController"],"no Fog observer while only Disable height fog is on")
    h.apply("Fog","Fog",h.height_fog,{Enabled=true});h.tick()
    assert(h.height_fog.Enabled==false,"the fog came back")
    c.disable_height_fog=false;h.tick();assert(h.height_fog.Enabled==true)
end)

test("a controller can read the original, skip a write or compute a new value from it",function()
    local h=boot()
    h.cfg.custom_bloom_intensity=true;h.cfg.bloom_intensity=2;h.tick()
    local hooks=h.hooks["ace.PostEffect.cSoftBloomController"]
    h.ctrl._SoftBloomCount=1
    h.ctrl._SoftBlooms=h.ctrl._ToneMappings
    h.ctrl._SoftBlooms[0]=h.bloom
    local args={[2]=h.ctrl}
    for i=1,3 do
        hooks[1](args)
        assert(h.bloom.OutputRatio==.1)
        if i==3 then h.bloom.OutputRatio=h.bloom.OutputRatio+.025 end
        hooks[2](0)
        assert(h.bloom.OutputRatio==(i==3 and .25 or .2))
    end
    h.bloom.OutputRatio=.17
    hooks[1](args);assert(h.bloom.OutputRatio==.17)
    hooks[2](0);h.tick()
    assert(h.bloom.OutputRatio==.34)
    h.bloom.OutputRatio=.21
    h.cfg.custom_bloom_intensity=false;h.tick()
    assert(h.bloom.OutputRatio==.21)
end)

test("a nested controller must not expose the override to its caller",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.6;h.tick()
    local hooks=h.hooks["ace.PostEffect.cTonemapController"]
    hooks[1]({[2]=h.ctrl})
    assert(h.tone.Contrast==.3)
    h.scope(function() h.apply("ToneMapping","ToneMapping",h.tone,{Contrast=.45}) end)
    assert(h.tone.Contrast==.45)
    hooks[2](0);assert(h.tone.Contrast==.6)
    h.properties.reset();assert(h.tone.Contrast==.45)
end)

test("a failed handoff keeps the old baseline available for retry",function()
    local h=boot()
    h.cfg.custom_bloom_intensity=true;h.cfg.bloom_intensity=2;h.tick()
    h.reject="OutputRatio"
    h.apply("SoftBloom","SoftBloom",h.bloom,{})
    assert(next(h.errors) and h.bloom.OutputRatio==.2)
    h.reject=nil;h.tick()
    assert(h.bloom.OutputRatio==.2)
    h.properties.reset();assert(h.bloom.OutputRatio==.1)
end)

test("multiple fog targets keep the shared input and unrelated components intact",function()
    local h=boot()
    local c=h.cfg
    c.custom_volumetric_fog_density=true;c.volumetric_fog_density=.5
    c.custom_volumetric_fog_brightness=true;c.volumetric_fog_brightness=2;h.tick()
    local other={AmbientLightRate=.25}
    local v={Density=.02}
    h.apply("VolumetricFog","VolumetricFog",h.global,v,h.box)
    assert(v.Density==.02 and h.box.Density==.02)
    local p={AmbientLightRate=.6}
    h.apply("VolumetricFogControl","VFogControl",h.control,p,other)
    assert(p.AmbientLightRate==.6 and other.AmbientLightRate==.6)
    h.tick()
    assert(h.global.Density==.01 and h.control.AmbientLightRate==1.2)
    h.apply("VolumetricFog","VolumetricFog",h.global,{},h.box);h.tick()
    assert(h.global.Density==.01)
    h.properties.reset()
    assert(h.global.Density==.02 and h.control.AmbientLightRate==.6 and not next(h.errors))
end)

test("a missing observer polls the affected control only",function()
    local h=boot("ace.PostEffect.cSoftBloomController")
    h.cfg.custom_bloom_intensity=true;h.cfg.bloom_intensity=2
    h.cfg.custom_contrast=true;h.cfg.contrast=.4;h.tick();h.tick()
    local calls=h.reads.get_Contrast
    h.bloom.OutputRatio=.15;h.tick()
    assert(h.bloom.OutputRatio==.3 and h.reads.get_Contrast==calls)
    h.properties.reset();assert(h.bloom.OutputRatio==.15)
end)

test("RenderConfig catches changes without an event after a quarter second",function()
    local clock,now=os.clock,0
    os.clock=function() return now end
    local h=boot()
    h.cfg.disable_lens_distortion=true
    h.cfg.custom_bloom_intensity=true;h.cfg.bloom_intensity=2;h.tick();h.tick()
    h.render.LensDistortionSetting=1;h.render.BloomEnable=false
    now=.24;h.tick();assert(h.render.LensDistortionSetting==1 and h.bloom.OutputRatio==.2)
    now=.25;h.tick();assert(h.render.LensDistortionSetting==2 and h.bloom.OutputRatio==.1)
    h.properties.reset();assert(h.render.LensDistortionSetting==1)
    os.clock=clock
end)
test("scene loads discover unregistered skies once and only while density is active",function()
    local h=boot()
    assert(not h.hooks["app.EnvironmentManager"])
    h.cfg.custom_volumetric_fog_density=true;h.cfg.volumetric_fog_density=.5;h.tick()
    local load_scene=h.hooks["app.EnvironmentManager"][1]
    local first=h.global
    h.global={Enabled=true,VolumeType=0,Density=.008}
    load_scene();load_scene();assert(h.scans==1)
    h.tick();h.tick()
    assert(h.scans==2 and first.Density==.004 and h.global.Density==.004)
    h.cfg.custom_volumetric_fog_density=false;h.tick()
    assert(h.global.Density==.008)
    local calls=h.calls
    load_scene();h.tick()
    assert(h.calls==calls and h.scans==2)
end)
test("a sky can refresh its density without a camera controller call",function()
    local h=boot()
    h.cfg.custom_volumetric_fog_density=true;h.cfg.volumetric_fog_density=.5;h.tick()
    local writes=h.writes
    h.tick();assert(h.writes==writes and h.global.Density==.002)
    h.global.Density=.004;h.tick();assert(h.global.Density==.002)
    h.global.Density=.012;h.tick();assert(h.global.Density==.006)
    h.tick();assert(h.writes==writes+2 and h.scans==1)
    h.properties.reset();assert(h.global.Density==.012)
end)

test("a settings change between pre and post does not block later re-applies",function()
    local h=boot();local c=h.cfg
    c.custom_contrast=true;c.contrast=.6;h.tick();assert(h.tone.Contrast==.6)
    local hooks=h.hooks["ace.PostEffect.cTonemapController"]
    h.scope(function()
        hooks[1]({[2]=h.ctrl})
        c.custom_contrast=false;h.tick()
        hooks[2](0)
        assert(not h.properties.pending() and not next(thread.get_hook_storage()))
    end)
    c.custom_contrast=true;h.tick();assert(h.tone.Contrast==.6)
    h.apply("Tonemap","ToneMapping",h.tone,{Contrast=.45});h.tick()
    assert(h.tone.Contrast==.6,"override lost after the next controller call: "..h.tone.Contrast)
end)

test("a shared fog call that writes the mod's own value becomes the new baseline",function()
    local h=boot();local c=h.cfg
    c.custom_volumetric_fog_brightness=true;c.volumetric_fog_brightness=2;h.tick()
    assert(h.control.AmbientLightRate==1.6)
    local other={AmbientLightRate=.25}
    h.apply("VolumetricFogControl","VFogControl",h.control,{AmbientLightRate=1.6},other);h.tick()
    c.custom_volumetric_fog_brightness=false;h.tick()
    assert(h.control.AmbientLightRate==1.6,"restored stale "..h.control.AmbientLightRate)
end)

test("the scene load hook stays out while density is off",function()
    local h=boot()
    h.cfg.custom_bloom_intensity=true;h.cfg.bloom_intensity=2;h.tick();h.tick()
    assert(not h.hooks["app.EnvironmentManager"],"scene load hook installed with density off")
end)

test("a missing post cannot block recovery or the next controller",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.6;h.tick()
    local hooks=h.hooks["ace.PostEffect.cTonemapController"]
    h.scope(function()
        hooks[1]({[2]=h.ctrl})
        assert(h.tone.Contrast==.3)
        h.tone.Contrast=.45
    end)
    h.tick();assert(h.tone.Contrast==.6)
    h.apply("Tonemap","ToneMapping",h.tone,{Contrast=.5})
    assert(h.tone.Contrast==.6)
    h.properties.reset();assert(h.tone.Contrast==.5 and not next(h.errors))
end)

test("a late post cannot edit the previous camera or suppress a new controller",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.6;h.tick()
    local old=h.tone
    local hooks=h.hooks["ace.PostEffect.cTonemapController"]
    h.scope(function()
        hooks[1]({[2]=h.ctrl})
        h.camera={};h.tone={Contrast=.25};h.tick()
        assert(old.Contrast==.3 and h.tone.Contrast==.6)
        old.Contrast=.45
        h.tone.Contrast=.35
        hooks[2](0)
        assert(old.Contrast==.45 and h.tone.Contrast==.35)
    end)
    h.apply("Tonemap","ToneMapping",h.tone,{Contrast=.35})
    assert(h.tone.Contrast==.6 and not next(h.errors))
    h.properties.reset();assert(h.tone.Contrast==.35)
end)

test("a late post ignores a replaced component on the same camera",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.6;h.tick()
    local hooks=h.hooks["ace.PostEffect.cTonemapController"]
    h.scope(function()
        hooks[1]({[2]=h.ctrl})
        h.tone.invalid=true
        h.tone={Contrast=.25};h.tick()
        assert(h.tone.Contrast==.6)
        h.tone.Contrast=.42
        hooks[2](0)
        assert(h.tone.Contrast==.42 and not next(h.errors))
    end)
    h.properties.reset();assert(h.tone.Contrast==.42)
end)

test("a controller for another camera does not request hook storage",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.6;h.tick()
    local reads,get=0,thread.get_hook_storage
    thread.get_hook_storage=function() reads=reads+1;return get() end
    local other={Contrast=.5}
    h.apply("Tonemap","ToneMapping",other,{Contrast=.4})
    assert(reads==0 and other.Contrast==.4)
    h.apply("Tonemap","ToneMapping",other,{Contrast=.45},h.tone)
    assert(reads==2 and other.Contrast==.45 and h.tone.Contrast==.6)
end)

test("a post only reapplies the controls selected on entry",function()
    local h=boot()
    h.cfg.custom_bloom_intensity=true;h.cfg.bloom_intensity=2;h.tick()
    local hooks=h.hooks["ace.PostEffect.cSoftBloomController"]
    h.cfg.custom_bloom_threshold=true;h.cfg.bloom_threshold=4;h.tick()
    h.apply("SoftBloom","SoftBloom",h.bloom,{Threshold=7})
    h.cfg.custom_bloom_threshold=false;h.tick()
    local list=h.ctrl._ToneMappings
    list[0]=h.bloom
    h.scope(function()
        hooks[1]({[2]={_SoftBloomCount=1,_SoftBlooms=list}})
        h.cfg.custom_bloom_threshold=true;h.cfg.bloom_threshold=4;h.tick()
        h.bloom.OutputRatio=.15;h.bloom.Threshold=5
        hooks[2](0)
        assert(h.bloom.OutputRatio==.3 and h.bloom.Threshold==5)
    end)
    h.apply("SoftBloom","SoftBloom",h.bloom,{Threshold=6})
    assert(h.bloom.Threshold==4 and not next(h.errors))
    h.properties.reset();assert(h.bloom.Threshold==6 and h.bloom.OutputRatio==.15)
end)
test("a missing post on shutdown does not keep the idle gate open",function()
    local h=boot()
    h.cfg.custom_contrast=true;h.cfg.contrast=.6;h.tick()
    local hooks=h.hooks["ace.PostEffect.cTonemapController"]
    h.scope(function()
        hooks[1]({[2]=h.ctrl})
        h.cfg.enabled=false;h.tick()
    end)
    assert(h.tone.Contrast==.3)
    h.tick()
    assert(not h.properties.pending())
    h.cfg.enabled=true;h.tick()
    h.apply("Tonemap","ToneMapping",h.tone,{Contrast=.42})
    assert(h.tone.Contrast==.6 and not next(h.errors))
end)
