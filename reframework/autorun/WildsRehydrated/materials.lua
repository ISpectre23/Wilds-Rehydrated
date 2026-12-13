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
    api.caps.hair,api.caps.coat=true,true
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
    local cutoff=string.unpack("f",string.pack("f",.45))
    local function ear(o,j,s)
        for k=0,variables:call(o,j)-1 do
            if variable:call(o,j,k)=="AlphaTest_Ref" then
                local v=read:call(o,j,k)
                if finite(v) and v~=cutoff then
                    s.alpha,s.threshold=k,v
                    set(o,j,k,cutoff)
                end
                return
            end
        end
    end
    local function restore_slot(o,j,r)
        if j>=count:call(o) or label:call(o,j)~=r.name then return end
        local n=variables:call(o,j)
        if r.alpha and r.alpha<n and variable:call(o,j,r.alpha)=="AlphaTest_Ref" then
            local v=read:call(o,j,r.alpha)
            assert(finite(v),"Could not read the ear cutoff.")
            if v==cutoff then set(o,j,r.alpha,r.threshold) end
            r.alpha=nil
        end
        if r.index>=n or variable:call(o,j,r.index)~="UseTempDither" then return end
        local v=read:call(o,j,r.index)
        assert(finite(v),"Could not read the material.")
        if v==0 then set(o,j,r.index,r.before) end
    end
    local function reconcile(id,r,wanted)
        local o=r.mesh
        if not valid:call(o) then owned[id]=nil;return end
        if not ready:call(o) then return true end
        local file=filename(o)
        if not file then return true end
        if file~=r.file then owned[id]=nil;return end
        for j,s in pairs(r.slots) do
            if wanted&s.kind==0 then
                restore_slot(o,j,s)
                r.slots[j]=nil
            end
        end
        if not next(r.slots) then owned[id]=nil end
    end
    local retry=false
    local function restore(wanted)
        retry=false
        local failure
        for id,r in pairs(owned) do
            local ok,result=pcall(reconcile,id,r,wanted)
            if not ok then failure=result end
            if not ok or result then retry=true end
        end
        if failure then problem("restore",failure)
        elseif not retry then errors.restore=nil end
    end
    local function inspect(o)
        if not o or not valid:call(o) then return end
        if not ready:call(o) then return true end
        local id=address(o)
        local r=owned[id]
        for j=0,count:call(o)-1 do
            local name=label:call(o,j)
            local kind=name and group(name)
            if kind and mask&kind~=0 then
                for k=0,variables:call(o,j)-1 do
                    if variable:call(o,j,k)=="UseTempDither" then
                        local v=read:call(o,j,k)
                        if finite(v) and v~=0 then
                            local file=filename(o)
                            if not file then return true end
                            if not r or r.file~=file then
                                r={mesh=o,file=file,slots={}}
                                o:add_ref()
                                owned[id]=r
                            end
                            local s=r.slots[j]
                            if not s or s.name~=name or s.index~=k then
                                s={name=name,index=k,kind=kind}
                                r.slots[j]=s
                            end
                            s.before=v
                            set(o,j,k,0.0)
                            if name=="AirouFace" and file==outer then ear(o,j,s) end
                        end
                        break
                    end
                end
            end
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
        for i=1,64 do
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
            if os.clock()-started>=.001 then return end
        end
    end
    local sweep=interval(2)
    function api.tick()
        local wanted=not stopped and cfg.enabled and
            ((cfg.disable_hair_dithering and 1 or 0)|(cfg.disable_fur_dithering and 2 or 0)) or 0
        if wanted~=mask then
            mask,dirty,array=wanted,wanted~=0,nil
            if mask==0 then pending,head,tail,waiting,last={},nil,nil,nil,nil end
            sweep.reset()
            restore(mask)
        elseif retry and (stopped or sweep.due()) then restore(mask)
        elseif next(owned) and sweep.due() then
            for id,r in pairs(owned) do
                if not valid:call(r.mesh) then owned[id]=nil end
            end
        end
        if mask==0 then return end
        job.request(true)
        if not job.ready() then return end
        local ok,err=pcall(advance)
        if not ok then problem("scan",err) else errors.scan=nil end
    end
    function api.reset()
        stopped=true
        api.tick()
        if next(owned) then problem("reset","Some materials could not be restored. Restart the game.") end
    end
    return api
end
