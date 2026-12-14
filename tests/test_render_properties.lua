local boot=dofile("tests/render_host.lua")
local settings=require("WildsRehydrated/settings")
local function test(name,fn) fn();print("PASS render_properties: "..name) end

test("only remove FXAA from the combined mode",function()
    local h=boot()
    h.cfg.disable_fxaa=true
    for _,v in ipairs({0,1,3,4}) do
        h.render.AntiAliasing=v;h.tick();assert(h.render.AntiAliasing==v)
    end
    h.render.AntiAliasing=2;h.tick();h.tick();assert(h.render.AntiAliasing==1)
    h.render.AntiAliasing=4;h.tick();h.properties.reset();assert(h.render.AntiAliasing==4)
    h.render.AntiAliasing=2;h.tick();h.properties.reset();assert(h.render.AntiAliasing==2)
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
    h.render.LensDistortionSetting=1;h.tick();assert(h.render.LensDistortionSetting==2)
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
    h.bloom.OutputRatio=.5;h.tick();assert(h.bloom.OutputRatio==1)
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
test("live height fog reset follows the original value",function()
    local h=boot()
    h.cfg.custom_height_fog_start_distance=true;h.cfg.height_fog_start_distance=123;h.tick()
    assert(h.properties.original("height_fog_start_distance")==20)
    h.height_fog.StartDistance=-1000
    assert(h.properties.original("height_fog_start_distance")==-1000)
    h.tick();assert(h.properties.original("height_fog_start_distance")==-1000)
    h.height_fog.invalid=true;assert(not h.properties.original("height_fog_start_distance"))
end)
