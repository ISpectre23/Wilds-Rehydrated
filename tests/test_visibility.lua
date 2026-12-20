local boot,obj,near,far=dofile("tests/visibility_host.lua")
local settings=require("WildsRehydrated/settings")
local function test(name,fn)
    local previous=os.clock
    fn()
    os.clock=previous
    print("PASS visibility: "..name)
end

test("failed character registration retries and selected actors stay owned",function()
    local now=1
    os.clock=function() return now end
    local h=boot()
    local first=h.actor("Npc")
    h.cfg.disable_npc_fade=true
    h.tick(4)
    assert(not first.active and first.writes==1)
    local late=h.actor("Npc")
    late.reject=true
    h.hooks.start[1]({nil,late})
    h.hooks.start[2](0)
    assert(late.active and h.view.visibility_errors.birth)
    late.reject=false
    h.tick()
    assert(late.active)
    now=2
    h.tick()
    assert(not late.active and first.writes==1)
    h.cfg.disable_buddy_fade=true
    h.tick()
    assert(first.writes==1 and late.writes==2)
    h.v.reset()
    assert(first.active and late.active)
end)

test("scenery yields to combat only when both switches are enabled",function()
    local now=1
    os.clock=function() return now end
    local h=boot()
    h.cfg.allow_scenery_fade_in_combat=true
    h.tick(3)
    assert(h.combat_calls==0 and not h.depth._IsRequestedDisable)
    h.cfg.disable_scenery_fade=true
    h.cfg.allow_scenery_fade_in_combat=false
    for _,v in ipairs({false,true,false}) do
        h.hunter.boss=v;h.depth._IsRequestedDisable=false;h.tick()
        assert(h.depth._IsRequestedDisable and h.combat_calls==0)
    end
    h.cfg.allow_scenery_fade_in_combat=true
    h.depth._IsRequestedDisable=false;h.tick()
    assert(h.combat_calls==1 and h.depth._IsRequestedDisable)
    h.hunter.boss=true;h.depth._IsRequestedDisable=false;now=1.249;h.tick()
    assert(h.depth._IsRequestedDisable and h.combat_calls==1)
    now=1.25;h.tick()
    assert(not h.depth._IsRequestedDisable and h.combat_calls==2)
    h.cfg.allow_scenery_fade_in_combat=false;h.tick()
    assert(h.depth._IsRequestedDisable and h.combat_calls==2)
    h.cfg.allow_scenery_fade_in_combat=true;h.tick()
    assert(not h.depth._IsRequestedDisable)
    h.cfg.enabled=false;h.tick(3)
    assert(not h.depth._IsRequestedDisable and h.combat_calls==3 and not h.v.pending())
    h.cfg.enabled=true;h.hunter.boss=false;h.tick()
    assert(h.depth._IsRequestedDisable)
    h.cam._MasterPlCamera._OwnerCharacter=obj{boss=true};now=1.5;h.tick()
    assert(not h.depth._IsRequestedDisable)
    h.cfg.disable_scenery_fade=false;h.tick()
    assert(not h.depth._IsRequestedDisable and h.combat_calls==5)
end)

test("a replacement camera manager forces a combat check even before the deadline",function()
    local h=boot()
    h.cfg.disable_scenery_fade=true
    h.cfg.allow_scenery_fade_in_combat=true
    h.hunter.boss=true
    h.tick()
    h.hunter.boss=false
    h.tick(4)
    assert(not h.depth._IsRequestedDisable and h.combat_calls==1)
    local current=obj{_MasterPlCamera=h.cam._MasterPlCamera}
    sdk.get_managed_singleton=function() return current end
    h.tick()
    assert(h.depth._IsRequestedDisable and h.combat_calls==2)
    current=nil;h.tick()
    current=h.cam;h.hunter.boss=true;h.tick()
    assert(not h.depth._IsRequestedDisable and h.combat_calls==3)
end)

