-- GPL-3.0-or-later. Warthog/STECS routing with a single master-mode owner.
dofile(LockOn_Options.script_path .. "devices.lua")
local input_value = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local commands = dofile(LockOn_Options.script_path .. "Systems/Combat_Commands.lua")
local hotas = dofile(LockOn_Options.script_path .. "Systems/HOTAS_Controls.lua")
local route_input = hotas.new_router()
local radar = dofile(LockOn_Options.script_path .. "Systems/Radar_Commands.lua")
local navigation = dofile(LockOn_Options.script_path .. "Systems/Nav_Commands.lua")
local dev = GetSelf()
local dt = 0.02
make_default_activity(dt)
local handles = {}
local function h(n)
	if not handles[n] then
		handles[n] = get_param_handle(n)
	end
	return handles[n]
end
local function get(n)
	return h(n):get()
end
local function put(n, v)
	h(n):set(v)
end
local physical = dofile(LockOn_Options.script_path .. 'Systems/Physical_Snapshot.lua')
local steering = physical.new(get, {
	'EFM_NWS_SELECTED', 'EFM_GROUND_VALID', 'EFM_WEIGHT_ON_WHEELS',
})
local function toggle_steering()
	steering:update()
	local state = steering.values
	if steering.valid and state.EFM_GROUND_VALID == 1 and state.EFM_WEIGHT_ON_WHEELS == 1
		and physical.boolean(state.EFM_NWS_SELECTED) then
		-- The EFM owns steering authority; the stock DCS 562 steering command does not.
		dispatch_action(nil, 11701, 1 - state.EFM_NWS_SELECTED)
	end
end
local by_id = {}
dev:listen_command(10742) -- internal bezel-focus notification
for n, id in pairs(commands) do
	by_id[id] = n
	dev:listen_command(id)
end
for alias in pairs(hotas.aliases) do dev:listen_command(alias) end
local function send(id, c, v)
	dispatch_action(id, c, v or 1)
end
-- Fixed commands forward to their existing owner; dynamic requests below
-- only translate input gestures. No release or sensor state is owned here.
local display_nav_focus=dofile(LockOn_Options.script_path .. "Systems/Sensor_Control.lua").nav_focus
local mfd_routing = dofile(LockOn_Options.script_path .. "Systems/Display_Routing.lua")
local routes = {
	display_range = {devices.MFD_SYSTEM, mfd_routing.focused_range_command},
	weapon_mode = {devices.WEAPON_SYSTEM, 10800},
	mrm_visual = {devices.WEAPON_SYSTEM, 10814, pulse = true},
	mrm_target = {devices.WEAPON_SYSTEM, 10815},
	ag_gun = {devices.WEAPON_SYSTEM, 10807},
	ag_ccip = {devices.WEAPON_SYSTEM, 10808},
	ag_auto = {devices.WEAPON_SYSTEM, 10809},
	ag_cycle = {devices.WEAPON_SYSTEM, 10813},
	ag_mark = {devices.AG_MARK_SYSTEM, 10810, pulse = true},
	ag_clear = {devices.AG_MARK_SYSTEM, 10811, pulse = true},
	ag_waypoint = {devices.AG_MARK_SYSTEM, 10812, pulse = true},
	nav_zoom = {devices.NAV_SYSTEM, navigation.range_in},
	nav_range_out = {devices.NAV_SYSTEM, navigation.range_out},
	nav_next = {devices.NAV_SYSTEM, navigation.next, pulse = true},
	nav_cursor_select = {devices.NAV_SYSTEM, navigation.cursor_select, pulse = true},
	nav_undesignate = {devices.NAV_SYSTEM, navigation.undesignate, pulse = true},
	trigger_first = {devices.WEAPON_SYSTEM, 10801},
	trigger_second = {devices.WEAPON_SYSTEM, 10802},
	pickle = {devices.WEAPON_SYSTEM, 10803},
	arm = {devices.WEAPON_SYSTEM, 10008},
	same_munition_step = {devices.WEAPON_SYSTEM, 10816, pulse = true},
	munition_cycle = {devices.WEAPON_SYSTEM, 10971, pulse = true},
	restore_ground_weapon = {devices.WEAPON_SYSTEM, 10817, pulse = true},
	cage = {devices.WEAPON_SYSTEM, 10805},
	nav_cage = {devices.HUD_FLIGHT_DATA, 11840},
	ground_preview_cancel = {devices.RADAR_COMPUTER, radar.preview_cancel},
	defense_flare = {devices.EW_SYSTEM, 11118, pulse = true},
	defense_chaff = {devices.EW_SYSTEM, 11119, pulse = true},
	defense_continuous = {devices.EW_SYSTEM, 11120}, -- 1 while CMS depress is held, 0 on release.
}
-- CMS left/right run fixed EW program banks 1/2.
local defense_program_commands = {[1] = 11126, [2] = 11127}
local ground_requests = {
	ground_tdc = {radar.designate_begin, radar.designate_end},
	ground_acquire = {radar.acquire_begin, radar.acquire},
}
local function radar_request(n)
	if log and log.write then
		log.write("F22_RADAR_REQUEST", log.INFO, string.format(
			"action=%s hud=%.0f soi=%.0f native=%.0f", n,
			get("HUD_MODE"), get("F22_SOI"), get("F22N_RADAR_MODE")))
	end
	send(devices.RADAR_COMPUTER, radar[n])
