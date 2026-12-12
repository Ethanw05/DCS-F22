return function(page_parameter,prefix,detail_parameter)
-- GPL-3.0-or-later. Ground map page (MAP / GMT), game display only.
-- Overview: live MAP video under range rings, own aircraft, cursor, runway outlines,
-- emitter markers and outlines of the stored map pictures. A stored picture
-- (material F22SAR0..3, sensor at the bottom) replaces the overview when
-- selected. Everything dynamic is positioned by AG_Radar_System.lua in plot
-- units; this file only draws.
dofile(LockOn_Options.script_path .. "PMFD_CENTER/definitions.lua")
dofile(LockOn_Options.script_path .. "fonts.lua")
SetScale(FOV)
local scale = GetScale()
local Sar = dofile(LockOn_Options.script_path .. "Systems/AG_SAR_Collection.lua")
local geometry = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Computer.lua")
-- Plot frame half extents and full-range scales shared with the A/G computer.
local PW, PH, PX, PY = geometry.plot_half_width, geometry.plot_half_height, geometry.plot_x_scale, geometry.plot_y_scale
local aspect = GetAspect and GetAspect() or 1
local display = dofile(LockOn_Options.script_path .. "MFD_COMMON/display_layout.lua").for_display(page_parameter,aspect,scale)
local plot_layout = display.ground_plot
local content_x, content_y = plot_layout.x_scale, plot_layout.y_scale
local content = math.min(content_x,content_y) -- Symbol/font size only.
local colors = {
	green = MakeMaterial(nil, { 0, 255, 0, 255 }),
	white = MakeMaterial(nil, { 240, 247, 246, 255 }),
	blue = MakeMaterial(nil, { 113, 188, 240, 255 }),
	background = MakeMaterial(nil, {0,0,0,255}),
	grid = MakeMaterial(nil, { 0, 105, 48, 170 }),
	video = MakeMaterial("mfd8", {255,255,255,255}),
}
local fonts = { green = "F22_LCD_FONT_GREEN", white = "F22_LCD_FONT_WHITE", blue = "F22_LCD_FONT_BLUE",
    yellow = "F22_LCD_FONT_YELLOW", red = "F22_LCD_FONT_RED" }
local root = "F22_AG_RADAR_FORMAT"
local seq = 0
local function add(e, parent, name)
	seq = seq + 1
	e.name = prefix..(name or "F22_AG_RDR_ELEMENT_" .. seq)
	e.parent_element = prefix..(parent or root)
	e.collimated = false
	e.additive_alpha = false
	e.h_clip_relation = h_clip_relations.COMPARE
	e.level = 20
	Add(e)
end
-- The pictures do not follow an element's opacity, so they live in their own
-- root under the symbology: background, live video, stored pictures, then a
-- black layer whose opacity is the display dimming (F22_AG_VIDEO_DIM, from the
-- MFD brightness; strong at night). Symbols above keep the usual MFD opacity.
local under_root = "F22_AG_RADAR_UNDER"
do
	local under = CreateElement("ceSimple")
	under.name = prefix..under_root
	under.element_params = { "MFD_OPACITY", page_parameter, "HUD_MODE" }
	under.controllers =
		{ { "parameter_in_range", 0, .000001, 1.1 }, { "parameter_in_range", 1, 0.9, 1.1 }, { "parameter_in_range", 2, 6.9, 7.1 } }
	under.collimated = false
	under.h_clip_relation = h_clip_relations.COMPARE
	under.level = 20
	Add(under)
end
local base = CreateElement("ceSimple")
base.name = prefix..root
base.element_params = { "MFD_OPACITY", page_parameter, "HUD_MODE" }
base.controllers =
	{ { "opacity_using_parameter", 0 }, { "parameter_in_range", 1, 0.9, 1.1 }, { "parameter_in_range", 2, 6.9, 7.1 } }
