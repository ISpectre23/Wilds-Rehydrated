local boot,obj,near,far=dofile("tests/visibility_host.lua")
local function test(name,fn)
    local previous=os.clock
    fn()
    os.clock=previous
    print("PASS shadows: "..name)
end

test("lights use one indexed inventory and discover later lights on start",function()
    local now=1
    os.clock=function() return now end
    local h=boot()
    h.cfg.disable_shadow_cascade_dithering=true
    h.tick(4)
    assert(h.light.value==0)
    local scans=h.light_scans
    local extra=obj{value=.5}
    local dormant=obj{value=.6,off=true}
    h.lights={h.light,extra,dormant}
    for i=1,10 do now=now+1;h.tick() end
    assert(h.light_scans==scans and extra.value==.5)
    local hook=h.hooks.start
    hook[1]({nil,obj{_Light=extra}})
    hook[2](0)
    hook[1]({nil,obj{_Light=dormant}})
    hook[2](0)
    h.tick()
    assert(extra.value==0 and dormant.value==.6)
    dormant.off=false
    now=now+1;h.tick()
    assert(dormant.value==0)
    extra.value=.35
    h.cfg.enabled=false;h.tick()
    assert(h.light.value==.2 and dormant.value==.6 and extra.value==.35)
end)

test("camera and lights retain their separate originals, including reset and external changes",function()
    for _,mode in ipairs({"master","reset","external","retry"}) do
        local h=boot()
        h.cfg.disable_monster_fade=true;h.cfg.disable_shadow_cascade_dithering=true
        h.tick(4);assert(h.light.value==0 and h.p[near]==1 and h.p[far]==1)
        if mode=="external" then h.light.value=.4;h.p[near]=.6 end
        if mode=="retry" then h.light.reject=true;h.p.reject=true end
        if mode=="reset" then h.v.reset();h.s.reset() else h.cfg.enabled=false;h.tick() end
        if mode=="retry" then
            assert(h.view.visibility_errors.monster and h.view.shadow_errors.shadow)
            h.light.reject=false;h.p.reject=false;h.tick()
        end
        assert(h.light.value==(mode=="external" and .4 or .2))
        assert(h.p[near]==(mode=="external" and .6 or .2) and h.p[far]==.95)
    end
end)
