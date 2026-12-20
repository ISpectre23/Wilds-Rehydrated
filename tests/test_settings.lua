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
        eq(settings.sanitize({[key]=-1})[key],-1)
        eq(settings.sanitize({[key]=2.25})[key],2.25)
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
        assert(settings.ranges[k][1]==v[2] and settings.ranges[k][2]==v[3],k)
    end
    assert(c.custom_local_exposure==false and c.local_exposure_method=="blurred")
end)

test("new and partial presets",function()
    local c=settings.defaults()
    assert(c.fixed_exposure==nil and settings.sanitize({volumetric_fog_density=10}).volumetric_fog_density==10)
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

test("direct input has its own bounds and survives settings, slots and presets",function()
    local c=settings.defaults()
    local limits={shadow_variance={0,65536,5},cascade_blend={-1024,128,-.45},grain_amount={0,262144,24},
        grain_strength={-68719476736,17179869184,-300},color_noise={-281474976710656,281474976710656,-2},
        grain_contrast={.0001,1280,.05},grain_size={0,7680,5120},vignette_strength_tent={0,2,1.3},
        vignette_strength_global={0,2,1.2},vignette_strength_cinematic={0,2,1.1},grain_density={0,1,.7},
        contrast={-4194304,4194304,-.2},exposure={-48,16,7},local_detail={-67108864,67108864,-.25},
        sdr_gamma={0,1024,8},bloom_intensity={-4194304,1073741824,4},bloom_threshold={-.0001,65536,25},
        volumetric_fog_density={-65536,67108864,-1},volumetric_fog_brightness={-4096,67108864,3},
        volumetric_fog_start_distance={-1048576,16777216,-40},volumetric_fog_draw_distance={-65536,3.4028234663852886e38,80},
        height_fog_density={-65536,65536,4},height_fog_opacity={-16,4,-.5},
        height_fog_start_distance={-65536,1048576,12345},fur_density={-2.255,10/3,-1},feather_density={-1.2525,17/7,2.1}}
    for key,r in pairs(limits) do
        settings.change(c,key,1e40);eq(c[key],r[2],key)
        settings.change(c,key,-1e15);eq(c[key],r[1],key)
        eq(settings.sanitize({[key]=math.huge})[key],settings.defaults()[key],key)
        settings.change(c,key,r[3])
    end
    local saved=settings.sanitize(c)
    local slot=settings.sanitize_slots({["1"]={settings=settings.preset_snapshot(saved)}})
    local loaded=settings.defaults()
    settings.apply_preset(loaded,slot[1].settings)
    for key,r in pairs(limits) do eq(loaded[key],r[3],key) end
    eq(settings.sanitize({grain_size=4.8}).grain_size,5)
    eq(settings.sanitize({vignette_strength_tent_mode=3}).vignette_strength_tent_mode,2)
    eq(settings.sanitize({vignette_strength_cinematic_mode=-1}).vignette_strength_cinematic_mode,0)
    local fresh=settings.sanitize({disable_shadow_cascade_dithering=true})
    assert(fresh.disable_shadow_cascade_dithering==nil and not fresh.custom_cascade_blend and fresh.cascade_blend==.20)
end)

test("film grain and vignette defaults match the reset values",function()
    local c=settings.defaults()
    eq(c.grain_amount,.015);eq(c.grain_strength,.25);eq(c.color_noise,.25)
    eq(c.grain_density,.5);eq(c.grain_contrast,1);eq(c.grain_size,1)
    eq(c.vignette_strength_global,.30);eq(c.vignette_strength_tent,.70)
    eq(c.vignette_strength_cinematic,.45)
end)

test("brightness preserves narrow float intervals and rejects crossed edits",function()
    local c=settings.defaults()
    local a,b="sdr_min_brightness","sdr_max_brightness"
    settings.change(c,a,-1e15);settings.change(c,b,1e15)
    eq(c[a],-67108864);eq(c[b],1073741824)
    settings.change(c,a,100);eq(c[a],1)
    assert(not settings.change(c,b,.8) and c[a]==1 and c[b]==1073741824)
    settings.change(c,b,1.0001)
    local p=settings.preset_snapshot(c)
    eq(p[a],1);eq(p[b],1.0001)
    assert(not settings.change(c,b,1+1e-10) and c[b]==1.0001)
    settings.change(c,a,-.0001);settings.change(c,b,-7)
    eq(c[a],-.0001);eq(c[b],0)
end)

test("film grain drag ranges fit the six controls together",function()
    local expected={grain_amount={0,1},grain_strength={0,16},color_noise={0,16},
        grain_density={0,1},grain_contrast={.0001,16},grain_size={1,64}}
    for key,bounds in pairs(expected) do
        eq(settings.ranges[key][1],bounds[1],key)
        eq(settings.ranges[key][2],bounds[2],key)
    end
end)