end
local function emit(n, v)
	local route = routes[n]
	local ground = ground_requests[n]
	if route then
		send(route[1], route[2], v)
		if route.pulse then send(route[1], route[2], 0) end
	elseif ground then
		send(devices.RADAR_COMPUTER, ground[v > 0 and 1 or 2])
	elseif n == "nws" then
		toggle_steering()
	elseif n == "autopilot_off" then
		dispatch_action(nil, 11603, 1)
	elseif n == "defense_program" then
		local command = defense_program_commands[v]
		if command then
			send(devices.EW_SYSTEM, command, 1)
			send(devices.EW_SYSTEM, command, 0)
		end
	elseif radar[n] then
		radar_request(n)
	end
end
local logic = dofile(LockOn_Options.script_path .. "Systems/Combat_Logic.lua").new(emit)
local physical_down, power_blocked = {}, {}
local function context()
	return {
		acm = get("F22_RADAR_ACM_CONTEXT") > .5 or get("F22_ACM_MODE") > .5,
		selected = get("F22_RADAR_SELECTED_ID"),
		weapon_station = get("F22_WEAPON_STATION"),
		weapon_type = get("F22_WEAPON_TYPE4"),
		weapon_group = get("F22_SMS_SELECTED_INDEX"),
		nav_target = get("F22_NAV_DESIGNATED") > .5,
        nav_focus = display_nav_focus(get),
		ground = get("WoW") > 0.5,
		primary_page = get("F22_PMFD_PAGE"),
		left_page = get("LMFD_PAGE"),
		right_page = get("RMFD_PAGE"),
		center_page = get("CMFD_PAGE"),
		common_formats = get('F22_MFD_LAYOUT_READY')>.5 and {
			[2]=get('F22_PMFD_FORMAT'),[3]=get('F22_LMFD_FORMAT'),
			[4]=get('F22_RMFD_FORMAT'),[5]=get('F22_CMFD_FORMAT'),
		}or nil,
	}
end
local function publish_display_control()
	put("F22_SOI", logic.soi)
end
local function observe_master_mode()
	local mode = get("HUD_MODE")
	local valid = mode == 1 or mode == 2 or mode == 3 or mode == 5 or mode == 7
	if valid and mode ~= logic.mode then logic:observe_mode(mode) end
end
function post_initialize()
	put("F22_SOI", 2)
	publish_display_control()
end
local function select_display_focus(value)
	local focus = input_value(value, devices.COMBAT_SYSTEM)
	if get("MAIN_POWER") <= 0.5 then return end
	if focus ~= math.floor(focus) or focus < 1 or focus > 5 then return end
	logic:focus(focus)
	publish_display_control()
end
function SetCommand(c, v)
	if type(v) ~= "number" or v ~= v or math.abs(v) == math.huge then return end
	if c == 10742 then
		select_display_focus(v)
		return
	end
	local decoded
	c, decoded = route_input(c, input_value(v, devices.COMBAT_SYSTEM))
	local n = c and by_id[c]
	if n then
		-- Disconnect remains available through electrical interruptions and does
		-- not depend on display focus or the powered HOTAS gesture state.
		if n == "paddle" then
			if decoded > 0 then
				if not physical_down[n] then emit("autopilot_off", 1) end
				physical_down[n] = true
			else
				physical_down[n], power_blocked[n] = nil, nil
			end
			return
		end
		if decoded > 0 then
			physical_down[n] = true
			if get('MAIN_POWER') < .5 then power_blocked[n] = true end
			if power_blocked[n] then return end
		else
			physical_down[n], power_blocked[n] = nil, nil
			if get('MAIN_POWER') < .5 then logic:cancel_inputs() end
		end
		if log and log.write then
			log.write("F22_HOTAS", log.INFO, n .. " value=" .. tostring(v) .. string.format(
				" decoded=%.3f mode=%d soi=%d primary=%.0f", decoded,
				logic.mode, logic.soi, get("F22_PMFD_PAGE")))
		end
		observe_master_mode()
		logic:input(n, decoded, context())
		publish_display_control()
	end
end
function update()
	-- Mirror keyboard/cockpit mode changes without re-emitting them.
	observe_master_mode()
	if get("MAIN_POWER") > 0.5 then
		logic:update(dt, context())
	else
		logic:cancel_inputs()
		for name in pairs(physical_down) do power_blocked[name] = true end
		-- The weapon owner cancels consent from its physical supply snapshot.
		-- Fabricated UP events here erase physical ownership across recovery.
	end
	publish_display_control()
end
need_to_be_closed = false
