-- Font and session state ----------------------------------------------------
local settings = require("WildsRehydrated/settings")
local M = {}
local TITLE_TEXT = "Wilds Rehydrated"
local title_font, title_font_attempted

-- REFramework owns and caches the title font.
function M.init_title_font()
    if title_font_attempted then return end
    title_font_attempted = true
    if not (imgui and imgui.load_font and imgui.push_font and imgui.pop_font) then return end
    local base = imgui.get_default_font_size and imgui.get_default_font_size()
    local size = type(base) == "number" and base > 0 and math.floor(base * 1.625 + 0.5) or 26
    local ok, handle = pcall(imgui.load_font, "WildsRehydrated/WildsRehydratedTitle.ttf", size, {0x20, 0x7E, 0})
    if ok and type(handle) == "number" and handle >= 0 then title_font = handle end
end

-- Keep view state separate from saved settings and preset snapshots.
local selected_slot, preset_name = 1, nil
local lut_filter, catalog_view, catalog_search = 1, 1, ""

-- LUT choices ---------------------------------------------------------------
local FOLLOW = "Follow global"
local choice_cache
local function lut_choices(cfg, library)
    local entries=library and library.entries
    local scanned=library and library.scanned
    if choice_cache and choice_cache.entries==entries and choice_cache.scanned==scanned
        and choice_cache.rules_ref==cfg.lut_overrides and choice_cache.custom==cfg.replacement_lut then return choice_cache end
    local choices={labels={},ids={},indices={},rules={FOLLOW,"Vanilla"},rule_ids={[2]="vanilla"},rule_indices={vanilla=2},
        entries=entries,scanned=scanned,rules_ref=cfg.lut_overrides,custom=cfg.replacement_lut}
    local function add(replacement)
        local index=#choices.labels+1
        choices.labels[index]=replacement.label;choices.ids[index]=replacement.id;choices.indices[replacement.id]=index
        choices.rules[index+2]=replacement.label;choices.rule_ids[index+2]=replacement.id;choices.rule_indices[replacement.id]=index+2
    end
    for _,replacement in ipairs(settings.lut_replacements) do add(replacement) end
    local custom={}
    for _,entry in ipairs(entries or {}) do custom[entry.id]=entry end
    local function retain(id)
        if custom[id] then return end
        local entry=settings.lut_replacement(id)
        if entry and entry.custom then
            if scanned then entry.label=entry.label.." [missing]" end
            custom[id]=entry
        end
    end
    retain(cfg.replacement_lut)
    for _,id in pairs(cfg.lut_overrides or {}) do retain(id) end
    local order={};for id in pairs(custom) do order[#order+1]=id end;table.sort(order)
    for _,id in ipairs(order) do add(custom[id]) end
    choices.rules[1]=FOLLOW.." ("..choices.labels[choices.indices[cfg.replacement_lut]]..")"
    choice_cache=choices
    return choices
end

-- Theme and layout helpers --------------------------------------------------
-- ImGui colors store red in the low byte.
local function abgr(r, g, b, a) return ((a or 255) << 24) | (b << 16) | (g << 8) | r end
-- Draw-list paths need an explicit color. The Lua binding exposes no text color getter.
local reset_ink = 0xFFE9E9E9
local accent, muted, faint, red = abgr(217, 192, 157), abgr(183, 178, 171), abgr(137, 132, 125), 0xFF6666FF
-- Requirements use amber because their status cannot be checked.
local amber = abgr(242, 196, 92)
-- ImGuiCol indices after 18 shifted in 1.92.8; REFramework exposes no enum.
local base_theme = {
    {4, 29, 25, 20}, {5, 98, 84, 64},                        -- PopupBg, Border
    {7, 53, 47, 38}, {8, 74, 64, 50}, {9, 92, 77, 57},       -- FrameBg, FrameBgHovered, FrameBgActive
    {18, 210, 178, 134},                                      -- CheckMark
}
local accent_theme = { -- Dear ImGui <=1.92.7.
    {19, 179, 144, 92}, {20, 217, 192, 157},                 -- SliderGrab, SliderGrabActive
    {21, 92, 70, 37}, {22, 120, 91, 47}, {23, 149, 114, 62}, -- Button, ButtonHovered, ButtonActive
    {24, 54, 43, 28}, {25, 79, 61, 36}, {26, 103, 80, 47},    -- Header, HeaderHovered, HeaderActive
    {27, 98, 84, 64},                                        -- Separator
}
local PAD_X, PAD_Y, GAP, INDENT, TIP_WIDTH = 8, 5, 10, 14, 500

-- The older color layout uses ImageBorderSize <=23, or has no such field.
-- Keep default accent colors when the layout is unknown.
local function known_color_layout(style)
    if type(style) ~= "table" then return true end
    local image_border = style.ImageBorderSize
    return image_border == nil or (type(image_border) == "number" and image_border <= 23)
end
local function style_vars_available()
    local style = imgui.ImGuiStyleVar
    return type(style) == "table" and imgui.push_style_var ~= nil and imgui.pop_style_var ~= nil and Vector2f ~= nil
end

-- Theme values are immutable; reuse their Lua and native vector objects.
local theme_vars,theme_colors
local function prepare_theme()
    if not theme_vars and Vector2f then
        theme_vars={
            {"FramePadding",Vector2f.new(PAD_X,PAD_Y)},{"ItemSpacing",Vector2f.new(GAP,7)},
            {"ItemInnerSpacing",Vector2f.new(6,4)},{"FrameRounding",4.0},{"GrabRounding",4.0},
            {"WindowPadding",Vector2f.new(16,12)},{"PopupRounding",4.0},
        }
    end
    if not theme_colors and Vector4f then
        theme_colors={base={},accent={}}
        for name,list in pairs({base=base_theme,accent=accent_theme}) do
            for i,c in ipairs(list) do
                theme_colors[name][i]={c[1],Vector4f.new(c[2]/255,c[3]/255,c[4]/255,1.0)}
            end
        end
    end
end
-- Restore pushed styles before leaving the mod's tree so other menus keep their appearance.
local function push_colors(list)
    for _,c in ipairs(list) do imgui.push_style_color(c[1],c[2]) end
    return #list
end
local function push_theme()
    prepare_theme()
    local vars,colors=0,0
    local style=imgui.ImGuiStyleVar
    if style_vars_available() then
        for _,entry in ipairs(theme_vars) do
            if style[entry[1]]~=nil then imgui.push_style_var(style[entry[1]],entry[2]);vars=vars+1 end
        end
    end
    if imgui.push_style_color and imgui.pop_style_color and theme_colors then
        colors=push_colors(theme_colors.base)
        if known_color_layout(style) then colors=colors+push_colors(theme_colors.accent) end
    end
    return vars,colors
end

local function available_width()
    return math.max(1, imgui.get_window_size().x - imgui.get_cursor_pos().x - 24)
end
local function field_width() return available_width() end
-- Separate title and body metrics, and discard old layouts when font scale changes.
local body_text={sizes={},layouts={},size_count=0,layout_count=0}
local title_text={sizes={},layouts={},size_count=0,layout_count=0}
local text_cache=body_text
local function refresh_text_cache(cache)
    local size=imgui.calc_text_size("MmWw")
    local base=imgui.get_default_font_size and imgui.get_default_font_size()
    if cache.width~=size.x or cache.height~=size.y or cache.base~=base then
        cache.sizes={};cache.layouts={};cache.size_count=0;cache.layout_count=0
        cache.width,cache.height,cache.base=size.x,size.y,base
    end
end
local function text_size(value)
    local size=text_cache.sizes[value]
    if not size then
        local measured=imgui.calc_text_size(value)
        size={x=measured.x,y=measured.y}
        if text_cache.size_count>=2048 then text_cache.sizes={};text_cache.size_count=0 end
        text_cache.sizes[value]=size;text_cache.size_count=text_cache.size_count+1
    end
    return size
end
local function text_width(value) return text_size(value).x end

-- Cache wrapping as well as widths; unchanged labels need no parsing on later draws.
local function text(value,color,width)
    width=width or available_width()
    local layout=text_cache.layouts[value]
    if not layout or layout.width~=width then
        layout={width=width,lines={}}
        local function emit(line)
            line=line:gsub(" +$","")
            layout.lines[#layout.lines+1]={plain=line,format=line:gsub("%%","%%%%")}
        end
        for paragraph in (value.."\n"):gmatch("([^\n]*)\n") do
            local line=""
            for word in paragraph:gmatch("%S+") do
                if line~="" and text_width(line..word)>width then emit(line);line="" end
                if text_width(word)<=width then line=line..word
                else
                    for _,codepoint in utf8.codes(word) do
                        local char=utf8.char(codepoint)
                        if text_width(line..char)>width and line~="" then emit(line);line="" end
                        line=line..char
                    end
                end
                line=line.." "
            end
            emit(line)
        end
        if not text_cache.layouts[value] then
            if text_cache.layout_count>=512 then text_cache.layouts={};text_cache.layout_count=0 end
            text_cache.layout_count=text_cache.layout_count+1
        end
        text_cache.layouts[value]=layout
    end
    for _,line in ipairs(layout.lines) do
        -- text_colored treats its argument as a printf format.
        if color then imgui.text_colored(line.format,color) else imgui.text(line.plain) end
    end
end

local function note(value) text(value, muted) end
local function warning(value) text(value, red); imgui.spacing() end
local function caution(value) text(value, amber); imgui.spacing() end
local function hint(value, title, requirement)
    if not imgui.is_item_hovered() then return end
    imgui.begin_tooltip()
    local spaced = style_vars_available() and imgui.ImGuiStyleVar.ItemSpacing ~= nil
    if spaced then imgui.push_style_var(imgui.ImGuiStyleVar.ItemSpacing, Vector2f.new(GAP, 4)) end
    if title then text(title, accent, TIP_WIDTH); imgui.spacing() end
    local first = true
    for paragraph in (value .. "\n"):gmatch("([^\n]*)\n") do
        if not first then imgui.spacing() end
        text(paragraph, nil, TIP_WIDTH); first = false
    end
    if requirement then imgui.spacing(); text(requirement, amber, TIP_WIDTH) end
    if spaced then imgui.pop_style_var(1) end
    imgui.end_tooltip()
end
local function horizontal_rule(offset, thickness, from, to, color)
    if not (imgui.get_window_draw_list and imgui.get_cursor_screen_pos and Vector2f) then return false end
    local width = field_width()
    return pcall(function()
        local list, p = imgui.get_window_draw_list(), imgui.get_cursor_screen_pos()
        local rgb = (color or accent) & 0xFFFFFF
        local left, right = (from << 24) | rgb, (to << 24) | rgb
        list:add_rect_filled_multi_color(Vector2f.new(p.x, p.y + offset), Vector2f.new(p.x + width, p.y + offset + thickness),
            left, right, right, left)
    end)
end
local category_start_y
-- The first heading shares the category padding; later groups need separation.
local function heading(name)
    if not category_start_y or imgui.get_cursor_pos().y ~= category_start_y then
        imgui.spacing(); imgui.spacing(); imgui.spacing()
    end
    text(name:upper(), accent)
    if horizontal_rule(-4, 1, 170, 30, accent) then imgui.spacing() else imgui.separator() end
end
-- Keep nested groups visually below the main headings.
local function subheading(name)
    imgui.spacing(); imgui.spacing(); imgui.spacing()
    text(name, faint)
    if horizontal_rule(-4, 1, 170, 30, faint) then imgui.spacing() else imgui.separator() end
end
-- Keep the ### ID stable when the visible override count changes.
local function section(id,title,count,open)
    local label=(count and count>0) and (title.."  ("..count.." on)") or title
    imgui.set_next_item_open(open,2) -- ImGuiCond.Once.
    if imgui.collapsing_header(label.."###"..id) then
        imgui.indent(10);imgui.spacing()
        category_start_y=imgui.get_cursor_pos().y
        return true
    end
    imgui.spacing();imgui.spacing()
    return false
end
local function end_section()
    category_start_y=nil
    imgui.spacing();imgui.spacing();imgui.spacing();imgui.unindent(10)
    imgui.spacing();imgui.spacing()
end

local function subsection(label, open, body, force)
    imgui.set_next_item_open(open, force and 1 or 2)
    if imgui.tree_node(label) then
        imgui.spacing(); body(); imgui.spacing()
        imgui.tree_pop()
    end
end
local function error_message(name, detail, advice)
    if not detail then return end
    warning(name .. ". " .. (advice and advice .. " " or "") .. "See Error details for more information.")
    imgui.push_id(name)
    subsection("Error details", false, function() text(tostring(detail)) end)
    imgui.pop_id()
end
local function caption(label)
    text(label, muted)
    imgui.set_next_item_width(field_width())
    return "##" .. label
end
local function combo(label, value, choices) return imgui.combo(caption(label), value, choices) end

local AUTHOR = "ISpectre23"
local function title(version)
    local base = imgui.get_default_font_size and imgui.get_default_font_size()
    local sized = type(base) == "number" and base > 0
    -- Title metrics belong to a different font from the controls.
    text_cache=title_text
    if title_font ~= nil then
        local size = sized and math.floor(base * 1.625 + 0.5) or 26
        imgui.push_font(title_font, size + 0.0)
        refresh_text_cache(title_text)
        text(TITLE_TEXT, accent)
        imgui.pop_font()
    elseif sized and imgui.push_font_size and imgui.pop_font_size then
        imgui.push_font_size(math.floor(base * 1.625 + 0.5) + 0.0)
        refresh_text_cache(title_text)
        text(TITLE_TEXT, accent)
        imgui.pop_font_size()
    else
        refresh_text_cache(title_text)
        text(TITLE_TEXT, accent)
    end
    text_cache=body_text
    local tagline, tag = "The game finally looks alive.", "v" .. version .. " · by " .. AUTHOR
    text(tagline, muted)
    if available_width() >= text_width(tagline) + GAP + text_width(tag) then imgui.same_line() end
    text(tag, faint)
    if horizontal_rule(3, 2, 230, 0) then imgui.spacing(); imgui.spacing() else imgui.separator(); imgui.spacing() end
end

-- Control summaries ---------------------------------------------------------
-- Count only enabled overrides that can currently apply.
local function count(...)
    local total=0
    for i=1,select("#",...) do if select(i,...) then total=total+1 end end
    return total
end
local function active_counts(cfg, view)
    if not cfg.enabled then return {} end
    local luts = view.ready and cfg.lut_enabled
    local c=view.caps or {}
    local tone=c.tonemapping and cfg.disable_tonemapping
    local method=cfg.local_exposure_method
    local exposure=method=="off" and c.local_exposure or method=="legacy" and c.blurred_luminance
        or method=="blurred" and c.local_detail
    local volumetric_fog=c.volumetric_fog and cfg.disable_volumetric_fog
    local height_fog=c.height_fog and cfg.disable_height_fog
    local sdr=view.hdr=="SDR"
    local visibility=count(c.gather_glow and cfg.disable_gathering_glow,
        c.shadow_variance and cfg.custom_shadow_variance,c.cascade_blend and cfg.custom_cascade_blend)
    for _,list in ipairs({settings.proximity_controls,settings.dither_controls}) do
        for _,v in ipairs(list) do
            if c[v.cap] and cfg[v.key] and (v.cap~="hunter" or not cfg.hunter_fade_self_only or c.hunter_self) then
                visibility=visibility+1
            end
        end
    end
    return {visibility=visibility,color=count(luts, luts and cfg.use_lut_overrides),
        image=count(c.fxaa and cfg.disable_fxaa,c.contrast and cfg.custom_contrast and not tone,
            c.exposure and cfg.custom_exposure,exposure and cfg.custom_local_exposure,
            c.vignette and cfg.disable_vignette,c.film_grain and cfg.custom_film_grain,
            c.vignette_strength and cfg.custom_vignette_strength and not (c.vignette and cfg.disable_vignette),
            c.lens_distortion and cfg.disable_lens_distortion,sdr and c.sdr_gamma and cfg.custom_sdr_gamma,
            sdr and c.sdr_brightness and cfg.custom_sdr_brightness),
        bloom_fog=count(view.bloom_on and c.bloom_intensity and cfg.custom_bloom_intensity,
            view.bloom_on and c.bloom_threshold and cfg.custom_bloom_threshold,height_fog,
            volumetric_fog,not volumetric_fog and c.volumetric_fog_density and cfg.custom_volumetric_fog_density,
            not volumetric_fog and c.volumetric_fog_brightness and cfg.custom_volumetric_fog_brightness,
            not volumetric_fog and c.volumetric_fog_draw_distance and cfg.custom_volumetric_fog_draw_distance,
            not volumetric_fog and c.volumetric_fog_start_distance and cfg.custom_volumetric_fog_start_distance,
            not height_fog and c.height_fog_density and cfg.custom_height_fog_density,not height_fog and c.height_fog_opacity and cfg.custom_height_fog_opacity,
            not height_fog and c.height_fog_start_distance and cfg.custom_height_fog_start_distance),
        advanced=count(tone)}
end

-- Controls retain the live configuration table, which changes in place.
local reset_values={exposure=0,local_detail=1.5,bloom_intensity=1,volumetric_fog_brightness=1,volumetric_fog_density=1,
    volumetric_fog_draw_distance=1,height_fog_density=1,fur_density=1,feather_density=1,
    cascade_blend=.20,shadow_variance=1,vignette_strength_global=.30,vignette_strength_tent=.70,vignette_strength_cinematic=.45,
    grain_amount=.015,grain_strength=.25,color_noise=.25,grain_density=.50,grain_contrast=1,grain_size=1}
local use_default={fur_density=true,feather_density=true,grain_amount=true,grain_strength=true,color_noise=true,
    grain_density=true,grain_contrast=true,grain_size=true}
local display_keys={sdr_gamma=true,sdr_min_brightness=true,sdr_max_brightness=true}
local control_cache
local function controls_for(cfg,actions)
    if control_cache and control_cache.cfg==cfg and control_cache.actions==actions then return control_cache end
    local function checkbox(label, key)
        local changed, value = imgui.checkbox(label, cfg[key])
        if changed then actions.change(key, value) end
    end
    -- Rotate the whole arrow around its optically balanced center in a 36-unit square.
    local rotation=math.rad(53)
    local sine,cosine=math.sin(rotation),math.cos(rotation)
    local start=math.pi+rotation
    local finish=start+math.rad(285)
    local radius,stem,wing=8.35,4.35,2.79
    local tail_x,tail_y=radius*math.cos(finish),radius*math.sin(finish)
    local function point(cx,cy,scale,x,y)
        return Vector2f.new(cx+scale*(x*cosine-y*sine),cy+scale*(x*sine+y*cosine))
    end
    local function reset_icon(list,pos,size,disabled)
        local color=disabled and faint or reset_ink
        local scale=size/36
        local cx,cy=pos.x+18.2*scale,pos.y+18.42*scale
        local tip=point(cx,cy,scale,-radius,stem)
        local left=point(cx,cy,scale,-radius-wing,stem-wing)
        local right=point(cx,cy,scale,-radius+wing,stem-wing)

        -- Join the stem to the arc in one stroke to avoid antialiasing seams.
        list:path_clear()
        list:path_line_to(tip)
        list:path_arc_to(Vector2f.new(cx,cy),radius*scale,start,finish,32)
        list:path_stroke(color,0,2.2*scale)
        list:path_line_to(left)
        list:path_line_to(tip)
        list:path_line_to(right)
        list:path_stroke(color,0,2.4*scale)

        -- ImGui leaves the ends of open strokes flat.
        if list.add_circle_filled then
            list:add_circle_filled(Vector2f.new(cx+tail_x*scale,cy+tail_y*scale),1.1*scale,color,12)
            list:add_circle_filled(left,1.2*scale,color,12)
            list:add_circle_filled(right,1.2*scale,color,12)
        end
    end
    local dragging
    local function slider(id, key, format, description)
        local range=settings.ranges[key]
        local lo,hi=range[1],range[2]
        if key=="sdr_min_brightness" then hi=math.min(hi,cfg.sdr_max_brightness-.0001) end
        if key=="sdr_max_brightness" then lo=math.max(lo,cfg.sdr_min_brightness+.0001) end
        local size=text_size("M").y+2*PAD_Y
        local list=imgui.get_window_draw_list and imgui.get_cursor_screen_pos and Vector2f and imgui.get_window_draw_list()
        local icon=list and list.path_clear and list.path_arc_to and list.path_line_to and list.path_stroke
        local width=icon and size or text_width("Reset")+2*PAD_X
        local spacing=style_vars_available() and imgui.ImGuiStyleVar.ItemSpacing
        if spacing then imgui.push_style_var(spacing,Vector2f.new(6,7)) end
        format=format or "%.3f"
        imgui.set_next_item_width(math.max(1,field_width()-width-(spacing and 6 or GAP)))
        local changed,value=imgui.slider_float("##"..id,cfg[key],lo,hi,format)
        local density=key=="fur_density" or key=="feather_density"
        local active=density and imgui.is_item_active and imgui.is_item_active()
        if changed and settings.finite(value) then
            local typed=settings.clamp(key,value)
            if settings.fits_brightness(cfg,key,typed) then actions.change(key,typed,active) end
        end
        if active then dragging=key
        elseif dragging==key then
            dragging=nil
            if actions.finish_density then actions.finish_density() end
        end
        if description then hint(description,id) end
        imgui.same_line()
        local target=reset_values[key]
        local message=use_default[key] and "Reset to default: " or "Reset to vanilla: "
        if target==nil then
            target=actions.original and actions.original(key)
            message=display_keys[key] and "Reset to the game's value: " or "Reset to the game's value here: "
        end
        -- Do not reset the other endpoint to make an invalid interval fit.
        local valid=settings.finite(target) and target==settings.clamp(key,target)
            and settings.fits_brightness(cfg,key,target)
        local label=valid and string.format(format,target)
        local inactive=not valid or string.format(format,cfg[key])==label
        local pos=icon and imgui.get_cursor_screen_pos()
        imgui.begin_disabled(inactive)
        local clicked=imgui.button((icon and "" or "Reset").."##reset_"..key,{width,size})
        if icon then reset_icon(list,pos,size,inactive or not cfg.enabled) end
        if not inactive then
            if clicked then actions.change(key,target) end
            if imgui.is_item_hovered() then hint(message..label) end
        end
        imgui.end_disabled()
        if spacing then imgui.pop_style_var(1) end
    end
    local function toggle(label, key, description, controls, suspended)
        imgui.begin_disabled(not cfg.enabled or suspended == true)
        checkbox(label, key)
        if description then hint(description, label) end
        if cfg[key] and controls then
            imgui.indent(INDENT); controls(); imgui.unindent(INDENT)
            imgui.spacing()
        end
        imgui.end_disabled()
    end

    control_cache={cfg=cfg,actions=actions,checkbox=checkbox,slider=slider,toggle=toggle}
    return control_cache
end

-- Menu rendering ------------------------------------------------------------
-- Presets ---------------------------------------------------------------
local share_opened, selected_preset_file=false,nil
local missing_preset,missing_library,missing_preset_luts
local function draw_preset_files(view,actions,slot)
    local files=view.preset_files
    subsection("Share presets",false,function()
        if not share_opened then
            share_opened=true
            actions.refresh_preset_files()
        end
        note([[Export a slot to share it, or import a preset file someone shared with you. Preset files go in reframework\data\WildsRehydrated\shared_presets.]])
        imgui.begin_disabled(slot==nil)
        if imgui.button("Export preset",{field_width(),0}) then actions.export_slot(selected_slot) end
        hint("Save the look in this slot as a file in the shared_presets folder, ready to share. A file with the same name is replaced.","Export preset")
        imgui.end_disabled()
        if not files.available then
            note("Importing presets needs a newer REFramework build.")
            return
        end
        local selected
        if files.ready then
            if #files.files>0 then
                local index=1
                for i,entry in ipairs(files.files) do
                    if entry.file==selected_preset_file then index=i end
                end
                imgui.set_next_item_width(field_width())
                local changed,value=combo("Preset file",index,files.labels)
                selected=files.files[changed and value or index]
                if selected then selected_preset_file=selected.file end
            else note("No preset files found. Put them in the shared_presets folder and press Refresh preset files.") end
        end
        if imgui.button("Refresh preset files",{field_width(),0}) then actions.refresh_preset_files() end
        hint("Discover added or removed preset files.","Refresh preset files")
        local label=(slot and "Overwrite slot " or "Import to slot ")..selected_slot
        imgui.begin_disabled(selected==nil)
        if imgui.button(label,{field_width(),0}) and selected then
            actions.import_file(selected_slot,selected.file)
            preset_name=nil
        end
        hint(slot and "Replace the look in this slot with the selected preset file. Other slots are unchanged."
            or "Copy the selected preset file into this slot. Other slots are unchanged.",label)
        imgui.end_disabled()
        local library=view
        if selected and library and library.scanned then
            local entries=library.entries
            if selected~=missing_preset or entries~=missing_library then
                missing_preset,missing_library=selected,entries
                missing_preset_luts=files.missing_luts(selected.settings,entries)
            end
            local missing=missing_preset_luts
            if #missing>0 then
                warning("This preset uses custom LUTs you don't have. Neutral is used until you add them to the custom_lut folder and press Refresh custom LUTs:")
                for _,path in ipairs(missing) do note(path) end
            end
        end
        if #files.invalid>0 then
            subsection("Invalid preset files",false,function()
                for _,message in ipairs(files.invalid) do note(message) end
            end)
        end
        if files.error then warning(files.error) end
    end)
end

local function draw_presets(view, actions, slot_count)
    if section("presets", "Presets", nil, false) then
        local width=field_width()
        local minimum=text_width("Vanilla")+3*PAD_X
        local button_width=width>=minimum*3+2*GAP and (width-2*GAP)/3 or width
        if imgui.button("Vanilla",{button_width,0}) then actions.apply_builtin("Vanilla") end
        hint("The game's original look. Turns visual overrides off.","Vanilla")
        note("These presets replace your visual settings. Save your current look to a custom slot first.")
        heading("Custom presets")
        local labels = {}
        for i = 1, slot_count do labels[i] = "Slot " .. i .. ": " .. (view.slots[i] and view.slots[i].name or "Empty") end
        if selected_slot > slot_count then selected_slot, preset_name = 1, nil end
        local slot_button = math.max(text_width("Load"), text_width("Clear")) + 3 * PAD_X
        local beside = field_width() - 2 * (slot_button + GAP)
        local pair_row = field_width() >= 2 * slot_button + GAP
        local pair_width = pair_row and slot_button or field_width()
        text("Slot", muted)
        imgui.set_next_item_width(beside >= 120 and beside or field_width())
        local changed, index = imgui.combo("##Slot", selected_slot, labels)
        if changed then selected_slot = index; preset_name = nil end
        local slot, cleared = view.slots[selected_slot], false
        imgui.begin_disabled(not slot)
        if beside >= 120 then imgui.same_line() end
        if imgui.button("Load", {pair_width, 0}) then actions.load_slot(selected_slot) end
        hint("Apply the look saved in this slot.")
        if pair_row then imgui.same_line() end
        if imgui.button("Clear", {pair_width, 0}) then actions.delete_slot(selected_slot); preset_name, cleared = nil, true end
        hint("Delete the look saved in this slot.")
        imgui.end_disabled()
        if preset_name == nil then preset_name = slot and not cleared and slot.name or "Custom " .. selected_slot end
        local edited, name = imgui.input_text(caption("Name"), preset_name)
        if edited then preset_name = name end
        if imgui.button(slot and "Overwrite custom preset" or "Save custom preset", {field_width(), 0}) then
            actions.save_slot(selected_slot, preset_name)
            preset_name = settings.clean_name(preset_name)
        end
        hint(slot and "Replace this slot's look with your current settings." or "Save your current look to this slot.")
        note(slot_count .. " slots. Each stores your visual settings.")
        if view.preset_files then draw_preset_files(view,actions,not cleared and slot or nil) end
        end_section()
    end
end

-- LUT Manager -----------------------------------------------------------
local pause_label = "Disable LUT replacement on title screen and cutscenes"
local function draw_color(cfg, view, actions, counts, toggle)
    local lut = view.lut
    if section("color", "LUT Manager", counts.color, false) then
        local lut_suspended = not view.ready or not cfg.lut_enabled
        local choices = lut_choices(cfg, view)
        note("Replace the scene's color lookup tables (LUTs) with Neutral or your own grading.")
        toggle("LUT replacement", "lut_enabled",
            "Replace the game's LUTs using Global replacement and LUT overrides. Turning it off gives the game back its own LUTs and keeps your choices.", nil, not view.ready)
        if not view.ready then warning("LUT replacement is unavailable with the current REFramework or game version.") end
        if lut and (lut.protection_available or cfg.preserve_cinematic_lut) then
            toggle(pause_label, "preserve_cinematic_lut",
                "Use the game's own color grading on the title screen and during cutscenes. Your LUTs come back when gameplay resumes.", nil,
                not cfg.lut_enabled and lut.protection_available)
            if not lut.protection_available then
                warning("LUT replacement stays paused. Turn off Disable LUT replacement on title screen and cutscenes, or update REFramework.")
            end
        elseif lut then note("Title screen and cutscene detection is unavailable with the current REFramework or game version.") end
        if lut and lut.status then note(lut.status) end
        if lut and lut.hdr and lut.custom_active then caution("Custom LUTs are made for SDR. HDR may look different.") end
        heading("Global replacement")
        imgui.begin_disabled(not cfg.enabled or lut_suspended)
        local changed, value = combo("Replacement LUT", choices.indices[cfg.replacement_lut], choices.labels)
        hint("Set the LUT that replaces the game's color grading in every scene. LUT overrides take priority over it.", "Replacement LUT")
        if changed then actions.change("replacement_lut", choices.ids[value]) end
        imgui.end_disabled()
        if lut and lut.custom_active then
            caution("Requirement: custom LUTs use REFramework's Enable Loose File Loader (LooseFileLoader section). Nothing to do if it's already set up.")
        end
        if view.library_unsupported then
            warning(view.library_error)
        elseif lut and lut.unavailable and next(lut.unavailable) then
            warning("Some replacement LUTs could not be loaded. Neutral is used for those grades; your selections are kept.")
            subsection("Unavailable LUTs", false, function()
                for id, reason in pairs(lut.unavailable) do text((choices.labels[choices.indices[id]] or id) .. ": " .. reason) end
            end)
        end
        if not view.library_unsupported then
            subsection("Custom LUT library", false, function()
                note("Neutral is included with the game. Entries beginning with Custom are your own LUT files.")
                note("Folder: natives/STM/wilds_rehydrated/custom_lut")
                note("Export as Monster Hunter Wilds in ReShade LUT Baker, then copy the .tex.241106027 file here. Subfolders are supported.")
                imgui.begin_disabled(not cfg.enabled)
                if imgui.button("Refresh custom LUTs") then actions.refresh_custom_luts() end
                hint("Discover added or removed files. Restart Wilds after replacing a LUT that has already been loaded.", "Refresh custom LUTs")
                imgui.end_disabled()
                if view.library_error then warning(view.library_error) end
                if view.scanned then
                    note(("%d custom LUTs discovered"):format(#view.entries))
                    for _, entry in ipairs(view.entries) do
                        note(entry.label); hint(entry.path:sub(#settings.directory+1), entry.label)
                    end
                end
            end)
        end
        heading("Advanced: LUT overrides")
        note("Pick what replaces each of the game's LUTs individually, grouped by map. Overrides take priority over Global replacement.")
        toggle("Use LUT overrides", "use_lut_overrides", "Remember a choice for each of the game's LUTs, across zones and slots. Your choices are kept while this is off.", nil, lut_suspended)
        if cfg.use_lut_overrides then
            imgui.begin_disabled(not cfg.enabled or lut_suspended)
            local edited, value = imgui.input_text(caption("Search LUTs"), catalog_search)
            hint("Search by file path, map group, filename or variant.", "Search LUTs")
            if edited then catalog_search = value end
            edited, value = combo("Show", catalog_view, {"All discovered LUTs", "Current scene", "With overrides"})
            if edited then catalog_view = value end
            edited, value = combo("Slot filter", lut_filter, {"All slots", "ColorCube 0", "ColorCube 1"})
            if edited then lut_filter = value end
            if catalog_search ~= "" or catalog_view ~= 1 or lut_filter ~= 1 then
                if imgui.button("Clear filters") then catalog_search = ""; catalog_view = 1; lut_filter = 1 end
            end
            imgui.end_disabled()
            local active, groups, order = {}, {}, {}
            if lut then
                for index = 0,1 do
                    local path = lut.current[index]
                    if path then active[path] = true end
                end
            end
            local search, shown = catalog_search:lower(), 0
            for _, entry in ipairs(view.catalog or {}) do
                local matches = lut_filter == 1 or entry.bits & (1 << (lut_filter - 2)) ~= 0
                if matches and catalog_view == 2 then matches = active[entry.path] ~= nil end
                if matches and catalog_view == 3 then matches = cfg.lut_overrides[entry.path] ~= nil end
                if matches and search ~= "" then
                    matches = (entry.path .. " " .. entry.group .. " " .. entry.variant .. " " .. entry.filename):lower():find(search, 1, true) ~= nil
                end
                if matches then
                    if not groups[entry.group] then groups[entry.group] = {}; order[#order + 1] = entry.group end
                    groups[entry.group][#groups[entry.group] + 1] = entry
                    shown = shown + 1
                end
            end
            note(shown .. " shown / " .. #(view.catalog or {}) .. " discovered")
            for _, group in ipairs(order) do
                local current = false
                for _, entry in ipairs(groups[group]) do if active[entry.path] then current = true; break end end
                subsection(group .. (current and "  (current scene)" or "") .. "###" .. group, false, function()
                    for _, entry in ipairs(groups[group]) do
                        imgui.push_id(entry.path)
                        imgui.begin_disabled(not cfg.enabled or lut_suspended)
                        local label = entry.variant .. " / " .. entry.filename .. (active[entry.path] and " [active]" or "")
                        text(label, active[entry.path] and accent or nil)
                        local rule_choices = choices.rules
                        imgui.set_next_item_width(field_width())
                        local choice, index = imgui.combo("##" .. label .. "###lut_override", choices.rule_indices[cfg.lut_overrides[entry.path]] or 1, rule_choices)
                        hint(entry.path .. "\nFollow global uses the Replacement LUT. Any other choice applies to this LUT wherever the game uses it.", entry.filename)
                        if choice then
                            local rules = {}
                            for path, rule in pairs(cfg.lut_overrides) do rules[path] = rule end
                            rules[entry.path] = choices.rule_ids[index]; actions.change("lut_overrides", rules)
                        end
                        imgui.end_disabled(); imgui.pop_id(); imgui.spacing()
                    end
                end)
            end
            if shown == 0 then note(#(view.catalog or {}) == 0 and "Visit scenes to discover their LUTs." or "No LUTs match these filters.") end
        end
        if lut and lut.restoration_failed then
            warning("LUT restoration is incomplete. Restart the game before updating or uninstalling the mod.")
        end
        if view.catalog_full then warning(view.catalog_error)
        else error_message("LUT catalog error", view.catalog_error) end
        error_message("LUT replacement error", view.error or lut and lut.error, "Turn LUT replacement off and on to retry.")
        end_section()
    end
end

local function draw_vignette(cfg,view,actions,caps,slider,toggle)
    local disabled=caps.vignette and cfg.disable_vignette
    if view.vignette_conflict then
        warning("Vignette controls are paused. Turn off Camera in REFramework or the other tool, then reload the scene and toggle the vignette controls off and back on.")
    end
    if caps.vignette then
        toggle("Disable vignette","disable_vignette",
            "Remove the darkening at the edges of the screen. Suspends Custom vignette strength.")
    else note("Disable vignette is unavailable.") end
    if not caps.vignette_strength then note("Custom vignette strength is unavailable.");return end
    if disabled and cfg.custom_vignette_strength then note("Custom vignette strength is suspended while Disable vignette is on.") end
    toggle("Custom vignette strength","custom_vignette_strength",
        "Adjust the darkening at the edges while keeping the game's fades. High values can darken the whole picture to black.",nil,disabled)
    if cfg.custom_vignette_strength then
        imgui.indent(INDENT)
        toggle("Global vignette strength","vignette_strength_global_enabled",
            "Use this strength wherever Global is selected. Turn it off to use the game's strength in those situations.",function()
            slider("Global vignette strength value","vignette_strength_global","%.4f")
        end,disabled)
        subsection("Situation overrides###vignette_situations",false,function()
            if view.vignette_situation and view.vignette_situation~="Unknown" then
                imgui.spacing();note("Current situation: "..view.vignette_situation)
            end
            imgui.begin_disabled(not cfg.enabled or disabled==true)
            local grid=imgui.set_cursor_pos and imgui.get_cursor_pos and Vector2f
            local label_w=text_width("Title screen and cutscenes")+2*GAP
            local combo_w=text_width("Vanilla")+2*PAD_X+text_size("A").y+2*PAD_Y+4
            local full=field_width()
            local columns=grid and full>=label_w+combo_w+140
            for _,context in ipairs(settings.vignette_situations) do
                local label,key=context.label,context.key
                local id=label.." vignette strength"
                local mode=cfg[key.."_mode"]
                local p=columns and imgui.get_cursor_pos()
                if columns then imgui.set_cursor_pos(Vector2f.new(p.x,p.y+PAD_Y)) end
                text(label,mode~=0 and petal or muted)
                if columns then imgui.set_cursor_pos(Vector2f.new(p.x+label_w,p.y)) end
                imgui.set_next_item_width(columns and combo_w or field_width())
                local changed,value=imgui.combo("##"..id.." mode",mode+1,settings.vignette_modes)
                if changed then actions.change(key.."_mode",value-1);mode=cfg[key.."_mode"] end
                hint("Global: Follow Global vignette strength, or vanilla if it is off.\nVanilla: Keep the game's strength.\nCustom: Use a separate strength here.",label)
                if mode==2 then
                    if columns then imgui.set_cursor_pos(Vector2f.new(p.x+label_w,imgui.get_cursor_pos().y))
                    else imgui.indent(INDENT) end
                    slider(id,key,"%.4f")
                    if not columns then imgui.unindent(INDENT) end
                else
                    local global=mode==0 and cfg.vignette_strength_global_enabled
                    local aside=global and string.format("%.4f · Global",cfg.vignette_strength_global) or "Vanilla"
                    if columns and full-label_w-combo_w-GAP>=text_width(aside) then imgui.same_line() end
                    text(aside,global and muted or faint)
                end
                imgui.spacing()
            end
            imgui.end_disabled()
        end)
        imgui.unindent(INDENT)
        imgui.spacing()
    end
end

local function draw_grain(slider,toggle)
    toggle("Custom film grain","custom_film_grain",
        "Add a moving layer of film grain. Strong grain can obscure fine details.",function()
        caption("Grain amount")
        slider("Grain amount","grain_amount","%.6f","Set how much of the grain layer blends into the picture. 0 hides it.")
        caption("Grain strength")
        slider("Grain strength","grain_strength","%.4f","Adjust the intensity of the grain. This can also brighten or darken the picture.")
        caption("Color noise")
        slider("Color noise","color_noise","%.4f","Add colored speckles to the grain. 0 removes the color noise.")
        caption("Grain density")
        slider("Grain density","grain_density","%.4f","Set how much of the picture the grain covers. Higher values fill in more gaps.")
        caption("Grain contrast")
        slider("Grain contrast","grain_contrast","%.4f","Adjust the contrast of the grain.")
        caption("Grain size")
        slider("Grain size","grain_size","%.0f","Set the size of the speckles. Higher values make the pattern coarser.")
    end)
end

local methods={"Blurred luminance (vanilla)","Legacy","Off"}
local method_keys={"blurred","legacy","off"}
local method_index={blurred=1,legacy=2,off=3}
local function draw_image(cfg, view, actions, caps, counts, tone_off, slider, toggle)
    if section("image", "Image", counts.image, false) then
        if cfg.enabled and tone_off then warning("Enable tonemapping in Experimental to use Custom contrast.") end
        if caps.contrast or caps.fxaa then heading("Detail & contrast") end
        if caps.contrast then
            toggle("Custom contrast", "custom_contrast", "Adjust the contrast of the rendered scene.",
                function() slider("Contrast", "contrast", "%.4f") end, tone_off)
        end
        if caps.fxaa then
            toggle("Disable FXAA", "disable_fxaa", "Remove the FXAA pass the game applies on top of TAA, including with upscalers. Edges get sharper; fine detail may shimmer slightly more.")
        end
        if caps.exposure or caps.local_exposure or caps.blurred_luminance or caps.local_detail then
            heading("Exposure")
        end
        if caps.exposure then
            toggle("Custom exposure (EV)", "custom_exposure", "Shift scene exposure in EV, from -5 to 5. Higher values darken the image. Scene lighting and automatic adaptation still affect the result.",
                function() slider("Exposure", "exposure", "%+.3f EV") end)
            toggle("Disable Custom exposure on title screen and cutscenes", "preserve_cinematic_exposure",
                "Suspend Custom exposure on the title screen and during cutscenes. Your chosen exposure resumes during gameplay.", nil, not cfg.custom_exposure)
        end
        if caps.local_exposure or caps.blurred_luminance or caps.local_detail then
            toggle("Custom local exposure", "custom_local_exposure", "Change how the game's local exposure balances light and dark areas of the image.", function()
                local changed,index=combo("Method",method_index[cfg.local_exposure_method],methods)
                hint("Blurred luminance: the game's own method.\nLegacy: bright areas and distant scenery get lighter and softer, without the edge sharpening of blurred luminance. With frame generation, the screen can flash black for a moment when entering a tent or the smithy, or when fast travelling. Blurred luminance with a lower Local detail softens the image without this issue.\nOff: shadows get much darker, bright areas lighter and fine detail flatter.","Method")
                if changed then actions.change("local_exposure_method",method_keys[index]) end
                local method=cfg.local_exposure_method
                if method=="blurred" and caps.local_detail then
                    imgui.indent(INDENT)
                    caption("Local detail")
                    slider("Local detail","local_detail","%.2f","How strongly local exposure brings out fine detail and texture. Lower values soften the image; 0 removes the effect. Higher values make surfaces look grittier.")
                    imgui.unindent(INDENT)
                elseif method=="blurred" then note("Local detail is unavailable.")
                elseif method=="legacy" and not caps.blurred_luminance then note("Legacy is unavailable.")
                elseif method=="off" and not caps.local_exposure then note("Turning off local exposure is unavailable.") end
            end)
        end
        heading("Lens & film")
        if caps.lens_distortion then
            toggle("Disable lens distortion", "disable_lens_distortion", "Remove the game's lens distortion, which magnifies the center of the image and bends the edges. You see slightly more at the edges of the screen.")
        end
        draw_vignette(cfg,view,actions,caps,slider,toggle)
        if caps.film_grain then draw_grain(slider,toggle) else note("Custom film grain is unavailable.") end
        if view.read_display then view.read_display() end
        local sdr = view.hdr == "SDR"
        if caps.sdr_gamma or caps.sdr_brightness then
            heading("SDR output")
            if sdr then note("Gamma and brightness change the scene while the interface keeps its own settings.")
            elseif view.hdr == "HDR" then warning("SDR gamma and brightness are suspended while the game outputs HDR.")
            else warning("SDR gamma and brightness are suspended until the display mode is detected as SDR.") end
        end
        if caps.sdr_gamma then
            toggle("Custom SDR gamma", "custom_sdr_gamma", "Adjust SDR display gamma.",
                function() slider("Gamma", "sdr_gamma") end, not sdr)
        end
        if caps.sdr_brightness then
            toggle("Custom SDR brightness", "custom_sdr_brightness", "Adjust the darkest and brightest levels of the SDR image.", function()
                slider("Min brightness", "sdr_min_brightness", "Min  %.4f", "Darkest output level. Always stays below Max brightness.")
                slider("Max brightness", "sdr_max_brightness", "Max  %.4f", "Brightest output level. Always stays above Min brightness.")
            end, not sdr)
        end
        end_section()
    end
end

-- Bloom and fog ---------------------------------------------------------
local function draw_bloom_fog(cfg, view, caps, counts, slider, toggle)
    if section("bloom_fog", "Bloom & Fog", counts.bloom_fog, false) then
        if view.read_bloom then view.read_bloom() end
        local blocked=view.bloom_on~=true
        if caps.bloom_intensity or caps.bloom_threshold then
            heading("Bloom")
            if view.bloom_on==false then warning("Bloom is off in the game's graphics options.")
            elseif blocked then warning("Bloom settings are unavailable.") end
        end
        if caps.bloom_intensity then
            toggle("Custom bloom intensity", "custom_bloom_intensity", "Multiply the scene's bloom. 0 removes it. At the game's threshold the change is subtle; lower Bloom threshold to see more of it.",
                function() slider("Bloom intensity", "bloom_intensity", "%.3fx") end, blocked)
        end
        if caps.bloom_threshold then
            toggle("Custom bloom threshold", "custom_bloom_threshold", "Higher thresholds restrict bloom to the brightest highlights.",
                function() slider("Bloom threshold", "bloom_threshold") end, blocked)
        end

        local disabled=caps.volumetric_fog and cfg.disable_volumetric_fog
        if caps.volumetric_fog or caps.volumetric_fog_density or caps.volumetric_fog_brightness
            or caps.volumetric_fog_start_distance or caps.volumetric_fog_draw_distance then heading("Volumetric fog") end
        if caps.volumetric_fog then
            toggle("Disable volumetric fog", "disable_volumetric_fog",
                "Remove volumetric fog, the haze that fills the air. Distant scenery shows its full color and contrast. The custom volumetric fog options are suspended while this is on.")
        end
        if caps.volumetric_fog_density then
            toggle("Custom volumetric fog density", "custom_volumetric_fog_density",
                "Multiply the density of the haze that fills the air. 0 clears it, though some local patches of fog can remain.",
                function() slider("Volumetric density", "volumetric_fog_density", "%.3fx") end, disabled)
        end
        if caps.volumetric_fog_brightness then
            toggle("Custom volumetric fog brightness", "custom_volumetric_fog_brightness",
                "Multiply how much ambient light the fog picks up. Lower values make the haze darker and clearer; higher values make it whiter and milkier.",
                function() slider("Volumetric brightness", "volumetric_fog_brightness", "%.3fx") end, disabled)
        end
        if caps.volumetric_fog_start_distance then
            toggle("Custom volumetric fog start distance", "custom_volumetric_fog_start_distance",
                "Set how far from the camera volumetric fog begins, in game units. Higher values clear the haze around you and in the middle distance; far scenery stays hazy.",
                function() slider("Near fade", "volumetric_fog_start_distance", "%.1f") end, disabled)
        end
        if caps.volumetric_fog_draw_distance then
            toggle("Custom volumetric fog draw distance", "custom_volumetric_fog_draw_distance",
                "Limit how far from the camera volumetric fog is drawn. Lower values clear the haze over distant scenery; very low values can show a visible edge where the fog ends.",
                function() slider("Volumetric distance", "volumetric_fog_draw_distance", "%.4fx") end, disabled)
        end

        if caps.height_fog or caps.height_fog_density or caps.height_fog_opacity or caps.height_fog_start_distance then heading("Height fog") end
        if caps.height_fog then toggle("Disable height fog", "disable_height_fog", "Remove height fog. The custom height fog options are suspended while this is on.") end
        if caps.height_fog_density then
            toggle("Custom height fog density", "custom_height_fog_density", "Multiply height fog density. A scene with zero fog opacity needs Custom height fog opacity above 0 to show the change.",
                function() slider("Fog density", "height_fog_density", "%.3fx") end, caps.height_fog and cfg.disable_height_fog)
        end
        if caps.height_fog_opacity then
            toggle("Custom height fog opacity", "custom_height_fog_opacity", "Limit how opaque height fog can get. 0 is transparent and 1 allows full opacity.",
                function() slider("Fog opacity", "height_fog_opacity", "%.4f") end, caps.height_fog and cfg.disable_height_fog)
        end
        if caps.height_fog_start_distance then
            toggle("Custom height fog start distance", "custom_height_fog_start_distance", "Set how far from the camera height fog begins, in game units.",
                function() slider("Fog start distance", "height_fog_start_distance", "%.1f") end, caps.height_fog and cfg.disable_height_fog)
        end
        end_section()
    end
end

local function draw_visibility(cfg,view,caps,counts,controls)
    if not section("visibility","Visibility & Glow",counts.visibility,false) then return end
    local function combat()
        if not caps.scenery_combat and not cfg.allow_scenery_fade_in_combat then
            note("Allow fade in combat is unavailable.")
            return
        end
        controls.checkbox("Allow fade in combat","allow_scenery_fade_in_combat")
        hint("Let the game fade nearby scenery while you fight large monsters, so it doesn't block your view. Outside fights, scenery stays visible.","Allow fade in combat")
        if not caps.scenery_combat then
            warning("Combat detection is unavailable, so scenery stays visible in fights too.")
        end
    end
    local function self_only()
        imgui.begin_disabled(not caps.hunter_self and not cfg.hunter_fade_self_only)
        controls.checkbox("Apply only to your hunter","hunter_fade_self_only")
        hint("Keep only your own hunter visible. Other hunters and quest followers fade normally near the camera.","Apply only to your hunter")
        imgui.end_disabled()
        if cfg.hunter_fade_self_only and not caps.hunter_self then
            warning("Filtering to your hunter is unavailable. Turn off Apply only to your hunter to affect all hunters.")
        end
    end
    local function density()
        caption("Fur density")
        controls.slider("Fur density","fur_density","%.2f",
            "How full the fur tufts on Palico ears look without dithering. Higher keeps more of the tips, lower makes them thinner.")
        caption("Feather density")
        controls.slider("Feather density","feather_density","%.2f",
            "How full Seikret feathers look without dithering. Higher fills the edges for a cleaner look, lower frays them like the game but can open small holes.")
    end
    local function group(list)
        for _,c in ipairs(list) do
            if caps[c.cap] then
                local children=c.cap=="hunter" and self_only or c.cap=="fur" and density
                    or c.cap=="scenery" and combat or nil
                controls.toggle(c.label,c.key,c.description,children)
            else note(c.label.." is unavailable.") end
        end
    end
    local errors=view.visibility_errors or {}
    local shadows=view.shadow_errors or {}
    local materials=view.material_errors or {}
    heading("Proximity fade")
    error_message("Scenery fade error",errors.scenery or errors.scenery_hook or errors.combat)
    error_message("Character fade error",errors.birth_hook or errors.birth or errors.overlap or errors.prune)
    error_message("Monster fade error",errors.monster)
    if caps.monster and caps.small_monster==false then note("Small monster fade control is unavailable.") end
    if caps.monster and caps.collision==false then note("Camera collision fade control is unavailable.") end
    group(settings.proximity_controls)
    heading("Dithering")
    error_message("Material dithering error",materials.hook or materials.density or materials.restore or materials.scan or materials.queue or materials.wake)
    group(settings.dither_controls)
    heading("Shadows")
    error_message("Shadow error",shadows.light_hook or shadows.light_start or shadows.shadow or shadows.variance or shadows.writer)
    if caps.shadow_variance then
        controls.toggle("Custom shadow variance","custom_shadow_variance",
            "Multiply the game's shadow variance. Higher values can soften edges and let light through shadows.",function()
            controls.slider("Shadow variance","shadow_variance","%.2fx")
        end)
    else note("Custom shadow variance is unavailable.") end
    if caps.cascade_blend then
        controls.toggle("Custom cascade blend","custom_cascade_blend",
            "Width of the band where one shadow cascade dithers into the next. 0 removes the dither but leaves a hard seam.",function()
            controls.slider("Cascade blend","cascade_blend","%.4f")
        end)
    else note("Custom cascade blend is unavailable.") end
    heading("Gathering glow")
    error_message("Gathering glow error",errors.glow)
    if caps.gather_glow then
        controls.toggle("Disable gathering glow","disable_gathering_glow",
            "Remove the highlight on gathering points. They can be harder to spot. Scoutfly particles stay visible.")
    else note("Gathering glow is unavailable.") end
    end_section()
end

local function draw_advanced(cfg, caps, counts, tone_off, toggle)
    if section("advanced", "Experimental", counts.advanced, false) then
        if caps.tonemapping then
            toggle("Disable tonemapping", "disable_tonemapping", "Bypass the game's tone curve. Exposure and color grading still apply; bright areas can lose detail.")
            if tone_off then note("Custom contrast is suspended while tonemapping is disabled.") end
        else note("No experimental options are available with the current game version.") end
        end_section()
    end
end

function M.draw(cfg, view, actions)
    if not imgui.tree_node("Wilds Rehydrated") then return end
    text_cache=body_text
    refresh_text_cache(body_text)
    imgui.push_id("WildsRehydrated")
    local style_vars, style_colors = push_theme()
    local caps=view.caps or {}
    local counts = active_counts(cfg, view)
    local tone_off=caps.tonemapping and cfg.disable_tonemapping
    local controls = controls_for(cfg, actions)
    local checkbox = controls.checkbox

    title(view.version)
    checkbox("Enable mod", "enabled")
    hint("Turn off to suspend every override and see the game's own visuals. Your settings and presets are kept.", "Enable mod")
    note(cfg.enabled and "Changes save automatically. Hover an option for details."
        or "Mod disabled. Every override is suspended and your settings are kept.")
    if view.notice then text(view.notice, view.notice_error and red or accent) end
    imgui.spacing()

    if view.save_error then warning("Could not save settings; retrying.") end
    draw_presets(view, actions, settings.preset_slots)
    draw_color(cfg, view, actions, counts, controls.toggle)
    draw_image(cfg,view,actions,caps,counts,tone_off,controls.slider,controls.toggle)
    draw_bloom_fog(cfg,view,caps,counts,controls.slider,controls.toggle)
    draw_visibility(cfg,view,caps,counts,controls)
    draw_advanced(cfg,caps,counts,tone_off,controls.toggle)
    if section("diagnostics", "Diagnostics", nil, false) then
        if imgui.button("Read active LUT") then actions.diagnose() end
        error_message("Visual settings error",view.effect_error,"Check the REFramework log and reset scripts.")
        text(view.diagnostic)
        text(view.rewrite_status())
        subsection("Observed LUT paths", false, function() text(view.history) end)
        end_section()
    end

    if style_colors > 0 then imgui.pop_style_color(style_colors) end
    if style_vars > 0 then imgui.pop_style_var(style_vars) end
    imgui.pop_id(); imgui.tree_pop()
end
return M