test("scenery reuses each camera wrapper but checks the current owner",function()
    local now=2
    os.clock=function() return now end
    local h=boot()
    local pins=0
    local function pin() pins=pins+1 end
    h.cam._MasterPlCamera.add_ref=pin
    h.cfg.disable_scenery_fade=true
    h.cfg.allow_scenery_fade_in_combat=true
    h.tick(4)
    assert(pins==1 and h.combat_calls==1)
    h.depth._IsRequestedDisable=false
    h.cam._MasterPlCamera._OwnerCharacter=obj{boss=true}
    now=2.25;h.tick()
    assert(pins==1 and not h.depth._IsRequestedDisable)
    local replacement=obj{_OwnerCharacter=h.hunter}
    replacement.add_ref=pin
    h.cam._MasterPlCamera=replacement
    now=2.5;h.tick(2)
    assert(pins==2 and h.depth._IsRequestedDisable)
    h.cfg.allow_scenery_fade_in_combat=false;h.tick()
    h.cfg.allow_scenery_fade_in_combat=true;h.tick()
    assert(pins==3)
end)

test("only a confirmed fight allows fading when detection is unavailable or fails",function()
    local now=0
    os.clock=function() now=now+.25;return now end
    local h=boot()
    h.cfg.disable_scenery_fade=true;h.cfg.allow_scenery_fade_in_combat=true
    h.tick()
    h.depth._IsRequestedDisable=false;h.hunter.broken=true;h.tick()
    assert(h.depth._IsRequestedDisable and h.view.visibility_errors.combat)
    h.depth._IsRequestedDisable=false;h.hunter.broken=false;h.hunter.boss=nil;h.tick()
    assert(h.depth._IsRequestedDisable)
    h.depth._IsRequestedDisable=false;h.cam._MasterPlCamera._OwnerCharacter=nil;h.tick()
    assert(h.depth._IsRequestedDisable and not h.view.visibility_errors.combat)
    h.depth._IsRequestedDisable=false;h.cam._MasterPlCamera=nil;h.tick()
    assert(h.depth._IsRequestedDisable and not h.view.visibility_errors.combat)
    for _,field in ipairs({"get_IsCombatBoss","_MasterPlCamera","_OwnerCharacter"}) do
        local q=boot(field)
        assert(q.v.caps.scenery and not q.v.caps.scenery_combat,field)
        q.cfg.disable_scenery_fade=true;q.cfg.allow_scenery_fade_in_combat=true;q.tick()
        assert(q.depth._IsRequestedDisable and q.combat_calls==0,field)
        q.cfg.disable_scenery_fade=false;q.tick()
        assert(not q.depth._IsRequestedDisable,field)
    end
end)

test("scenery alone protects an equal request from the camera",function()
    local h=boot()
    h.cfg.disable_scenery_fade=true
    h.cfg.allow_scenery_fade_in_combat=false
    h.tick()
    assert(h.depth._IsRequestedDisable and h.hooks.requestDisable)
    h.hooks.requestDisable[1]({[2]=h.depth})
    h.cfg.disable_scenery_fade=false;h.tick()
    assert(h.depth._IsRequestedDisable and h.combat_calls==0)
end)

test("combat and reset respect the source of outstanding camera requests",function()
    local now=0
    os.clock=function() now=now+.25;return now end
    for _,writer in ipairs({"none","another camera","game","external"}) do
        local h=boot()
        h.cfg.disable_scenery_fade=true
        h.cfg.allow_scenery_fade_in_combat=true
        h.tick()
        assert(h.depth._IsRequestedDisable)
        local before=h.hooks.requestDisable[1]
        local writes=0
        h.depth.set_field=function(o,k,v) writes=writes+1;o[k]=v end
        if writer=="another camera" then before({[2]=obj{}})
        elseif writer=="game" then
            before({[2]=h.depth})
            h.depth._IsRequestedDisable=true
        elseif writer=="external" then h.depth._IsRequestedDisable=false end
        h.hunter.boss=true
        h.tick()
        h.cfg.enabled=false
        h.v.reset()
        assert(h.depth._IsRequestedDisable==(writer=="game"))
        assert(writes==((writer=="none" or writer=="another camera") and 1 or 0))
    end
end)

test("the camera consumes the scenery request each frame",function()
    local h=boot()
    h.tick();assert(not next(h.hooks))
    h.cfg.disable_scenery_fade=true;h.tick()
    assert(h.depth._IsRequestedDisable and not h.hooks.apply)
    h.depth._IsRequestedDisable=false;h.depth.reject=true;h.tick()
    assert(h.view.visibility_errors.scenery)
    h.depth.reject=false;h.tick()
    assert(h.depth._IsRequestedDisable and not h.view.visibility_errors.scenery)
    h.depth.reject=true;h.cfg.enabled=false;h.tick()
    assert(h.depth._IsRequestedDisable and h.view.visibility_errors.scenery)
    h.depth.reject=false;h.tick()
    assert(not h.depth._IsRequestedDisable)
    h.depth._IsRequestedDisable=true;h.cfg.enabled=true;h.tick()
    h.v.reset();assert(h.depth._IsRequestedDisable)
end)

