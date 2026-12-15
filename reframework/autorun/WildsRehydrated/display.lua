-- Display settings ---------------------------------------------------------
local finite=require("WildsRehydrated/settings").finite
local function method(owner,name)
    local t=sdk.find_type_definition(owner)
    return t and t:get_method(name)
end
local function equal(a,b)
    if type(a)=="number" and type(b)=="number" then
        return math.abs(a-b)<=0.000001*math.max(1,math.abs(a),math.abs(b))
    end
    return a==b
end
return function(cfg,status,fail,effective,recovered)
    recovered=recovered or function() end
    local api={caps={}}
    local caps=api.caps
    local stopping
    local function guarded(key,fn,...)
        local ok,err=pcall(fn,...)
        if ok then recovered(key) else fail(key,err) end
        return ok
    end
    -- SDR output ------------------------------------------------------------
    local display="via.render.DisplaySettings"
    local function static(name)
        local m=method(display,name)
        if m and m:is_static() then return m end
    end
    local function property(name)
        return {get=static("get_"..name),set=static("set_"..name)}
    end
    local hdr=static("get_HDRMode")
    local sdr_gamma,lower,upper=property("Gamma"),property("OutputLowerLimit"),property("OutputUpperLimit")
    local overlay=property("UseSDRBrightnessOptionForOverlay")
    local function supported(d) return d.get and d.set end
    caps.sdr_gamma=not not (hdr and supported(sdr_gamma) and supported(overlay))
    caps.sdr_brightness=not not (hdr and supported(lower) and supported(upper) and supported(overlay))
    function api.refresh_status()
        local v=hdr and hdr:call(nil)
        status.hdr=type(v)=="boolean" and (v and "HDR" or "SDR") or nil
        return status.hdr=="SDR"
    end
    local display_values={sdr_gamma=sdr_gamma,sdr_min_brightness=lower,sdr_max_brightness=upper}
    function api.original(key)
        local d=display_values[key]
        if not d or not d.get or not api.refresh_status() then return end
        local value=d.get:call(nil)
        if not finite(value) then return end
        if d.last~=nil and equal(value,d.last) then return d.before end
        return value
    end
    local function plan(d,active,value)
        local current=d.get:call(nil)
        assert(finite(current) or (d==overlay and type(current)=="boolean"),"Invalid display setting")
        if d.last~=nil and not equal(current,d.last) then d.before,d.last=nil,nil end
        d.current,d.target,d.active=current,current,active
        if active then d.target=value elseif d.last~=nil then d.target=d.before end
    end
    local function write(d)
        if not equal(d.current,d.target) then
            if d.last==nil then d.before=d.current end
            local previous=d.last
            d.last=d.target
            local value=d.target
            if d~=overlay then value=value+0.0 end
            local ok,err=pcall(d.set.call,d.set,nil,value)
            local read=d.get:call(nil)
            if not equal(read,d.target) then
                if equal(read,d.current) then d.last=previous end
                error(err or "Display setting was not accepted")
            end
            if not ok then error(err) end
        end
        if not d.active then d.before,d.last=nil,nil end
    end
    local function brightness(active)
        plan(lower,active,cfg.sdr_min_brightness)
        plan(upper,active,cfg.sdr_max_brightness)
        if lower.target>=upper.target then
            -- Never restore an inverted interval over a newer external value.
            if not lower.active and not upper.active then
                lower.before,lower.last,upper.before,upper.last=nil,nil,nil,nil
                return
            end
            error("Brightness interval is not ordered")
        end
        if lower.target>=upper.current then write(upper);write(lower)
        else write(lower);write(upper) end
    end
    local function update_display()
        local g=not stopping and cfg.enabled and caps.sdr_gamma and cfg.custom_sdr_gamma
        local b=not stopping and cfg.enabled and caps.sdr_brightness and cfg.custom_sdr_brightness
        if not g and not b and sdr_gamma.last==nil and lower.last==nil and upper.last==nil and overlay.last==nil then return end
        local ok,sdr=pcall(api.refresh_status)
        if ok then recovered("Read display mode") else status.hdr=nil;fail("Read display mode",sdr) end
        g,b=g and ok and sdr,b and ok and sdr
        if g or b then plan(overlay,true,true);write(overlay) end
        if g or sdr_gamma.last~=nil then plan(sdr_gamma,g,cfg.sdr_gamma);write(sdr_gamma) end
        if b or lower.last~=nil or upper.last~=nil then guarded("SDR brightness",brightness,b) end
        if not g and not b and overlay.last~=nil then plan(overlay,false);write(overlay) end
    end
    -- The brightness menu previews edits before it closes. Catch those edits
    -- and HDR changes on a timer, then check the committed values on close.
    local interval=require("WildsRehydrated/interval")(.25)
    local close=method("app.GUIOptionBrightness","onClose()")
    local dirty,watch=true,false
    local hook
    if close and sdk.hook then
        local function closed(ret)
            if watch then dirty=true;hook.observe() end
            return ret
        end
        hook=require("WildsRehydrated/hooks")(function() sdk.hook(close,nil,closed) end,
            function(err) fail("Observe brightness menu",err) end)
    end
    function api.changed(key)
        if not key or key=="enabled" or key:find("sdr_",1,true) then dirty=true end
    end
    function api.pending()
        return sdr_gamma.last~=nil or lower.last~=nil or upper.last~=nil or overlay.last~=nil
    end
    function api.tick()
        local wanted=not stopping and cfg.enabled and
            (caps.sdr_gamma and cfg.custom_sdr_gamma or caps.sdr_brightness and cfg.custom_sdr_brightness)
        if not wanted and not watch and not api.pending() then return end
        if wanted and not watch and hook then hook.request(true) end
        if wanted and not interval.due(dirty or not watch) then return end
        watch,dirty=wanted,false
        if not guarded("SDR gamma",update_display) then dirty=true end
    end
    function api.reset()
        stopping=true
        api.tick()
    end
    return api
end
