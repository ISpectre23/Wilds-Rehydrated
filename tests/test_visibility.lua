local settings=require("WildsRehydrated/settings")
local function test(name,fn) fn();print("PASS visibility: "..name) end
local function obj(o)
    o.add_ref=function() end
    o.get_address=function() return o end
    o.get_field=function(_,k) return o[k] end
    o.set_field=function(_,k,v) if not o.reject then o[k]=v end end
    return o
end
local near,far="OverNear_Alpha_Near","OverNear_Alpha_Far"
local function boot(missing)
    local h={actors={},cfg=settings.defaults(),view={},hooks={},storage={},failures={},light=obj{value=.2},p=obj{[near]=.2,[far]=.95}}
    h.depth=obj{_IsRequestedDisable=false}
    h.unpack=0
    local holder={get_field=function(_,k) if k=="AdjustCollision" then h.unpack=h.unpack+1;return obj{_SettingParam=h.p} end end}
    local cam=obj{_MasterPlCamera=obj{_MiniComponents=holder}}
    h.cam=cam
    local meshes={get_size=function(a)return a.n end,n=0,add_ref=function()end}
    function h.add(name,v)
        local m=obj{name=name,value=v}
        meshes[meshes.n]=m;meshes.n=meshes.n+1
        return m
    end
    local methods={
        ["get_Dither()"]=function() return h.depth end,
        ["requestDrawOffGimmickGlow()"]=function() h.glows=(h.glows or 0)+1 end,
        get_CurrentScene=function() return {} end,
        ["findComponents(System.Type)"]=function(_,t)
            if t=="via.render.Mesh" then h.scans=(h.scans or 0)+1;return meshes end
            if t~="via.render.DirectionalLight" then
                h.searches=(h.searches or 0)+1
                local a=h.actors[t] or {}
                return setmetatable({get_size=function()return #a end},{__index=function(_,k)return a[k+1] end})
            end
            return {get_elements=function()return {h.light} end}
        end,
        get_ActiveTransparency=function(o)return o.active end,
        set_ActiveTransparency=function(o,v) if not o.reject then o.active=v end end,
        ["get_GameObject()"]=function(o)return o.go end,
        get_Valid=function(o)return not o.dead end,
        get_Enabled=function(o)return not o.off end,
        get_ShadowBlendBorder=function(o)return o.value end,
        set_ShadowBlendBorder=function(o,v) if not o.reject then o.value=v end end,
        getMesh=function(o)return o end,get_ResourcePath=function(o)return o.file or "test.mesh" end,
        get_MaterialNum=function()return 1 end,getMaterialName=function(o)return o.name end,
        get_MaterialReady=function(o)return not o.busy end,getMaterialVariableNum=function(o)return o.alpha and 2 or 1 end,
        getMaterialVariableName=function(o,j,k)if k==1 then return o.alt or "AlphaTest_Ref" end;return o.variable or "UseTempDither" end,
        getMaterialFloat=function(o,j,k) if k==1 then return o.alpha end;return o.value end,
        ["setMaterialFloat(System.UInt32, System.UInt32, System.Single)"]=function(o,j,k,v)
            if k==1 then if not o.block then o.alpha=v end;return end
            assert(j==0 and k==0);if not o.reject then o.value=v end
        end,
        ["getComponent(System.Type)"]=function(o,t)o.calls=(o.calls or 0)+1;return o[t] end,
    }
    local function td(t)
        if missing==t then return end
        return {get_field=function(_,n)if missing~=n then return {} end end,
            get_method=function(_,n)
                if missing==n then return end
                return {name=n,call=function(_,...)return methods[n](...) end,is_static=function()return true end}
            end}
    end
    local function identity(v)return v end
    _G.sdk={find_type_definition=td,typeof=identity,to_ptr=identity,to_int64=identity,to_managed_object=identity,
        hook=function(m,a,b) h.hooks[m.name:match("^%w+") ]={a,b} end,
        get_managed_singleton=function()return cam end}
    _G.thread={get_hook_storage=function()return h.storage end}
    local callbacks={}
    _G.re={on_frame=function(fn)callbacks[#callbacks+1]=fn end}
    local function fail(k,e)h.failures[k]=e end
    package.loaded["WildsRehydrated/managed"]=nil
    h.v=assert(loadfile("reframework/autorun/WildsRehydrated/visibility.lua"))()(h.cfg,h.view,fail)
    h.m=assert(loadfile("reframework/autorun/WildsRehydrated/materials.lua"))()(h.cfg,h.view,fail)
    function h.tick(n)
        for _=1,n or 1 do
            h.v.tick();h.m.tick()
            for _,f in ipairs(callbacks) do f() end
        end
    end
    function h.actor(family,master,enabled)
        local k="app.CameraOverlapTransparencyController"..family
        local o=obj{_IsMaster=master,active=enabled~=false}
        local name=k
        o.definition={get_full_name=function()return name end}
        o.get_type_definition=function()return o.definition end
        k="app.CameraOverlapTransparencyControllerBase"
        h.actors[k]=h.actors[k] or {}
        table.insert(h.actors[k],o)
        return o
    end
    return h
end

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

test("camera and lights retain their separate originals, including reset and external changes",function()
    for _,mode in ipairs({"master","reset","external","retry"}) do
        local h=boot()
        h.cfg.disable_monster_fade=true;h.cfg.disable_shadow_cascade_dithering=true
        h.tick();assert(h.light.value==0 and h.p[near]==1 and h.p[far]==1)
        if mode=="external" then h.light.value=.4;h.p[near]=.6 end
        if mode=="retry" then h.light.reject=true;h.p.reject=true end
        if mode=="reset" then h.v.reset() else h.cfg.enabled=false;h.tick() end
        if mode=="retry" then
            assert(h.view.visibility_errors.monster and h.view.visibility_errors.shadow)
            h.light.reject=false;h.p.reject=false;h.tick()
        end
        assert(h.light.value==(mode=="external" and .4 or .2))
        assert(h.p[near]==(mode=="external" and .6 or .2) and h.p[far]==.95)
    end
end)

test("bounded discovery, material ownership, unload and late arrivals",function()
    local now,old=1,os.clock
    os.clock=function()return now end
    local h=boot()
    local a,b,c,u,s,t=h.add("eyelashes",.7),h.add("LongFurFace",1),h.add("glass",1),h.add("hair",1),h.add("feather",1),h.add("hair",1)
    h.tick(4);assert(not h.scans)
    h.cfg.disable_hair_dithering=true;h.tick(5)
    assert(a.value==0 and b.value==1 and c.value==1 and u.value==0)
    h.cfg.disable_fur_dithering=true;h.tick(3)
    assert(s.value==0 and b.value==0)
    local late=h.add("beard_hair",.8)
    local scans=h.scans
    local source=obj{go={["via.render.Mesh"]=late}}
    late.busy=true
    h.hooks.doAwakeBefore[1]({nil,source})
    h.hooks.doAwakeBefore[1]({nil,source})
    h.tick(4);assert(late.value==.8)
    late.busy=false;now=4;h.tick(4);assert(late.value==0 and h.scans==scans)
    local delayed=obj{}
    h.hooks.doAwakeBefore[1]({nil,delayed});h.tick()
    local ear=h.add("earin",1)
    delayed.go={["via.render.Mesh"]=ear}
    now=5;h.tick();assert(ear.value==0 and h.scans==scans)
    u.dead=true;t.file="replacement.mesh";b.value=.3
    h.cfg.disable_hair_dithering=false;h.tick()
    assert(a.value==.7 and late.value==.8 and u.value==0 and t.value==0 and s.value==0)
    s.reject=true;h.cfg.enabled=false;h.tick()
    assert(h.view.material_errors.restore and s.value==0)
    s.reject=false;now=8;h.tick()
    assert(s.value==1 and b.value==.3)
    local n=h.scans
    h.hooks.doAwakeBefore[1]();now=16;h.tick(4);assert(h.scans==n)
    h.cfg.enabled=true;h.tick(4);assert(s.value==0)
    h.m.reset();assert(s.value==1)
    os.clock=old
end)

test("reset reports a material still owned after a rejected restoration",function()
    local h=boot()
    local m=h.add("hair",.8)
    h.cfg.disable_hair_dithering=true;h.tick(5)
    assert(m.value==0)
    m.reject=true;h.m.reset()
    assert(m.value==0 and h.failures["Material reset"]=="Some materials could not be restored. Restart the game.")
end)

test("gathering glow changes only the mesh request while enabled",function()
    local h=boot()
    h.tick()
    assert(not h.hooks.emitMesh and h.cfg.disable_gathering_glow==false)
    assert(not settings.sanitize({disable_gathering_glow=1}).disable_gathering_glow)
    h.cfg.disable_gathering_glow=true;h.tick()
    assert(settings.preset_snapshot(h.cfg).disable_gathering_glow)
    assert(h.glows==1 and not h.hooks.emitMesh)
    h.cfg.enabled=false;h.tick();assert(h.glows==1)
    h.cfg.enabled=true;h.cfg.disable_gathering_glow=false;h.tick();assert(h.glows==1)
    h.cfg.disable_gathering_glow=true;h.v.reset();assert(h.glows==1)
    local q=boot("requestDrawOffGimmickGlow()")
    q.cfg.disable_gathering_glow=true;q.tick()
    assert(not q.v.caps.gather_glow and not q.glows and q.v.caps.npc)
end)

test("missing methods isolate controls and toggles round trip",function()
    local h=boot("getMaterialFloat")
    assert(not h.m.caps.hair and h.v.caps.shadow)
    h=boot("get_ShadowBlendBorder");assert(not h.v.caps.shadow and h.m.caps.coat)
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
    local now,old=1,os.clock
    os.clock=function()return now end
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
    os.clock=old
end)

test("wake duplicates, missing meshes and disabled queues are bounded",function()
    local now,old=1,os.clock
    os.clock=function()return now end
    local h=boot()
    h.cfg.disable_hair_dithering=true;h.tick(6)
    local source=obj{go={}}
    local wake=h.hooks.doAwakeBefore[1]
    wake({nil,source});wake({nil,source});h.tick(3)
    assert(source.go.calls==1)
    for i=2,12 do now=i;h.tick() end
    assert(source.go.calls==5)
    local delayed=obj{go={}}
    wake({nil,delayed});h.tick()
    local queued=obj{go={}}
    wake({nil,queued})
    h.cfg.enabled=false;h.tick()
    now=16;h.cfg.enabled=true;h.tick(6)
    assert(delayed.go.calls==1 and not queued.go.calls)
    os.clock=old
end)

test("only the outer ear changes cutoff and both values restore independently",function()
    local now,old=1,os.clock
    os.clock=function()return now end
    for _,mode in ipairs({"external","reject","rename","normal"}) do
        local h=boot()
        local a,b,c=h.add("AirouFace",1),h.add("AirouFace",1),h.add("EarIn",1)
        a.file="Art/Model/Character/ch00/800/2000/ch00_800_2000.mesh"
        c.file=a.file
        a.alpha,b.alpha,c.alpha=1,.31,.1
        h.cfg.disable_fur_dithering=true;h.tick(5)
        assert(a.value==0 and math.abs(a.alpha-.45)<1e-6 and b.alpha==.31 and c.alpha==.1)
        if mode=="external" then a.value=.4;a.alpha=.6
        elseif mode=="reject" then a.block=true
        elseif mode=="rename" then a.alt="Other" end
        h.cfg.enabled=false;h.tick()
        if mode=="reject" then
            assert(h.view.material_errors.restore)
            now=now+4;a.block=false;h.tick()
        end
        if mode=="rename" then assert(a.alpha<.5)
        elseif mode=="external" then assert(a.alpha==.6 and a.value==.4)
        else assert(a.value==1 and a.alpha==1) end
    end
    os.clock=old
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

test("a permanently busy mesh expires while an owned one still restores",function()
    local now,old=1,os.clock
    os.clock=function()return now end
    local h=boot()
    local m=h.add("hair",1)
    h.cfg.disable_hair_dithering=true;h.tick(6)
    local late=obj{name="hair",value=.8,busy=true}
    local source=obj{go={["via.render.Mesh"]=late}}
    h.hooks.doAwakeBefore[1]({nil,source})
    for i=2,12 do now=i;h.tick() end
    late.busy=false;now=13;h.tick()
    assert(late.value==.8 and source.go.calls==5)
    m.busy=true;h.cfg.enabled=false;h.tick()
    for i=1,12 do now=now+3;h.tick() end
    assert(m.value==0)
    m.busy=false;now=now+3;h.tick()
    assert(m.value==1)
    os.clock=old
end)
