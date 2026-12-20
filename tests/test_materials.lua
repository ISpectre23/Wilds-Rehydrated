local settings=require("WildsRehydrated/settings")
local boot,obj=dofile("tests/visibility_host.lua")
local function test(name,fn)
    local previous=os.clock
    fn()
    os.clock=previous
    print("PASS materials: "..name)
end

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
    local last
    for i=1,13 do last=h.add("hair",1) end
    h.cfg.disable_hair_dithering=true
    h.tick(4)
    assert(last.value==1)
    h.tick()
    assert(last.value==0)
    h.m.reset()
    assert(last.value==1)
end)

test("bounded discovery, material ownership, unload and late arrivals",function()
    local now=1
    os.clock=function() return now end
    local h=boot()
    local a,b,c,u,s,t=h.add("eyelashes",.7),h.add("LongFurFace",1),h.add("glass",1),h.add("hair",1),h.add("feather",1),h.add("hair",1)
    h.tick(4);assert(not h.scans)
    h.cfg.disable_hair_dithering=true;h.tick(5)
    assert(a.value==0 and b.value==1 and c.value==1 and u.value==0)
    h.cfg.disable_fur_and_feather_dithering=true;h.tick(3)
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
end)

test("reset reports a material still owned after a rejected restoration",function()
    local h=boot()
    local m=h.add("hair",.8)
    h.cfg.disable_hair_dithering=true;h.tick(5)
    assert(m.value==0)
    m.reject=true;h.m.reset()
    assert(m.value==0 and h.failures["Material reset"]=="Some materials could not be restored. Restart the game.")
end)

test("wake duplicates, missing meshes and disabled queues are bounded",function()
    local now=1
    os.clock=function() return now end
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
    local now=1
    os.clock=function() return now end
    local h=boot()
    local m=h.add("ch07_000_0000_feather2",1)
    m.alpha=.1
    h.cfg.disable_fur_and_feather_dithering=true;h.tick(6)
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
    h.cfg.disable_fur_and_feather_dithering=true;h.tick(6)
    assert(high.value==1 and edge.value==1 and not next(h.failures))
    assert(below.value==0 and low.value==0 and low.alpha==.40)
    assert(face.value==1 and other.value==1 and not face.writes and not other.writes)
    assert(ear.value==0 and math.abs(ear.alpha-.35)<1e-6 and plume.value==0 and plume.alpha==.75)
    local late=h.add("new_fur",1)
    late.alpha=.50
    h.hooks.doAwakeBefore[1]({nil,obj{go={["via.render.Mesh"]=late}}});h.tick(2)
    assert(late.value==1 and late.alpha==.50)
    h.cfg.disable_fur_and_feather_dithering=false;h.tick(3)
    assert(ear.value==1 and ear.alpha==1 and low.value==1 and below.value==1)
    assert(not high.writes and not edge.writes and plume.value==1 and plume.alpha==.75)
    high.reject=false;high.alpha=.4;low.alpha=1
    h.cfg.disable_fur_and_feather_dithering=true;h.tick(6)
    assert(high.value==0 and low.value==1)
    h.m.reset()
    assert(high.value==1 and ear.value==1 and ear.alpha==1)
end)

test("outfits sharing feather names or a body mesh keep their own materials",function()
    local h=boot()
    local stock=h.add("ch07_000_0000_feather",1)
    stock.go.name="Body_500"
    local alternate=h.add("ch07_000_0000_feather",1)
    alternate.go.name="Body_002"
    local reused=h.add("ch07_000_0000_feather2",1)
    reused.file="Art/Model/Character/ch07/000/0090/ch07_000_0090.mesh"
    local extra=h.add("ch07_000_0000_feather3",1)
    local saddle=h.add("mt_fur",1)
    saddle.file="Art/Model/Character/ch07/901/0020/ch07_901_0020.mesh"
    local skipped={alternate,reused,extra,saddle}
    for _,m in ipairs(skipped) do m.alpha=.1 end
    stock.alpha=.1
    h.cfg.disable_fur_and_feather_dithering=true;h.cfg.feather_density=0;h.tick(6)
    assert(stock.value==0 and math.abs(stock.alpha-.65)<1e-6)
    for _,m in ipairs(skipped) do assert(m.value==1 and not m.writes) end
    h.m.reset();assert(stock.value==1 and stock.alpha==.1)
end)

