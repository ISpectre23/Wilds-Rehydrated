local directory = "WildsRehydrated/"

local function result(result_ok, value)
    if not result_ok then return false, tostring(value) end
    if value ~= true then return false, "REFramework could not save the file." end
    return true
end

local M = {
    load = function(name, clean, fail)
        local ok, value = pcall(json.load_file, directory .. name .. ".json")
        if not ok then
            if fail then fail("Load " .. name, value) end
            return clean(nil)
        end
        return clean(value)
    end,
    save = function(name, value)
        return result(pcall(json.dump_file, directory .. name .. ".json", value))
    end,
}
-- Delayed writes ------------------------------------------------------------
function M.deferred(write,clock)
    clock=clock or os.clock
    local pending,deadline,previous=false,nil,nil
    local invalid_frames,invalid_limit,delay=0,21,.35
    local function time()
        local ok,now=pcall(clock)
        if ok and type(now)=="number" and now==now and now>=0 and now<math.huge then return now end
    end
    local function schedule(seconds)
        delay=seconds
        local now=time()
        deadline=now and now+seconds or nil;previous=now
        -- Approximate the delay at 60 FPS when the clock is unavailable.
        invalid_frames=0;invalid_limit=math.max(1,math.ceil(seconds*60))
    end
    local function attempt()
        local ok,result=pcall(write)
        if ok and result==true then pending=false;deadline=nil;return true end
        pending=true;schedule(1)
        if not ok then return false,result end
        return false
    end
    local api={}
    function api.mark() pending=true;schedule(.35) end
    function api.pending() return pending end
    function api.flush(force)
        if pending or force then return attempt() end
        return true
    end
    function api.tick()
        if not pending then return false end
        local now=time()
        if now then
            if not deadline or (previous and now<previous) then deadline=now+delay end
            previous=now;invalid_frames=0
            if now>=deadline then return attempt() end
        else
            previous=nil;deadline=nil;invalid_frames=invalid_frames+1
            if invalid_frames>=invalid_limit then return attempt() end
        end
        return false
    end
    return api
end
return M
