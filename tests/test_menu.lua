-- Test helpers --------------------------------------------------------------
local settings=require("WildsRehydrated/settings")
local count=0
local function test(name,fn) fn();count=count+1;print("PASS menu: "..name) end
local RED,ACCENT,GRAY=0xFF6666FF,0xFF9DC0D9,0xFF7D8489
-- options.full_api adds the optional bindings found in current REFramework builds
-- (style colors, font size, draw list, cursor placement).
-- options.old_api removes ImGuiStyleVar, matching REFramework v1.5.9.1.
local function boot(options)
    options=options or {}
    local h={cfg=settings.defaults(),click={},values={},labels={},ranges={},events={},depth={},disabled={},
        colors={},formats={},defaults={},headers={},titles={},controls={},nodes={},path={},trace={},button_rows={},
        widths={},cursor_x=30,spacing=0,style_vars={},style_values={},style_colors={},fonts={},rules={},ids={}}
    local menu=assert(loadfile("reframework/autorun/WildsRehydrated/menu.lua"))()
    local function push(key) h.depth[key]=(h.depth[key] or 0)+1 end
    local function pop(key,n) h.depth[key]=(h.depth[key] or 0)-(n or 1);assert(h.depth[key]>=0,"unbalanced "..key) end
    local function disabled() for _,v in ipairs(h.disabled) do if v then return true end end;return false end
    local pending_open, pending_condition, next_width, next_x, same_row, current_header, current_group, last_item, tooltip_source
    -- "Visible###id" keeps the ImGui ID stable; tests address nodes by that ID.
    local function split(label)
        local visible,id=label:match("^(.-)###(.+)$")
        return visible or label,id or label
    end
    local function node(label, header)
        local visible,id=split(label)
        h.labels[visible]=true;h.labels[id]=true
        if header then h.headers[#h.headers+1]=id;h.titles[id]=visible;current_header=id;current_group=nil end
        if pending_open~=nil then h.defaults[id]=pending_open end
        local value=true
        if options.defaults and pending_condition==1 then h.nodes[id]=pending_open end
        if options.defaults and h.nodes[id]==nil then h.nodes[id]=pending_open~=false end
        if options.defaults then value=h.nodes[id] end
        pending_open=nil;pending_condition=nil
        if options.nodes and options.nodes[id]~=nil then value=options.nodes[id] end
        if (header and options.collapse) or (not header and options.closed) then value=false end
        assert(not disabled(),"navigation must remain usable with the mod disabled")
        return value
    end
    local function record(label,kind)
        local raw=label;label=label:gsub("^##",""):gsub("###.*$","")
        h.labels[label]=true
        local item={label=label,raw=raw,kind=kind,header=current_header,group=current_group,path=table.concat(h.path,"/"),
            disabled=disabled(),width=next_width,cursor_x=next_x or h.cursor_x,id_scope=table.concat(h.ids,"/"),face=h.face}
        local key=item.id_scope:find("environment_editor",1,true) and "Rule / "..label or label
        h.controls[key]=item;h.trace[#h.trace+1]=item;next_width=nil;next_x=nil;same_row=false
        last_item=key
        return key
    end
    imgui={
        ImGuiStyleVar={ItemSpacing=1,FramePadding=2,FrameRounding=3},
        tree_node=function(label) if not node(label,false) then return false end;push("tree");h.path[#h.path+1]=split(label);h.cursor_x=h.cursor_x+20;return true end,
        tree_pop=function() pop("tree");table.remove(h.path);h.cursor_x=h.cursor_x-20 end,
        collapsing_header=function(label) return node(label,true) end,
        text=function(label)
            assert(utf8.len(label),"valid UTF-8 required");h.labels[label]=true
            h.trace[#h.trace+1]={label=label,kind="text",tooltip=(h.depth.tooltip or 0)>0,tooltip_source=tooltip_source,cursor_x=h.cursor_x,header=current_header,group=current_group,face=h.face}
        end,
        text_colored=function(label,color)
            h.formats[#h.formats+1]=label;label=label:gsub("%%%%","%%");imgui.text(label);h.colors[label]=color;h.trace[#h.trace].color=color
            if (color==ACCENT or color==GRAY) and label:upper()==label and label:find("%a") and current_header then current_group=label;h.trace[#h.trace].heading=true end
        end,
        same_line=function() same_row=true end,spacing=function() h.spacing=h.spacing+1 end,separator=function() h.separators=(h.separators or 0)+1 end,
        push_id=function(id) push("id");h.ids[#h.ids+1]=tostring(id) end,
        pop_id=function() pop("id");table.remove(h.ids) end,
        push_item_width=function() push("width") end,pop_item_width=function() pop("width") end,
        indent=function(value) push("indent");h.cursor_x=h.cursor_x+value end,
        unindent=function(value) pop("indent");h.cursor_x=h.cursor_x-value end,
        set_next_item_open=function(value,condition) assert(condition==2 or condition==1);pending_open=value;pending_condition=condition end,
        set_next_item_width=function(value) assert(value>0);next_width=value;h.widths[#h.widths+1]=value end,
        get_window_size=function() return {x=options.width or 1100,y=900} end,
        get_cursor_pos=function() return {x=h.cursor_x,y=0} end,
        calc_text_size=function(value) local scale=options.font_scale or 1;return {x=assert(utf8.len(value))*7*scale,y=14*scale} end,
        push_style_var=function(index,value)
            assert(type(index)=="number","style var index")
            local vector=index==1 or index==2 or index==4 or index==6
            assert(vector==(type(value)=="table" and value.x~=nil),"style var value type must match the variable")
            if (h.depth.tooltip or 0)>0 then h.tooltip_vars=(h.tooltip_vars or 0)+1 else h.style_vars[#h.style_vars+1]=index;h.style_values[index]=value end;push("style")
        end,
        pop_style_var=function(n) pop("style",n or 1) end,
        is_item_hovered=function() return not options.no_hover end,
        begin_tooltip=function() push("tooltip");tooltip_source=last_item end,end_tooltip=function() pop("tooltip");tooltip_source=nil end,
        begin_disabled=function(value) assert(type(value)=="boolean","nil defaults to disabled in REFramework");h.disabled[#h.disabled+1]=value end,
        end_disabled=function() assert(#h.disabled>0);table.remove(h.disabled) end,
        button=function(label,size) h.button_rows[label]={same_line=same_row,size=size};local key=record(label,"button");local value=h.click[key];h.click[key]=nil;return not disabled() and value==true end,
    }
    if options.full_api then
        imgui.ImGuiStyleVar={ItemSpacing=1,FramePadding=2,FrameRounding=3,ItemInnerSpacing=4,GrabRounding=5,WindowPadding=6,PopupRounding=7,ImageBorderSize=options.image_border or 22}
        imgui.push_style_color=function(index,color)
            assert(math.type(index)=="integer" and index>=0 and index<=29,"stable ImGuiCol index")
            for _,c in ipairs({color.x,color.y,color.z,color.w}) do assert(c>=0 and c<=1,"normalized RGBA") end
            h.style_colors[#h.style_colors+1]=index;push("color")
        end
        imgui.pop_style_color=function(n) pop("color",n or 1) end
        imgui.get_default_font_size=function() return 16 end
        imgui.push_font_size=function(size) assert(size>0);h.fonts[#h.fonts+1]=size;push("font") end
        imgui.pop_font_size=function() pop("font") end
        imgui.get_cursor_screen_pos=function() return {x=100+h.cursor_x,y=200} end
        imgui.get_window_draw_list=function()
            return {add_rect_filled_multi_color=function(_,a,b,c1,c2,c3,c4) h.rules[#h.rules+1]={a,b,c1,c2,c3,c4} end}
        end
        imgui.set_cursor_pos=function(pos) assert(pos.x>=h.cursor_x,"columns move right");next_x=pos.x end
        imgui.small_button=function(label) h.small_buttons=(h.small_buttons or 0)+1;return imgui.button(label) end
    end
    if options.font_api then
        h.font_loads={};h.font_pushes={}
        imgui.get_default_font_size=function() return options.base_size or 16 end
        imgui.load_font=function(path,size,ranges)
            h.font_loads[#h.font_loads+1]={path=path,size=size,ranges=ranges}
            if options.font_failure=="throw" then error("Font file unavailable") end
            if options.font_failure=="nil" then return nil end
            if options.font_failure=="negative" then return -1 end
            return 0 -- REFramework font handles start at zero.
        end
        imgui.push_font=function(handle,size)
            assert(handle==0 and not h.face,"valid handle and no inherited custom font")
            h.face="title";h.font_pushes[#h.font_pushes+1]=size;push("font")
        end
        imgui.pop_font=function() assert(h.face=="title");h.face=nil;pop("font") end
        if options.font_api=="incomplete" then imgui.pop_font=nil end
    end
    if options.old_api then imgui.ImGuiStyleVar=nil end
    local function control(label,value)
        label=record(label,"control")
        local new=h.values[label];h.values[label]=nil
        if new~=nil and not disabled() then return true,new end
        return false,value
    end
    imgui.checkbox=control;imgui.input_text=control
    imgui.combo=function(label,value,items)
        local changed,new=control(label,value)
        local key=label:gsub("^##",""):gsub("###.*$","")
        if h.controls[key] then h.controls[key].items=items;h.controls[key].value=value end
        return changed,new
    end
    Vector3f={new=function(x,y,z) return {x=x,y=y,z=z} end}
    Vector2f={new=function(x,y) return {x=x,y=y} end}
    Vector4f={new=function(x,y,z,w) return {x=x,y=y,z=z,w=w} end}
    imgui.color_edit3=control
    imgui.drag_float=function() error("Native scalars must retain their slider controls") end
    imgui.slider_float=function(label,value,lo,hi,format)
        assert(lo<=hi,"invalid slider interval");h.ranges[label:gsub("^##","")]={lo,hi}
        assert(type(format)=="string" and select(2,format:gsub("%%[^%%]",""))==1,"one printf conversion per slider format")
        local key=record(label,"control");h.controls[key].format=format;h.controls[key].slider=true
        local new=h.values[key];h.values[key]=nil
        if new~=nil and not disabled() then return true,new end
        return false,value
    end

    h.view={version="1.0",slots={},ready=true,entries={},diagnostic="Probe",history="History",
        lut={current={},protection_available=true},rewrite_status=function() return "Writes" end,
        catalog={{path="a.tex",bits=1,filename="one",group="Day",variant="Plenty"},
            {path="b.tex",bits=2,filename="two",group="Night",variant="Fallow"}}}
    h.actions={change=function(k,v) settings.change(h.cfg,k,v) end}
    menu.init_title_font()
    function h.draw()
        menu.draw(h.cfg,h.view,h.actions)
        for key,n in pairs(h.depth) do assert(n==0,key) end
        assert(#h.disabled==0)
    end
    return h
end

test("theme and title are scoped and the root can remain closed",function()
    local h=boot({full_api=true,font_api=true})
    h.draw()
    assert(#h.style_colors==15 and #h.style_vars==7 and #h.rules>=4)
    assert(h.font_loads[1].path=="WildsRehydrated/WildsRehydratedTitle.ttf" and h.font_pushes[1]==26)
    assert(h.colors["Wilds Rehydrated"]==ACCENT and h.colors["GLOBAL REPLACEMENT"]==ACCENT)
    assert(table.concat(h.headers,",")=="presets,color,diagnostics")
    assert(h.defaults.presets==false and h.defaults.color==false and h.defaults.diagnostics==false)
    h=boot({closed=true,full_api=true})
    h.draw()
    assert(#h.style_colors==0 and #h.style_vars==0)
    h=boot({full_api=true,image_border=25})
    h.draw()
    assert(#h.style_colors==6)
end)

test("font fallback handles unavailable files",function()
    for _,why in ipairs({"throw","nil","negative"}) do
        local h=boot({font_api=true,full_api=true,font_failure=why})
        h.draw()
        assert(#h.font_pushes==0 and h.fonts[1]==26 and h.labels["Wilds Rehydrated"])
    end
    local h=boot({old_api=true})
    h.draw()
    assert(h.labels["Wilds Rehydrated"])
end)

test("fixed tooltip width is independent of window width",function()
    for _,width in ipairs({230,1400}) do
        local h=boot({width=width,full_api=true})
        h.draw()
        local lines={}
        for _,item in ipairs(h.trace) do
            if item.tooltip and item.tooltip_source=="LUT replacement" then lines[#lines+1]=item.label end
        end
        assert(lines[1]=="LUT replacement" and h.tooltip_vars>0)
        assert(lines[2]=="Replace the game's LUTs using Global replacement and LUT overrides.")
        assert(lines[3]=="Turning it off gives the game back its own LUTs and keeps your choices.")
    end
end)

test("counter, slot filter and missing labels respect current state",function()
    local h=boot()
    h.cfg.replacement_lut="custom:absent.tex"
    h.draw()
    assert(h.titles.color=="LUT Manager" and h.controls["Replacement LUT"].items[2]=="Custom - absent")
    h.view.scanned=true
    h.cfg.lut_enabled=true
    h.draw()
    assert(h.titles.color=="LUT Manager  (1 on)" and h.controls["Replacement LUT"].items[2]=="Custom - absent [missing]")
    h.cfg.use_lut_overrides=true
    h.values["Slot filter"]=3
    h.draw()
    assert(h.titles.color=="LUT Manager  (2 on)" and h.labels.Night and not h.labels.Day)
    assert(h.controls["Fallow / two"].items[1]=="Follow global (Custom - absent [missing])")
    h.values["Enable mod"]=false
    h.draw();h.draw()
    assert(h.titles.color=="LUT Manager" and h.controls["LUT replacement"].disabled)
end)

test("failed settings saves have a separate warning",function()
    local h=boot()
    h.view.save_error=true
    h.draw()
    assert(h.colors["Could not save settings; retrying."]==RED and not h.labels["Error details"])
end)
