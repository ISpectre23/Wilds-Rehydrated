-- Test helpers --------------------------------------------------------------
local settings = assert(loadfile("reframework/autorun/WildsRehydrated/settings.lua"))()
local count = 0
local function check(v, m) assert(v, m) end
local function eq(a, b, m) check(a == b, (m or "mismatch") .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
local function test(name, fn) fn(); count = count + 1; print("PASS " .. name) end


test("preset slots preserve holes and sanitize names and settings", function()
    local cfg=settings.defaults()
    eq(settings.preset_slots,5);eq(cfg.enabled,true)
    local slots=settings.sanitize_slots({["5"]={name="  #Test ",settings={enabled=false}},["6"]={settings={}}})
    check(slots[1]==nil and not slots[6])
    eq(slots[5].name,"Test")
    settings.apply_preset(cfg,slots[5].settings)
    eq(cfg.enabled,false)
    check(not settings.change(cfg,"unknown",1))
    check(not settings.finite(0/0) and not settings.finite(math.huge) and settings.finite(0))
    check(not settings.change(cfg,"lut_overrides",{}))
end)
