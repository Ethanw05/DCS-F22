return function(page_parameter,prefix,detail_parameter,yield_parameter)
-- GPL-3.0-or-later. Top Mach manual p24 PMFD visual conventions, original code.
-- Heading-up polar display; actual radar and navigation data only at runtime.
dofile(LockOn_Options.script_path .. "PMFD_CENTER/definitions.lua")
dofile(LockOn_Options.script_path .. "fonts.lua")
local layout = dofile(LockOn_Options.script_path .. "Systems/Radar_Display.lua")
local identity=dofile(LockOn_Options.script_path..'Systems/Tactical_Identity.lua')
SetScale(FOV)
local native_page_scale = GetScale()
local aspect = GetAspect and GetAspect() or 1
local content_scale = 0.95 * math.min(1, aspect)
local art = dofile(LockOn_Options.script_path .. "MFD_COMMON/texture_art.lua")
local aircraft = dofile(LockOn_Options.script_path .. "MFD_COMMON/aircraft_contact.lua")
local flight_member = dofile(LockOn_Options.script_path .. "MFD_COMMON/flight_contact.lua")
local contact_size = dofile(LockOn_Options.script_path .. "MFD_COMMON/contact_size.lua")
local near = contact_size.offset
local draw_level = 20
if get_param_handle then
	get_param_handle("F22_RADAR_PAGE_SCALE"):set(native_page_scale)
end
local palette=dofile(LockOn_Options.script_path..'MFD_COMMON/radar_palette.lua')
local materials = {}
local fonts = {}
for name in pairs(palette.linear)do
	materials[name]=palette.line(name)
	fonts[name]=palette.font(name)
end
-- The background matches the upper UFD material; it is already calibrated.
materials.background=MakeMaterial(nil,{0,0,0,255})
-- This page owns its LCD aperture. It does not borrow clipping masks from
-- unrelated MENU/SYS subsets. FOV coordinates use the real connector aspect.
local function mask(name, relation)
	local e = CreateElement("ceMeshPoly")
	e.name = prefix..name
	e.material = materials.background
	e.primitivetype = "triangles"
	e.vertices = { { -1, -aspect }, { 1, -aspect }, { 1, aspect }, { -1, aspect } }
	e.indices = { 0, 1, 2, 2, 3, 0 }
	e.h_clip_relation = relation
	e.level = draw_level - 1
	e.collimated = false
	e.isvisible = false
	e.change_opacity = false
	Add(e)
end
mask("F22_RDR_LCD_APERTURE", h_clip_relations.REWRITE_LEVEL)
mask("F22_RDR_LCD_CONTENT", h_clip_relations.INCREASE_IF_LEVEL)
local root = "F22_RADAR_FORMAT"
local seq = 0
local default_parent = root
local function add(e, name, parent)
	e.name = prefix..name
	if parent then
		e.parent_element = prefix..parent
	end
	e.collimated = false
	e.h_clip_relation = h_clip_relations.COMPARE
	e.level = draw_level
	e.additive_alpha = false
	e.use_mipfilter = true
	Add(e)
end
local main = CreateElement("ceSimple")
-- The attack format (attack_format.lua) owns the display while it is presented.
local main_params = { "MFD_OPACITY", page_parameter, "F22_AG_RADAR_PAGE", yield_parameter }
local main_controllers = { { "opacity_using_parameter", 0 }, { "parameter_in_range", 1, 0.9, 1.1 },
    { "parameter_in_range", 2, -0.1, 0.1 } }
if yield_parameter then main_controllers[4] = { "parameter_in_range", 3, -0.1, 0.1 } end
main.element_params = main_params
main.controllers = main_controllers
add(main, root)
local function group(name, params, controllers, parent, x, y)
	local e = CreateElement("ceSimple")
	e.init_pos = { (x or 0) * content_scale, (y or 0) * content_scale, 0 }
	-- DCS matrix controllers bypass SetScale; convert normalized page units
	-- to the same physical units as init_pos and vertices.
	local scaled = {}
	for i, c in ipairs(controllers or {}) do
		local row = {}
		for k, v in ipairs(c) do
			row[k] = v
		end
		if row[1] == "move_left_right_using_parameter" or row[1] == "move_up_down_using_parameter" then
			row[3] = row[3] * native_page_scale * content_scale
		end
		scaled[i] = row
	end
	e.element_params = params
	e.controllers = scaled
	add(e, name, parent or default_parent)
