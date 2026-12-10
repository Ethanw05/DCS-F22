return function(page_parameter, prefix)
-- GPL-3.0-or-later. Attack format: own range scale, shoot list and own flight
-- only, target/flight altitude scale, launch-range bar and weapon quantities.
-- Presentation only; every value is published by its system owner.
dofile(LockOn_Options.script_path .. "PMFD_CENTER/definitions.lua")
dofile(LockOn_Options.script_path .. "fonts.lua")
local A = dofile(LockOn_Options.script_path .. "Systems/Attack_Display.lua")
local identity = dofile(LockOn_Options.script_path .. "Systems/Tactical_Identity.lua")
SetScale(FOV)
local native_scale = GetScale()
local aspect = GetAspect and GetAspect() or 1
local scale = 0.95 * math.min(1, aspect)
local gain = native_scale * scale
local art = dofile(LockOn_Options.script_path .. "MFD_COMMON/texture_art.lua")
local aircraft = dofile(LockOn_Options.script_path .. "MFD_COMMON/aircraft_contact.lua")
local member = dofile(LockOn_Options.script_path .. "MFD_COMMON/flight_contact.lua")
local contact_size = dofile(LockOn_Options.script_path .. "MFD_COMMON/contact_size.lua")
local near = contact_size.offset
local palette = dofile(LockOn_Options.script_path .. "MFD_COMMON/radar_palette.lua")
local level = 20
local black = MakeMaterial(nil, { 0, 0, 0, 255 })
local root, seq = "F22_ATK_FORMAT", 0
local function add(e, name, parent)
	e.name = prefix .. name
	if parent then e.parent_element = prefix .. parent end
	e.collimated = false
	e.h_clip_relation = h_clip_relations.COMPARE
	e.level = level
	e.additive_alpha = false
	e.use_mipfilter = true
	Add(e)
end
for _, mask in ipairs({ { "APERTURE", h_clip_relations.REWRITE_LEVEL }, { "CONTENT", h_clip_relations.INCREASE_IF_LEVEL } }) do
	local name, relation = mask[1], mask[2]
	local e = CreateElement("ceMeshPoly")
	e.name = prefix .. "F22_ATK_LCD_" .. name
	e.material = black
	e.primitivetype = "triangles"
	e.vertices = { { -1, -aspect }, { 1, -aspect }, { 1, aspect }, { -1, aspect } }
	e.indices = { 0, 1, 2, 2, 3, 0 }
	e.h_clip_relation = relation
	e.level = level - 1
	e.collimated = false
	e.isvisible = false
	e.change_opacity = false
	Add(e)
end
local main = CreateElement("ceSimple")
main.element_params = { "MFD_OPACITY", page_parameter, "F22_AG_RADAR_PAGE" }
main.controllers = { { "opacity_using_parameter", 0 }, { "parameter_in_range", 1, 0.9, 1.1 },
	{ "parameter_in_range", 2, -0.1, 0.1 } }
add(main, root)
-- Matrix controllers bypass SetScale: page units -> physical units here.
local function group(name, params, controllers, parent, x, y)
	local e = CreateElement("ceSimple")
	e.init_pos = { (x or 0) * scale, (y or 0) * scale, 0 }
	local scaled = {}
	for i, c in ipairs(controllers or {}) do
		local row = {}
		for k, v in ipairs(c) do row[k] = v end
		if row[1] == "move_left_right_using_parameter" or row[1] == "move_up_down_using_parameter" then
			row[3] = row[3] * gain
		end
		scaled[i] = row
	end
	e.element_params = params
	e.controllers = scaled
	add(e, name, parent or root)
