-- Deferred hook registration ------------------------------------------------
return function(register,on_error)
    local info={state="idle"}
    local job={info=info}
    local accepted,flushed=false,false
    function job.observe(primary)
        if not accepted or info.state=="failed" then return false end
        flushed=true
        -- Auxiliary updates prove installation progressed, but only the effect hook confirms activation.
        if primary~=false then info.state="active" end
        return true
    end
    function job.ready() return accepted and flushed and info.state~="failed" end
    function job.request(wanted)
        if not wanted or info.state~="idle" then return end
        info.state="queued"
        local ok,err=pcall(function()
            register(job)
            if not re or not re.on_frame then error("REFramework frame callbacks are unavailable. Update REFramework and reset scripts.") end
            local stop=re.CallbackNextAction and re.CallbackNextAction.STOP
            local frames,done=0,false
            re.on_frame(function()
                if done then return stop end
                frames=frames+1
                -- Hook installation follows on_frame; wait until the previous flush has finished.
                if frames>=2 or info.state=="failed" then
                    done=true;flushed=true
                    if info.state=="queued" then info.state="waiting" end
                    return stop
                end
            end)
        end)
        if ok then accepted=true
        else
            info.state="failed";info.error=tostring(err)
            on_error(err)
        end
    end
    return job
end