end
local function line(x1, y1, x2, y2, color, parent, width)
	seq = seq + 1
	local e = CreateElement("ceSMultiLine")
	e.material = materials[color or "white"]
	e.vertices = { { x1 * content_scale, y1 * content_scale }, { x2 * content_scale, y2 * content_scale } }
	e.indices = { 0, 1 }
	e.thickness = 3.0
	e.fuzziness = 0.25
	e.draw_as_wire = false
	add(e, "F22_RDR_LINE_" .. seq, parent or default_parent)
end
-- One element for a set of segments: {x1,y1,x2,y2, ...} pairs in page units.
local function segments(points, color, parent, thickness)
	seq = seq + 1
	local e = CreateElement("ceSMultiLine")
	e.material = materials[color or "white"]
	local vertices, indices = {}, {}
	for i = 1, #points, 4 do
		local n = #vertices
		vertices[n + 1] = { points[i] * content_scale, points[i + 1] * content_scale }
		vertices[n + 2] = { points[i + 2] * content_scale, points[i + 3] * content_scale }
		indices[#indices + 1] = n
		indices[#indices + 1] = n + 1
	end
	e.vertices, e.indices = vertices, indices
	e.thickness = thickness or 3.0
	e.fuzziness = 0.25
	e.draw_as_wire = false
	add(e, "F22_RDR_SEGMENTS_" .. seq, parent or default_parent)
end
local function circle_points(radius)
	local points = {}
	for i = 0, 23 do
		local a, b = i * math.pi / 12, (i + 1) * math.pi / 12
		for _, v in ipairs({ radius * math.cos(a), radius * math.sin(a), radius * math.cos(b), radius * math.sin(b) }) do
			points[#points + 1] = v
		end
	end
	return points
end
-- Dashed diamond: each side drawn as two dashes with a gap at its middle and ends.
local function dashed_diamond_points(radius)
	local corners = { { 0, radius }, { radius, 0 }, { 0, -radius }, { -radius, 0 }, { 0, radius } }
	local points = {}
	for i = 1, 4 do
		local a, b = corners[i], corners[i + 1]
		for _, span in ipairs({ { 0.08, 0.42 }, { 0.58, 0.92 } }) do
			points[#points + 1] = a[1] + (b[1] - a[1]) * span[1]
			points[#points + 1] = a[2] + (b[2] - a[2]) * span[1]
			points[#points + 1] = a[1] + (b[1] - a[1]) * span[2]
			points[#points + 1] = a[2] + (b[2] - a[2]) * span[2]
		end
	end
	return points
end
local lock_circle, secondary_diamond = circle_points(near(0.075)), dashed_diamond_points(near(0.095))
local function text(value, x, y, param, color, parent, size, alignment)
	seq = seq + 1
	local e = CreateElement("ceStringSLine")
	e.material = fonts[color or "white"]
	e.init_pos = { x * content_scale, y * content_scale, 0 }
	e.alignment = alignment or "CenterCenter"
	local h = (size or 0.0052) * content_scale
	e.stringdefs = { h, (h) * 0.60, h * 0.08, 0 }
	if param then
		e.formats = { value }
		e.element_params = { param }
		e.controllers = { { "text_using_parameter", 0, 0 } }
	else
		e.value = value
	end
	add(e, "F22_RDR_TEXT_" .. seq, parent or default_parent)
end
add(art.quad("background",0,0,2,2*aspect), "F22_RDR_BACKGROUND", root)
group("F22_RDR_POLAR", { "F22_RADAR_VSR_ACTIVE" }, { { "parameter_in_range", 0, -.1, .1 } })
group("F22_RDR_VELOCITY", { "F22_RADAR_VSR_ACTIVE" }, { { "parameter_in_range", 0, .9, 1.1 } })
for _, y in ipairs({-.58, -.26, .06, .38, .70}) do line(-.8, y, .8, y, "blue", "F22_RDR_VELOCITY") end
for _, x in ipairs({-.8, -.4, 0, .4, .8}) do line(x, -.58, x, .70, "blue", "F22_RDR_VELOCITY") end
text("VC KTS", -.62, .81, nil, "white", "F22_RDR_VELOCITY", .0052)
text("%+.0f", -.84, .70, "F22_RADAR_VSR_MAX_KTS", "white", "F22_RDR_VELOCITY", .004, "RightCenter")
text("%+.0f", -.84, -.58, "F22_RADAR_VSR_MIN_KTS", "white", "F22_RDR_VELOCITY", .004, "RightCenter")
text("%+.0f", -.84, .06, "F22_RADAR_VSR_MID_KTS", "blue", "F22_RDR_VELOCITY", .004, "RightCenter")
text("%+.0f", -.84, .38, "F22_RADAR_VSR_UPPER_KTS", "blue", "F22_RDR_VELOCITY", .004, "RightCenter")
text("0", -.84, -.26, nil, "blue", "F22_RDR_VELOCITY", .004, "RightCenter")
text("L %.0f", -.8, -.66, "F22_RADAR_AZ_DEG", "blue", "F22_RDR_VELOCITY", .004)
text("R %.0f", .8, -.66, "F22_RADAR_AZ_DEG", "blue", "F22_RDR_VELOCITY", .004)
text("TDC %+.0f", .52, .81, "F22_RADAR_VSR_CURSOR_KTS", "white", "F22_RDR_VELOCITY", .004)
group("F22_RDR_VELOCITY_UNAVAILABLE", {"F22_RADAR_VSR_READY"},
    {{"parameter_in_range", 0, -.1, .1}}, "F22_RDR_VELOCITY")
text("VELOCITY UNAV", 0, .15, nil, "yellow", "F22_RDR_VELOCITY_UNAVAILABLE", .0052)
group("F22_RDR_NORMAL", {"F22_RADAR_ZOOM"}, {{"parameter_in_range",0,-.1,1.1}}, "F22_RDR_POLAR")
group("F22_RDR_EXP", {"F22_RADAR_ZOOM"}, {{"parameter_in_range",0,1.9,32.1}}, "F22_RDR_POLAR")
text("EXP x%.0f", -.55, .81, "F22_RADAR_ZOOM", "white", "F22_RDR_EXP", .0052)
text("SCALE %.1f NM", .5, .81, "F22_RADAR_RANGE_NM", "blue", "F22_RDR_EXP", .004)
default_parent = "F22_RDR_NORMAL"
-- Antialiased original static range geometry; no baked measurements.
add(art.quad("aa_grid",0,0,2*content_scale,2*content_scale,"blue"),"F22_RDR_GRID","F22_RDR_NORMAL")
for i = 1, 19 do
	local p = string.format("F22_COMPASS_%02d_", i)
	local name = "F22_RDR_COMPASS_" .. i
	group(name, { p .. "X", p .. "Y", p .. "ROT", p .. "TICK_VISIBLE" }, {
		{ "move_left_right_using_parameter", 0, 1 },
		{ "move_up_down_using_parameter", 1, 1 },
		{ "rotate_using_parameter", 2, 1 },
		{ "parameter_in_range", 3, 0.9, 1.1 },
	})
	line(0, 0, 0, -0.026, "blue", name)
	group(name .. "_MAJOR", { p .. "MAJOR" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name)
	line(0, -0.026, 0, -0.055, "blue", name .. "_MAJOR")
	group(name .. "_LABEL", { p .. "LABEL_X", p .. "LABEL_Y", p .. "VISIBLE", p .. "MAJOR" }, {
		{ "move_left_right_using_parameter", 0, 1 },
		{ "move_up_down_using_parameter", 1, 1 },
		{ "parameter_in_range", 2, 0.9, 1.1 },
		{ "parameter_in_range", 3, 0.9, 1.1 },
	})
	group(name .. "_NUMERIC", { p .. "CARDINAL" }, { { "parameter_in_range", 0, -0.1, 0.1 } }, name .. "_LABEL")
	text("%02.0f", 0, 0, p .. "LABEL_NUMBER", "blue", name .. "_NUMERIC", 0.0055)
	for code, letter in ipairs({ "N", "E", "S", "W" }) do
		group(
			name .. "_CARDINAL_" .. code,
			{ p .. "CARDINAL" },
			{ { "parameter_in_range", 0, code - 0.1, code + 0.1 } },
			name .. "_LABEL"
		)
		text(letter, 0, 0, nil, "blue", name .. "_CARDINAL_" .. code, 0.0055)
	end
end
text("%03.0f", 0, 0.934, "F22_RADAR_HEADING_DEG", "white", nil, 0.007)
line(-0.092, 0.885, -0.092, 0.984, "blue")
line(-0.092, 0.984, 0.092, 0.984, "blue")
line(0.092, 0.984, 0.092, 0.885, "blue")
line(-0.092, 0.885, 0, 0.844, "blue")
line(0.092, 0.885, 0, 0.844, "blue")
line(0, 0.844, 0, 0.79, "blue")
default_parent = root
-- F22_RADAR_MODE_CODE: AUTO sensor manager, Malas mode names (RS/MTT/VRS/
-- CUED/RAID) and the ACM sub-modes. Codes 2/3/11 keep RWS/TWS/VSR's slots.
for code, value in ipairs({ "OFF", "STBY", "RS", "MTT", "ACQ", "STT",
    "ACM BORE", "ACM VACQ", "ACM WIDE", "SENSOR N/A", "AUTO", "VRS", "CUED", "RAID" }) do
	local name = "F22_RDR_MODE_" .. code
	group(name, { "F22_RADAR_MODE_CODE" }, { { "parameter_in_range", 0, code - 1.1, code - 0.9 } })
	text(value, 0.79, 0.936, nil, "white", name)
end
-- Raid Assessment: files resolved in the group around the primary.
group("F22_RDR_RAID", { "F22_RADAR_RAID_COUNT" }, { { "parameter_in_range", 0, 0.5, 99.5 } })
text("RAID %.0f", 0.79, 0.815, "F22_RADAR_RAID_COUNT", "white", "F22_RDR_RAID")
group("F22_RDR_IFF", { "F22_RADAR_IFF_ON" }, { { "parameter_in_range", 0, 0.9, 1.1 } })
text("IFF", 0.79, 0.875, nil, "green", "F22_RDR_IFF")
group("F22_RDR_IFF_UNAVAILABLE", { "F22_RADAR_IFF_REQUESTED", "F22_RADAR_IFF_UNAVAILABLE" }, {
    { "parameter_in_range", 0, 0.9, 1.1 }, { "parameter_in_range", 1, 0.9, 1.1 },
})
text("IFF UNAV", 0.79, 0.875, nil, "white", "F22_RDR_IFF_UNAVAILABLE")
group("F22_RDR_IFF_PENDING", { "F22_RADAR_IFF_PENDING" }, { { "parameter_in_range", 0, 0.9, 1.1 } })
text("IFF WAIT", 0.79, 0.875, nil, "white", "F22_RDR_IFF_PENDING")
text("%.0f", 0.68, 0.75, "F22_RADAR_RANGE_NM", "white", "F22_RDR_NORMAL", 0.006)
text("%.0f", 0.41, -0.065, "F22_RADAR_HALF_RANGE_NM", "blue", "F22_RDR_NORMAL", 0.0055)
-- AUTO globes (Radar_Sensor_Manager.lua) drive track priority and auto-IFF only;
-- they are deliberately not drawn, to keep the scope uncluttered.
-- Search area: one closed outline of the commanded sector out to the searched
-- range, starting at the ownship nose (Radar_Coverage.lua points).
group("F22_RDR_SEARCH_COVERAGE", { "F22_RADAR_SEARCH_OUTLINE_VALID", "F22_RADAR_COVERAGE_VALID", "F22N_RADAR_MODE" }, {
	{ "parameter_in_range", 0, 0.9, 1.1 },
	{ "parameter_in_range", 1, 0.9, 1.1 },
	{ "parameter_in_range", 2, -0.1, 3.1 },
}, "F22_RDR_NORMAL")
do
	local coverage = dofile(LockOn_Options.script_path .. "Systems/Radar_Coverage.lua")
	local e = CreateElement("ceSimpleLineObject")
	local vertices, params, controllers = {}, {}, {}
	local move = native_page_scale * content_scale
	for k = 1, coverage.points do
		vertices[k] = { 0, 0 }
		params[#params + 1] = string.format("F22_RADAR_SEARCH_%02d_X", k)
		params[#params + 1] = string.format("F22_RADAR_SEARCH_%02d_Y", k)
		controllers[k] = { "line_object_set_point_using_parameters", k - 1, 2 * k - 2, 2 * k - 1, move, move }
	end
	e.vertices, e.element_params, e.controllers = vertices, params, controllers
	e.primitivetype = "lines"
	e.material, e.width = materials.white, 0.008 * move
	add(e, "F22_RDR_SEARCH_OUTLINE", "F22_RDR_SEARCH_COVERAGE")
end
-- A track symbol has its own measured position. A missing weapon envelope
-- does not create a full-scale forward ray.
add(art.quad("ownship",0,layout.origin_y*content_scale,.15*content_scale,.20*content_scale,"white"),
    "F22_RDR_OWNSHIP","F22_RDR_NORMAL")
group(
	"F22_RDR_CURSOR",
	{ "F22_RADAR_CURSOR_X", "F22_RADAR_CURSOR_Y", "RADAR_PWR" },
	{
		{ "move_left_right_using_parameter", 0, 1 },
		{ "move_up_down_using_parameter", 1, 1 },
		{
			"parameter_in_range",
			2,
			0.9,
			1.1,
		},
	}
)
add(art.quad("cursor",0,0,.085*content_scale,.085*content_scale,"green"),
    "F22_RDR_CURSOR_ICON","F22_RDR_CURSOR")
-- Highest / lowest altitude (kft) inside the elevation coverage at the cursor range.
group("F22_RDR_CURSOR_ALT", { "F22_RADAR_CURSOR_ALT_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, "F22_RDR_CURSOR")
-- Right of the cursor: the left side carries the shoot-list number when the
-- cursor rests on a designated file.
text("%.0f", 0.085, 0.04, "F22_RADAR_CURSOR_ALT_HI_KFT", "white", "F22_RDR_CURSOR_ALT", 0.0030, "LeftCenter")
text("%.0f", 0.085, -0.04, "F22_RADAR_CURSOR_ALT_LO_KFT", "white", "F22_RDR_CURSOR_ALT", 0.0030, "LeftCenter")
for i = 1, 24 do
	local p = string.format("F22_SCOPE_%02d_", i)
	local name = "F22_RDR_TRACK_" .. i
	group(name, { p .. "X", p .. "Y", p .. "VALID", "RADAR_PWR" }, {
		{ "move_left_right_using_parameter", 0, 1 },
		{ "move_up_down_using_parameter", 1, 1 },
		{ "parameter_in_range", 2, 0.9, 1.1 },
		{ "parameter_in_range", 3, 0.9, 1.1 },
	})
	-- Keep identity separate from selection and track-memory state.
	for _, spec in ipairs(identity.styles) do
		local code, color = spec[1], spec[2]
		local symbol = name .. "_IFF_" .. code
		group(symbol, { p .. "AFFILIATION" }, { { "parameter_in_range", 0, code - 0.1, code + 0.1 } }, name)
		if code == identity.flight then
			-- A numbered own-flight member is the disc; its position number replaces
			-- the type/altitude labels. Unnumbered flight files keep the cyan contact.
			group(symbol .. "_MEMBER", { p .. "FLIGHT_NUM" }, { { "parameter_in_range", 0, 0.5, 99.5 } }, symbol)
			flight_member(prefix .. symbol .. "_MEMBER", prefix .. symbol .. "_MEMBER", p, p .. "FLIGHT_NUM",
				content_scale, native_page_scale, draw_level)
			symbol = symbol .. "_PLAIN"
			group(symbol, { p .. "FLIGHT_NUM" }, { { "parameter_in_range", 0, -0.1, 0.1 } }, name .. "_IFF_" .. code)
		end
        aircraft(prefix .. symbol, prefix .. symbol, p, color, content_scale, native_page_scale, draw_level,
            contact_size.ratio)
		group(symbol .. "_ALT", { p .. "ALT_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, symbol)
        dofile(LockOn_Options.script_path..'Systems/Contact_Label_Indicator.lua')(
            {group=group,text=text},p,near(-.065,.034),0,symbol,symbol..'_TYPE',color,.0032)
		text("%.0f", 0, near(0.061, 0.02), p .. "ALT_FT", color, symbol .. "_ALT", 0.0038)
	end
	-- Lock state, separate from identity: primary = thin circle, STT = slightly
	-- heavier circle with an STT tag, secondary = dashed diamond. Only these two files
	-- are marked; earlier bugs leave no retained symbol.
	group(name .. "_BUG", { p .. "SELECTED" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name)
	group(name .. "_BUG_SOFT", { p .. "STT" }, { { "parameter_in_range", 0, -0.1, 0.1 } }, name .. "_BUG")
	segments(lock_circle, "white", name .. "_BUG_SOFT", 2.0)
	group(name .. "_BUG_STT", { p .. "STT" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name .. "_BUG")
	segments(lock_circle, "white", name .. "_BUG_STT", 2.5)
	text("STT", near(0.085), 0.0, nil, "white", name .. "_BUG_STT", 0.0030, "LeftCenter")
	group(name .. "_SEC", { p .. "SECONDARY" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name)
	segments(secondary_diamond, "white", name .. "_SEC", 2.5)
	-- Shoot-list number (hostile/unknown threat order), left of the contact.
	group(name .. "_RANK", { p .. "RANK" }, { { "parameter_in_range", 0, 0.5, 99.5 } }, name)
	text("%.0f", near(-0.115), 0, p .. "RANK", "white", name .. "_RANK", 0.0042, "RightCenter")
	group(name .. "_COAST", { p .. "COAST" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name)
	text("C", near(0.062, 0.02), 0, nil, "white", name .. "_COAST", 0.0036)
	group(name .. "_DL", { p .. "DATALINK" }, { { "parameter_in_range", 0, .9, 2.1 } }, name)
	text("DL", near(-.035), near(-.047, .017), nil, "white", name .. "_DL", .0027)
	group(name .. "_IRST", { p .. "IRST" }, { { "parameter_in_range", 0, .9, 1.1 } }, name)
	text("IR", near(.035), near(-.047, .017), nil, "white", name .. "_IRST", .0027)
	group(name .. "_CONFLICT", { p .. "IDENTITY_CONFLICT" }, { { "parameter_in_range", 0, .9, 1.1 } }, name)
	text("ID?", near(.07, .025), near(.06, .017), nil, "yellow", name .. "_CONFLICT", .0027)
	for signal, label in pairs({ [2] = "LOCK", [3] = "LAUNCH" }) do
		local warning = name .. "_RF_" .. signal
		group(warning, { p .. "EW_SIGNAL" }, { { "parameter_in_range", 0, signal - .1, signal + .1 } }, name)
		text(label, 0, near(-.08, .017), nil, signal == 3 and "red" or "yellow", warning, .0027)
	end
end
default_parent = "F22_RDR_POLAR"
group(
	"F22_RDR_WAYPOINT",
	{ "F22_TSD_NAV_X", "F22_TSD_NAV_Y", "F22_TSD_NAV_VALID" },
	{
		{ "move_left_right_using_parameter", 0, 1 },
		{ "move_up_down_using_parameter", 1, 1 },
		{
			"parameter_in_range",
			2,
			0.9,
			1.1,
		},
	}
)
for _, v in ipairs({
	{ 0, 0.034, 0.034, 0 },
	{ 0.034, 0, 0, -0.034 },
	{ 0, -0.034, -0.034, 0 },
	{ -0.034, 0, 0, 0.034 },
}) do
	line(v[1], v[2], v[3], v[4], "magenta", "F22_RDR_WAYPOINT", 0.003)
end
text("STPT %.0f", 0, 0.07, "F22_TSD_NAV_ID", "white", "F22_RDR_WAYPOINT", 0.0035)
default_parent = root
-- Bearing/range to the current steerpoint (Navigation_System), top left.
group("F22_RDR_STEERPOINT", { "HUD_WP_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } })
text("%03.0f/", -0.70, 0.86, "HUD_WP_BEARING_DEG", "magenta", "F22_RDR_STEERPOINT", 0.0042, "RightCenter")
text("%03.0f", -0.70, 0.86, "HUD_WP_RANGE_NM", "magenta", "F22_RDR_STEERPOINT", 0.0042, "LeftCenter")
group("F22_RDR_SELECTED", { "F22_RADAR_SELECTED_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } })
group("F22_RDR_SELECTED_RANGE", {"F22_RADAR_VSR_ACTIVE"},
    {{"parameter_in_range", 0, -.1, .1}}, "F22_RDR_SELECTED")
-- Primary data block (primary only): shoot-list number/STT, altitude, Mach,
-- aspect, range and closure, stacked above the existing BUG/VC rows.
local data_x = -0.62
group("F22_RDR_SEL_RANK", { "F22_RADAR_SELECTED_RANK" }, { { "parameter_in_range", 0, 0.5, 99.5 } }, "F22_RDR_SELECTED")
text("TGT %.0f", data_x, -0.555, "F22_RADAR_SELECTED_RANK", "white", "F22_RDR_SEL_RANK", 0.0042, "LeftCenter")
group("F22_RDR_SEL_STT", { "F22_RADAR_SELECTED_STT" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, "F22_RDR_SELECTED")
text("STT", data_x + 0.23, -0.555, nil, "white", "F22_RDR_SEL_STT", 0.0042, "LeftCenter")
group("F22_RDR_SEL_ALT", { "F22_RADAR_SELECTED_ALT_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, "F22_RDR_SELECTED")
text("ALT %.0f", data_x, -0.61, "F22_RADAR_SELECTED_ALT_FT", "white", "F22_RDR_SEL_ALT", 0.0042, "LeftCenter")
group("F22_RDR_SEL_MACH", { "F22_RADAR_SELECTED_MACH_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, "F22_RDR_SELECTED")
text("M %.2f", data_x, -0.665, "F22_RADAR_SELECTED_MACH", "white", "F22_RDR_SEL_MACH", 0.0042, "LeftCenter")
for code, label in ipairs({ "HOT", "FLANK", "BEAM", "DRAG" }) do
	local aspect = "F22_RDR_SEL_ASPECT_" .. code
	group(aspect, { "F22_RADAR_SELECTED_ASPECT" }, { { "parameter_in_range", 0, code - 0.1, code + 0.1 } }, "F22_RDR_SELECTED")
	text(label, data_x, -0.72, nil, "white", aspect, 0.0042, "LeftCenter")
end
text("RNG %.1f NM", data_x, -0.775, "F22_RADAR_SELECTED_RANGE_NM", "white", "F22_RDR_SELECTED_RANGE", 0.0042, "LeftCenter")
group(
	"F22_RDR_CLOSURE",
	{ "F22_RADAR_SELECTED_CLOSURE_VALID" },
	{ { "parameter_in_range", 0, 0.9, 1.1 } },
	"F22_RDR_SELECTED"
)
text("VC %+.0f", data_x, -0.83, "F22_RADAR_SELECTED_CLOSURE_KTS", "white", "F22_RDR_CLOSURE", 0.0042, "LeftCenter")
group(
	"F22_SA_SELECTED_SENSOR",
	{ "F22_RADAR_SELECTED_EW_SIGNAL", "F22_RADAR_SELECTED_VALID" },
	{ { "parameter_in_range", 0, 0.9, 3.1 }, { "parameter_in_range", 1, 0.9, 1.1 } }
)
text("SENS R+EW", -0.46, -0.882, nil, "green", "F22_SA_SELECTED_SENSOR", 0.0035)
-- Primary/secondary swap is available (secondary held, not in STT).
group("F22_SA_SWAP_READY", { "F22_RADAR_SECONDARY_SWAP_AVAILABLE" }, { { "parameter_in_range", 0, 0.9, 1.1 } })
text("SWAP", -0.62, -0.935, nil, "white", "F22_SA_SWAP_READY", 0.0035, "LeftCenter")

-- Selected-weapon native range envelope, on the ownship -> contact ray.
group("F22_RDR_DLZ", { "F22_RDR_LAR_VISIBLE" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, "F22_RDR_POLAR")
for _,name in ipairs({'MIN','MAX','TURN','AXIS'})do
 local p='F22_RDR_LAR_'..name..'_'
 local e=CreateElement('ceSimpleLineObject')
 e.material=materials.white;e.vertices={{0,0},{.001,0}};e.primitivetype='lines'
 e.width=.008*native_page_scale*content_scale
 e.element_params={p..'X1',p..'Y1',p..'X2',p..'Y2',p..'VALID'}
 local gain=native_page_scale*content_scale
 e.controllers={{'line_object_set_point_using_parameters',0,0,1,gain,gain},
  {'line_object_set_point_using_parameters',1,2,3,gain,gain},{'parameter_in_range',4,.9,1.1}}
 add(e,'F22_RDR_LAR_'..name,'F22_RDR_DLZ')
end

group("F22_RDR_SHOOT", { "F22_FC_SHOOT" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, "F22_RDR_DLZ")
-- RDR_AA.lua places the enlarged shoot cue at the lower tactical-area centre.
text("SHOOT", -0.05, -0.50, nil, "green", "F22_RDR_SHOOT", 0.0063)
group("F22_RDR_TIMER", { "F22_FC_TIMER_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } })
group(
	"F22_RDR_PREACTIVE",
	{ "F22_FC_TIMER_TERMINAL", "F22_FC_TTA_VALID" },
	{ { "parameter_in_range", 0, -0.1, 0.1 }, { "parameter_in_range", 1, 0.9, 1.1 } },
	"F22_RDR_TIMER"
)
text("ACT E%.0f", 0.63, -0.775, "F22_FC_TTA", "white", "F22_RDR_PREACTIVE", 0.0042)
group(
	"F22_RDR_ACTIVE",
	{ "F22_FC_TIMER_TERMINAL", "F22_FC_TTG_VALID" },
	{ { "parameter_in_range", 0, 0.9, 1.1 }, { "parameter_in_range", 1, 0.9, 1.1 } },
	"F22_RDR_TIMER"
)
text("TTG E%.0f", 0.63, -0.775, "F22_FC_TTG", "white", "F22_RDR_ACTIVE", 0.0042)
text("MSL %.0f", 0.63, -0.83, "F22_FC_TIMER_SEQUENCE", "blue", "F22_RDR_TIMER", 0.0038)
default_parent = "F22_RDR_POLAR"
local overlay_api = {group=group, line=line, text=text, add=add, materials=materials,
	move_gain=native_page_scale*content_scale}
overlay_api.icon = function(asset,x,y,w,h,color,parent)
    seq = seq+1
    add(art.quad(asset,x*content_scale,y*content_scale,w*content_scale,h*content_scale,color),
        "F22_OVERLAY_ART_"..seq,parent)
end
dofile(LockOn_Options.script_path..'MFD_COMMON/planned_threats.lua')(
    overlay_api,'RADAR',native_page_scale*content_scale,default_parent)
dofile(LockOn_Options.script_path..'MFD_COMMON/missile_flyout.lua')(
    overlay_api,'RADAR',default_parent)

default_parent = root
-- Support warnings remain visible independently of the selected weapon/target.
group("F22_RDR_SUPPORT_WARN", { "F22_FC_MISSILES" }, { { "parameter_in_range", 0, 0.5, 8.5 } })
group(
	"F22_RDR_SUPPORT_LOST",
	{ "F22_FC_SUPPORT_LOST" },
	{ { "parameter_in_range", 0, 0.9, 1.1 } },
	"F22_RDR_SUPPORT_WARN"
)
text("SUPPORT LOST", 0, -0.89, nil, "red", "F22_RDR_SUPPORT_LOST", 0.0036)
group(
	"F22_RDR_SUPPORT_COAST",
	{ "F22_FC_SUPPORT_DEGRADED", "F22_FC_SUPPORT_LOST" },
	{ { "parameter_in_range", 0, 0.9, 1.1 }, { "parameter_in_range", 1, -0.1, 0.1 } },
	"F22_RDR_SUPPORT_WARN"
)
text("SUPPORT COAST", 0, -0.89, nil, "yellow", "F22_RDR_SUPPORT_COAST", 0.0036)

-- Show actual sensor degradation; queue depth belongs in diagnostics.
group("F22_RDR_SERVICE_DEGRADED", { "F22_RADAR_SERVICE_STATE" }, { { "parameter_in_range", 0, 1.9, 2.1 } })
text("SENS DEG", 0.70, -0.89, nil, "yellow", "F22_RDR_SERVICE_DEGRADED", 0.0033)
dofile(LockOn_Options.script_path..'PMFD_CENTER/tactical_overlay.lua')(
 {group=group,line=line,text=text,add=add,materials=materials,
    near=near,
    aircraft=function(name,parent,parameter,color)
        aircraft(prefix..name,prefix..parent,parameter,color,content_scale,native_page_scale,draw_level,
            contact_size.ratio)
    end,
    flight_member=function(name,parent,parameter)
        flight_member(prefix..name,prefix..parent,parameter,parameter..'FLIGHT_NUM',
            content_scale,native_page_scale,draw_level)
    end},layout,native_page_scale*content_scale,"F22_RDR_POLAR")
dofile(LockOn_Options.script_path..'Systems/RWR_Warning_Indicator.lua')(
 {group=group,text=text},root,'F22_RDR_RF_WARNING',0,.74,.0052)

end