test("character switches keep local filtering, independent ownership and restore retries",function()
    local h=boot()
    local me,other,unknown=h.actor("Hunter",true),h.actor("Hunter",false),h.actor("Hunter")
    local cat,bird,npc=h.actor("Otomo"),h.actor("Porter"),h.actor("Npc")
    local dormant,charm=h.actor("Npc",nil,false),h.actor("Charm")
    h.cfg.disable_hunter_fade=true;h.cfg.hunter_fade_self_only=true;h.tick(3)
    assert(not me.active and other.active and unknown.active and cat.active and npc.active)
    h.cfg.hunter_fade_self_only=false;h.cfg.disable_buddy_fade=true;h.tick()
    assert(not other.active and not cat.active and not bird.active and npc.active)
    h.cfg.disable_npc_fade=true;h.tick()
    assert(not npc.active and charm.active and not h.hooks.checkOverlapTransparencyLevel)
    h.cfg.hunter_fade_self_only=true;h.tick()
    assert(other.active and not me.active)
    npc.reject=true;cat.dead=true;h.cfg.enabled=false;h.tick()
    assert(me.active and not cat.active and bird.active and not dormant.active and h.view.visibility_errors.overlap)
    npc.reject=false;h.v.reset();assert(npc.active and not h.view.visibility_errors.overlap)
    local q=boot("_IsMaster")
    local player=q.actor("Hunter",true)
    q.cfg.disable_hunter_fade=true;q.cfg.hunter_fade_self_only=true;q.tick()
    assert(player.active and not q.v.caps.hunter_self)
end)

test("gathering glow changes only the mesh request while enabled",function()
    local h=boot()
    h.tick()
    assert(not h.hooks.emitMesh and h.cfg.disable_gathering_glow==false)
    assert(not settings.sanitize({disable_gathering_glow=1}).disable_gathering_glow)
    h.cfg.disable_gathering_glow=true;h.tick()
    assert(settings.preset_snapshot(h.cfg).disable_gathering_glow)
    local flag="_IsRequestDisableCustomFilter"
    assert(h.cam[flag] and not h.glows and not h.hooks.emitMesh)
    h.cam[flag]=false;h.tick();assert(h.cam[flag])
    h.cam.reject=true;h.cfg.enabled=false;h.tick()
    assert(h.cam[flag] and h.view.visibility_errors.glow)
    h.cam.reject=false;h.tick()
    assert(not h.cam[flag] and not h.view.visibility_errors.glow)
    h.cam[flag]=true;h.cfg.enabled=true;h.tick()
    h.cfg.disable_gathering_glow=false;h.tick();assert(h.cam[flag])
    h.cam[flag]=false;h.cam.reject=true;h.cfg.disable_gathering_glow=true;h.tick()
    assert(h.view.visibility_errors.glow)
    h.cam.reject=false;h.tick()
    assert(h.cam[flag] and not h.view.visibility_errors.glow)
    h.v.reset();assert(not h.cam[flag])
    local q=boot(flag)
    q.cfg.disable_gathering_glow=true;q.tick()
    assert(not q.v.caps.gather_glow and not q.glows and q.v.caps.npc)
end)

test("missing methods isolate controls and toggles round trip",function()
    local h=boot("getMaterialFloat")
    assert(not h.m.caps.hair and h.s.caps.cascade_blend)
    h=boot("get_ShadowBlendBorder");assert(not h.s.caps.cascade_blend and h.m.caps.fur)
    local cfg=settings.defaults()
    for _,list in ipairs({settings.proximity_controls,settings.dither_controls}) do
        for _,c in ipairs(list) do
            assert(cfg[c.key]==false and settings.sanitize({[c.key]=1})[c.key]==false)
            cfg[c.key]=true;assert(settings.preset_snapshot(cfg)[c.key])
        end
    end
    assert(not h.hooks.emitMesh)
end)

