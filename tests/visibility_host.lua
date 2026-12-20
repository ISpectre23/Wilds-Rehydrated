local settings=require("WildsRehydrated/settings")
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
    h.hunter=obj{boss=false}
    h.combat_calls=0
    cam._MasterPlCamera._OwnerCharacter=h.hunter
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
        get_IsCombatBoss=function(o)
            h.combat_calls=h.combat_calls+1
            if o.broken then error("Missing combat state") end
            return o.boss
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
        get_ShadowBlendBorder=function(o) h.border_reads=(h.border_reads or 0)+1;return o.value end,
        get_ShadowVarianceScale=function()return h.scale or 1 end,
        set_ShadowVarianceScale=function(_,v)
            if not h.reject_scale then h.scale=v end
            h.scale_writes=(h.scale_writes or 0)+1
        end,
        set_ShadowBlendBorder=function(o,v) if not o.reject then o.value=v end end,
        getMesh=function(o)return o end,get_ResourcePath=function(o)return o.file or "test.mesh" end,
        get_MaterialNum=function(o)return o.count or 1 end,getMaterialName=function(o)h.names=(h.names or 0)+1;return o.name end,
        get_MaterialReady=function(o)return not o.busy end,getMaterialVariableNum=function(o)return (o.alpha~=nil or o.unreadable) and 2 or 1 end,
        getMaterialVariableName=function(o,j,k)if k==1 then return o.alt or "AlphaTest_Ref" end;return o.variable or "UseTempDither" end,
        getMaterialFloat=function(o,j,k) if k==1 then o.cutoff_reads=(o.cutoff_reads or 0)+1;return o.alpha end;return o.value end,
        ["setMaterialFloat(System.UInt32, System.UInt32, System.Single)"]=function(o,j,k,v)
            if k==1 then o.writes=(o.writes or 0)+1;if not o.block then o.alpha=v end;return end
            assert(j==0 and k==0)
            o.dither_writes=(o.dither_writes or 0)+1
            if not o.reject then o.value=v end
            if h.after_write then h.after_write(o) end
        end,
        ["getComponent(System.Type)"]=function(o,t)o.calls=(o.calls or 0)+1;return o[t] end,
    }
    local function td(t)
        if missing==t then return end
        return {get_field=function(_,n)if missing~=n then return {get_data=function(_,o)if o then return o[n] end;return tags[n] end} end end,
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
    h.s=assert(loadfile("reframework/autorun/WildsRehydrated/shadows.lua"))()(h.cfg,h.view,fail)
    h.m=assert(loadfile("reframework/autorun/WildsRehydrated/materials.lua"))()(h.cfg,h.view,fail)
    function h.tick(n)
        for _=1,n or 1 do
            h.view.visibility_inventory=false
            h.v.tick();h.s.tick();h.m.tick()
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

return boot,obj,near,far
