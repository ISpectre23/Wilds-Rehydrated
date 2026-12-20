-- Temporal coverage on cutout materials -------------------------------------
local address=require("WildsRehydrated/managed").get_address
local hooks=require("WildsRehydrated/hooks")
local interval=require("WildsRehydrated/interval")
local finite=require("WildsRehydrated/settings").finite
local function classify(name)
    local s=name:lower()
    if s:find("hair") or s:find("lash") or s:find("brow") or s:find("beard") then return 1 end
    if s:find("fur") or s:find("airou") or s:find("earin") or s:find("feather") then return 2 end
end

return function(cfg,view,fail)
    local api={caps={}}
    local errors={}
    view.material_errors=errors
    local function problem(key,err)
        errors[key]=tostring(err)
        fail("Material "..key,err)
    end
    local function method(t,k)
        local def=sdk.find_type_definition(t)
        return def and def:get_method(k)
    end
    local mesh="via.render.Mesh"
    local current=method("via.SceneManager","get_CurrentScene")
    local find=method("via.Scene","findComponents(System.Type)")
    local valid=method("via.Component","get_Valid")
    local ready=method(mesh,"get_MaterialReady")
    local count=method(mesh,"get_MaterialNum")
    local label=method(mesh,"getMaterialName")
    local variables=method(mesh,"getMaterialVariableNum")
    local variable=method(mesh,"getMaterialVariableName")
    local read=method(mesh,"getMaterialFloat")
    local write=method(mesh,"setMaterialFloat(System.UInt32, System.UInt32, System.Single)")
    local game_object=method("via.Component","get_GameObject()")
    local component=method("via.GameObject","getComponent(System.Type)")
    local awake=method("app.MeshSetting","doAwakeBefore()")
    local resource=method(mesh,"getMesh")
    local path=method("via.ResourceHolder","get_ResourcePath")
    local function idle() end
    api.tick,api.reset=idle,idle
    if not (current and find and valid and ready and count and label and variables and variable
        and read and write and awake and game_object and component and sdk.to_managed_object and path and resource) then return api end
    local t=sdk.typeof(mesh)
    if not t then return api end
    api.caps.hair,api.caps.fur=true,true
    local stopped,dirty=false,false
    local cache={}
    local function group(name)
        local kind=cache[name]
        if kind==nil then
            kind=classify(name) or false
            cache[name]=kind
        end
        return kind
    end
    local mask=0
    local array,pos,total
    local owned={}
    local function filename(o)
        local holder=resource:call(o)
        return holder and path:call(holder)
    end
    local function set(o,j,k,value)
        write:call(o,j,k,value)
        assert(read:call(o,j,k)==value,"The material rejected its coverage setting.")
    end
    -- Only the outer ear mesh uses this cutoff. The same material name
    -- also appears on the face and inner ear with different thresholds.
    local outer="Art/Model/Character/ch00/800/2000/ch00_800_2000.mesh"
    local fur,feathers={},{}
    local body="Art/Model/Character/ch07/000/0000/ch07_000_0000.mesh"
    local alabaster="Art/Model/Character/ch07/000/0150/ch07_000_0150.mesh"
    local outfits={
        [body]={Body_000=true,Body_001=true,Body_500=true},
        [alabaster]={Body_016=true},
    }
    for i=2,6 do
        local path=string.format("Art/Model/Character/ch07/000/00%d0/ch07_000_00%d0.mesh",i,i)
        outfits[path]={["Body_00"..(i+1)]=true}
    end
    local object_name=method("via.GameObject","get_Name()")
    local plume_layers={ch07_000_0000_feather=1,ch07_000_0000_feather2=2,ch07_000_0000_feather3=3}
    -- Mesh paths and material names can both be shared between outfits.
    -- Match the prefab too and keep the extra layer specific to Alabaster.
    local function supported(o,file,layer)
        if not layer then return not file:find("/ch07/",1,true) end
        local names=outfits[file]
        if not names or not object_name or layer==3 and file~=alabaster then return false end
        local go=game_object:call(o)
        return go and names[object_name:call(go)]
    end
    local function discard(id)
        owned[id],fur[id],feathers[id]=nil,nil,nil
    end
    -- The midpoint on feathers gives the cutoff back to the game.
    -- Each offset has the same double spacing as the target float.
    -- Adding and subtracting it rounds the cutoff without allocating a string.
    local function single(v)
        -- Exactly one still admits fully opaque tips. Stop just beyond it.
        -- Never pass a negative cutoff to the logarithm.
        if v<=0 then return 0.0 end
        if v>1 then v=1.001 end
        local offset=2.0^(29+math.floor(math.log(v,2)))
        return (offset+v)-offset
    end
    local function target(group,value)
        if group==feathers and value==1 then return nil end
        local v
        if group==fur then v=.35+(1-value)*(value<1 and .20 or .15)
        else v=.10+(1-value)*(value<1 and .55 or .07) end
        return single(v)
    end
    local fur_target,feather_target,last_feather_density
    local function layer_target(s,common)
        if s.thin and cfg.feather_density<1 then
            return single(.10+(1-cfg.feather_density)*(s.thin-.10))
        end
        return common
    end
    -- Materials can share a name without sharing their variable layout.
    -- Treat the last index as a hint and check the name before using it.
    local dither_indices,cutoff_indices,hair_indices={},{},{}
    local function locate(o,j,name,indices,key)
        local n=variables:call(o,j)
        local index=indices[name]
        if index and index<n and variable:call(o,j,index)==key then return index end
        for k=0,n-1 do
            if variable:call(o,j,k)==key then
                indices[name]=k
                return k
            end
        end
    end
    local function cutoff(o,j,s,to)
        if not to and not s.applied and not s.pending then return end
        local k=s.cutoff_index
        if not k then return end
        local v=read:call(o,j,k)
        assert(finite(v),"Could not read the material cutoff.")
        -- If readback failed after the setter ran, the next successful
        -- read tells us which write (if any) the material still holds.
        if s.pending then
            if v==s.pending then s.applied=s.pending end
            s.pending=nil
        end
        if s.applied and v~=s.applied then s.applied=nil end
        if not s.applied then s.threshold=nil end
        if not to then
            if s.applied then
                set(o,j,k,s.threshold)
                s.applied,s.threshold=nil,nil
            end
        elseif v~=to then
            local original=s.threshold or v
            s.threshold,s.pending=original,to
            set(o,j,k,to)
            s.pending=nil
            if to==original then s.applied,s.threshold=nil,nil
            else s.applied,s.threshold=to,original end
        end
    end
    -- UI edits and preset loads can coincide. Consume only the last value
    -- at the next render update, without searching the scene again.
    local changed,again,dragging,due=false,false,false,0
    function api.density_changed(key,active)
        if not key or key=="fur_density" or key=="feather_density" then
            changed,dragging=true,active==true
        end
    end
    function api.finish_density()
        dragging=false
        due=0
    end
    local function update(id,r,group,to)
        local o=r.mesh
        if not valid:call(o) then discard(id);return end
        local n=count:call(o)
        if n~=r.count then return true end
        for j,s in pairs(r.slots) do
            if s.group==group and j<n then cutoff(o,j,s,layer_target(s,to)) end
        end
    end
    local function refresh(group,to)
        for id,r in pairs(group) do
            local ok,result=pcall(update,id,r,group,to)
            if not ok then problem("density",result) end
            if not ok or result then again=true end
        end
    end
    local function apply_density()
        local f=target(fur,cfg.fur_density)
        local p=target(feathers,cfg.feather_density)
        local force=again
        changed,again=false,false
        if force or fur_target~=f then refresh(fur,f) end
        -- One layer may still change after the common cutoff reaches its end.
        if force or last_feather_density~=cfg.feather_density then refresh(feathers,p) end
        last_feather_density=cfg.feather_density
        fur_target,feather_target=f,p
        if not again then errors.density=nil end
    end
    local function restore_slot(o,j,r)
        if j>=count:call(o) or label:call(o,j)~=r.name then return end
        if r.applied or r.pending then
            r.cutoff_index=locate(o,j,r.name,cutoff_indices,"AlphaTest_Ref")
            cutoff(o,j,r,nil)
        end
        if r.hair_value then
            local k=locate(o,j,r.name,hair_indices,"AlphaAdjust")
            if k then
                local value=read:call(o,j,k)
                assert(finite(value),"Could not read the hair opacity.")
                if value==r.hair_value then set(o,j,k,r.hair_original) end
            end
            r.hair_value=nil
        end
        if not r.before or r.index>=variables:call(o,j) or variable:call(o,j,r.index)~="UseTempDither" then return end
        local v=read:call(o,j,r.index)
        assert(finite(v),"Could not read the material.")
        if v==0 then set(o,j,r.index,r.before) end
    end
    local function reconcile(id,r,wanted)
        local o=r.mesh
        if not valid:call(o) then discard(id);return end
        if not ready:call(o) then return true end
        local file=filename(o)
        if not file then return true end
        if file~=r.file then discard(id);return end
        for j,s in pairs(r.slots) do
            if wanted&s.kind==0 then
                restore_slot(o,j,s)
                r.slots[j]=nil
            end
        end
        if wanted&2==0 then fur[id],feathers[id]=nil,nil end
        if not next(r.slots) then discard(id) end
    end
    -- Pause discovery while iterating the ownership table. Removing the
    -- current entry is safe, but inserting new keys could invalidate next().
    local retry,restoring,cursor,failure=false,false
    local function begin_restore()
        retry,restoring,cursor,failure=false,true,nil,nil
    end
    local function restore(wanted)
        local budget=stopped and math.huge or 8
        while budget>0 do
            local id,r=next(owned,cursor)
            if not id then
                restoring,cursor=false,nil
                if failure then problem("restore",failure)
                elseif not retry then errors.restore=nil end
                return
            end
            cursor=id
            local ok,result=pcall(reconcile,id,r,wanted)
            if not ok then failure=result end
            if not ok or result then retry=true end
            budget=budget-1
        end
    end
    local function hair(o,j,s)
        local k=locate(o,j,s.name,hair_indices,"AlphaAdjust")
        if not k then return end
        local original=read:call(o,j,k)
        if not finite(original) or original==s.hair_value then return end
        local value=string.unpack("f",string.pack("f",original*1.36))
        if finite(value) and value~=original then
            s.hair_original,s.hair_value=original,value
            set(o,j,k,value)
        end
    end
    local function inspect(o)
        if not o or not valid:call(o) then return end
        if not ready:call(o) then return true end
        local id=address(o)
        local r=owned[id]
        local size=count:call(o)
        for j=0,size-1 do
            local name=label:call(o,j)
            local kind=name and group(name)
            if kind and mask&kind~=0 then
                local k=locate(o,j,name,dither_indices,"UseTempDither")
                if k then
                    local v=read:call(o,j,k)
                    local plume=plume_layers[name]
                    if finite(v) and (v~=0 or plume or name=="AirouFace") then
                        local file=filename(o)
                        if not file then return true end
                        if kind==2 and not supported(o,file,plume) then goto skip end
                        local bucket=plume and feathers or (name=="AirouFace" and file==outer and fur)
                        -- A high cutoff can erase entire tufts without dithering.
                        -- Check each slot before writing, even when names match.
                        if kind==2 and not bucket then
                            local ref=locate(o,j,name,cutoff_indices,"AlphaTest_Ref")
                            if ref then
                                local value=read:call(o,j,ref)
                                if not finite(value) or value>=.50 then goto skip end
                            end
                        end
                        if not r or r.file~=file then
                            discard(id)
                            r={mesh=o,file=file,slots={}}
                            o:add_ref()
                            owned[id]=r
                        end
                        r.count=size
                        local s=r.slots[j]
                        if not s or s.name~=name or s.index~=k then
                            s={name=name,index=k,kind=kind}
                            r.slots[j]=s
                        end
                        if v~=0 then
                            s.before=v
                            set(o,j,k,0.0)
                        end
                        if kind==1 then hair(o,j,s) end
                        if bucket then
                            s.cutoff_index=locate(o,j,name,cutoff_indices,"AlphaTest_Ref")
                            s.group=bucket
                            bucket[id]=r
                            local to=feather_target
                            if bucket==fur then to=fur_target end
                            s.thin=file==alabaster and (plume==2 and .50 or .55) or nil
                            cutoff(o,j,s,layer_target(s,to))
                        end
                    end
                end
            end
            ::skip::
        end
    end

    -- The wake callback can run before the mesh or its materials are ready.
    -- Keep the source alive until the game thread can resolve its mesh.
    local pending,head,tail,waiting,last={}
    local function append(r)
        if tail then tail.next=r else head=r end
        tail=r
    end
    local function enqueue(o,source)
        if not o then return end
        local id=address(o)
        if pending[id] then return end
        o:add_ref()
        local r={object=o,id=id,source=source}
        pending[id]=r
        append(r)
    end
    local function wake(args)
        enqueue(sdk.to_managed_object(args[2]),true)
    end
    local job=hooks(function(j)
        sdk.hook(awake,function(args)
            if mask==0 or not cfg.enabled or stopped or not j.observe() then return end
            local ok,e=pcall(wake,args)
            if not ok then problem("wake",e) else errors.wake=nil end
        end)
    end,function(e) problem("hook",e) end)
    local function start()
        local scene
        if current:is_static() then scene=current:call(nil)
        else scene=current:call(sdk.get_native_singleton("via.SceneManager")) end
        local found=scene and find:call(scene,t)
        if not found then return end
        found:add_ref()
        pos,total=0,found:get_size()
        array,dirty=found,false
        errors.scan=nil
    end
    local function process(r)
        local o=r.object
        if r.source then
            if not valid:call(o) then return end
            local go=game_object:call(o)
            if not go then return true end
            o=component:call(go,t)
            if not o then return true end
        end
        return inspect(o)
    end
    local function drain(now)
        local r=head
        head=r.next
        if not head then tail=nil end
        r.next=nil
        local ok,result=pcall(process,r)
        -- Limit discovery retries only. Owned materials keep their separate
        -- restoration queue until they are restored or the mesh disappears.
        r.attempts=(r.attempts or 0)+1
        if not ok then problem("queue",result);r.failed=true end
        if (not ok or result) and r.attempts<5 then
            r.due=now+.75
            if last then last.next=r else waiting=r end
            last=r
        else
            pending[r.id]=nil
            if ok and r.failed then errors.queue=nil end
        end
    end
    local function advance()
        if dirty then start();return end
        if not array and not head and not waiting then return end
        local started=os.clock()
        local retries=0
        for i=1,12 do
            if retries<8 and waiting and waiting.due<=started then
                retries=retries+1
                local r=waiting
                waiting=r.next
                if not waiting then last=nil end
                r.next=nil
                append(r)
            end
            if head and (not array or i%2==1) then
                drain(started)
            elseif array then
                if pos>=total then array=nil;return end
                local o=array[pos]
                pos=pos+1
                local ok,retry_mesh=pcall(inspect,o)
                if not ok or retry_mesh then enqueue(o,false) end
                if not ok then error(retry_mesh) end
            else return end
            if os.clock()>started then return end
        end
    end
    local sweep=interval(2)
    function api.tick()
        if mask==0 and not restoring and not retry and
            (stopped or not cfg.enabled or not (cfg.disable_hair_dithering or cfg.disable_fur_and_feather_dithering)) then return end
        local wanted=not stopped and cfg.enabled and
            ((cfg.disable_hair_dithering and 1 or 0)|(cfg.disable_fur_and_feather_dithering and 2 or 0)) or 0
        if wanted~=mask then
            if wanted&2==0 then
                changed,again,errors.density=false,false,nil
                api.finish_density()
            elseif mask&2==0 then changed=true end
            mask,dirty,array=wanted,wanted~=0,nil
            if mask==0 then pending,head,tail,waiting,last={},nil,nil,nil,nil end
            sweep.reset()
            if next(owned) then begin_restore() end
        elseif stopped or (retry and not restoring and sweep.due()) then begin_restore()
        elseif not restoring and next(owned) and sweep.due() then
            if again then changed=true end
            for id,r in pairs(owned) do
                if not valid:call(r.mesh) then discard(id) end
            end
        end
        if restoring then
            restore(mask)
            if restoring then return end
        end
        if mask==0 then return end
        if changed and mask&2~=0 then
            if not dragging then apply_density()
            else
                local now=os.clock()
                if now>=due then apply_density();due=now+.10 end
            end
        end
        job.request(true)
        if not job.ready() or view.visibility_inventory then return end
        local ok,err=pcall(advance)
        if not ok then problem("scan",err) else errors.scan=nil end
    end
    function api.pending() return restoring or retry or mask~=0 end
    function api.reset()
        stopped=true
        begin_restore()
        api.tick()
        if next(owned) then problem("reset","Some materials could not be restored. Restart the game.") end
    end
    return api
end
