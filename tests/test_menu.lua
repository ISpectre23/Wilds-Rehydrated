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
        imgui.get_cursor_screen_pos=function() h.origin={x=100+h.cursor_x,y=200};return h.origin end
        imgui.get_window_draw_list=function()
            local list={add_rect_filled_multi_color=function(_,a,b,c1,c2,c3,c4) h.rules[#h.rules+1]={a,b,c1,c2,c3,c4} end}
            if options.paths then
                local points=0
                function list:path_clear()
                    h.widths_icon,h.points,h.caps={},{},{}
                    h.icon_origin=h.origin
                    points=0
                end
                function list:path_arc_to(center,r,a,b,n)
                    assert(center.x and center.y and r>0 and b>a and b-a<2*math.pi and n>=24)
                    assert(points==1)
                    h.arc={center=center,radius=r,start=a,finish=b}
                    h.arcs=(h.arcs or 0)+1
                    points=n
                end
                function list:path_line_to(p)
                    h.points[#h.points+1]=p
                    points=points+1
                end
                function list:add_circle_filled(center,r,color,n)
                    assert(color and n>=8)
                    h.caps[#h.caps+1]={center=center,r=r}
                end
                function list:path_stroke(color,flags,width)
                    assert(flags==0 and width>0 and color and (points>=24 or points==3))
                    h.widths_icon[#h.widths_icon+1]=width
                    h.strokes=(h.strokes or 0)+1;points=0
                end
            end
            return list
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
    assert(table.concat(h.headers,",")=="presets,color,image,bloom_fog,visibility,advanced,diagnostics")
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

test("the library reports scan errors independently of LUT replacement",function()
    local h=boot()
    h.view.library_error="Could not read the custom LUT folder."
    h.draw()
    assert(h.labels["Refresh custom LUTs"] and h.colors[h.view.library_error]==RED)
    assert(not h.labels["Enable LUT replacement to discover custom LUTs."])
    assert(not h.labels["0 custom LUTs discovered"])
    h.view.scanned=true;h.view.library_error=nil;h.draw()
    assert(h.labels["0 custom LUTs discovered"])
end)

test("catalog capacity and missing file APIs give direct instructions",function()
    local h=boot()
    h.view.library_unsupported=true
    h.view.library_error="Update REFramework."
    h.view.catalog_full=true
    h.view.catalog_error="LUT catalog is full."
    h.draw()
    assert(h.colors[h.view.catalog_error]==RED and h.colors[h.view.library_error]==RED)
    assert(not h.labels["Refresh custom LUTs"] and not h.labels["Error details"])
end)

test("catalog errors stay visible with replacement off and clear after recovery",function()
    local h=boot()
    h.view.catalog_error="Catalog unavailable."
    local title="LUT catalog error. See Error details for more information."
    h.draw()
    assert(h.colors[title]==RED and h.labels["Error details"])
    h.labels={};h.view.catalog_error=nil;h.draw()
    assert(not h.labels[title])
end)

test("failed settings saves have a separate warning",function()
    local h=boot()
    h.view.save_error=true
    h.draw()
    assert(h.colors["Could not save settings; retrying."]==RED and not h.labels["Error details"])
end)

test("Image and Bloom & Fog capabilities, suspension and counts",function()
    local h=boot()
    h.view.caps={contrast=true,exposure=true,tonemapping=true,lens_distortion=true,
        blurred_luminance=true,bloom_threshold=true,bloom_intensity=true,sdr_gamma=true,sdr_brightness=true,height_fog=true}
    h.view.hdr="HDR";h.view.bloom_on=false
    h.cfg.custom_sdr_brightness=true;h.cfg.custom_sdr_gamma=true;h.cfg.custom_bloom_intensity=true;h.cfg.custom_contrast=true
    h.cfg.disable_lens_distortion=true;h.cfg.custom_local_exposure=true;h.cfg.local_exposure_method="legacy"
    h.draw()
    assert(h.titles.image=="Image  (3 on)" and h.titles.bloom_fog=="Bloom & Fog")
    assert(h.controls["Custom SDR gamma"].disabled and h.controls["Custom bloom intensity"].disabled)
    assert(not h.controls["Custom height fog opacity"] and not h.controls["Disable FXAA"])
    assert(h.controls["Disable lens distortion"] and h.controls["Custom local exposure"])
    h.view.bloom_on=true;h.view.hdr="SDR";h.cfg.disable_tonemapping=true
    h.draw()
    assert(h.titles.advanced=="Experimental  (1 on)" and h.titles.bloom_fog=="Bloom & Fog  (1 on)")
    assert(h.controls["Custom contrast"].disabled and not h.controls["Custom exposure (EV)"].disabled)
    local empty=boot()
    empty.view.caps={}
    empty.draw()
    assert(not empty.controls["Custom contrast"] and not empty.controls["Disable lens distortion"])
end)

test("local methods and partial exposure capabilities",function()
    for _,cap in ipairs({"local_exposure","local_detail","blurred_luminance"}) do
        local h=boot()
        h.view.caps={[cap]=true}
        h.cfg.custom_local_exposure=true
        h.cfg.local_exposure_method=cap=="local_exposure" and "off" or cap=="local_detail" and "blurred" or "legacy"
        h.draw()
        assert(h.labels.EXPOSURE and h.controls.Method and h.titles.image=="Image  (1 on)")
        assert((h.controls["Local detail"]~=nil)==(cap=="local_detail"))
    end
    for _,index in ipairs({2,3}) do
        local h=boot()
        h.view.caps={local_detail=true,local_exposure=true,blurred_luminance=true}
        h.cfg.custom_local_exposure=true;h.values.Method=index;h.draw()
        assert(not h.controls["Local detail"] and h.cfg.local_exposure_method==({"blurred","legacy","off"})[index])
    end
end)
test("slider resets use change and respect the game baseline",function()
    local h=boot()
    h.view.caps={height_fog_start_distance=true,height_fog_density=true,contrast=true,sdr_brightness=true}
    h.view.hdr="SDR"
    local c=h.cfg
    c.custom_height_fog_start_distance=true;c.height_fog_start_distance=123;c.custom_height_fog_density=true;c.height_fog_density=.5
    c.custom_contrast=true;c.custom_sdr_brightness=true;c.sdr_max_brightness=.4
    local changed={}
    h.actions.change=function(k,v) changed[k]=v;settings.change(c,k,v) end
    h.actions.original=function(k) return ({height_fog_start_distance=42.25,sdr_min_brightness=.5,sdr_max_brightness=.9})[k] end
    h.click["Reset##reset_height_fog_density"]=true;h.click["Reset##reset_height_fog_start_distance"]=true
    h.draw()
    assert(changed.height_fog_density==1 and changed.height_fog_start_distance==42.25 and c.custom_height_fog_start_distance)
    assert(h.controls["Reset##reset_contrast"].disabled and h.controls["Reset##reset_sdr_min_brightness"].disabled)
    c.height_fog_density=.99999;h.draw()
    assert(h.controls["Reset##reset_height_fog_density"].disabled)
    h.click["Reset##reset_sdr_max_brightness"]=true;h.draw();assert(c.sdr_max_brightness==.9)
    h.click["Reset##reset_sdr_min_brightness"]=true;h.draw();assert(c.sdr_min_brightness==.5)
    h.values["Min brightness"]=-2;h.values["Max brightness"]=20
    h.draw();assert(c.sdr_min_brightness==-2 and c.sdr_max_brightness==20)
    h.actions.original=function(k) if k=="sdr_max_brightness" then return 10 end end
    h.click["Reset##reset_sdr_max_brightness"]=true;h.draw();assert(c.sdr_max_brightness==10)
    h.values["Max brightness"]=.0001;h.draw()
    h.values["Min brightness"]=.0002;h.draw()
    assert(c.sdr_min_brightness==-2 and c.sdr_max_brightness==.0001)
end)
test("volumetric controls are independent of height fog",function()
    local h=boot()
    h.view.caps={volumetric_fog_start_distance=true,volumetric_fog_draw_distance=true,volumetric_fog=true,volumetric_fog_density=true,height_fog=true,height_fog_opacity=true}
    h.cfg.disable_volumetric_fog=true;h.cfg.custom_volumetric_fog_density=true
    h.draw()
    assert(h.controls["Custom volumetric fog start distance"].disabled)
    assert(h.controls["Custom volumetric fog draw distance"].disabled)
    assert(h.controls["Custom volumetric fog density"].disabled and not h.controls["Custom height fog opacity"].disabled)
    assert(h.titles.bloom_fog=="Bloom & Fog  (1 on)" and not h.controls["Exposure mode"])
end)

test("fine sliders keep precision for small changes and reset states",function()
    local h=boot()
    h.view.caps={height_fog_opacity=true,volumetric_fog_draw_distance=true,contrast=true}
    h.cfg.custom_height_fog_opacity=true;h.cfg.custom_volumetric_fog_draw_distance=true;h.cfg.custom_contrast=true
    h.actions.original=function(k) if k=="contrast" then return .3 end end
    h.values.Contrast=.3001
    h.draw()
    assert(h.controls["Fog opacity"].format=="%.4f")
    assert(h.controls["Volumetric distance"].format=="%.4fx")
    assert(h.controls.Contrast.format=="%.4f" and h.cfg.contrast==.3001)
    assert(not h.controls["Reset##reset_contrast"].disabled)
end)

test("fog resets allow a local value beyond the bar but respect input limits",function()
    local h=boot()
    h.view.caps={height_fog_start_distance=true,volumetric_fog_start_distance=true}
    h.cfg.custom_height_fog_start_distance=true;h.cfg.custom_volumetric_fog_start_distance=true
    h.cfg.height_fog_start_distance=123;h.cfg.volumetric_fog_start_distance=12
    h.actions.original=function(k) return ({height_fog_start_distance=-1000,volumetric_fog_start_distance=-30})[k] end
    h.draw()
    assert(not h.controls["Reset##reset_height_fog_start_distance"].disabled and h.ranges["Fog start distance"][1]==0)
    assert(not h.controls["Reset##reset_volumetric_fog_start_distance"].disabled and h.ranges["Near fade"][1]==-10)
    h.click["Reset##reset_height_fog_start_distance"]=true
    h.click["Reset##reset_volumetric_fog_start_distance"]=true
    h.draw()
    assert(h.cfg.height_fog_start_distance==-1000 and h.cfg.volumetric_fog_start_distance==-30)
    h.actions.original=function()return -1e15 end
    h.draw()
    assert(h.controls["Reset##reset_height_fog_start_distance"].disabled)
end)

test("density slider reports active edits and the release frame",function()
    local h=boot()
    h.view.caps={fur=true}
    h.cfg.disable_fur_and_feather_dithering=true
    local active,finished=true,0
    imgui.is_item_active=function()return active end
    h.actions.change=function(k,v,drag)
        assert(k=="fur_density" and drag)
        settings.change(h.cfg,k,v)
    end
    h.actions.finish_density=function()finished=finished+1 end
    h.values["Fur density"]=.4;h.draw()
    assert(finished==0 and h.cfg.fur_density==.4)
    h.values["Fur density"]=nil;active=false;h.draw();h.draw()
    assert(finished==1)
end)

test("fur and feather density sliders follow the toggle and reset separately",function()
    local h=boot()
    h.view.caps={fur=true}
    h.draw()
    assert(not h.controls["Fur density"] and not h.controls["Feather density"])
    h.cfg.disable_fur_and_feather_dithering=true
    h.values["Fur density"]=.5;h.values["Feather density"]=2
    h.draw()
    for _,label in ipairs({"Fur density","Feather density"}) do
        assert(h.ranges[label][1]==0 and h.ranges[label][2]==2)
        assert(h.controls[label].format=="%.2f")
    end
    local a,b="Reset##reset_fur_density","Reset##reset_feather_density"
    assert(not h.controls[a].disabled and not h.controls[b].disabled)
    local tips={}
    for _,r in ipairs(h.trace) do
        if r.tooltip then tips[r.tooltip_source]=(tips[r.tooltip_source] or "")..r.label.." " end
    end
    for _,k in ipairs({a,b}) do assert(tips[k]:find("Reset to default: 1.00",1,true)) end
    assert(tips["Fur density"]:find("How full the fur tufts",1,true))
    assert(tips["Feather density"]:find("How full Seikret feathers",1,true))
    h.click[a]=true;h.draw()
    assert(h.cfg.fur_density==1 and h.cfg.feather_density==2)
    h.click[b]=true;h.draw();h.draw()
    assert(h.cfg.feather_density==1 and h.controls[a].disabled and h.controls[b].disabled)
    assert(h.titles.visibility=="Visibility & Glow  (1 on)")
end)

test("visibility counts supported families and scopes the hunter filter",function()
    local h=boot()
    h.view.caps={hair=true,hunter=true,hunter_self=true,monster=true,gather_glow=true}
    h.cfg.disable_gathering_glow=true
    h.cfg.disable_hunter_fade=true;h.cfg.disable_hair_dithering=true;h.cfg.disable_npc_fade=true
    h.draw()
    assert(h.controls["Disable gathering glow"] and h.titles.visibility=="Visibility & Glow  (3 on)" and h.defaults.visibility==false)
    assert(h.controls["Apply only to your hunter"] and not h.controls["Disable NPC fade"])
    assert(not h.controls["Disable shadow cascade dithering"] and h.controls["Disable monster fade"])
    h=boot();h.view.caps={hunter=true};h.draw()
    assert(not h.controls["Apply only to your hunter"])
end)

test("combat scope follows scenery fade without adding to its count",function()
    for _,on in ipairs({true,false}) do
        local h=boot()
        h.view.caps={scenery=true,scenery_combat=true}
        h.cfg.disable_scenery_fade=on
        h.cfg.allow_scenery_fade_in_combat=true
        h.draw()
        assert((not not h.controls["Allow fade in combat"])==on)
        if on then assert(h.titles.visibility=="Visibility & Glow  (1 on)") end
    end
end)

test("missing combat detection explains the fallback and keeps saved choices editable",function()
    local h=boot()
    h.view.caps={scenery=true,scenery_combat=false}
    h.cfg.disable_scenery_fade=true
    h.draw()
    assert(h.labels["Allow fade in combat is unavailable."] and not h.controls["Allow fade in combat"])
    h.cfg.allow_scenery_fade_in_combat=true
    h.draw()
    assert(h.controls["Allow fade in combat"])
    assert(h.labels["Combat detection is unavailable, so scenery stays visible in fights too."])
end)

test("combat read errors appear under scenery fade",function()
    local h=boot()
    h.view.caps={scenery=true,scenery_combat=true}
    h.cfg.disable_scenery_fade=true
    h.cfg.allow_scenery_fade_in_combat=true
    h.view.visibility_errors={combat="The hunter could not be read."}
    h.draw()
    assert(h.labels["Scenery fade error. See Error details for more information."])
end)

test("monster fade warns only for the missing part",function()
    for _,small in ipairs({true,false}) do
        local h=boot()
        h.view.caps={monster=true,small_monster=small,collision=not small}
        h.draw()
        assert(h.controls["Disable monster fade"])
        assert((not not h.labels["Small monster fade control is unavailable."])==not small)
        assert((not not h.labels["Camera collision fade control is unavailable."])==small)
    end
end)

test("reset keeps the gap on the left and the arrowhead symmetric at different scales",function()
    local function close(a,b) return math.abs(a-b)<.001 end
    for _,font_scale in ipairs({1,26/14,2.5}) do
        local h=boot({full_api=true,paths=true,font_scale=font_scale})
        h.view.caps={local_detail=true}
        h.cfg.custom_local_exposure=true
        h.cfg.local_detail=2
        h.click["reset_local_detail"]=true
        h.draw()
        assert(h.arcs==1 and h.strokes==2 and h.cfg.local_detail==1.5)
        local size=h.button_rows["##reset_local_detail"].size
        assert(size[1]==size[2] and close(size[1],14*font_scale+10))
        local scale=size[1]/36
        local arc=h.arc
        local function check(p,x,y)
            assert(close((p.x-h.icon_origin.x)/scale,x) and close((p.y-h.icon_origin.y)/scale,y))
        end
        check(arc.center,18.2,18.42)
        assert(close(arc.radius/scale,8.35) and close(math.deg(arc.start),233))
        assert(close(math.deg(arc.finish-arc.start),285))
        assert(close(h.widths_icon[1]/scale,2.2) and close(h.widths_icon[2]/scale,2.4))
        assert(#h.points==4 and h.points[1]==h.points[3])
        check(h.points[1],9.70078,14.36929)
        check(h.points[2],10.24991,10.46203)
        check(h.points[4],13.60804,14.91842)
        assert(#h.caps==3)
        check(h.caps[1].center,10.45802,21.54796)
        assert(close(h.caps[1].r/scale,1.1))
        for _,i in ipairs({2,3}) do
            assert(h.caps[i].center==h.points[2*i-2] and close(h.caps[i].r/scale,1.2))
        end
    end
end)
test("every menu binding points to a validated setting",function()
    local file=assert(io.open("reframework/autorun/WildsRehydrated/menu.lua","rb"))
    local source=file:read("a")
    file:close()
    local defaults=settings.defaults()
    local seen={}
    local function binding(key)
        assert(defaults[key]~=nil,"Unknown menu setting: "..key)
        seen[key]=true
    end
    for _,helper in ipairs({"toggle","slider","checkbox"}) do
        for key in source:gmatch(helper..'%s*%(%s*[^,\n]+,%s*"([%w_]+)"') do
            binding(key)
            if helper=="slider" then assert(settings.ranges[key],key) end
        end
    end
    for key in source:gmatch('actions%.change%s*%(%s*"([%w_]+)"') do binding(key) end
    for key in source:gmatch('cfg%.([%w_]+)') do assert(defaults[key]~=nil,key) end
    for _,group in ipairs({settings.proximity_controls,settings.dither_controls}) do
        for _,option in ipairs(group) do binding(option.key) end
    end
    for _,context in ipairs(settings.vignette_situations) do
        binding(context.key);binding(context.key.."_mode")
    end
    for key in pairs(defaults) do assert(seen[key],"Missing menu binding: "..key) end
end)

test("lens, film and shadow controls keep typed values, reset and count overrides once",function()
    for _,width in ipairs({300,940}) do
        local h=boot({width=width})
        local c=h.cfg
        h.view.caps={vignette=true,vignette_strength=true,film_grain=true,shadow_variance=true,cascade_blend=true}
        c.custom_vignette_strength=true;c.vignette_strength_global_enabled=true
        c.custom_shadow_variance=true;c.custom_cascade_blend=true;c.custom_film_grain=true
        local limits={
            {"Shadow variance","shadow_variance",5,4,1},{"Cascade blend","cascade_blend",.3,.2,.2},
            {"Global vignette strength value","vignette_strength_global",1.3,1,.3},
            {"Tent vignette strength","vignette_strength_tent",1.4,1,.7},
            {"Title screen and cutscenes vignette strength","vignette_strength_cinematic",1.2,1,.45},
            {"Grain strength","grain_strength",1024,16,.25},{"Color noise","color_noise",-2,16,.25},
            {"Grain density","grain_density",.2,1,.5},{"Grain contrast","grain_contrast",50,16,1},
            {"Grain amount","grain_amount",24,1,.015},{"Grain size","grain_size",5000,64,1}}
        h.draw()
        assert(h.controls["Grain amount"].format=="%.6f" and h.ranges["Grain strength"][1]==0)
        assert(h.ranges["Color noise"][1]==0 and h.ranges["Grain amount"][1]==0)
        assert(h.ranges["Grain size"][1]==1 and h.ranges["Grain density"][1]==0)
        assert(h.ranges["Grain contrast"][1]==.0001)
        h.values["Grain amount"]=.000001;h.values["Grain strength"]=.005
        h.draw()
        assert(c.grain_amount==.000001 and c.grain_strength==.005)
        assert(h.labels["LENS & FILM"] and h.labels.SHADOWS and not h.controls["Tent vignette strength"])
        assert(h.titles.image:find("2 on") and h.titles.visibility:find("2 on"))
        h.values["Tent vignette strength mode"]=2
        h.draw()
        assert(c.vignette_strength_tent_mode==1 and not h.controls["Tent vignette strength"])
        h.values["Tent vignette strength mode"]=3
        h.values["Title screen and cutscenes vignette strength mode"]=3
        for _,r in ipairs(limits) do h.values[r[1]]=r[3] end
        h.draw()
        for _,r in ipairs(limits) do
            assert(c[r[2]]==r[3] and h.ranges[r[1]][2]==r[4],r[1])
            local format=r[2]=="shadow_variance" and "%.2fx" or r[2]=="grain_size" and "%.0f" or r[2]=="grain_amount" and "%.6f" or "%.4f"
            assert(h.controls[r[1]].format==format,r[1])
            h.click["Reset##reset_"..r[2]]=true
        end
        h.draw()
        for _,r in ipairs(limits) do assert(c[r[2]]==r[5],r[1]) end
        h.values["Shadow variance"]=1e12;h.values["Grain contrast"]=0;h.values["Grain size"]=11.7
        c.disable_vignette=true;h.draw()
        assert(c.shadow_variance==65536 and c.grain_size==12 and c.grain_contrast==.0001)
        assert(h.controls["Custom vignette strength"].disabled and h.titles.image:find("2 on"))
        assert(not h.controls["Disable shadow cascade dithering"])
    end
end)

test("vignette status follows the situation and surfaces camera conflicts and variance errors",function()
    for _,label in ipairs({"Global","Tent","Title screen and cutscenes","Unknown"}) do
        local h=boot({width=940})
        h.view.caps={vignette=true,vignette_strength=true,shadow_variance=true}
        h.cfg.custom_vignette_strength=true
        h.view.vignette_situation=label
        h.view.vignette_conflict=true
        h.view.shadow_errors={variance="Variance rejected"}
        h.draw()
        assert(not not h.labels["Current situation: "..label]==(label~="Unknown"))
        local warning
        for text,color in pairs(h.colors) do
            if text:find("Vignette controls are paused",1,true) and color==RED then warning=true end
        end
        assert(warning)
        assert(h.colors["Shadow error. See Error details for more information."]==RED)
        assert(h.labels["Variance rejected"])
    end
end)