end
-- {x1,y1,x2,y2, ...} segment list in page units.
local function segments(points, color, parent, thickness)
	seq = seq + 1
	local e = CreateElement("ceSMultiLine")
	e.material = palette.line(color or "white")
	local vertices, indices = {}, {}
	for i = 1, #points, 4 do
		local n = #vertices
		vertices[n + 1] = { points[i] * scale, points[i + 1] * scale }
		vertices[n + 2] = { points[i + 2] * scale, points[i + 3] * scale }
		indices[#indices + 1] = n
		indices[#indices + 1] = n + 1
	end
	e.vertices, e.indices = vertices, indices
	e.thickness = thickness or 3.0
	e.fuzziness = 0.25
	e.draw_as_wire = false
	add(e, "F22_ATK_LINES_" .. seq, parent or root)
end
local function text(value, x, y, param, color, parent, size, alignment)
	seq = seq + 1
	local e = CreateElement("ceStringSLine")
	e.material = palette.font(color or "white")
	e.init_pos = { x * scale, y * scale, 0 }
	e.alignment = alignment or "CenterCenter"
	local h = (size or 0.0052) * scale
	e.stringdefs = { h, h * 0.60, h * 0.08, 0 }
	if param then
		e.formats = { value }
		e.element_params = { param }
		e.controllers = { { "text_using_parameter", 0, 0 } }
	else
		e.value = value
	end
	add(e, "F22_ATK_TEXT_" .. seq, parent or root)
end
-- Vertical line between two published heights (y = parameter * factor).
local function span(name, parent, from, to, factor, color, x)
	group(name .. "_AT", {}, {}, parent, x, 0)
	local e = CreateElement("ceSimpleLineObject")
	e.vertices = { { 0, 0 }, { 0, .001 } }
	e.primitivetype = "lines"
	e.material = palette.line(color)
	e.width = .008 * gain
	e.element_params = { from, to }
	e.controllers = { { "line_object_set_point_using_parameters", 0, 0, 0, 0, factor * gain },
		{ "line_object_set_point_using_parameters", 1, 1, 1, 0, factor * gain } }
	add(e, name, name .. "_AT")
end
local function arc(radius, limit_deg, color)
	local points, previous = {}, nil
	for degrees = -limit_deg, limit_deg, 2 do
		local a = math.rad(degrees)
		local x, y = radius * math.sin(a), A.origin_y + radius * math.cos(a)
		if previous then
			points[#points + 1] = previous[1]; points[#points + 1] = previous[2]
			points[#points + 1] = x; points[#points + 1] = y
		end
		previous = { x, y }
	end
	segments(points, color, root, 2.6)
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
local function dashed_diamond_points(radius)
	local corners = { { 0, radius }, { radius, 0 }, { 0, -radius }, { -radius, 0 }, { 0, radius } }
	local points = {}
	for i = 1, 4 do
		local a, b = corners[i], corners[i + 1]
		for _, part in ipairs({ { 0.08, 0.42 }, { 0.58, 0.92 } }) do
			points[#points + 1] = a[1] + (b[1] - a[1]) * part[1]
			points[#points + 1] = a[2] + (b[2] - a[2]) * part[1]
			points[#points + 1] = a[1] + (b[1] - a[1]) * part[2]
			points[#points + 1] = a[2] + (b[2] - a[2]) * part[2]
		end
	end
	return points
end
-- Same lock symbology as the tactical scope (radar_format.lua).
local lock_circle, secondary_diamond = circle_points(near(0.075)), dashed_diamond_points(near(0.095))

add(art.quad("background", 0, 0, 2, 2 * aspect), "F22_ATK_BACKGROUND", root)
-- Heading box.
text("%03.0f", 0, 0.934, "F22_RADAR_HEADING_DEG", "white", nil, 0.007)
segments({ -0.092, 0.885, -0.092, 0.984, -0.092, 0.984, 0.092, 0.984, 0.092, 0.984, 0.092, 0.885,
	-0.092, 0.885, 0, 0.844, 0.092, 0.885, 0, 0.844, 0, 0.844, 0, 0.80 }, "blue")
-- Own range scale: full and half range arcs ahead of ownship.
local full_limit = math.floor(math.deg(math.asin(A.half_width / A.radius)) / 2) * 2
arc(A.radius, full_limit, "blue")
arc(A.radius / 2, 64, "blue")
text("%.0f", 0.655, A.origin_y + A.radius * math.cos(math.rad(full_limit)) + 0.085,
	"F22_ATK_RANGE_NM", "white", nil, 0.006)
text("%.0f", A.radius / 2 * math.sin(math.rad(64)) + 0.03, A.origin_y + A.radius / 2 * math.cos(math.rad(64)) - 0.07,
	"F22_ATK_HALF_RANGE_NM", "blue", nil, 0.0050)
add(art.quad("ownship", 0, A.origin_y * scale, .15 * scale, .20 * scale, "white"), "F22_ATK_OWNSHIP", root)

-- Shoot-list targets: existing contact symbol, lock state and rank number.
local function at(name, p, extra)
	local params = { p .. "X", p .. "Y", p .. "VALID" }
	local controllers = { { "move_left_right_using_parameter", 0, 1 }, { "move_up_down_using_parameter", 1, 1 },
		{ "parameter_in_range", 2, 0.9, 1.1 } }
	if extra then
		params[4] = extra
		controllers[4] = { "parameter_in_range", 3, 0.9, 1.1 }
	end
	group(name, params, controllers)
end
for i = 1, A.targets do
	local p = string.format("F22_ATK_TGT_%02d_", i)
	local name = "F22_ATK_TGT_" .. i
	at(name, p)
	for _, spec in ipairs(identity.styles) do
		local code, color = spec[1], spec[2]
		if code ~= identity.flight then
			local symbol = name .. "_IFF_" .. code
			group(symbol, { p .. "AFFILIATION" }, { { "parameter_in_range", 0, code - 0.1, code + 0.1 } }, name)
			aircraft(prefix .. symbol, prefix .. symbol, p, color, scale, native_scale, level, contact_size.ratio)
		end
	end
	group(name .. "_BUG", { p .. "SELECTED" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name)
	group(name .. "_BUG_SOFT", { p .. "STT" }, { { "parameter_in_range", 0, -0.1, 0.1 } }, name .. "_BUG")
	segments(lock_circle, "white", name .. "_BUG_SOFT", 2.0)
	group(name .. "_BUG_STT", { p .. "STT" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name .. "_BUG")
	segments(lock_circle, "white", name .. "_BUG_STT", 6.0)
	text("STT", near(0.085), 0.0, nil, "white", name .. "_BUG_STT", 0.0030, "LeftCenter")
	group(name .. "_SEC", { p .. "SECONDARY" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, name)
	segments(secondary_diamond, "white", name .. "_SEC", 2.5)
	group(name .. "_RANK", { p .. "RANK" }, { { "parameter_in_range", 0, 0.5, 99.5 } }, name)
	text("%.0f", near(-0.115), 0, p .. "RANK", "white", name .. "_RANK", 0.0042, "RightCenter")
end
-- Own flight: numbered disc when the position is known, else the cyan contact.
for i = 1, A.members do
	local p = string.format("F22_ATK_FLT_%02d_", i)
	local name = "F22_ATK_FLT_" .. i
	at(name, p)
	group(name .. "_PLAIN", { p .. "FLIGHT_NUM" }, { { "parameter_in_range", 0, -0.1, 0.1 } }, name)
	aircraft(prefix .. name .. "_PLAIN", prefix .. name .. "_PLAIN", p, "cyan", scale, native_scale, level,
		contact_size.ratio)
	group(name .. "_MEMBER", { p .. "FLIGHT_NUM" }, { { "parameter_in_range", 0, 0.5, 99.5 } }, name)
	member(prefix .. name .. "_MEMBER", prefix .. name .. "_MEMBER", p, p .. "FLIGHT_NUM", scale, native_scale, level)
end
-- Radar cursor at the attack scale; designation stays with the radar computer.
at("F22_ATK_CURSOR", "F22_ATK_CURSOR_", "RADAR_PWR")
add(art.quad("cursor", 0, 0, .085 * scale, .085 * scale, "green"), "F22_ATK_CURSOR_ICON", "F22_ATK_CURSOR")

-- Altitude scale, left edge: ticks 1-4 (x10,000 ft); primary target and flight marks.
local scale_x, scale_y = -0.90, -0.50
group("F22_ATK_ALT", {}, {}, root, scale_x, scale_y)
local ticks = { 0, 0, 0, A.scale_height, 0, 0, 0.02, 0, 0, A.scale_height, 0.02, A.scale_height }
for mark = 1, 4 do
	local y = A.altitude_y(mark * 10000)
	for _, v in ipairs({ 0, y, 0.04, y }) do ticks[#ticks + 1] = v end
	text(tostring(mark), 0.075, y, nil, "green", "F22_ATK_ALT", 0.0040)
end
segments(ticks, "green", "F22_ATK_ALT", 2.6)
for i = 1, A.members do
	local p = string.format("F22_ATK_FLT_%02d_", i)
	group("F22_ATK_ALT_FLT_" .. i, { p .. "ALT_Y", p .. "ALT_VALID" },
		{ { "move_up_down_using_parameter", 0, 1 }, { "parameter_in_range", 1, 0.9, 1.1 } }, "F22_ATK_ALT")
	segments({ -0.05, 0, -0.012, 0 }, "cyan", "F22_ATK_ALT_FLT_" .. i, 4.0)
end
group("F22_ATK_ALT_TGT", { "F22_ATK_ALT_TGT_Y", "F22_ATK_ALT_TGT_VALID" },
	{ { "move_up_down_using_parameter", 0, 1 }, { "parameter_in_range", 1, 0.9, 1.1 } }, "F22_ATK_ALT")
segments({ -0.07, 0, 0.04, 0 }, "white", "F22_ATK_ALT_TGT", 4.0)

-- Launch-range bar, right edge, for the weapon target (Engagement_System DLZ).
-- F22_FC_DLZ_*_Y are 0..0.46 of the DLZ scale; the bar is one page unit tall.
local bar_x, bar_y, factor = 0.88, -0.50, 1 / 0.46
group("F22_ATK_DLZ", { "F22_FC_DLZ_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, root, bar_x, bar_y)
segments({ -0.03, 0, 0.03, 0 }, "white", "F22_ATK_DLZ", 2.6)
span("F22_ATK_DLZ_ZONE", "F22_ATK_DLZ", "F22_FC_DLZ_MIN_Y", "F22_FC_DLZ_MAX_Y", factor, "green", 0)
local function moved(name, parameter, parent)
	group(name, { parameter }, { { "move_up_down_using_parameter", 0, factor } }, parent or "F22_ATK_DLZ")
end
moved("F22_ATK_DLZ_MAX", "F22_FC_DLZ_MAX_Y")
segments({ -0.035, 0, 0.035, 0 }, "yellow", "F22_ATK_DLZ_MAX", 5.0)
-- No-escape zone (minimum to turn-and-run range): white box, red along its side.
group("F22_ATK_DLZ_NEZ", { "F22_FC_DLZ_DYNAMIC" }, { { "parameter_in_range", 0, 0.9, 1.1 } }, "F22_ATK_DLZ")
for _, side in ipairs({ -1, 1 }) do
	span("F22_ATK_DLZ_NEZ_SIDE_" .. side, "F22_ATK_DLZ_NEZ", "F22_FC_DLZ_MIN_Y", "F22_FC_DLZ_TURN_Y", factor,
		"white", side * 0.03)
end
span("F22_ATK_DLZ_NEZ_RED", "F22_ATK_DLZ_NEZ", "F22_FC_DLZ_MIN_Y", "F22_FC_DLZ_TURN_Y", factor, "red", 0.046)
for _, edge in ipairs({ "MIN", "TURN" }) do
	moved("F22_ATK_DLZ_NEZ_" .. edge, "F22_FC_DLZ_" .. edge .. "_Y", "F22_ATK_DLZ_NEZ")
	segments({ -0.03, 0, 0.03, 0 }, "white", "F22_ATK_DLZ_NEZ_" .. edge, 2.6)
end
moved("F22_ATK_DLZ_RANGE", "F22_FC_DLZ_RANGE_Y")
segments({ -0.095, 0, -0.04, 0, -0.04, 0, -0.062, 0.02, -0.04, 0, -0.062, -0.02 }, "white", "F22_ATK_DLZ_RANGE", 3.0)

-- Weapon quantities, top right: M<n><variant> AMRAAM, G<rounds> gun, S<n> AIM-9.
for row, spec in ipairs({ { "MRM", "white" }, { "GUN", "green" }, { "SRM", "white" } }) do
	local name = "F22_ATK_" .. spec[1]
	group(name, { name .. "_VALID" }, { { "parameter_in_range", 0, 0.9, 1.1 } })
	text("%s", 0.60, 1.0 - row * 0.068, name .. "_TEXT", spec[2], name, 0.0048, "LeftCenter")
end
end
