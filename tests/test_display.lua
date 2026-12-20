local boot=dofile("tests/render_host.lua")
local function test(name,fn) fn();print("PASS display: "..name) end

test("unordered active limits report a failure and retain ownership",function()
    local h=boot()
    assert(h.cfg.sdr_gamma==1)
    h.cfg.custom_sdr_brightness=true;h.cfg.sdr_min_brightness=.1;h.cfg.sdr_max_brightness=.9;h.tick()
    h.cfg.sdr_min_brightness=.95;h.tick()
    assert(h.errors["SDR brightness"]:find("Brightness interval is not ordered"))
    h.output.reset()
    assert(h.display.OutputLowerLimit==0 and h.display.OutputUpperLimit==1)
end)

test("HDR restores a disjoint interval and adopts external brightness",function()
    local h=boot()
    local d=h.display
    h.cfg.custom_sdr_gamma=true;h.cfg.sdr_gamma=.5
    h.cfg.custom_sdr_brightness=true;h.cfg.sdr_min_brightness=.75;h.cfg.sdr_max_brightness=1.5
    d.OutputUpperLimit=.6
    h.tick();assert(d.Gamma==.5 and d.OutputLowerLimit==.75 and d.OutputUpperLimit==1.5 and d.UseSDRBrightnessOptionForOverlay)
    d.Gamma=.8;h.hooks["app.GUIOptionBrightness"][2](0);h.tick()
    d.HDRMode=true;h.hooks["app.GUIOptionBrightness"][2](0);h.tick()
    assert(d.Gamma==.8 and d.OutputLowerLimit==0 and d.OutputUpperLimit==.6 and not d.UseSDRBrightnessOptionForOverlay)
    d.HDRMode=nil;h.hooks["app.GUIOptionBrightness"][2](0);h.tick();assert(d.Gamma==.8 and not h.inverted and not next(h.errors))
end)

test("live gamma reset follows game values and ignores owned values",function()
    local h=boot()
    h.cfg.custom_sdr_gamma=true;h.cfg.sdr_gamma=.5;h.tick()
    assert(h.output.original("sdr_gamma")==1)
    h.display.Gamma=.75;assert(h.output.original("sdr_gamma")==.75)
    h.display.HDRMode=true;assert(not h.output.original("sdr_gamma"))
end)
test("display events bypass the interval and inactive output stays idle",function()
    local previous,now=os.clock,0
    os.clock=function() return now end
    local h=boot()
    h.cfg.custom_sdr_gamma=true;h.cfg.sdr_gamma=.9;h.tick()
    local calls=h.calls
    for i=1,10 do h.tick() end
    assert(h.calls==calls)
    h.display.Gamma=.8;h.tick();assert(h.display.Gamma==.8)
    h.hooks["app.GUIOptionBrightness"][2](0);h.tick()
    assert(h.display.Gamma==.9 and h.output.original("sdr_gamma")==.8)
    h.display.HDRMode=true
    now=.26;h.tick();assert(h.display.Gamma==.8)
    h.cfg.enabled=false;h.tick()
    calls=h.calls
    now=10;h.tick();assert(h.calls==calls)
    os.clock=previous
end)

test("a narrow negative lower limit survives readback and restores",function()
    local h=boot()
    h.cfg.custom_sdr_brightness=true;h.cfg.sdr_min_brightness=-.0000005;h.cfg.sdr_max_brightness=0
    h.tick()
    assert(h.display.OutputLowerLimit==-.0000005 and h.display.OutputUpperLimit==0)
    h.output.reset()
    assert(h.display.OutputLowerLimit==0 and h.display.OutputUpperLimit==1)
end)
