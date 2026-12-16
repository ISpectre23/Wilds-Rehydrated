-- Test helpers --------------------------------------------------------------
local settings = assert(loadfile("reframework/autorun/WildsRehydrated/settings.lua"))()
local count = 0
local function check(v, m) assert(v, m) end
local function eq(a, b, m) check(a == b, (m or "mismatch") .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
local function test(name, fn) fn(); count = count + 1; print("PASS " .. name) end


test("scenery combat scope is an opt-in preset flag",function()
    local key="allow_scenery_fade_in_combat"
    eq(settings.defaults()[key],false)
    eq(settings.builtin("Vanilla")[key],false)
    eq(settings.sanitize({[key]=1})[key],false)
    eq(settings.preset_snapshot({[key]=true})[key],true)
end)

test("density defaults, limits and preset values",function()
    for _,key in ipairs({"fur_density","feather_density"}) do
        eq(settings.defaults()[key],1)
        eq(settings.sanitize({[key]=-1})[key],0)
        eq(settings.sanitize({[key]=3})[key],2)
        eq(settings.sanitize({[key]=0/0})[key],1)
        eq(settings.sanitize({[key]="2"})[key],1)
        eq(settings.preset_snapshot({[key]=.75})[key],.75)
    end
end)

test("preset slots preserve holes and sanitize names and settings", function()
    local cfg=settings.defaults()
    eq(settings.preset_slots,5);eq(cfg.enabled,true)
    local slots=settings.sanitize_slots({["5"]={name="  #Test ",settings={enabled=false}},["6"]={settings={}}})
    check(slots[1]==nil and not slots[6])
    eq(slots[5].name,"Test")
    settings.apply_preset(cfg,slots[5].settings)
    eq(cfg.enabled,false)
    check(not settings.change(cfg,"unknown",1))
    check(not settings.finite(0/0) and not settings.finite(math.huge) and settings.finite(0))
    check(not settings.change(cfg,"lut_overrides",{}))
end)

test("dithering options explain the visual tradeoffs",function()
    local expected={
        disable_hair_dithering={"Disable hair dithering",
            "Remove the shifting dot pattern on hair, eyebrows and eyelashes. Hair tips look sharper but more solid and less natural."},
        disable_fur_and_feather_dithering={"Disable fur and feather dithering",
            "Remove the shifting dot pattern on fur and feathers. Long fur and some Seikret outfits keep it so their strands stay whole. Tips look sharper but less soft and natural."},
        disable_shadow_cascade_dithering={"Disable shadow cascade dithering",
            "Remove the blended band between levels of shadow detail. Shadows look sharper, but the switch between levels is easier to spot as you move."},
    }
    for _,c in ipairs(settings.dither_controls) do
        local text=expected[c.key]
        if text then
            assert(c.label==text[1] and c.description==text[2],c.key)
            expected[c.key]=nil
        end
    end
    assert(not next(expected))
end)


test("volumetric and detail defaults and bounds",function()
    local c=settings.defaults()
    for k,v in pairs({volumetric_fog_density={1,0,2},volumetric_fog_brightness={1,0,2},
        volumetric_fog_start_distance={-10,-10,150},volumetric_fog_draw_distance={1,.1,1},local_detail={1.5,0,3}}) do
        assert(c[k]==v[1] and (k=="local_detail" or c["custom_"..k]==false),k)
        assert(settings.sanitize({[k]=-500})[k]==v[2] and settings.sanitize({[k]=500})[k]==v[3],k)
    end
    assert(c.custom_local_exposure==false and c.local_exposure_method=="blurred")
end)

test("new and partial presets",function()
    local c=settings.defaults()
    assert(c.fixed_exposure==nil and settings.sanitize({volumetric_fog_density=10}).volumetric_fog_density==2)
    local v={custom_local_exposure=true,local_exposure_method="legacy",local_detail=.75,
        disable_volumetric_fog=true,custom_volumetric_fog_density=true,volumetric_fog_density=.5,
        custom_volumetric_fog_brightness=true,volumetric_fog_brightness=2,custom_volumetric_fog_start_distance=true,volumetric_fog_start_distance=10,
        custom_volumetric_fog_draw_distance=true,volumetric_fog_draw_distance=.4,custom_contrast=true,contrast=.5,custom_exposure=true,exposure=2,preserve_cinematic_exposure=false,
        preserve_cinematic_lut=true,disable_fur_and_feather_dithering=true,
        disable_fxaa=true,disable_lens_distortion=true,custom_sdr_gamma=true,sdr_gamma=.7,custom_sdr_brightness=true,
        sdr_min_brightness=.2,sdr_max_brightness=.8,custom_bloom_threshold=true,bloom_threshold=4,custom_bloom_intensity=true,
        bloom_intensity=2,custom_height_fog_start_distance=true,height_fog_start_distance=12,custom_height_fog_density=true,height_fog_density=.5,
        custom_height_fog_opacity=true,height_fog_opacity=.8,disable_height_fog=true,disable_tonemapping=true}
    local snapshot=settings.preset_snapshot(v)
    local slots=settings.sanitize_slots({["1"]={name="Custom",settings=snapshot}})
    settings.apply_preset(c,slots[1].settings)
    for k,value in pairs(v) do assert(c[k]==value,k) end
    settings.apply_preset(c,{enabled=true})
    for k,value in pairs(v) do assert(c[k]==settings.defaults()[k] and c[k]~=value,k) end
    assert(c.contrast==.3 and c.bloom_threshold==10 and c.preserve_cinematic_exposure)
    assert(settings.sanitize({sdr_min_brightness=.8,sdr_max_brightness=.5}).sdr_max_brightness==1)
end)

test("renamed preset fields ignore earlier spellings",function()
    local names={
        custom_gamma="custom_sdr_gamma",
        gamma="sdr_gamma",
        custom_brightness="custom_sdr_brightness",
        min_brightness="sdr_min_brightness",
        max_brightness="sdr_max_brightness",
        custom_ev="custom_exposure",
        ev="exposure",
        pause_lut_in_events="preserve_cinematic_lut",
        disable_fog="disable_height_fog",
        disable_fur_dithering="disable_fur_and_feather_dithering",
        volumetric_density="volumetric_fog_density",
        custom_volumetric_density="custom_volumetric_fog_density",
        volumetric_light="volumetric_fog_brightness",
        custom_volumetric_light="custom_volumetric_fog_brightness",
        volumetric_near="volumetric_fog_start_distance",
        custom_volumetric_near="custom_volumetric_fog_start_distance",
        volumetric_distance="volumetric_fog_draw_distance",
        custom_volumetric_distance="custom_volumetric_fog_draw_distance",
        fog_density="height_fog_density",
        custom_fog_density="custom_height_fog_density",
        fog_opacity="height_fog_opacity",
        custom_fog_opacity="custom_height_fog_opacity",
        fog_distance="height_fog_start_distance",
        custom_fog_distance="custom_height_fog_start_distance",
    }
    local defaults=settings.defaults()
    for old,key in pairs(names) do
        local value=defaults[key]
        local input
        if type(value)=="boolean" then input=not value
        else
            local range=settings.ranges[key]
            input=value==range[1] and range[2] or range[1]
        end
        local cfg=settings.defaults()
        local saved=settings.preset_snapshot({[key]=input})
        settings.apply_preset(cfg,saved)
        eq(cfg[key],input,key)
        settings.apply_preset(cfg,{[old]=input})
        eq(cfg[key],value,key)
        eq(cfg[old],nil,old)
    end
end)
