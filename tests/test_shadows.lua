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
    h.cfg.custom_cascade_blend=true;h.cfg.cascade_blend=0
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
        local now=1;os.clock=function() return now end
        local h=boot()
        h.cfg.disable_monster_fade=true;h.cfg.custom_cascade_blend=true;h.cfg.cascade_blend=0
        h.tick(4);assert(h.light.value==0 and h.p[near]==1 and h.p[far]==1)
        if mode=="external" then h.light.value=.4;h.p[near]=.6 end
        if mode=="retry" then h.light.reject=true;h.p.reject=true end
        if mode=="reset" then h.v.reset();h.s.reset() else h.cfg.enabled=false;h.tick() end
        if mode=="retry" then
            assert(h.view.visibility_errors.monster and h.view.shadow_errors.shadow)
            h.light.reject=false;h.p.reject=false;now=now+.75;h.tick()
        end
        assert(h.light.value==(mode=="external" and .4 or .2))
        assert(h.p[near]==(mode=="external" and .6 or .2) and h.p[far]==.95)
    end
end)

test("shadow settings keep separate originals across controller calls and later writers",function()
    for _,mode in ipairs({"nothing","same","external","retry"}) do
        local now=1;os.clock=function() return now end
        local h=boot()
        h.scale=1.5
        local c=h.cfg
        c.custom_cascade_blend,c.custom_shadow_variance=true,true
        c.cascade_blend=.4;c.shadow_variance=5
        h.tick(4);assert(h.light.value==.4 and h.scale==7.5)
        c.cascade_blend=.1;c.shadow_variance=2
        h.tick();assert(h.light.value==.1 and h.scale==3)
        h.tick(10);assert(h.scale_writes==2)
        if mode=="external" then h.scale,h.light.value=1.2,.17
        else
            h.hooks.applyShadowSettings[1]({nil,obj{_Light=h.light}})
            assert(h.scale==1.5 and h.light.value==.2)
            if mode=="same" then h.scale,h.light.value=3,.1 end
            h.tick()
            assert(h.light.value==.1 and h.scale==(mode=="same" and 6 or 3))
        end
        c.custom_cascade_blend,c.custom_shadow_variance=false,false
        h.reject_scale=mode=="retry";h.tick()
        if mode=="retry" then
            assert(h.scale==3 and h.s.pending())
            h.reject_scale=false;now=now+.75;h.tick()
        end
        assert(h.scale==(mode=="external" and 1.2 or mode=="same" and 3 or 1.5))
        assert(h.light.value==(mode=="external" and .17 or mode=="same" and .1 or .2))
    end
end)

test("shadow hooks wait for demand and start can adopt the current blend",function()
    local h=boot()
    assert(not h.hooks.start and not h.hooks.applyShadowSettings)
    h.tick(4)
    assert(not h.hooks.start and not h.hooks.applyShadowSettings)
    h.cfg.custom_cascade_blend=true;h.cfg.cascade_blend=.12
    h.tick(4)
    assert(h.hooks.applyShadowSettings and h.light.value==.12)
    local hook=h.hooks.start
    hook[1]({nil,obj{_Light=h.light}})
    assert(h.light.value==.2)
    h.light.value=.12
    hook[2](0);h.tick()
    h.cfg.custom_cascade_blend=false;h.tick()
    assert(h.light.value==.12)
end)

test("failed shadow updates and restores wait for the retry interval",function()
    for _,variance in ipairs({false,true}) do
        local now=1
        os.clock=function() return now end
        local h=boot()
        h.cfg.custom_cascade_blend=not variance;h.cfg.cascade_blend=.08
        h.cfg.custom_shadow_variance=variance;h.cfg.shadow_variance=2
        local key=variance and "variance" or "shadow"
        local function reject(v) h.reject_scale=v;h.light.reject=v end
        for _,active in ipairs({true,false}) do
            h.cfg.enabled=active;reject(true);h.tick(5)
            assert(h.view.shadow_errors[key] and h.s.pending())
            if not variance then
                local reads=h.border_reads
                assert(reads and reads>0)
                h.tick(12)
                assert(h.border_reads==reads,"The failed blend must wait for its own retry interval")
            end
            reject(false);now=now+.74;h.tick(3)
            assert(h.view.shadow_errors[key])
            now=now+.01;h.tick()
            assert(not h.view.shadow_errors[key])
            if variance then assert(h.scale==(active and 2 or 1))
            else assert(h.light.value==(active and .08 or .2)) end
        end
        assert(not h.s.pending())
    end
end)

test("a light writer cannot force a retry while the blend is failing",function()
    local previous,now=os.clock,1
    os.clock=function() return now end
    local h=boot()
    h.cfg.custom_cascade_blend=true;h.cfg.cascade_blend=.08
    h.light.reject=true;h.tick(5)
    assert(h.view.shadow_errors.shadow)
    for i=1,10 do
        h.hooks.applyShadowSettings[1]({nil,obj{_Light=h.light}})
        local before=h.border_reads
        now=now+.06;h.tick()
        assert(h.border_reads==before and h.view.shadow_errors.shadow)
    end
    h.light.reject=false;now=1.75;h.tick()
    assert(h.light.value==.08 and not h.view.shadow_errors.shadow)
    os.clock=previous
end)
