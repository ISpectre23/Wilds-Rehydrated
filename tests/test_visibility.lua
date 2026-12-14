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
    assert(not h.m.caps.hair and h.s.caps.shadow)
    h=boot("get_ShadowBlendBorder");assert(not h.s.caps.shadow and h.m.caps.fur)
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
    h.cfg.disable_shadow_cascade_dithering=true;h.cfg.disable_npc_fade=true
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
