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
    local cam=obj{_IsRequestDisableCustomFilter=false,_MasterPlCamera=obj{_MiniComponents=holder}}
    h.cam=cam
    local meshes={get_size=function(a)return a.n end,n=0,add_ref=function()end}
    function h.add(name,v)
        local m=obj{name=name,value=v}
        if name:find("ch07_000_0000_feather",1,true) then
            m.file="Art/Model/Character/ch07/000/0000/ch07_000_0000.mesh"
            m.go={name="Body_000"}
        end
        meshes[meshes.n]=m;meshes.n=meshes.n+1
        return m
    end
    local tags={Player=1,Otomo=2,Porter=4,NPC=8,Enemy=16}
    local methods={
        ["findGameObjectsWithTag(System.UInt32)"]=function(_,bits)
            h.searches=(h.searches or 0)+1
            h.bits=bits
            local key="app.CameraOverlapTransparencyControllerBase"
            local a=h.actors[key] or {}
            return setmetatable({get_size=function()return #a end,add_ref=function()end},
                {__index=function(_,k)return {[key]=a[k+1],dead=a[k+1].missing} end})
        end,
        ["get_Dither()"]=function() return h.depth end,
        ["requestDrawOffGimmickGlow()"]=function() h.glows=(h.glows or 0)+1 end,
        get_CurrentScene=function() return {} end,
        ["findComponents(System.Type)"]=function(_,t)
            if t=="via.render.Mesh" then h.scans=(h.scans or 0)+1;return meshes end
            if t~="via.render.DirectionalLight" then
                h.searches=(h.searches or 0)+1
                local a=h.actors[t] or {}
                return setmetatable({get_size=function()return #a end,add_ref=function()end},{__index=function(_,k)return a[k+1] end})
            end
            h.light_scans=(h.light_scans or 0)+1
            local a=h.lights or {h.light}
            return setmetatable({get_size=function()return #a end},{__index=function(_,k)return a[k+1] end})
        end,
        get_ActiveTransparency=function(o)return o.active end,
        set_ActiveTransparency=function(o,v) o.writes=(o.writes or 0)+1;if not o.reject then o.active=v end end,
        ["get_GameObject()"]=function(o)return o.go end,
        ["get_Name()"]=function(o)return o.name end,
        get_Valid=function(o)return not o.dead end,
        get_Enabled=function(o)return not o.off end,
        get_ShadowBlendBorder=function(o)return o.value end,
        set_ShadowBlendBorder=function(o,v) if not o.reject then o.value=v end end,
        getMesh=function(o)return o end,get_ResourcePath=function(o)return o.file or "test.mesh" end,
        get_MaterialNum=function(o)return o.count or 1 end,getMaterialName=function(o)h.names=(h.names or 0)+1;return o.name end,
        get_MaterialReady=function(o)return not o.busy end,getMaterialVariableNum=function(o)return o.alpha and 2 or 1 end,
        getMaterialVariableName=function(o,j,k)if k==1 then return o.alt or "AlphaTest_Ref" end;return o.variable or "UseTempDither" end,
        getMaterialFloat=function(o,j,k) if k==1 then return o.alpha end;return o.value end,
        ["setMaterialFloat(System.UInt32, System.UInt32, System.Single)"]=function(o,j,k,v)
            if k==1 then o.writes=(o.writes or 0)+1;if not o.block then o.alpha=v end;return end
            assert(j==0 and k==0);if not o.reject then o.value=v end
        end,
        ["getComponent(System.Type)"]=function(o,t)o.calls=(o.calls or 0)+1;return o[t] end,
    }
    local function td(t)
        if missing==t then return end
        return {get_field=function(_,n)if missing~=n then return {get_data=function()return tags[n] end} end end,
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

test("failed character registration retries and selected actors stay owned",function()
    local old,now=os.clock,1
    os.clock=function()return now end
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
    os.clock=old
end)

test("dithering options explain the visual tradeoffs",function()
    local expected={
        disable_hair_dithering={"Disable hair dithering",
            "Remove the shifting dot pattern on hair, eyebrows and eyelashes. Hair tips look sharper but more solid and less natural."},
        disable_fur_dithering={"Disable fur and feather dithering",
            "Remove the shifting dot pattern on fur and feathers. Tips look sharper but less soft and natural."},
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

test("lights use one indexed inventory and discover later lights on start",function()
    local old,now=os.clock,1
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
    os.clock=old
end)

test("camera and lights retain their separate originals, including reset and external changes",function()
    for _,mode in ipairs({"master","reset","external","retry"}) do
        local h=boot()
        h.cfg.disable_monster_fade=true;h.cfg.disable_shadow_cascade_dithering=true
        h.tick(4);assert(h.light.value==0 and h.p[near]==1 and h.p[far]==1)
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

test("cached material indices are hints, not a shared layout",function()
    local h=boot()
    local a,b,c=h.add("hair",1),h.add("hair",.7),h.add("hair",1)
    b.variable="Other"
    b.alpha,b.alt=.45,"UseTempDither"
    h.cfg.disable_hair_dithering=true;h.tick(6)
    assert(a.value==0 and b.value==.7 and b.alpha==0 and c.value==0)
    h.m.reset()
    assert(a.value==1 and b.value==.7 and b.alpha==.45 and c.value==1)
end)

test("material discovery limits a batch even on a coarse clock",function()
    local h=boot()
    local old=os.clock
    os.clock=function()return 1 end
    local last
    for i=1,13 do last=h.add("hair",1) end
    h.cfg.disable_hair_dithering=true
    h.tick(4)
    assert(last.value==1)
    h.tick()
    assert(last.value==0)
    os.clock=old
    h.m.reset()
    assert(last.value==1)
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

test("hair leaves cutoff and edge width unchanged",function()
    local h=boot()
    local meshes={}
    for i,variable in ipairs({"AlphaTest_Ref","AlphaAdjust","EdgeWidth"}) do
        local m=h.add("hair",1)
        m.alpha,m.alt=.51,variable
        meshes[i]=m
    end
    h.cfg.disable_hair_dithering=true;h.tick(5)
    for _,m in ipairs(meshes) do
        assert(m.value==0)
        if m.alt=="AlphaAdjust" then assert(math.abs(m.alpha-.51*1.36)<1e-6)
        else assert(m.alpha==.51) end
    end
    h.cfg.disable_hair_dithering=false;h.tick()
    for _,m in ipairs(meshes) do assert(m.value==1 and m.alpha==.51) end
end)

test("drag throttles updates and releases the final edit without any label reads",function()
    local old,now=os.clock,1
    os.clock=function()return now end
    local h=boot()
    local m=h.add("ch07_000_0000_feather2",1)
    m.alpha=.1
    h.cfg.disable_fur_dithering=true;h.tick(6)
    local function drag(v)
        h.cfg.feather_density=v
        h.m.density_changed("feather_density",true)
        h.tick()
    end
    h.names=0
    drag(0)
    assert(m.writes==1)
    now=1.09;drag(.2)
    assert(m.writes==1)
    now=1.101;drag(.5)
    assert(m.writes==2 and math.abs(m.alpha-.375)<1e-6)
    now=1.11;drag(2)
    assert(m.writes==2)
    h.m.finish_density();h.tick(2)
    assert(h.names==0 and m.writes==3 and math.abs(m.alpha-.03)<1e-6)
    m.count=2;drag(0);assert(m.writes==3)
    h.m.finish_density();m.count=1
    h.m.reset();assert(m.alpha==.1)
    os.clock=old
end)

test("bulk release advances in bounded batches and reset drains the rest",function()
    local h=boot()
    local meshes,actors={},{}
    for i=1,51 do
        meshes[i]=h.add("hair",1)
        actors[i]=h.actor("Npc")
    end
    local function remaining()
        local a,b=0,0
        for i=1,#actors do
            if meshes[i].value==0 then a=a+1 end
            if not actors[i].active then b=b+1 end
        end
        return a,b
    end
    h.cfg.disable_hair_dithering=true;h.cfg.disable_npc_fade=true
    for i=1,2 do
        h.cfg.enabled=true;h.tick(24)
        local m,a=remaining();assert(m==51 and a==51)
        h.cfg.enabled=false;h.tick()
        m,a=remaining();assert(m>=43 and a>=35 and m<51 and a<51)
        if i==1 then h.tick(20) else h.v.reset();h.m.reset() end
        m,a=remaining();assert(m==0 and a==0)
        local scans,searches=h.scans,h.searches
        h.tick(20);assert(h.scans==scans and h.searches==searches)
    end
end)

test("fur checks the original cutoff per slot before taking ownership",function()
    local h=boot()
    local high,edge,below,low=h.add("unknown_fur",1),h.add("unknown_fur",1),h.add("unknown_fur",1),h.add("unknown_fur",1)
    high.alpha,edge.alpha,below.alpha,low.alpha=1,.50,.499,.40
    high.reject,edge.reject=true,true
    local face,ear,other=h.add("AirouFace",1),h.add("AirouFace",1),h.add("another_fur",1)
    ear.file="Art/Model/Character/ch00/800/2000/ch00_800_2000.mesh"
    other.file=ear.file
    face.alpha,ear.alpha,other.alpha=1,1,1
    local plume=h.add("ch07_000_0000_feather",1)
    plume.alpha=.75
    h.cfg.disable_fur_dithering=true;h.tick(6)
    assert(high.value==1 and edge.value==1 and not next(h.failures))
    assert(below.value==0 and low.value==0 and low.alpha==.40)
    assert(face.value==1 and other.value==1 and not face.writes and not other.writes)
    assert(ear.value==0 and math.abs(ear.alpha-.35)<1e-6 and plume.value==0 and plume.alpha==.75)
    local late=h.add("new_fur",1)
    late.alpha=.50
    h.hooks.doAwakeBefore[1]({nil,obj{go={["via.render.Mesh"]=late}}});h.tick(2)
    assert(late.value==1 and late.alpha==.50)
    h.cfg.disable_fur_dithering=false;h.tick(3)
    assert(ear.value==1 and ear.alpha==1 and low.value==1 and below.value==1)
    assert(not high.writes and not edge.writes and plume.value==1 and plume.alpha==.75)
    high.reject=false;high.alpha=.4;low.alpha=1
    h.cfg.disable_fur_dithering=true;h.tick(6)
    assert(high.value==0 and low.value==1)
    h.m.reset()
    assert(high.value==1 and ear.value==1 and ear.alpha==1)
end)

test("outfits sharing feather names or a body mesh keep their own materials",function()
    local h=boot()
    local stock=h.add("ch07_000_0000_feather",1)
    stock.go.name="Body_500"
    local alternate=h.add("ch07_000_0000_feather",1)
    alternate.go.name="Body_001"
    local reused=h.add("ch07_000_0000_feather2",1)
    reused.file="Art/Model/Character/ch07/000/0090/ch07_000_0090.mesh"
    local extra=h.add("ch07_000_0000_feather3",1)
    local saddle=h.add("mt_fur",1)
    saddle.file="Art/Model/Character/ch07/901/0020/ch07_901_0020.mesh"
    local skipped={alternate,reused,extra,saddle}
    for _,m in ipairs(skipped) do m.alpha=.1 end
    stock.alpha=.1
    h.cfg.disable_fur_dithering=true;h.cfg.feather_density=0;h.tick(6)
    assert(stock.value==0 and math.abs(stock.alpha-.65)<1e-6)
    for _,m in ipairs(skipped) do assert(m.value==1 and not m.writes) end
    h.m.reset();assert(stock.value==1 and stock.alpha==.1)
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

test("densities coalesce edits and keep ownership independent",function()
    local h=boot()
    local ear=h.add("AirouFace",1)
    ear.file="Art/Model/Character/ch00/800/2000/ch00_800_2000.mesh"
    local a,b=h.add("ch07_000_0000_feather",1),h.add("ch07_000_0000_feather2",1)
    local plain=h.add("ch07_000_0000_feather",0)
    local other=h.add("ch91_154_0000_feather",1)
    ear.alpha,a.alpha,b.alpha,plain.alpha,other.alpha=1,.10,.10,.10,.03
    h.cfg.disable_fur_dithering=true;h.tick(6)
    local function close(value,target) assert(math.abs(value-target)<1e-6) end
    close(ear.alpha,.35)
    assert(not a.writes and not b.writes and not plain.writes)
    local scans=h.scans
    local function edit(key,value)
        settings.change(h.cfg,key,value)
        h.m.density_changed(key)
    end
    edit("fur_density",.5);edit("fur_density",0)
    assert(ear.writes==1);h.tick()
    assert(ear.writes==2 and not a.writes);close(ear.alpha,.55)
    edit("feather_density",0);h.tick()
    close(a.alpha,.65);close(b.alpha,.65);close(plain.alpha,.65)
    assert(ear.writes==2 and other.alpha==.03)
    edit("fur_density",2);edit("feather_density",2);h.tick()
    close(ear.alpha,.20);close(a.alpha,.03);close(b.alpha,.03)
    edit("fur_density",2);h.tick(10)
    assert(ear.writes==3 and a.writes==2 and b.writes==2 and h.scans==scans)
    local late=h.add("ch07_000_0000_feather2",1)
    late.alpha=.12
    h.hooks.doAwakeBefore[1]({nil,obj{go={["via.render.Mesh"]=late}}});h.tick(2)
    close(late.alpha,.03);assert(h.scans==scans)
    edit("feather_density",1);h.tick()
    assert(a.alpha==.10 and b.alpha==.10 and late.alpha==.12 and late.value==0)
    edit("feather_density",1.5);edit("fur_density",.5);h.tick()
    close(a.alpha,.065);close(ear.alpha,.45)
    a.alpha=.73;b.value=.4
    h.cfg.disable_fur_dithering=false;h.tick()
    assert(ear.alpha==1 and ear.value==1 and a.alpha==.73 and b.value==.4 and b.alpha==.10)
    assert(plain.value==0 and plain.alpha==.10 and late.value==1 and late.alpha==.12)
end)

test("density retries preserve owned cutoffs through rejected edits and resets",function()
    local old,now=os.clock,1
    os.clock=function()return now end
    local h=boot()
    local p=h.add("ch07_000_0000_feather",1)
    p.alpha=.10
    h.cfg.feather_density=.5;h.cfg.disable_fur_dithering=true;h.tick(6)
    assert(p.alpha==.375)
    p.block=true;h.cfg.feather_density=2;h.m.density_changed();h.tick()
    assert(h.view.material_errors.density and p.alpha==.375)
    p.block=false;now=4;h.tick()
    assert(not h.view.material_errors.density and math.abs(p.alpha-.03)<1e-6)
    p.block=true;h.cfg.feather_density=1;h.m.density_changed();h.tick()
    assert(h.view.material_errors.density)
    p.block=false;h.m.reset()
    assert(p.value==1 and p.alpha==.10)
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
        assert(a.value==0 and math.abs(a.alpha-.35)<1e-6 and b.alpha==.31 and c.alpha==.1)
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