test("densities coalesce edits and keep ownership independent",function()
    local h=boot()
    local ear=h.add("AirouFace",1)
    ear.file="Art/Model/Character/ch00/800/2000/ch00_800_2000.mesh"
    local a,b=h.add("ch07_000_0000_feather",1),h.add("ch07_000_0000_feather2",1)
    local plain=h.add("ch07_000_0000_feather",0)
    local other=h.add("ch91_154_0000_feather",1)
    ear.alpha,a.alpha,b.alpha,plain.alpha,other.alpha=1,.10,.10,.10,.03
    h.cfg.disable_fur_and_feather_dithering=true;h.tick(6)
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
    h.cfg.disable_fur_and_feather_dithering=false;h.tick()
    assert(ear.alpha==1 and ear.value==1 and a.alpha==.73 and b.value==.4 and b.alpha==.10)
    assert(plain.value==0 and plain.alpha==.10 and late.value==1 and late.alpha==.12)
end)

test("density retries preserve owned cutoffs through rejected edits and resets",function()
    local now=1
    os.clock=function() return now end
    local h=boot()
    local p=h.add("ch07_000_0000_feather",1)
    p.alpha=.10
    h.cfg.feather_density=.5;h.cfg.disable_fur_and_feather_dithering=true;h.tick(6)
    assert(p.alpha==.375)
    p.block=true;h.cfg.feather_density=2;h.m.density_changed();h.tick()
    assert(h.view.material_errors.density and p.alpha==.375)
    p.block=false;now=4;h.tick()
    assert(not h.view.material_errors.density and math.abs(p.alpha-.03)<1e-6)
    p.block=true;h.cfg.feather_density=1;h.m.density_changed();h.tick()
    assert(h.view.material_errors.density)
    p.block=false;h.m.reset()
    assert(p.value==1 and p.alpha==.10)
end)

test("only the outer ear changes cutoff and both values restore independently",function()
    local now=1
    os.clock=function() return now end
    for _,mode in ipairs({"external","reject","rename","normal"}) do
        local h=boot()
        local a,b,c=h.add("AirouFace",1),h.add("AirouFace",1),h.add("EarIn",1)
        a.file="Art/Model/Character/ch00/800/2000/ch00_800_2000.mesh"
        c.file=a.file
        a.alpha,b.alpha,c.alpha=1,.31,.1
        h.cfg.disable_fur_and_feather_dithering=true;h.tick(5)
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
end)

test("a permanently busy mesh expires while an owned one still restores",function()
    local now=1
    os.clock=function() return now end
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
end)

test("an advancing clock interrupts discovery within a batch",function()
    local h=boot()
    local first,second,third=h.add("hair",1),h.add("hair",1),h.add("hair",1)
    local now=1
    os.clock=function() return now end
    h.after_write=function(mesh)
        if mesh==second then now=now+.001 end
    end
    h.cfg.disable_hair_dithering=true
    h.tick(4)
    assert(first.value==0 and second.value==0 and third.value==1)
    h.tick()
    assert(third.value==0 and first.dither_writes==1 and second.dither_writes==1)
end)

test("fur with an invalid or unreadable cutoff keeps its dither",function()
    local h=boot()
    local broken,missing,normal=h.add("fur",1),h.add("fur",1),h.add("fur",1)
    broken.alpha,missing.unreadable,normal.alpha=0/0,true,.4
    h.cfg.disable_fur_and_feather_dithering=true
    h.tick(6)
    assert(broken.cutoff_reads==1 and missing.cutoff_reads==1)
    assert(broken.value==1 and not broken.dither_writes and not broken.writes)
    assert(missing.value==1 and not missing.dither_writes and not missing.writes)
    assert(normal.value==0 and not next(h.failures))
end)

