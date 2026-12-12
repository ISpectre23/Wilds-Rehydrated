-- Cached managed-object API -------------------------------------------------
-- Resolve generic entry points once; looking them up on each object allocates.
local base=rawget(_G,"REManagedObject")
local function bind(name)
    local method=type(base)=="table" and base[name]
    if type(method)=="function" then return method end
    -- Keep the existing access path on hosts without the generic binding table.
    return function(object,...) return object[name](object,...) end
end
return {
    get_type_definition=bind("get_type_definition"),
    get_address=bind("get_address"),
    get_field=bind("get_field"),
    set_field=bind("set_field"),
    read_qword=bind("read_qword"),
}