base.collimated = false
base.h_clip_relation = h_clip_relations.COMPARE
base.level = 20
Add(base)
local art = dofile(LockOn_Options.script_path .. "MFD_COMMON/texture_art.lua")
add(art.quad("background",0,0,2,2*aspect),under_root)
local function group(name, params, controllers, parent)
	local e = CreateElement("ceSimple")
	e.element_params = params
	local scaled = {}
	for i, c in ipairs(controllers) do
		local row = {}
		for k, v in ipairs(c) do
			row[k] = v
		end
		if row[1] == "move_left_right_using_parameter" or row[1] == "move_up_down_using_parameter" then
			row[3] = row[3] * scale * (row[1] == "move_left_right_using_parameter" and content_x or content_y)
		end
		scaled[i] = row
	end
	e.controllers = scaled
	add(e, parent, name)
	return name
end
local function line(x1, y1, x2, y2, color, parent)
	local e = CreateElement("ceSMultiLine")
	e.material = colors[color or "blue"]
	e.vertices = { { x1 * content_x, y1 * content_y }, { x2 * content_x, y2 * content_y } }
	e.indices = { 0, 1 }
	e.thickness = 3.0
	e.fuzziness = 0.25
	e.draw_as_wire = false
	add(e, parent)
end
local function text(value, x, y, param, color, parent, size, alignment, screen)
	local e = CreateElement("ceStringSLine")
	e.material = fonts[color or "white"]
	e.init_pos = { screen and x or x * content_x, screen and y or y * content_y, 0 }
	e.alignment = alignment or "CenterCenter"
	local h = (size or 0.0045) * (screen and .95 * math.min(1,aspect) or content)
	e.stringdefs = { h, (h) * 0.60, h * 0.08, 0 }
	if param then
		e.formats = { value }
		e.element_params = { param }
		e.controllers = { { "text_using_parameter", 0, 0 } }
	else
		e.value = value
	end
	add(e, parent)
end
local function gate(name, param, value, parent)
	return group(name, { param }, { { "parameter_in_range", 0, value - 0.1, value + 0.1 } }, parent)
