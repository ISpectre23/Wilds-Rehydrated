local settings = require("WildsRehydrated/settings")
local M = {}
M.update_message = "Custom LUTs need a newer REFramework build. Update REFramework to use them."

function M.supported()
    return fs and type(fs.glob) == "function" and io and type(io.open) == "function"
end
local file_root = "stm/" .. settings.directory
local payload_size = 512 * 33 * 33

local unsupported = "Unsupported LUT format. Export as Monster Hunter Wilds in ReShade LUT Baker. Then press Refresh custom LUTs."
local invalid_length = "Invalid LUT file length. Expected a complete 33 x 33 x 33 export. Then press Refresh custom LUTs."
local read_error = "Could not read the LUT file. Then press Refresh custom LUTs."

-- Validate the container layout before giving it to the texture loader.
function M.validate(header, length)
    if not header or #header ~= 108 or length <= 108 or length > payload_size + 65536 + 64 then
        return false, invalid_length
    end
    local magic, version, w, h, d, images, mip_header, format, swizzle, cube, flags, extra,
        mip_offset, pitch, slice_size, compressed, offset, codec, inverse, tiles, decoded, last =
        string.unpack("<c4I4I2I2I2BBI4i4I4I4I8I8I4I4I4I4BBI2I4I4", header)
    if magic ~= "TEX\0" or version ~= 241106027 or w ~= 33 or h ~= 33 or d ~= 33
        or images ~= 1 or mip_header ~= 16 or format ~= 10 or swizzle ~= -1 or cube ~= 0
        or flags ~= 0x700 or extra ~= 0 or mip_offset ~= 56 or pitch ~= 512 or slice_size ~= 16896
        or offset ~= 0 or codec ~= 4 or inverse ~= 0xfb then return false, unsupported end
    if compressed ~= length - 64 or tiles ~= 9 or decoded ~= 1 + (payload_size % 65536) * 4 then
        return false, invalid_length
    end

    local bytes = length - 108
    local previous = 0
    for index = 1, 8 do
        local boundary = string.unpack("<I4", header, 73 + index * 4)
        if boundary <= previous or boundary >= bytes or boundary % 4 ~= 0 then return false, invalid_length end
        previous = boundary
    end
    if bytes % 4 ~= 0 or last ~= bytes - previous then return false, invalid_length end
    return true
end

function M.scan()
    if not M.supported() then error(M.update_message, 0) end
    local files = fs.glob([[.*[\\/][cC][uU][sS][tT][oO][mM]_[lL][uU][tT][\\/].*]], "$natives")
    assert(type(files) == "table", "The custom LUT folder could not be scanned.")
    local entries, seen = {}, {}
    for _, file in ipairs(files) do
        if type(file) == "string" then
            local relative = file:gsub("\\", "/")
            local normalized = relative:lower()
            if normalized:sub(1,#file_root) == file_root and normalized:sub(-#settings.suffix) == settings.suffix then
                local name = relative:sub(#file_root+1,-#settings.suffix-1)
                local id = settings.custom_lut_id("custom:" .. name)
                if id and not seen[id] then
                    local entry = {id = id, label = "Custom - " .. name:sub(1,-5), path = settings.directory .. name}
                    entries[#entries+1], seen[id] = entry, entry
                end
            end
        end
    end
    table.sort(entries, function(a,b) return a.id < b.id end)
    return entries, seen
end

local function inspect(entry)
    if not io or type(io.open) ~= "function" then return false, M.update_message end
    local opened, file = pcall(io.open, "$natives/STM/" .. entry.path .. settings.suffix, "rb")
    if not opened or not file then return false, "The file is missing or unreadable. Check the custom LUT folder and refresh." end
    local ok, valid, reason = pcall(function()
        local header, err = file:read(108)
        local length = file:seek("end")
        if err or not length or (length >= 108 and (not header or #header < 108)) then
            return false, read_error
        end
        return M.validate(header, length)
    end)
    local closed, result, err = pcall(file.close, file)
    if not ok or not closed or result == false or err then return false, read_error end
    return valid, reason
end

-- A successful scan replaces the entries, including any failed checks.
function M.check(entry)
    if entry.valid == nil then entry.valid, entry.error = inspect(entry) end
    return entry.valid, entry.error
end

-- Keep saved choices ready even while replacement is off. An override may
-- refer to the same file as the global choice or another game path.
function M.pending_checks(cfg, indexed)
    local queue, seen
    local function add(id)
        local entry = indexed[id]
        if not entry or entry.valid ~= nil or (seen and seen[id]) then return end
        if not queue then queue, seen = {next = 1}, {} end
        seen[id] = true
        queue[#queue+1] = entry
    end
    add(cfg.replacement_lut)
    for _, id in pairs(cfg.lut_overrides) do add(id) end
    return queue
end

return M