test("outfit and layer select the thin endpoint at discovery and on edits",function()
    local h=boot()
    local function plume(file,body,layer)
        local m=h.add("ch07_000_0000_feather"..layer,1)
        m.alpha=.1;m.go.name=body
        m.file=string.format("Art/Model/Character/ch07/000/%04d/ch07_000_%04d.mesh",file,file)
        return m
    end
    local normal={plume(0,"Body_001","")}
    for i=2,6 do
        for _,k in ipairs({"","2"}) do normal[#normal+1]=plume(i*10,"Body_00"..(i+1),k) end
    end
    local wrong=plume(50,"Body_005","")
    local a,b=plume(150,"Body_016",""),plume(150,"Body_016","2")
    local other=plume(150,"Body_016","4")
    h.cfg.disable_fur_and_feather_dithering=true;h.cfg.feather_density=0;h.tick(20)
    local function check(m,to)
        assert(m.value==0 and math.abs(m.alpha-to)<1e-6,m.go.name..m.name)
    end
    for _,m in ipairs(normal) do check(m,.65) end
    check(a,.55);check(b,.50)
    assert(wrong.value==1 and other.value==1)
    local c=plume(150,"Body_016","3")
    h.hooks.doAwakeBefore[1]({nil,obj{go={["via.render.Mesh"]=c}}});h.tick(4);check(c,.55)
    local function edit(v) h.cfg.feather_density=v;h.m.density_changed();h.tick() end
    edit(-1);check(a,1.001);check(b,.90);check(c,1.001);check(normal[1],1.001)
    edit(-1.25);check(b,1)
    edit(-1.2525);check(b,1.001)
    edit(17/7);check(b,0);check(c,0)
    edit(.5);check(a,.325);check(b,.30);check(c,.325)
    edit(1);check(a,.10);check(b,.10);check(c,.10)
    edit(2);check(a,.03);check(b,.03);check(c,.03)
    b.alpha=.6
    h.m.reset()
    assert(a.value==1 and b.value==1 and c.value==1 and a.alpha==.10 and b.alpha==.6 and c.alpha==.10)
end)

test("late Alabaster plumes preserve matching values and independent external edits",function()
    for _,mode in ipairs({"nothing","same","external"}) do
        local h=boot()
        h.cfg.disable_fur_and_feather_dithering=true
        h.cfg.feather_density=0
        h.tick(4)
        local m=h.add("ch07_000_0000_feather3",1)
        m.go.name="Body_016"
        m.file="Art/Model/Character/ch07/000/0150/ch07_000_0150.mesh"
        m.alpha=.1
        local target=string.unpack("f",string.pack("f",.55))
        local source=obj{go={["via.render.Mesh"]=m}}
        h.hooks.doAwakeBefore[1]({nil,source})
        -- Inspect the values supplied by the game after material setup.
        if mode=="same" then m.value,m.alpha=0,target end
        h.tick(3)
        assert(m.value==0 and m.alpha==target)
        if mode=="same" then
            assert(not m.dither_writes and not m.writes)
        else
            assert(m.dither_writes==1 and m.writes==1)
        end
        if mode=="external" then m.value,m.alpha=.7,.42 end
        h.cfg.disable_fur_and_feather_dithering=false;h.tick(3)
        if mode=="nothing" then
            assert(m.value==1 and m.alpha==.1)
        elseif mode=="same" then
            assert(m.value==0 and m.alpha==target and not m.dither_writes and not m.writes)
        else
            assert(m.value==.7 and m.alpha==.42)
        end
        assert(not next(h.failures))
    end
end)
