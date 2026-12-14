local boot=dofile("tests/render_host.lua")
local function test(name,fn) fn();print("PASS exposure: "..name) end

test("steady exposure and rendering updates reuse storage",function()
    local h=boot()
    h.cfg.custom_exposure=true;h.cfg.exposure=1
    h.cfg.disable_lens_distortion=true;h.cfg.custom_sdr_gamma=true;h.cfg.sdr_gamma=.8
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
    h.cfg.custom_exposure=true;h.cfg.exposure=1;h.tick();h.run()
    h.tone.EV=7
    h.cfg.custom_exposure=false;h.tick()
    assert(h.tone.EV==7)
end)

test("exposure uses one fresh application and keeps game modes",function()
    local h=boot()
    h.cfg.custom_exposure=true;h.cfg.exposure=2
    h.tick();h.run();assert(h.tone.EV==4 and h.tone.AutoExposure==0)
    h.tick();h.tick();assert(h.tone.EV==4)
    h.run(2,15);assert(h.tone.AutoExposure==2)
    h.run(0,3);assert(h.tone.EV==5)
    h.exposure.reset();assert(h.tone.AutoExposure==0 and h.tone.EV==3)
end)
test("title, event, missing detection and foreign targets",function()
    local h=boot()
    h.cfg.custom_exposure=true;h.cfg.exposure=1;h.tick()
    h.stage="title";h.run();assert(h.tone.EV==2)
    h.stage="app.GameStateType.cIngame";h.event=true;h.run();assert(h.tone.EV==2)
    h.event=nil;h.run();assert(h.tone.EV==2)
    h.event=false;h.run();assert(h.tone.EV==3)
    h.ctrl._ToneMappingCount=2;h.run();assert(h.tone.EV==2)
    h.ctrl._ToneMappingCount=1;h.ctrl._ToneMappings[0]={};h.run();assert(h.tone.EV==2)
    assert(not boot("app.GameStateType.cIngame").exposure.caps.exposure)
end)