test("starts use the initialized local flag, independent storage and exact enemy type",function()
    local now=1
    os.clock=function() return now end
    local h=boot()
    h.cfg.disable_monster_fade=true
    h.cfg.disable_hunter_fade=true
    h.cfg.hunter_fade_self_only=true
    local em,gm=h.actor(""),h.actor("")
    em.go={["app.EnemyCharacter"]=true};gm.go={}
    h.tick(4)
    assert(not em.active and gm.active and h.searches==1)
    local pre,post=table.unpack(h.hooks.start)
    local player=h.actor("Hunter",false)
    pre({nil,player})
    local outer=h.storage
    h.storage={}
    local late=h.actor("");late.go=em.go
    pre({nil,late});post(1)
    assert(not late.active and player.active and not h.storage.controller)
    h.storage=outer;player._IsMaster=true;post(2)
    assert(not player.active and not outer.controller)
    for i=1,20 do now=now+1;h.tick() end
    assert(h.searches==1 and h.unpack==1)
    local orig=h.p
    h.p=obj{[near]=.4,[far]=.3}
    h.cam._MasterPlCamera=obj{_MiniComponents=h.cam._MasterPlCamera._MiniComponents}
    now=30;h.tick()
    assert(h.unpack==2 and orig[near]==.2 and h.p[near]==1)
    h.cfg.enabled=false;h.tick()
    assert(late.active and em.active and player.active and h.p[near]==.4)
    pre({nil,late});post(1);assert(late.active)
end)

test("root tags narrow searches without bypassing controller checks",function()
    local h=boot()
    local npc,other=h.actor("Npc"),h.actor("Npc")
    other.missing=true
    h.cfg.disable_npc_fade=true;h.tick(3)
    assert(h.bits==8 and not npc.active and other.active)
    h.cfg.disable_hunter_fade=true;h.cfg.disable_buddy_fade=true;h.cfg.disable_monster_fade=true;h.tick()
    assert(h.bits==31)
    h.v.reset()
    local q=boot("Enemy")
    local legacy=q.actor("Npc")
    q.cfg.disable_npc_fade=true;q.tick(3)
    assert(not q.bits and q.searches==1 and not legacy.active)
    q.v.reset()
end)

test("activation staggers inventories and cancels an unfinished scan",function()
    local h=boot()
    local actors={}
    for i=1,60 do actors[i]=h.actor("Npc") end
    h.cfg.custom_cascade_blend=true;h.cfg.cascade_blend=0;h.cfg.disable_npc_fade=true
    h.cfg.disable_hair_dithering=true
    h.tick(3)
    assert(h.searches==1 and not h.light_scans and not h.scans)
    h.tick();assert(not actors[1].active and actors[11].active and h.light_scans==1 and not h.scans)
    h.tick();assert(h.scans==1 and actors[21].active)
    h.cfg.enabled=false;h.tick(8)
    for _,r in ipairs(actors) do assert(r.active) end
    h.cfg.enabled=true;h.tick(12)
    for _,r in ipairs(actors) do assert(not r.active) end
    assert(h.searches==2)
    h.v.reset()
end)

test("camera and small monster support degrade independently",function()
    local h=boot("app.EnemyCharacter")
    assert(h.v.caps.monster and h.v.caps.collision and not h.v.caps.small_monster)
    h.cfg.disable_monster_fade=true;h.tick(3)
    assert(h.p[near]==1 and not h.hooks.start)
    local q=boot("_MiniComponents")
    local e=q.actor("");e.go={["app.EnemyCharacter"]=true}
    q.cfg.disable_monster_fade=true;q.tick(3)
    assert(q.v.caps.monster and q.v.caps.small_monster and not q.v.caps.collision)
    assert(not e.active and q.p[near]==.2)
    q.v.reset();assert(e.active)
end)

test("losing the camera invalidates combat even if the same manager returns",function()
    os.clock=function() return 1 end
    local h=boot()
    h.cfg.disable_scenery_fade=true
    h.cfg.allow_scenery_fade_in_combat=true
    h.hunter.boss=true
    h.tick()
    assert(not h.depth._IsRequestedDisable and h.combat_calls==1)
    local singleton=sdk.get_managed_singleton
    sdk.get_managed_singleton=function() return nil end
    h.tick()
    h.hunter.boss=false
    sdk.get_managed_singleton=singleton
    h.tick()
    assert(h.depth._IsRequestedDisable and h.combat_calls==2)
end)