end
-- A group that sits at a published plot position while its SHOW parameter is 1.
local function placed(name, p, show, parent, extra_params, extra_controllers)
	local params, controllers = { p.."X", p.."Y", p..show }, { { "move_left_right_using_parameter", 0, 1 },
		{ "move_up_down_using_parameter", 1, 1 }, { "parameter_in_range", 2, .9, 1.1 } }
	for i, param in ipairs(extra_params or {}) do
		params[#params + 1] = param
		controllers[#controllers + 1] = extra_controllers[i]
	end
	return group(name, params, controllers, parent)
end
-- A straight line between two published plot positions, optionally shown only
-- while a parameter is 1.
local function segment(x1, y1, x2, y2, parent, color, show)
	local e = CreateElement("ceSimpleLineObject")
	e.material = colors[color or "white"]
	e.vertices = { { 0, 0 }, { .001, 0 } }
	e.primitivetype = "lines"
	e.width = .0007 * content
	e.element_params = { x1, y1, x2, y2, show }
	-- Native indicators serialize the property on assignment. Finish the
	-- Lua table before handing it to the element.
	local controllers = { { "line_object_set_point_using_parameters", 0, 0, 1, scale * content_x, scale * content_y },
		{ "line_object_set_point_using_parameters", 1, 2, 3, scale * content_x, scale * content_y } }
	if show then
		controllers[3] = { "parameter_in_range", 4, .9, 1.1 }
	end
	e.controllers = controllers
	e.thickness = 3.0
	e.fuzziness = .25
	add(e, parent)
end
local function outline_edges(p, parent, color)
	for edge = 1, 4 do
		local q = p..edge.."_"
		segment(q.."X1", q.."Y1", q.."X2", q.."Y2", parent, color, q.."SHOW")
	end
end
local function diamond(r, color, parent)
	line(-r,0,0,r,color,parent);line(0,r,r,0,color,parent)
	line(r,0,0,-r,color,parent);line(0,-r,-r,0,color,parent)
end
local function box(r, color, parent)
	line(-r,-r,r,-r,color,parent);line(r,-r,r,r,color,parent)
	line(r,r,-r,r,color,parent);line(-r,r,-r,-r,color,parent)
end
local function mesh(x1, y1, x2, y2, color, parent)
	local e = CreateElement("ceMeshPoly")
	e.material = colors[color]
	e.primitivetype = "triangles"
	e.vertices = { { x1 * content_x, y1 * content_y }, { x2 * content_x, y1 * content_y },
		{ x2 * content_x, y2 * content_y }, { x1 * content_x, y2 * content_y } }
	e.indices = { 0, 1, 2, 0, 2, 3 }
	add(e, parent)
end
local view_parameter = detail_parameter or ('F22_' .. page_parameter:gsub('_RDR_PAGE$','') .. '_VIEW')
local main = gate('F22_AG_MAIN',view_parameter,0)
local overview = gate('F22_AG_OVERVIEW','F22_SAR_VIEW_SLOT',0,main)
local picture = group('F22_AG_PICTURE',{'F22_SAR_VIEW_SLOT'},{{"parameter_in_range",0,.9,4.1}},main)
-- The same three gates under the picture root.
local under_main = gate('F22_AG_UNDER_MAIN',view_parameter,0,under_root)
local under_overview = gate('F22_AG_UNDER_OVERVIEW','F22_SAR_VIEW_SLOT',0,under_main)
local under_picture = group('F22_AG_UNDER_PICTURE',{'F22_SAR_VIEW_SLOT'},{{"parameter_in_range",0,.9,4.1}},under_main)

-- 1. Live ground picture. Gathering temporarily uses the same native render
-- target for tile views, so the page controller withholds this quad.
do
	local video = CreateElement("ceTexPoly")
	video.material = colors.video
	video.vertices = {{-PW*content_x,-PH*content_y},{PW*content_x,-PH*content_y},
		{PW*content_x,PH*content_y},{-PW*content_x,PH*content_y}}
	video.indices = {0,1,2,0,2,3}
	video.tex_coords = {{0,1},{1,1},{1,0},{0,0}}
	video.element_params = {"F22_AG_VIDEO_READY", "F22_AG_RADAR_OPERATING","F22_AG_MAP_VIDEO_SHOW"}
	-- This is a foreign MFD material in the PMFD parser. Its ordinary zeroed
	-- ceTexPoly parameters otherwise select BW with brightness/contrast 0/0.
	-- The common forced-color controller populates the same MFD parameter slots:
	-- colored=1, brightness=.5, contrast=.5 (neutral), third value=1.
	video.controllers = {{"parameter_in_range",0,.9,1.1},{"parameter_in_range",1,.9,1.1},{"parameter_in_range",2,.9,1.1},
		{"change_color_when_parameter_equal_to_number",0,1,.5,.5,1}}
	add(video,under_overview,"F22_AG_RADAR_VIDEO")
	-- Fixed lower corners meet at the nose.
	local cuts = gate("F22_AG_VIDEO_CUTS","F22_AG_MAP_VIDEO_SHOW",1,under_overview)
	local w,h = PW*content_x,PH*content_y
	local origin = {0,-h}
	local rim_y = -h + w * PY*content_y / (PX*content_x*math.tan(Sar.nose_limit))
	for _,sign in ipairs({-1,1}) do
		local cut = CreateElement("ceMeshPoly")
		cut.material = colors.background
		cut.primitivetype = "triangles"
		cut.vertices = {origin,{sign*w,-h},{sign*w,rim_y}}
		cut.indices = sign > 0 and {0,1,2} or {0,2,1}
		add(cut,cuts)
	end

	-- Each half pivots continuously about the same tip. Overlap the inner
	-- edges to cover the centre on rectangular displays. Beyond the video
	-- the black triangles meet the black background, beneath all readouts.
	local pivot = CreateElement("ceSimple")
	pivot.init_pos = {0,-h,0}
	pivot.element_params = {"F22_SAR_BLIND_SHOW"}
	pivot.controllers = {{"parameter_in_range",0,.9,1.1}}
	add(pivot,cuts,"F22_AG_NOSE_PIVOT")
	local length = math.sqrt(w*w + 4*h*h)
	local overlap = length * math.tan(1.5*Sar.side_limit)
	for _,side in ipairs({"LEFT","RIGHT"}) do
		local mask = CreateElement("ceMeshPoly")
		mask.material = colors.background
		mask.primitivetype = "triangles"
		mask.vertices = {{0,0},{0,length},{side == "LEFT" and overlap or -overlap,length}}
		mask.indices = side == "LEFT" and {0,2,1} or {0,1,2}
		mask.element_params = {"F22_SAR_BLIND_"..display.panel.."_"..side}
		mask.controllers = {{"rotate_using_parameter",0,1}}
		add(mask,"F22_AG_NOSE_PIVOT","F22_AG_NOSE_MASK_"..side)
	end
end

-- 2. Stored map picture: one quad per slot and zoom step, moved for panning.
-- "Sensor at the bottom": texture v = 1 is the bottom edge.
for slot=1,4 do
	local shown = gate("F22_AG_PICTURE_SLOT_"..slot,"F22_SAR_VIEW_SLOT",slot,under_picture)
	for _,zoom in ipairs({1,2,4}) do
		local name = "F22_AG_PICTURE_"..slot.."_X"..zoom
		group(name,{"F22_SAR_VIEW_IMG_X","F22_SAR_VIEW_IMG_Y","F22_SAR_VIEW_ZOOM"},
			{{"move_left_right_using_parameter",0,1},{"move_up_down_using_parameter",1,1},
			{"parameter_in_range",2,zoom-.1,zoom+.1}},shown)
		local quad = CreateElement("ceTexPoly")
		quad.material = "F22SAR"..(slot-1)
		local w, h = zoom*PW*content_x, zoom*PH*content_y
		quad.vertices = {{-w,-h},{w,-h},{w,h},{-w,h}}
		quad.indices = {0,1,2,0,2,3}
		quad.tex_coords = {{0,1},{1,1},{1,0},{0,0}}
		-- Use the same neutral presentation as the live video material.
		quad.element_params = {"F22_SAR_NATIVE_READY"}
		quad.controllers = {{"change_color_when_parameter_equal_to_number",0,1,.5,.5,1}}
		add(quad,name)
	end
end
-- A zoomed picture is larger than the plot: cover what lies outside it.
do
	local masks = group("F22_AG_PICTURE_MASKS",{"F22_SAR_VIEW_ZOOM"},{{"parameter_in_range",0,1.5,4.5}},under_picture)
	local far = 6
	mesh(-far,PH,far,far,"background",masks);mesh(-far,-far,far,-PH,"background",masks)
	mesh(-far,-far,-PW,far,"background",masks);mesh(PW,-far,far,far,"background",masks)
end
-- Display dimming of both pictures: last in the picture root, so under every symbol.
do
	local dim = CreateElement("ceMeshPoly")
	dim.material = colors.background
	dim.primitivetype = "triangles"
	dim.vertices = { { -PW * content_x, -PH * content_y }, { PW * content_x, -PH * content_y },
		{ PW * content_x, PH * content_y }, { -PW * content_x, PH * content_y } }
	dim.indices = { 0, 1, 2, 0, 2, 3 }
	dim.element_params = { "F22_AG_VIDEO_DIM" }
	dim.controllers = { { "opacity_using_parameter", 0 } }
	add(dim, under_main, "F22_AG_VIDEO_DIM_LAYER")
end

-- 3. Overview grid: range rings and radials, no numbers.
local function plot_line(x1,y1,x2,y2)
	-- Clip grid geometry before creation; no stencil state escapes this format.
	local t0,t1=0,1
	local dx,dy=x2-x1,y2-y1
	for _,edge in ipairs({{-dx,x1+PW},{dx,PW-x1},{-dy,y1+PH},{dy,PH-y1}}) do
		local p,q=edge[1],edge[2]
		if p==0 then if q<0 then return end
		else
			local r=q/p
			if p<0 then t0=math.max(t0,r) else t1=math.min(t1,r) end
			if t0>t1 then return end
		end
	end
	line(x1+t0*dx,y1+t0*dy,x1+t1*dx,y1+t1*dy,"grid",overview)
end
for _,radius in ipairs({.25,.5,.75,1}) do
	for angle=-60,59,4 do
		local a,b=math.rad(angle),math.rad(angle+4)
		plot_line(math.sin(a)*radius*PX,-PH+math.cos(a)*radius*PY,
			math.sin(b)*radius*PX,-PH+math.cos(b)*radius*PY)
	end
end
for _,angle in ipairs({-60,-30,0,30,60}) do
	local a=math.rad(angle)
	plot_line(0,-PH,math.sin(a)*PX,-PH+math.cos(a)*PY)
end
-- Own aircraft.
line(-.04,-.81,0,-PH,"white",overview)
line(0,-PH,.04,-.81,"white",overview)
-- Runways, stored-picture outlines with their slot number, current waypoint.
for i=1,8 do outline_edges("F22_SAR_RWY_"..i.."_",overview,"white") end
for i=1,4 do
	local p="F22_SAR_FOOT_"..i.."_"
	outline_edges(p,overview,"green")
	text(tostring(i),0,0,nil,"green",placed("F22_AG_FOOT_LABEL_"..i,p,"SHOW",overview),.0034)
end
do
	local waypoint=placed("F22_AG_WAYPOINT","F22_SAR_WPT_","SHOW",overview)
	local r=.022
	for step=0,7 do
		local a,b=math.rad(step*45),math.rad(step*45+45)
		line(math.sin(a)*r,math.cos(a)*r,math.sin(b)*r,math.cos(b)*r,"blue",waypoint)
	end
end
-- Plot frame.
line(-PW,-PH,PW,-PH,"grid",main)
line(-PW,PH,PW,PH,"grid",main)
line(-PW,-PH,-PW,PH,"grid",main)
line(PW,-PH,PW,PH,"grid",main)

-- 4. Picture furniture: north arrow and scale bar (a quarter of the plot wide).
segment("F22_SAR_VIEW_NORTH_X1","F22_SAR_VIEW_NORTH_Y1","F22_SAR_VIEW_NORTH_X2","F22_SAR_VIEW_NORTH_Y2",picture,"white")
text("N",0,0,nil,"white",group("F22_AG_NORTH_LABEL",{"F22_SAR_VIEW_NORTH_LX","F22_SAR_VIEW_NORTH_LY"},
	{{"move_left_right_using_parameter",0,1},{"move_up_down_using_parameter",1,1}},picture),.0034)
do
	local right,y=PW-.05,-PH+.05
	line(right-PX/4,y,right,y,"white",picture)
	line(right-PX/4,y-.012,right-PX/4,y+.012,"white",picture)
	line(right,y-.012,right,y+.012,"white",picture)
	text("%s",right-PX/8,y+.04,"F22_SAR_VIEW_SCALE","white",picture,.0034)
end

-- 5. Symbols common to the overview and a picture.
-- Emitter markers.
for i=1,8 do
	local name=placed("F22_AG_EMITTER_MARK_"..i,"F22_AG_EMITTER_"..i.."_","SHOW",main)
	line(-.03,-.03,0,.03,"blue",name);line(0,.03,.03,-.03,"blue",name);line(-.03,-.03,.03,-.03,"blue",name)
end
-- Moving vehicles: a dot with a line for direction and speed.
for i=1,64 do
	local p="F22_AG_GMT_DISPLAY_"..i.."_"
	local name=placed("F22_AG_GMT_DOT_"..i,p,"VALID",main,{p.."ALPHA"},{{"opacity_using_parameter",3}})
	mesh(-.011,-.011,.011,.011,"green",name)
	segment(p.."X",p.."Y",p.."VX",p.."VY",main,"green",p.."VALID")
end
-- Tracked vehicles: boxed; speed and heading text for the one under the cursor.
for i=1,8 do
	local p="F22_AG_GMT_TRKSYM_"..i.."_"
	local name=placed("F22_AG_GMT_TRACK_"..i,p,"SHOW",main)
	mesh(-.011,-.011,.011,.011,"white",name)
	box(.03,"white",name)
	segment(p.."X",p.."Y",p.."VX",p.."VY",main,"white",p.."SHOW")
end
text("%s",0,-.075,"F22_AG_GMT_HOVER_TEXT","white",placed("F22_AG_GMT_HOVER","F22_AG_GMT_HOVER_","SHOW",main),.0034)
-- Numbered markers; the white cross marks the one that is the weapon designation.
for slot=1,4 do
	local name=placed("F22_AG_TGT_MARK_"..slot,"F22_AG_TGT_"..slot.."_","SHOW",main)
	diamond(.028,"white",name)
	text(tostring(slot),0,.06,nil,"white",name,.0034)
end
do
	local target=placed("F22_AG_RDR_TARGET","F22_AG_MAP_TARGET_","VALID",main)
	line(-.055,0,-.03,0,"white",target);line(.03,0,.055,0,"white",target)
	line(0,-.055,0,-.03,"white",target);line(0,.03,0,.055,"white",target)
end
-- Cursor.
do
	local anchor=placed("F22_AG_RDR_CURSOR","F22_AG_CURSOR_","SHOW",main)
	local cursor=gate("F22_AG_CURSOR_ORDINARY","F22_SAR_CORRAL_SHOW",0,anchor)
	local w,h=geometry.cursor_half_width,geometry.cursor_half_height
	line(-w,-h,-w,h,"white",cursor);line(w,-h,w,h,"white",cursor)
	text("CUE",0,-.065,nil,"blue",gate("F22_AG_CURSOR_CUE","F22_SAR_UI_CUE",1,anchor),.0034)
end

-- The armed EXP replaces the normal cursor with a georeferenced outline.
outline_edges("F22_SAR_CORRAL_",main,"white")
for i=1,2 do
	local p="F22_SAR_CORRAL_X_"..i.."_"
	segment(p.."X1",p.."Y1",p.."X2",p.."Y2",main,"yellow",p.."SHOW")
end

-- 6. Text. One readout row above the plot, one status row below it.
local function readout(value,x,param,color,parent,alignment)
	text(value,x,plot_layout.readout_y,param,color,parent,.0037,alignment,true)
end
local function status(value,x,param,parent,alignment)
	text(value,x,plot_layout.status_y,param,'white',parent,.0037,alignment,true)
end
readout('%s',.28,'F22_SAR_UI_TITLE','white',main)
local row_edge = plot_layout.text_half_width
readout('%s',-row_edge,'F22_SAR_UI_QUALITY','white',
	gate('F22_AG_MAP_QUALITY','F22_AG_MODE',1,picture),'LeftCenter')
readout('%s',-row_edge,'F22_SAR_UI_MDV','white',main,'LeftCenter')
readout('%.0f NM',row_edge,'F22_AG_RADAR_RANGE_NM','white',overview,'RightCenter')
local live_map=gate('F22_AG_LIVE_READOUT','F22_AG_MODE',1,overview)
readout('EL %+.0f',-row_edge,'F22_AG_ANTENNA_DEG','white',
	gate('F22_AG_ANTENNA_READOUT','F22_AG_ANTENNA_VALID',1,live_map),'LeftCenter')
-- Why the overview is not live: one specific text per F22_AG_STATUS code.
for code,label in pairs({[1]="RADAR OFF",[2]="RADAR NOT READY",[3]="NO OWN POSITION",
	[4]="GROUND SENSOR NOT READY",[5]="MAP IMAGE BUILDING"}) do
	text(label,0,-.12,nil,"white",gate("F22_AG_STATUS_TEXT_"..code,"F22_AG_STATUS",code,overview),.005)
end
status("FRZ",-row_edge,nil,gate("F22_AG_STATUS_FRZ","F22_AG_STATUS",6,main),'LeftCenter')
status("SIL",-row_edge,nil,gate("F22_AG_STATUS_SIL","F22_AG_STATUS",7,main),'LeftCenter')
status("MAP N/A",0,nil,gate("F22_AG_STATUS_NA","F22_SAR_UI_NA",1,main))
status("%s",row_edge,"F22_SAR_UI_TGT",main,'RightCenter')
-- Stores linked to each marker ("T1 X2  T2 X2"), empty until ASGN is pressed.
status("%s",0,"F22_AG_ASGN_TEXT",gate("F22_AG_ASGN_LINE","F22_SAR_UI_NA",0,main))
-- One-shot notes (TURN L, MAP ABORT, NO RETURN ...) and the collection progress.
text("%s",0,.14,"F22_SAR_UI_NOTE","white",gate("F22_AG_NOTE","F22_SAR_UI_NOTE_SHOW",1,main),.005)
do
	local AG = dofile(LockOn_Options.script_path .. "Systems/AG_SAR_Maps.lua")
	local bar=gate("F22_AG_PROGRESS","F22_SAR_UI_BAR_SHOW",1,main)
	local left,right,y=AG.bar_left,AG.bar_right,AG.bar_y
	line(left,y-.014,right,y-.014,"white",bar);line(left,y+.014,right,y+.014,"white",bar)
	line(left,y-.014,left,y+.014,"white",bar);line(right,y-.014,right,y+.014,"white",bar)
	local fill=CreateElement("ceSimpleLineObject")
	fill.material=colors.white;fill.vertices={{left*content_x,y*content_y},{left*content_x,y*content_y}}
	fill.primitivetype="lines";fill.width=.004*content
	fill.element_params={"F22_SAR_UI_BAR_X","F22_SAR_UI_BAR_Y"}
	fill.controllers={{"line_object_set_point_using_parameters",1,0,1,scale*content_x,scale*content_y}}
	fill.thickness=9.0;fill.fuzziness=.25
	add(fill,bar,"F22_AG_PROGRESS_FILL")
end
-- Opt-in DIAG texture capture progress (native F22_AG_CAPTURE_TEXT); hidden otherwise.
text("%s",0,.3,"F22_AG_CAPTURE_TEXT","yellow",gate("F22_AG_CAPTURE_NOTICE","F22_AG_CAPTURE_SHOW",1,main),.005)

-- DATA view: fallback-picture gain and the marker list.
local data_menu = gate('F22_AG_DATA_MENU',view_parameter,2)
text('MAP DATA',0,.60,nil,'white',data_menu,.005)
text('GAIN %.0f',0,.42,'F22_AG_GAIN_INDEX','white',data_menu)
text('MARKERS %.0f',0,.28,'F22_AG_TGT_COUNT','white',data_menu)
text('EL %+.0f',0,.12,'F22_AG_VIDEO_ANTENNA_DEG','white',data_menu)
for slot=1,4 do
	local p='F22_AG_TGT_'..slot..'_'
	local row=gate('F22_AG_DATA_TGT_'..slot,p..'VALID',1,data_menu)
	for source,label in ipairs({'MAP','EMITTER','VEHICLE'}) do
		text('TGT '..slot..' '..label..'  CE %.0f M',0,.06-.13*slot,p..'CE_M','white',
			gate('F22_AG_DATA_TGT_'..slot..'_'..source,p..'SOURCE',source,row))
	end
end
-- The DATA view owns the title line at y .60; hide the warning there.
group('F22_AG_RF_WARNING_GATE',{view_parameter},{{"parameter_in_range",0,-.1,1.9}},root)
dofile(LockOn_Options.script_path..'Systems/RWR_Warning_Indicator.lua')(
 {group=group,text=text},'F22_AG_RF_WARNING_GATE','F22_AG_RF_WARNING',0,.66,.0052)

end
