-- Elapsed-time scheduling ---------------------------------------------------
return function(seconds,clock)
    clock=clock or os.clock -- On Windows, this measures elapsed time.
    local api={}
    local deadline,previous
    local pending,invalid_frames=true,0
    local fallback_frames=math.max(1,math.ceil(seconds*60))
    function api.due(force)
        local now=clock()
        local valid=type(now)=="number" and now==now and now>=0 and now<math.huge
        if valid then
            if previous and now<previous then deadline=nil end
            previous=now;invalid_frames=0
            if force or pending or not deadline or now>=deadline then
                deadline=now+seconds;pending=false;return true
            end
        else
            -- Keep retries bounded if the elapsed clock is temporarily unavailable.
            previous=nil;deadline=nil;invalid_frames=invalid_frames+1
            if force or pending or invalid_frames>=fallback_frames then
                pending=false;invalid_frames=0;return true
            end
        end
        return false
    end
    function api.reset()
        deadline=nil;previous=nil;pending=true;invalid_frames=0
    end
    return api
end
