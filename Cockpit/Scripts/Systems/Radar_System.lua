-- GPL-3.0-or-later. Single owner of owned AESA controls, tracks and presentation.
dofile(LockOn_Options.script_path .. "devices.lua")
dofile(LockOn_Options.script_path .. "command_defs.lua")
local input_value = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local nav_focus=dofile(LockOn_Options.script_path .. "Systems/Sensor_Control.lua").nav_focus
local nav_commands=dofile(LockOn_Options.script_path .. "Systems/Nav_Commands.lua")
local radar_focus_policy = dofile(LockOn_Options.script_path .. "Systems/Radar_Focus.lua")
local resource_policy = dofile(LockOn_Options.script_path .. "Systems/Radar_Resource.lua")
local commands = dofile(LockOn_Options.script_path .. "Systems/Radar_Commands.lua")
local closure_math = dofile(LockOn_Options.script_path .. "Systems/Radar_Closure.lua")
local Radar_Computer = dofile(LockOn_Options.script_path .. "Systems/Radar_Computer.lua")
local computer = Radar_Computer.new()
local pilot_control = dofile(LockOn_Options.script_path .. "Systems/Radar_Pilot_Control.lua")
computer.velocity_view = dofile(LockOn_Options.script_path .. "Systems/Radar_Velocity_View.lua").new()
local task_library = dofile(LockOn_Options.script_path .. "Systems/Radar_Sensor_Tasking.lua")
local sensor_manager_library = dofile(LockOn_Options.script_path .. "Systems/Radar_Sensor_Manager.lua")
local sensor_manager = sensor_manager_library.new()
local sensor_tasks = task_library.new()
local display = dofile(LockOn_Options.script_path .. "Systems/Radar_Display.lua")
local motion = dofile(LockOn_Options.script_path .. "Systems/Contact_Motion.lua")
local tactical = dofile(LockOn_Options.script_path .. "Systems/Radar_Tactical.lua")
local contact_metadata=dofile(LockOn_Options.script_path..'Systems/Radar_Contact_Metadata.lua')
local identification = dofile(LockOn_Options.script_path .. "Systems/Radar_IFF.lua").new()
local sensors = get_base_data()
local dev = GetSelf()
local dt = 1/60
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
local measured_motion = dofile(LockOn_Options.script_path .. "Systems/Navigation_Kinematics.lua").new(get)
local radar_resource=resource_policy.new(get)
local donor_cue=dofile(LockOn_Options.script_path .. "Systems/Radar_Donor_Cue.lua").new(get,put)
local irst_cue=dofile(LockOn_Options.script_path .. "Systems/IRST_Radar_Cue.lua").new(get,put)
local aesa = dofile(LockOn_Options.script_path .. "Systems/AESA_Control.lua").new(get, put)
tactical.publish({tracks={},clock=0}, put, false)
-- Attack format, own-flight numbers and search-volume presentation, in one
-- table for the same upvalue limit as `globe` below.
local shown = { attack_library = dofile(LockOn_Options.script_path .. "Systems/Attack_Display.lua"),
	coverage = dofile(LockOn_Options.script_path .. "Systems/Radar_Coverage.lua"),
	roster_library = dofile(LockOn_Options.script_path .. "Systems/Flight_Roster.lua"),
	roster = {}, contacts = {}, stamp = -100, outline_points = {}, outline_names = {}, offboard_names = {} }
shown.attack = shown.attack_library.new(get, put)
for i = 1, shown.coverage.points do
	shown.outline_names[i] = { string.format("F22_RADAR_SEARCH_%02d_X", i), string.format("F22_RADAR_SEARCH_%02d_Y", i) }
end
for i = 1, 24 do
	local p = string.format("F22_TSD_DL_%02d_", i)
	shown.offboard_names[i] = { valid = p .. "VALID", source = p .. "SOURCE", affiliation = p .. "AFFILIATION",
		number = p .. "FLIGHT_NUM" }
	h(string.format("F22_SCOPE_%02d_FLIGHT_NUM", i)); h(shown.offboard_names[i].number)
end
shown.attack:clear(); shown.attack:weapons()
-- Datalink-only files are native-owned; the flight position joins them here.
function shown.offboard_flight()
	for i = 1, 24 do
		local names = shown.offboard_names[i]
		put(names.number, get(names.valid) == 1 and get(names.affiliation) == 3
			and shown.roster[get(names.source)] or 0)
	end
end
-- Without radar files the attack format still shows datalinked flight members.
function shown.without_radar(pose, now)
	shown.roster_library.read(get, shown.roster)
	shown.offboard_flight()
	shown.attack:update(now, pose, shown.contacts, 0, shown.roster, display.scope_observation)
	put("F22_RADAR_SEARCH_OUTLINE_VALID", 0); put("F22_RADAR_CURSOR_ALT_VALID", 0)
end
local telemetry_config = dofile(LockOn_Options.script_path .. "Systems/Radar_Config.lua")
radar_resource:publish(put)
local telemetry = nil
if telemetry_config.telemetry_enabled then
	telemetry = dofile(LockOn_Options.script_path .. "Systems/Radar_Telemetry.lua").new(get, function(row)
		if log and log.write then
			log.write("F22_RADAR_TEST", log.INFO, row)
		end
	end)
end
local by_id = {}
local last_command = 0
for name, id in pairs(commands) do
	by_id[id] = name
	last_command = math.max(last_command, id)
	dev:listen_command(id)
end
-- Legacy mode keys remain usable; private commands avoid broadcast duplication.
local legacy = {
	[Keys.PlaneModeBVR] = "bvr",
	[Keys.PlaneModeVS] = "vertical",
	[Keys.PlaneModeBore] = "boresight",
	[285] = "toggle",
	[86] = "power",
	[88] = "cursor_left",
	[89] = "cursor_right",
	[90] = "cursor_up",
	[91] = "cursor_down",
}
for id in pairs(legacy) do
	dev:listen_command(id)
end
dev:listen_command(10620)
dev:listen_command(10621)
dev:listen_command(11311)
local slew_x, slew_y = 0, 0
local slew_focus, slew_role = nil, nil
local pending_unlock = false
local acquiring = false
local last_diagnostic = nil
local last_sensor_task_diagnostic = nil
local next_scope_diagnostic = 0
local emission_inhibited = false
local was_stt = false
local lock_iff = nil
local previous_hud_mode = 0
-- ACM is a weapon-specific request, not a global return mode. GUN starts in
-- WIDE; SRM starts in BORE so the HOTAS can select ACM patterns immediately.
local weapon_patterns = { [3] = "BORE", [5] = "WIDE" }
local last_fusion = nil
local latest_pose = nil
local last_acquire_request = -100
local previous_acquire_mode = -1
local cursor_clock = nil
local expansion = dofile(LockOn_Options.script_path .. "Systems/Radar_Expansion.lua")
local ag = nil
-- Launched-missile slots (Engagement_System) and the published shoot list.
local missile_slots = {}
for i = 1, 8 do
	local p = string.format("F22_MSL_%02d_", i)
	missile_slots[i] = { valid = p .. "VALID", target = p .. "TARGET", sequence = p .. "SEQUENCE",
		visual = p .. "VISUAL", supported = p .. "SUPPORT_REQUIRED", active = p .. "ACTIVE" }
end
-- Globe rings: page radius = step * globe.step (radar_format.lua builds the same steps).
-- One table: update() is at the Lua 5.1 limit of 60 upvalues.
local globe = { step = sensor_manager_library.ring_step, count = sensor_manager_library.ring_steps,
	steps = {}, ranges = {} }
for i = 1, 5 do
	globe.steps[i] = string.format("F22_RADAR_GLOBE_%d_STEP", i)
	globe.ranges[i] = string.format("F22_RADAR_GLOBE_%d_NM", i)
end
local shoot_sources = {}
for i = 1, 24 do shoot_sources[i] = string.format("F22_SHOOT_%02d_SOURCE", i) end
local last_launch_sequence = nil
-- Rebuild computer.shot (native ID -> newest AMRAAM slot on it). An AMRAAM is
-- on a file while it is datalink supported or active. Returns true when a new
-- AMRAAM launch appeared since the previous frame.
local function missiles_on_tracks()
	local shot = computer.shot
	for id in pairs(shot) do shot[id] = nil end
	local newest, launched = 0, false
	for i = 1, 8 do
		local m = missile_slots[i]
		local sequence, target = get(m.sequence), get(m.target)
		if display.finite(sequence) and sequence > newest then newest = sequence end
		if get(m.valid) == 1 and display.finite(target) and target > 0 and get(m.visual) ~= 1
			and (get(m.supported) == 1 or get(m.active) == 1) then
			local held = shot[target]
			if not held or sequence > get(missile_slots[held].sequence) then shot[target] = i end
			if last_launch_sequence and sequence > last_launch_sequence then launched = true end
		end
	end
	last_launch_sequence = newest
	return launched
end
local threat_pose, threat_correlated = nil, nil
local function classify_threat(t)
	local joined = threat_correlated and threat_correlated[t.native_id]
	local identity = contact_metadata.affiliation(display.affiliation(t.iff, t, computer.clock), joined)
	local closure = threat_pose and measured_motion.valid
		and closure_math.relative(t, threat_pose, measured_motion, computer.clock) or nil
	return identity == 1 or identity == 3, closure, identity
end
-- Target aspect from its horizontal velocity and the line of sight back to us.
-- 1 HOT, 2 FLANK, 3 BEAM, 4 DRAG; 0 when velocity or geometry is unavailable.
local function aspect_code(t, pose)
	if not t or not pose or not t.velocity_valid or not display.finite(t.vn) or not display.finite(t.ve)
		or not display.finite(t.north) or not display.finite(t.east) then return 0 end
	local dn, de = pose.north - t.north, pose.east - t.east
	local speed, distance = math.sqrt(t.vn * t.vn + t.ve * t.ve), math.sqrt(dn * dn + de * de)
	if speed < 10 or distance < 40 then return 0 end
	local cosine = math.max(-1, math.min(1, (t.vn * dn + t.ve * de) / (speed * distance)))
	local angle = math.deg(math.acos(cosine))
	return angle <= 30 and 1 or angle <= 70 and 2 or angle <= 110 and 3 or 4
end
-- ISA speed of sound at the target altitude (troposphere lapse, then isothermal).
local function target_mach(t)
	if not t or not t.velocity_valid or not display.finite(t.vn) or not display.finite(t.vu)
		or not display.finite(t.ve) or not display.finite(t.altitude) then return nil end
	local temperature = math.max(216.65, 288.15 - 0.0065 * t.altitude)
	return math.sqrt(t.vn * t.vn + t.vu * t.vu + t.ve * t.ve) / (20.0468 * math.sqrt(temperature))
end
local function bind_slew(value)
	-- Releases and neutral jitter cannot adopt another display's held axis.
	if not display.finite(value) or math.abs(value) <= 0.08 then return end
	local focus, role = get("F22_SOI"), get("HUD_MODE")
	if focus ~= slew_focus or role ~= slew_role then
		slew_x, slew_y = 0, 0
		if ag then
			ag:command("axis_x",0,false)
			ag:command("axis_y",0,false)
		end
	end
	slew_focus, slew_role = focus, role
end
local function sync_model_clock()
	if type(get_model_time) ~= "function" then
		return
	end
	local ok, now = pcall(get_model_time)
	if not ok or not display.finite(now) or now<0 then
		return
	end
	if now < computer.clock - 0.001 then
		computer:reset()
		identification:reset(now)
		cursor_clock = nil
		radar_resource:reset(true)
		aesa:reset()
		slew_x, slew_y, slew_focus, slew_role = 0, 0, nil, nil
		acquiring = false
		pending_unlock = false
		previous_acquire_mode = -1
		last_acquire_request = -100
		last_launch_sequence = nil
	end
	computer.clock = now
	return now
end
local function remembered_weapon_pattern(mode)
	if computer:profile() then return computer.mode end
	-- Returning to Sidewinder must retain a HOTAS path into acquisition even
	-- after the pilot temporarily used a normal radar search in that mode.
	return mode == 3 and "BORE" or "SEARCH"
end
local function sync_weapon_mode()
	local mode = get("HUD_MODE")
	if mode == previous_hud_mode or not ({[1]=true,[2]=true,[3]=true,[5]=true,[7]=true})[mode] then
		return
	end
	local old_mode, old_pattern = previous_hud_mode, computer.return_mode
	if old_mode == 3 or old_mode == 5 then
		weapon_patterns[old_mode] = remembered_weapon_pattern(old_mode)
	end
	previous_hud_mode = mode
	local pattern = weapon_patterns[mode]
	local next_mode = pattern and pattern ~= "SEARCH" and pattern or computer.search_mode
	if next_mode == "RAID" and not computer:primary_track() then next_mode = "MTT" end
	local native_mode = get("F22N_RADAR_MODE")
	if mode == 2 and not emission_inhibited then computer.power = true end
	if next_mode ~= computer.mode or computer.acquire or native_mode == 2 then
		if native_mode == 3 then
			-- Keep the confirmed target; reject/track loss must return to the
			-- new weapon's scan, never resurrect the previous GUN pattern.
			computer.mode, computer.return_mode = next_mode, next_mode
		else
			computer:enter_mode(next_mode)
			computer.acquire_id = nil
			pending_unlock = true
			acquiring = false
		end
	end
	computer.return_mode = next_mode
	sensor_tasks:reset()
	if mode == 7 or old_mode == 7 then
		slew_x, slew_y = 0, 0
		aesa:command(510, computer, computer.clock)
	end
	if log and log.write then
		log.write("F22_RADAR_WEAPON_MODE", log.INFO, string.format(
			"t=%.3f from=%d to=%d previous=%s requested=%s return=%s native=%d acquire=%d pending_unlock=%d",
			computer.clock, old_mode, mode, old_pattern, next_mode, computer.return_mode,
			native_mode, computer.acquire and 1 or 0, pending_unlock and 1 or 0))
	end
end
local function request_identification(name)
	identification:update(computer.clock, computer.power and get("MAIN_POWER") > 0.5)
	local target = computer.selected and computer.tracks[computer.selected]
	local az, el = computer.cursor_az, computer.elevation
	if target and latest_pose then
		local _, body_az, body_el = display.body_observation(target, latest_pose, computer:age(target))
		az, el = body_az, body_el
	end
	-- Accepted control remains pending until the matched native effect.
	identification:request(name, computer.clock, az, el)
	identification:publish(put)
end
local function pilot_input(name)
    if not pilot_control.handles[name] then return false end
    if not computer.power or get("MAIN_POWER") <= .5 then return true end
    if latest_pose then computer:geometry(display, latest_pose) end
    local tracking = computer.locked or computer.acquire or get("F22N_RADAR_MODE") == 3
    local changed = pilot_control[name](computer)
    if name == "return_search" or name == "reject_selected" or changed and tracking then
        pending_unlock, acquiring = true, false
        sensor_tasks:reset()
    end
    return true
end
local function iff_input(name, value, now)
    if value <= 0 then return false end
    -- The saved surface INTL command is not the dedicated HOTAS IFF intent.
    if name == "interrogate" and get("HUD_MODE") == 7 and ag then
        ag:command(name, value, computer.power and get("MAIN_POWER") > .5, now)
        return true
    end
    if name == "iff_auto" then
        identification:toggle_auto()
        identification:update(computer.clock, computer.power and get("MAIN_POWER") > .5)
        identification:publish(put)
        return true
    end
    if name == "interrogate" or name == "interrogate_los" or name == "iff_scan" then
        request_identification(name == "iff_scan" and "interrogate" or name)
        return true
    end
    return false
end
local function publish_pilot_context(powered, ready, selected)
    local valid = powered and ready
    put("F22_RADAR_SELECTED_ID", valid and selected and selected.id or 0)
    put("F22_RADAR_ACM_CONTEXT", valid and computer:profile() and 1 or 0)
end
function SetCommand(command, value)
	local command_time = sync_model_clock()
	if not command_time then
		identification:reset(computer.clock)
		identification:publish(put)
		slew_x, slew_y, slew_focus, slew_role = 0, 0, nil, nil
		cursor_clock = nil
		if ag then
			ag:command("axis_x", 0, false)
			ag:command("axis_y", 0, false)
		end
		return
	end
	if not display.finite(command) or command%1~=0 then return end
	if value==nil then value=0 end
	if not display.finite(value) then
		if command==10620 then
			slew_x=0
			if ag then ag:command("axis_x",0,false,command_time) end
		elseif command==10621 then
			slew_y=0
			if ag then ag:command("axis_y",0,false,command_time) end
		end
		return
	end
	-- Legacy ACM keys also broadcast an SRM role change. That change may
	-- arrive after this callback; retain its explicit pattern before syncing.
	if value == 1 and (command == Keys.PlaneModeVS or command == Keys.PlaneModeBore) then
		weapon_patterns[3] = command == Keys.PlaneModeVS and "VACQ" or "BORE"
	end
	-- Synchronize before accepting a pattern command as well as on update:
	-- weapon mode and its scan request can arrive during the same frame.
	sync_weapon_mode()
	if command==11311 then
		if value>0 then
			irst_cue:request(computer.clock,computer.power and not emission_inhibited
				and get('MAIN_POWER')==1,get('HUD_MODE')==7 or get('F22N_RADAR_MODE')==3 or computer.acquire)
		end
		return
	end
	if command >= 10600 and command <= last_command then
		value = input_value(value, devices.RADAR_COMPUTER)
	end
    if (command==10620 or command==10621) and nav_focus(get) then
        dispatch_action(devices.NAV_SYSTEM,command==10620 and nav_commands.cursor_x or nav_commands.cursor_y,value)
        return
    end
	if command == commands.ground_undesignate then
		if value > 0 and ag then
			ag:command("undesignate", value, get("MAIN_POWER") > .5, command_time)
		end
		return
	end
	if command == commands.diag_capture or command == commands.diag_capture_sweep then
		-- Opt-in graphics diagnostic; never a radar mode or state change.
		if value > 0 and ag then ag:diagnostic_capture(command == commands.diag_capture_sweep) end
		return
	end
	if iff_input(by_id[command], value, command_time) then return end
	if get("HUD_MODE") == 7 and ag then
		local name = command == 10620 and "axis_x" or command == 10621 and "axis_y" or by_id[command] or legacy[command]
		-- The A/G owner keeps its MAP/GMT command names for the shared 10601/10602 inputs.
		name = ({ rs = "rws", mtt = "tws" })[name] or name
		if name == "axis_x" or name == "axis_y" then
			bind_slew(value)
			if not display.finite(value) or not radar_focus_policy.allowed(get)
				or not computer.power or get("MAIN_POWER") <= 0.5 then value = 0 end
		end
		if name == "power" then
			if value > 0 then computer.power = not computer.power; emission_inhibited = not computer.power end
		elseif name == "operate" then
			if value > 0 and not emission_inhibited then computer.power = true end
		else
			ag:command(name, value, computer.power and get("MAIN_POWER") > .5, command_time)
		end
		return
	end
	if command == 10620 then
		bind_slew(value)
		slew_x = radar_focus_policy.allowed(get) and computer.power
			and get("MAIN_POWER") > 0.5 and display.finite(value) and value or 0
		if math.abs(slew_x) > 0.08 then
			computer.cursor_follow = false
		end
		return
	end
	if command == 10621 then
		bind_slew(value)
		slew_y = radar_focus_policy.allowed(get) and computer.power
			and get("MAIN_POWER") > 0.5 and display.finite(value) and value or 0
		if math.abs(slew_y) > 0.08 then
			computer.cursor_follow = false
		end
		return
	end
	local name = by_id[command] or legacy[command]
	-- Radar mode control cycles the manual modes; TMS right long ("toggle")
	-- switches AUTO <-> the last manual mode.
	if name == "search_toggle" then name = "manual_cycle" end
	if not name or value <= 0 then
		return
	end
	if pilot_input(name) then return end
	if name == "operate" then
		if not emission_inhibited then computer.power = true end
		return
	end
	if name == "bvr" then
		if not emission_inhibited then computer.power = true end
		name = string.lower(computer.search_mode)
		if computer.mode == computer.search_mode then
			return
		end
	end
	local pattern = ({ vertical = "VACQ", boresight = "BORE", wide = "WIDE" })[name]
	if pattern then pilot_control.reset_rejections(computer) end
	local mode_request = Radar_Computer.mode_commands[name] or name == "toggle" or name == "manual_cycle"
	if not emission_inhibited and (mode_request or name == "designate") then
		computer.power = true
	end
	if pattern and computer.mode == pattern then
		return
	end -- retain confirmation/lock
	-- Selecting the next search pattern preserves a valid owned priority lock.
	-- It takes effect on deliberate reject or genuine track loss.
	if mode_request and get("F22N_RADAR_MODE") == 3 then
		local next_mode = computer:requested_mode(name)
		if not next_mode then return end
		computer.mode = next_mode
		computer.return_mode = next_mode
		if next_mode == "VRS" then
			computer.secondary = nil
			for id, track in pairs(computer.tracks) do track.designated = id == computer.selected end
		end
		if Radar_Computer.search_modes[next_mode] then computer.search_mode = next_mode end
		if Radar_Computer.manual_modes[next_mode] then computer.manual_mode = next_mode end
		return
	end
	-- The shared backend can guide one STT target. Reject before swapping.
	if name == "swap_targets" and get("F22N_RADAR_MODE") == 3 then
		return
	end
	if name == "undesignate" or mode_request or name == "power" then
		pending_unlock = true
	end
	if latest_pose then
		computer:geometry(display, latest_pose)
	end
	sensor_tasks:command(name,computer.clock)
	measured_motion:update()
	if computer.velocity_view:refresh(computer, latest_pose, measured_motion, computer.clock) then
		pending_unlock = true
	end
    if name == "expand" or name == "zoom_in" then expansion.capture(computer, latest_pose) end
	computer:command(name)
	if name == "power" then
        emission_inhibited = not computer.power
        if not computer.power then donor_cue:retire(computer.clock) end
    end
	if (name == "designate" or name == "stt") and log and log.write then
		local t = computer.selected and computer.tracks[computer.selected]
		log.write(
			"F22_RADAR_DESIGNATE",
			log.INFO,
			string.format(
				"mode=%s native=%.0f file=%d source=%d acquire=%s cursor=(%.1f,%.3f) age=%.2f",
				computer.mode,
				get("F22N_RADAR_MODE"),
				computer.selected or 0,
				t and t.native_id or 0,
				tostring(computer.acquire),
				computer.cursor_range,
				computer.cursor_az,
				t and computer.clock - t.observed or 999
			)
		)
	end
end
function post_initialize()
	identification:reset(computer.clock)
	identification:publish(put)
	cursor_clock = nil
	donor_cue:retire(-100)
	aesa:reset()
	slew_x, slew_y, slew_focus, slew_role = 0, 0, nil, nil
	radar_resource:reset()
	radar_resource:publish(put)
	sensor_tasks:reset()
	last_sensor_task_diagnostic = nil
	sensor_tasks:publish(put,0)
	-- Default to radar operation. Actual emission still requires electrical
	-- supply and a qualified native backend; deliberate OFF remains respected.
	computer.power = true
	put("RADAR_PWR", 0)
	put("F22_RADAR_BACKEND_READY", 0)
	put("F22_RADAR_FC_ENABLE", 1)
	put("F22_RADAR_STT_VALID", 0)
	put("F22_RADAR_SELECTED_ID", 0)
	put("F22_RADAR_ACM_CONTEXT", 0)
	put("F22_RADAR_EMISSION_INHIBIT", 0)
end
local function native_command(c)
	aesa:command(c, computer, computer.clock)
end
ag = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_System.lua").new(get, put, native_command)
local function withdraw_clock()
    cursor_clock = nil
    donor_cue:retire(-100)
    computer:reset()
    aesa:reset()
    slew_x,slew_y,slew_focus,slew_role=0,0,nil,nil
    acquiring,pending_unlock=false,false
    latest_pose=nil
    identification:reset(computer.clock)
    identification:publish(put)
    sensor_tasks:reset()
    sensor_manager:reset()
    sensor_tasks:publish(put,computer.clock)
    radar_resource:reset(true)
    radar_resource:publish(put)
    aesa:state(computer.clock,computer,{})
    aesa:publish(computer.clock,computer,0,false,false,nil)
    ag:update(nil,computer.clock,0,false,false)
    tactical.publish(computer,put,false,nil,aesa.generation)
    for _,name in ipairs({"RADAR_PWR","F22_RADAR_BACKEND_READY","F22_RADAR_STT_VALID",
        "F22_RADAR_SUPPORT_ENABLED","F22_RADAR_OBSERVATION_BACKEND_READY","F22_RADAR_FC_ENABLE",
        "F22_RADAR_DESIGNATION_VALID","F22_RADAR_SELECTED_VALID","F22_RADAR_SELECTED_ID","F22_RADAR_ACM_CONTEXT",
        "F22_RADAR_SECONDARY_VALID",
        "F22_RADAR_SELECTED_CLOSURE_VALID","F22_RADAR_STT_CLOSURE_VALID","F22_RADAR_COVERAGE_VALID",
        "F22_RADAR_SEARCH_REQUEST_VALID","F22_RADAR_SECONDARY_SWAP_AVAILABLE","F22_SHOOT_COUNT",
        "F22_RADAR_SELECTED_RANK","F22_RADAR_SELECTED_STT","F22_RADAR_SELECTED_ALT_VALID",
        "F22_RADAR_SELECTED_MACH_VALID","F22_RADAR_SELECTED_ASPECT",
        "F22_RADAR_TRACK_COUNT","F22_RADAR_DRAWN_COUNT","F22_TWS_ACTIVE","F22_TWS_TARGET_ID",
        "F22_RADAR_GLOBES_VALID","F22_RADAR_RAID_COUNT",
        "F22N_IFF_INTERROGATOR_STATUS","F22_RADAR_IFF_ON","F22_RADAR_IFF_REQUEST","F22_RADAR_IFF_REMAINING"}) do
        put(name,0)
    end
    for index=1,24 do put(string.format("F22_SCOPE_%02d_VALID",index),0);put(shoot_sources[index],0)end
    shown.attack:clear(); put("F22_RADAR_SEARCH_OUTLINE_VALID", 0); put("F22_RADAR_CURSOR_ALT_VALID", 0)
end
local function publish_quality(prefix, t)
	local age = computer:age(t)
	put(prefix .. "AGE", display.finite(age) and age or 999)
	put(prefix .. "QUALITY", computer:quality(t))
	put(prefix .. "HITS", t and t.hits or 0)
	put(prefix .. "REVISIT_S", t and t.revisit_s or 0)
	put(prefix .. "PREDICTION_ERROR_VALID", t and t.prediction_error_m and 1 or 0)
	put(prefix .. "PREDICTION_ERROR_M", t and t.prediction_error_m or 0)
end
function update()
	local model_time = sync_model_clock()
	if not model_time then withdraw_clock();return end
	local cursor_dt = cursor_clock and model_time - cursor_clock or 0
	cursor_clock = model_time
	if not display.finite(cursor_dt) or cursor_dt < 0 or cursor_dt > .25 then
		cursor_dt = 0
		slew_x, slew_y, slew_focus, slew_role = 0, 0, nil, nil
	end
	-- Radar owns weapon-entry/exit state regardless of the input source.
	local hud_mode = get("HUD_MODE")
	sync_weapon_mode()
	local north, altitude, east = sensors.getSelfCoordinates()
	local heading = (2 * math.pi - sensors.getHeading()) % (2 * math.pi)
	local pose = nil
	local pitch, roll = sensors.getPitch(), sensors.getRoll()
	if
		display.finite(north)
		and display.finite(altitude)
		and display.finite(east)
		and display.finite(pitch)
		and display.finite(roll)
		and display.finite(heading)
	then
		pose = {
			north = north,
			east = east,
			altitude = altitude,
			heading = heading,
			pitch = pitch,
			roll = roll,
			time = computer.clock,
		}
	end
	latest_pose = pose
	display.compass(heading, put)
	put("F22_RADAR_HEADING_DEG", math.floor(math.deg(heading) + 0.5) % 360)
	local radar_focus = radar_focus_policy.allowed(get)
	local cursor_authority = radar_focus and get("MAIN_POWER") > 0.5 and computer.power
		and slew_focus == get("F22_SOI") and slew_role == hud_mode
	if not cursor_authority then
		slew_x, slew_y = 0, 0
	end
	if radar_focus and hud_mode ~= 7 then
		local x_rate = math.abs(slew_x) > 0.08 and slew_x or 0
		local y_rate = math.abs(slew_y) > 0.08 and slew_y or 0
		computer:move_cursor(x_rate * cursor_dt * 0.4, y_rate * cursor_dt * 0.4, nil, 60)
	end
	local powered = computer.power and get("MAIN_POWER") > 0.5
	-- A lock IFF result survives only while STT continues across frames.
	local now_stt = get("F22N_RADAR_MODE") == 3
	if not (now_stt and was_stt) then
		lock_iff = nil
	end
	was_stt = now_stt
	identification:update(computer.clock, powered)
	put("RADAR_PWR", powered and 1 or 0)
	local ready = get("F22_AESA_DRIVER_READY") == 1
	local service_resource = radar_resource:update(computer.clock,powered)
	ready = ready and service_resource >= resource_policy.minimum_resource and pose~=nil
	radar_resource:publish(put)
	-- The A/G computer keeps its frozen picture powered in SIL while the
	-- owned AESA transmitter is independently inhibited.
	if hud_mode==7 then
	 if not cursor_authority then ag:command("axis_x",0,powered);ag:command("axis_y",0,powered)end
	 ag:update(pose,computer.clock,cursor_dt,powered,ready)
	end
	local requested_power = powered and ready and not emission_inhibited and (hud_mode~=7 or ag:emitting())
	put("F22_RADAR_EMISSION_INHIBIT",(emission_inhibited or (hud_mode==7 and not ag:emitting()))and 1 or 0)
	aesa:set_power(requested_power)
	put("F22_RADAR_BACKEND_READY", ready and 1 or 0)
	put("F22_AG_RADAR_PAGE", hud_mode == 7 and 1 or 0)
	if hud_mode == 7 then
		put("F22_RADAR_SELECTED_ID", 0)
		put("F22_RADAR_ACM_CONTEXT", 0)
		put("F22_RADAR_SEARCH_REQUEST_VALID", 0)
		donor_cue:retire(computer.clock)
		sensor_tasks:reset()
		sensor_tasks:publish(put,computer.clock)
		local background = aesa:read(computer.clock, pose, display)
		put("F22_RADAR_OBSERVATION_BACKEND_READY", aesa.ready and 1 or 0)
		if aesa.generation_changed then computer:reset();aesa.locked,aesa.acquiring=nil,nil end
		computer:update(0, background, 1, aesa.ready)
		identification:apply(computer,aesa.generation,computer.clock)
		identification:publish(put)
		aesa:publish(computer.clock, computer, service_resource, powered and ready, true, nil)
		put("F22_RADAR_SUPPORT_ENABLED", requested_power and aesa.ready and 1 or 0)
		put("F22_TWS_ACTIVE",0);put("F22_TWS_TARGET_ID",0)
		tactical.publish(computer, put, powered and ready,nil,aesa.generation)
		shown.without_radar(pose, computer.clock)
		if telemetry then telemetry:sample(computer.clock,pose) end
		return
	end
	put("F22_AG_RADAR_OPERATING", 0)
	put("F22_AG_RADAR_EMITTING",0)
	ag:leave()
	put("F22_RADAR_FC_ENABLE", 1)
	if pending_unlock then
		-- The acquisition request may be newer than the last mode publication.
		-- Cancel the actual owner even before ACQ/STT has appeared on the page.
		native_command(510)
		pending_unlock = false
		acquiring = false
	end
	measured_motion:update()
	local observations = aesa:read(computer.clock, pose, display)
	if aesa.generation_changed then computer:reset();aesa.locked,aesa.acquiring=nil,nil end
	local observations_ready = aesa.ready == true
	put("F22_RADAR_OBSERVATION_BACKEND_READY", observations_ready and 1 or 0)
	local native_mode = aesa:state(computer.clock, computer, observations)
	local stt_observation = nil
	for i = 1, #observations do
		if observations[i].native_id == aesa.locked then stt_observation = observations[i]; break end
	end
	if powered and ready then
		computer:update(0, observations, native_mode, observations_ready)
	else
		computer:reset()
	end
	if native_mode == 3 and stt_observation then
		for id, t in pairs(computer.tracks) do
			if t.native_id == stt_observation.native_id then
				computer.selected = id
				if computer.secondary == id then
					computer.secondary = nil
				end
				break
			end
		end
	end
	if pose then
		computer:geometry(display, pose)
	end
	if computer.velocity_view:refresh(computer, pose, measured_motion, computer.clock) then
		native_command(510)
	end
	identification:apply(computer,aesa.generation,computer.clock)
	identification:publish(put)
	-- Shoot list and missile-on-file state, then the post-launch TWS auto-advance.
	local launched = missiles_on_tracks()
	local correlated = contact_metadata.read(get, computer.clock, aesa.generation)
	threat_pose, threat_correlated = pose, correlated
	computer:rank_threats(classify_threat)
	threat_pose, threat_correlated = nil, nil
	-- AUTO sensor manager: globe classification, native globe priority slots
	-- and a directed IFF interrogation for files entering globes 2-3.
	local iff_candidate = sensor_manager:update(computer, get)
	if iff_candidate and powered and ready and pose and identification.automatic
		and identification.mode == 0 and native_mode ~= 3 then
		local _, iff_az, iff_el = display.body_observation(iff_candidate, pose, computer:age(iff_candidate))
		if display.finite(iff_az) and display.finite(iff_el) then
			local accepted = identification:request("interrogate", computer.clock, iff_az, iff_el)
			sensor_manager:interrogated(iff_candidate, computer.clock, accepted)
			identification:publish(put)
		end
	end
	if launched and powered and ready and native_mode ~= 3 then
		pilot_control.advance_after_launch(computer)
	end
	for i = 1, 24 do
		local t = computer.shoot_list[i]
		put(shoot_sources[i], t and t.native_id or 0)
	end
	put("F22_SHOOT_COUNT", #computer.shoot_list)
	local support = aesa:support_targets()
	local required = {}
	for i = 1, 8 do
		local id = support[i]
		if display.finite(id) and id > 0 then
			required[#required + 1] = id
		end
	end
	local scan = nil
	if powered and ready and pose then
		scan = computer:search_plan(required)
	end
	local rf_cues={}
	if powered and ready and pose and get("HUD_MODE")~=7 then
		rf_cues=task_library.read(get,computer.clock,pose)
	end
	scan=sensor_tasks:update(computer.clock,computer,scan,rf_cues,
		telemetry_config.rf_tasking_enabled~=false and powered and ready and pose~=nil and get("HUD_MODE")~=7)
	scan=donor_cue:apply(computer.clock,pose,scan,requested_power and observations_ready and pose~=nil
        and (computer.mode=="AUTO" or computer.mode=="RS" or computer.mode=="MTT" or computer.mode=="VRS")
        and native_mode~=3 and not computer.acquire,computer)
	-- IRST contributes a bearing cue only. All radar detection and lock remain owned here.
	scan=irst_cue:apply(computer.clock,scan,powered and ready and get('HUD_MODE')~=7
		and native_mode~=3 and not computer.acquire)
	aesa:publish(computer.clock, computer, service_resource, powered and ready, false, scan, support)
	sensor_tasks:publish(put,computer.clock,scan)
	if log and log.write then
		local task=sensor_tasks.status or{}
		local signature=string.format("task=%d source=%d pending=%d",task.task or 0,task.source or 0,task.pending or 0)
		if signature~=last_sensor_task_diagnostic then
			log.write("F22_SENSOR_TASK",log.INFO,signature..string.format(
				" rf_age=%.2f az=%.1f el=%.1f width=%.1f height=%.1f hard=%d support=%d",
				task.age or -1,math.deg(scan and scan.az or 0),
				math.deg(scan and scan.el or computer.elevation),
				math.deg(scan and scan.half_az or math.rad(computer.azimuth))*2,
				math.deg(scan and scan.half_el or math.rad(computer.vertical_span/2))*2,
				scan and scan.obligations or 0,scan and scan.support_count or 0))
			last_sensor_task_diagnostic=signature
		end
	end
	put("F22_RADAR_SEARCH_REQUEST_VALID", powered and ready and scan and 1 or 0)
	put("F22_RADAR_SCAN_OBLIGATIONS", scan and scan.obligations or 0)
	put("F22_RADAR_SCAN_RANGE_NM", scan and scan.range / 1852 or computer:range() / 1852)
	local mode = not powered and "OFF"
		or (not ready or (not observations_ready and native_mode ~= 3)) and "SENSOR N/A"
		or native_mode == 3 and not stt_observation and "SENSOR N/A"
		or native_mode == 0 and "STBY"
		or native_mode == 3 and "STT"
		or computer.acquire and "ACQ"
		or computer.mode
	-- Short mode codes: AUTO, RS, VRS, MTT, CUED, RAID, ACM <pattern>, ACQ, STT.
	put("F22_RADAR_MODE_TEXT", computer:profile() and mode == computer.mode and "ACM " .. mode or mode)
	put("F22_RADAR_MODE_CODE", Radar_Computer.mode_codes[mode] or 9)
	put("F22_RADAR_RAID_COUNT", powered and ready and computer.mode == "RAID" and computer.raid_count or 0)
	local sr, sa, se = 0, 0, 0
	if stt_observation then
		sr, sa, se = stt_observation.range, stt_observation.az, stt_observation.el
	end
	local stt_valid = powered
		and ready
		and native_mode == 3
		and stt_observation ~= nil
		and display.finite(sr)
		and sr >= 40
		and sr <= computer.ranges[#computer.ranges] * 1852
		and display.finite(sa)
		and display.finite(se)
		and math.abs(sa) <= math.pi / 2
		and math.abs(se) <= math.pi / 2
	-- One timestamped contract for scope, HUD and gun-target consumers.
	put("F22_RADAR_STT_SOURCE_ID", stt_valid and stt_observation.native_id or 0)
	put("F22_RADAR_STT_TIME", stt_valid and stt_observation.observed or -100)
	put("F22_RADAR_STT_RANGE", stt_valid and sr or 0)
	put("F22_RADAR_STT_AZIMUTH", stt_valid and sa or 0)
	put("F22_RADAR_STT_ELEVATION", stt_valid and se or 0)
	local identified_track = stt_observation and computer:source(stt_observation.native_id)
	-- Only matched IFF replies identify a track; there is no hostile classification source.
	local friend = stt_valid and identified_track and identified_track.iff == 1
	put("F22_RADAR_STT_IFF", friend and 1 or -1)
	local closure = stt_valid and measured_motion.valid
		and closure_math.relative(stt_observation, pose, measured_motion, computer.clock)
	local closure_valid = type(closure) == "number"
	put("F22_RADAR_STT_CLOSURE_VALID", closure_valid and 1 or 0)
	put("F22_RADAR_STT_CLOSURE_KTS", closure_valid and closure or 0)
	put("F22_RADAR_STT_VALID", stt_valid and 1 or 0)
	local envelope_range = nil
	if (hud_mode == 2 or hud_mode == 3) and get("F22_DLZ_NATIVE_VALID") == 1
		and get("F22_DLZ_TARGET_ID") == get("F22_RADAR_WEAPON_TARGET_ID") then
		envelope_range = get("F22_DLZ_RMAX")
	end
	local scope_range = computer:scope_range(stt_valid and sr or nil, envelope_range)
	computer.cursor_display_range = scope_range
    local pan_x, pan_y = expansion.pan(computer, pose, scope_range, display)
    put("F22_RADAR_PAN_X", pan_x); put("F22_RADAR_PAN_Y", pan_y)
    put("F22_RADAR_ZOOM", computer.zoom_factor)
	-- Globe rings (AUTO only) as quantized page radii on the unexpanded scope.
	local globes_valid = powered and ready and computer.search_mode == "AUTO" and computer.globes ~= nil
	put("F22_RADAR_GLOBES_VALID", globes_valid and 1 or 0)
	for index = 1, 5 do
		local radius = globes_valid and computer.globes[index] or 0
		local step = math.floor(display.radius * radius / scope_range / globe.step + .5)
		put(globe.steps[index], globes_valid and step >= 1 and step <= globe.count and step or 0)
		put(globe.ranges[index], radius / 1852)
	end
	put("F22_RADAR_RANGE_NM", scope_range / 1852)
	put("F22_RADAR_HALF_RANGE_NM", scope_range / 3704)
	put("F22_RADAR_AZ_DEG", computer.azimuth)
	-- AUTO/CUED/RAID own their volume; the AZ/HT labels show what is searched.
	local _, _, volume_az, volume_el = computer:search_volume()
	local owned_volume = computer.mode == "AUTO" or computer.mode == "CUED" or computer.mode == "RAID"
	put("F22_RADAR_SEARCH_WIDTH_DEG", owned_volume and math.deg(volume_az) * 2 or computer.azimuth * 2)
	put("F22_RADAR_SEARCH_HEIGHT_DEG", owned_volume and math.deg(volume_el) * 2 or computer.vertical_span)
	put("F22_RADAR_EL_DEG", math.deg(computer.elevation))
	put("PMFD_RADAR_SELECTION", Radar_Computer.multi_target[computer.search_mode] and 1 or 0)
	put("F22_RADAR_AUTO_SELECTED", computer.search_mode == "AUTO" and 1 or 0)
	put("F22_RADAR_CUED_SELECTED", computer.search_mode == "CUED" and 1 or 0)
	put("F22_RADAR_RAID_SELECTED", computer.search_mode == "RAID" and 1 or 0)
    local velocity_scope = computer.mode == "VRS" and native_mode ~= 3
    put("F22_RADAR_VSR_SELECTED", computer.search_mode == "VRS" and 1 or 0)
    put("F22_RADAR_VSR_ACTIVE", velocity_scope and 1 or 0)
    put("F22_RADAR_VSR_READY", velocity_scope and computer.velocity_view.ready and 1 or 0)
    local velocity_low, velocity_high = computer.velocity_view:limits()
    put("F22_RADAR_VSR_MIN_KTS", velocity_low); put("F22_RADAR_VSR_MAX_KTS", velocity_high)
    put("F22_RADAR_VSR_MID_KTS", velocity_high / 3)
    put("F22_RADAR_VSR_UPPER_KTS", velocity_high * 2 / 3)
    put("F22_RADAR_VSR_CURSOR_KTS", computer.velocity_view.cursor)
	local vertical = computer.mode == "VACQ"
	local bore = computer.mode == "BORE"
	local wide = computer.mode == "WIDE"
	put("F22_ACM_MODE", native_mode ~= 3 and (vertical and 2 or bore and 1 or wide and 3 or 0) or 0)
	-- Body-frame scan coordinates: do not mix stabilized polar returns with HUD LOS.
	local scan_az = get("F22_AESA_CONTROL_HALF_AZ")
	local scan_el = get("F22_AESA_CONTROL_HALF_EL")
	put("F22_RADAR_SCAN_AZ_DEG", math.deg(scan_az) * 2)
	put("F22_RADAR_SCAN_EL_DEG", math.deg(scan_el) * 2)
	put("F22_RADAR_SCAN_CENTER_EL_DEG", math.deg(get("F22_AESA_CONTROL_EL")))
	-- These rays show the commanded search volume, which remains interleaved
	-- during a priority lock. They do not represent an antenna sweep or prove
	-- that every cell has already been illuminated.
	put("F22_RADAR_COVERAGE_VALID", powered and ready and 1 or 0)
	put("F22_RADAR_COVERAGE_CENTER_ROT", -get("F22_AESA_CONTROL_AZ"))
	local expanded = velocity_scope and computer.velocity_view.expanded or not velocity_scope and computer.expand
	put("F22_RADAR_EXPANDED", expanded and 1 or 0)
	put("F22_RADAR_COVERAGE_ROT", scan_az)
	-- Outline of the same commanded volume, out to the searched range.
	local outline = powered and ready and shown.coverage.outline(get("F22_AESA_CONTROL_AZ"), scan_az,
		(scan and scan.range or computer:range()) / scope_range, display, shown.outline_points)
	put("F22_RADAR_SEARCH_OUTLINE_VALID", outline and 1 or 0)
	if outline then
		for i = 1, shown.coverage.points do
			put(shown.outline_names[i][1], shown.outline_points[i][1])
			put(shown.outline_names[i][2], shown.outline_points[i][2])
		end
	end
	local selected = computer.selected and computer.tracks[computer.selected]
	local ar, aa, ae = computer.cursor_range, computer.cursor_az, computer.elevation
	-- Acquisition requests enter our own beam scheduler and require a new
	-- measured report. Legacy command numbers are internal bindings only.
	if
		computer.acquire
		and ready
		and native_mode == 1
		and (not acquiring or previous_acquire_mode == 2 or computer.clock - last_acquire_request >= 0.25)
	then
		native_command(509)
		acquiring = true
		last_acquire_request = computer.clock
	end
	previous_acquire_mode = native_mode
	if not computer.acquire or not ready then
		if acquiring and native_mode == 2 then
			native_command(510)
		end
		acquiring = false
	end
	local cursor_x, cursor_y = display.point(computer.cursor_range, computer.cursor_az, scope_range)
	if velocity_scope then
		cursor_x, cursor_y = computer.velocity_view:point(computer, computer.velocity_view.cursor, computer.cursor_az)
	end
    if not velocity_scope then cursor_x, cursor_y = cursor_x+pan_x, cursor_y+pan_y end
	put("F22_RADAR_CURSOR_X", cursor_x)
	put("F22_RADAR_CURSOR_Y", cursor_y)
	-- Altitude band (kft) the commanded elevation coverage spans at the cursor range.
	local cover_high, cover_low = nil, nil
	if powered and ready and pose and not velocity_scope then
		cover_high, cover_low = shown.coverage.altitudes(pose.altitude, computer.cursor_range,
			get("F22_AESA_CONTROL_EL"), scan_el)
	end
	put("F22_RADAR_CURSOR_ALT_VALID", cover_high and 1 or 0)
	put("F22_RADAR_CURSOR_ALT_HI_KFT", cover_high or 0)
	put("F22_RADAR_CURSOR_ALT_LO_KFT", cover_low or 0)
	local locked_track = stt_observation and computer:source(stt_observation.native_id)
	local visible = {}
	if powered and ready and native_mode == 3 then
		local r, a, e = sr, sa, se
		if stt_valid and math.abs(a) <= telemetry_config.array_limit then
			lock_iff = get("F22_RADAR_STT_IFF")
			visible[1] = {
				id = locked_track and locked_track.id or 0,
				range = r,
				az = a,
				el = e,
				stt = true,
				iff = lock_iff or -1,
				native_id = locked_track and locked_track.native_id or nil,
			}
			visible[1].observed = locked_track and locked_track.observed
			visible[1].hits = locked_track and locked_track.hits or 0
			visible[1].revisit_s = locked_track and locked_track.revisit_s
			visible[1].prediction_error_m = locked_track and locked_track.prediction_error_m
			display.world_observation(visible[1], pose)
		end
		-- Other files retain their actual AESA measurement ages during priority tracking.
		for _, t in pairs(computer.tracks) do
			if t.id ~= computer.selected and computer:quality(t) > 0 then
				visible[#visible + 1] = t
			end
		end
	else
		for _, t in pairs(computer.tracks) do
			if t.hits >= 1 and (not velocity_scope or computer.velocity_view:eligible(computer, t)) then
				visible[#visible + 1] = t
			end
		end
	end
    if computer.expand then
        for _, track in ipairs(visible) do
            local x, y = display.plot(track, pose, scope_range,
                track.observed and math.max(0, computer.clock-track.observed) or 0)
            x, y = x+pan_x, y+pan_y
            track.in_expansion = math.abs(x)<.95 and y>-.93 and y<.96
        end
    end
	table.sort(visible, function(a, b)
		local ab = a.stt or (a.id and a.id == computer.selected)
		local bb = b.stt or (b.id and b.id == computer.selected)
		if not not ab ~= not not bb then
			return not not ab
		end
        if computer.expand and a.in_expansion ~= b.in_expansion then return a.in_expansion end
		return a.range < b.range
	end)
	put("F22_RADAR_TRACK_COUNT", #visible)
	local drawn_count = 0
	put("F22_RADAR_SELECTED_EW_SIGNAL", 0)
	local diagnostic = string.format(
		"power=%s api=%s native=%s mode=%s returns=%d",
		tostring(powered),
		tostring(ready),
		tostring(native_mode),
		mode,
		#visible
	)
	if diagnostic ~= last_diagnostic and log and log.write then
		log.write("F22_RADAR", log.INFO, diagnostic)
		last_diagnostic = diagnostic
	end
	shown.roster_library.read(get, shown.roster)
	-- The attack format redraws at 20 Hz; the scope keeps the radar frame rate.
	local attack_due = computer.clock < shown.stamp or computer.clock - shown.stamp >= .05
	local attack_count = 0
	for i = 1, 24 do
		local t = visible[i]
		local p = string.format("F22_SCOPE_%02d_", i)
		local current_range = t and (t.current_range or t.range) or 0
		local current_az = t and (t.current_az or t.az) or 0
		local valid = t
			and current_range >= 40
			and math.abs(current_az) <= telemetry_config.array_limit
			and (computer.expand or current_range <= scope_range)
		local age = t and t.observed and math.max(0, computer.clock - t.observed) or 0
		local x, y = 0, 0
		if t then
			x, y = display.plot(t, pose, scope_range, age)
            x, y = x+pan_x, y+pan_y
			if velocity_scope then x, y = computer.velocity_view:point(computer, t.vsr_closure, t.current_az) end
		end
		valid = valid and math.abs(x) < 0.95 and y > -0.93 and y < 0.96
		put(p .. "VALID", valid and 1 or 0)
		put(p .. "X", x)
		put(p .. "Y", y)
		if valid then
			drawn_count = drawn_count + 1
		end
		put(p .. "SELECTED", t and (t.stt or (t.id and t.id == computer.selected)) and 1 or 0)
		put(p .. "SECONDARY", t and t.id == computer.secondary and 1 or 0)
		-- Only the primary and secondary are designated; no retained history.
		put(p .. "DESIGNATED", t and (t.stt or t.id == computer.selected or t.id == computer.secondary) and 1 or 0)
		put(p .. "STT", t and t.stt and 1 or 0)
		local ranked = t and t.stt and locked_track or t
		put(p .. "RANK", ranked and ranked.shoot_rank or 0)
        local joined=t and correlated[t.native_id]
        local ew_signal=joined and joined.signal or 0
		put(p..'LABEL_CODE',contact_metadata.label(t,joined))
		put(p .. "EW_SIGNAL", ew_signal)
		put(p .. "PICTURE_SOURCE", joined and joined.source or 0)
		put(p .. "SOURCES", joined and joined.sources or 1)
		put(p .. "DATALINK", joined and joined.datalink or 0)
		put(p .. "IRST", joined and joined.irst and 1 or 0)
		put(p .. "MWS_CURRENT", joined and joined.mws and 1 or 0)
		put(p .. "IDENTITY_CONFLICT", joined and joined.conflict and 1 or 0)
		if t and (t.stt or t.id == computer.selected) then
			put("F22_RADAR_SELECTED_EW_SIGNAL", ew_signal)
		end
		publish_quality(p, t)
		put(p .. "COAST", computer:quality(t) == 3 and 1 or 0)
		put(p .. "ID", t and t.id or 0)
		put(p .. "SOURCE", t and t.native_id or 0)
		local identity_track = t and t.stt and (locked_track or stt_observation) or t
		local affiliation = display.affiliation(t and t.iff, identity_track, computer.clock)
		-- Coalition metadata colors detected tracks without claiming an IFF reply.
		local shown_affiliation = contact_metadata.affiliation(affiliation, joined)
		put(p .. "AFFILIATION", shown_affiliation)
		-- Flight position (0 = not a numbered member of the own flight).
		local flight_number = t and shown_affiliation == 3 and t.native_id and shown.roster[t.native_id] or 0
		put(p .. "FLIGHT_NUM", flight_number)
		put(p .. "ALT_VALID", t and display.finite(t.altitude) and 1 or 0)
		put(p .. "ALT_FT", t and t.altitude and t.altitude * 3.280839895 or 0)
        -- STT's display record contains current LOS geometry, not measured velocity.
        -- Keep motion tied to its matching sensor track and original observation time.
        local motion_track = t
        if t and t.stt then motion_track = locked_track or stt_observation end
		if t and attack_due then
			attack_count = attack_count + 1
			local c = shown.contacts[attack_count] or {}
			shown.contacts[attack_count] = c
			c.track, c.vector, c.age = t, motion_track, age
			c.selected = (t.stt or (t.id and t.id == computer.selected)) and true or false
			c.secondary = t.id ~= nil and t.id == computer.secondary
			c.stt = t.stt and true or false
			c.rank = ranked and ranked.shoot_rank or 0
			c.affiliation, c.flight = shown_affiliation, flight_number
		end
		local length, rotation, moving = motion.radar(
            motion_track, computer.clock, heading, scope_range, display.radius)
        local vector_valid = valid and moving and not velocity_scope
        if not vector_valid then length = 0 end
        local vx, vy = -length * math.sin(rotation), length * math.cos(rotation)
		put(p .. "VECTOR_X", vx)
		put(p .. "VECTOR_Y", vy)
		put(p .. "VECTOR_LEN", length)
		put(p .. "VECTOR_ROT", rotation)
        put(p .. "VECTOR_VALID", vector_valid and 1 or 0)
	end
	put("F22_RADAR_DRAWN_COUNT", drawn_count)
	shown.offboard_flight()
	if attack_due then
		shown.stamp = computer.clock
		shown.attack:update(computer.clock, pose, shown.contacts, attack_count, shown.roster,
			display.scope_observation, powered and ready and computer.cursor_range or nil, computer.cursor_az)
	end
	if telemetry_config.telemetry_enabled then
		local rows = {}
		for i = 1, 24 do
			local p = string.format("F22_SCOPE_%02d_", i)
			if get(p .. "VALID") > 0.5 then
				rows[#rows + 1] = string.format(
					"file=%d source=%d iff=%d ew=%d pri=%d sec=%d coast=%d",
					get(p .. "ID"),
					get(p .. "SOURCE"),
					get(p .. "AFFILIATION"),
					get(p .. "EW_SIGNAL"),
					get(p .. "SELECTED"),
					get(p .. "SECONDARY"),
					get(p .. "COAST")
				)
			end
		end
		local signature = table.concat(rows, "; ")
		if signature ~= last_fusion and log and log.write then
			log.write("F22_SA", log.INFO, signature ~= "" and signature or "no ranged files")
			last_fusion = signature
		end
	end
	if telemetry_config.telemetry_enabled and powered and computer.clock >= next_scope_diagnostic and log and log.write then
		next_scope_diagnostic = computer.clock + 1
		log.write(
			"F22_RADAR_SCOPE",
			log.INFO,
			string.format(
				"pattern=%s native=%.0f raw=%d plots=%d drawn=%d page=%.0f opacity=%.2f scale=%.6f cue=(%.1f,%.4f,%.4f) first=(%.3f,%.3f) tws_backend=%.0f weapon_target=%.0f support_calls=%.0f support_ok=%.0f shot_seq=%.0f"
                    .. " motion_source=%.0f motion_valid=%.0f motion_rot=%.4f own_heading=%.4f",
				computer.mode,
				native_mode,
				#observations,
				#visible,
				drawn_count,
				get("PMFD_RDR_PAGE"),
				get("MFD_OPACITY"),
				get("F22_RADAR_PAGE_SCALE"),
				ar,
				aa,
				ae,
				get("F22_SCOPE_01_X"),
				get("F22_SCOPE_01_Y"),
				get("F22_TWS_GUIDANCE_BACKEND_READY"),
				get("F22_RADAR_WEAPON_TARGET_ID"),
				get("F22_TWS_SUPPORT_QUERIES"),
				get("F22_TWS_SUPPORT_ACCEPTS"),
				get("F22_LAUNCH_SEQUENCE"),
                get("F22_SCOPE_01_SOURCE"),
                get("F22_SCOPE_01_VECTOR_VALID"),
                get("F22_SCOPE_01_VECTOR_ROT"),
                heading
			)
		)
	end
	-- TWS designation is not a native weapon lock. Keep that distinction explicit.
	local secondary = computer.secondary and computer.tracks[computer.secondary]
	local age2 = secondary and math.max(0, computer.clock - secondary.observed) or 999
	local r2, a2, e2 = 0, 0, 0
	if secondary and pose then
		r2, a2, e2 = display.body_observation(secondary, pose, age2)
	end
	put("F22_RADAR_SECONDARY_VALID", powered and ready and secondary and computer:quality(secondary) > 0 and 1 or 0)
	put("F22_RADAR_SECONDARY_AZ", a2)
	put("F22_RADAR_SECONDARY_EL", e2)
	put("F22_RADAR_SECONDARY_RANGE", r2)
	put("F22_RADAR_SECONDARY_AGE", age2)
	put("F22_RADAR_SECONDARY_SWAP_AVAILABLE", powered and ready and secondary and computer:quality(secondary) > 0
		and native_mode ~= 3 and 1 or 0)
	local support_tracks = {}
	local priority = {}
	for _, id in ipairs(required) do
		priority[id] = true
	end
	if selected and selected.native_id then
		priority[selected.native_id] = true
	end
	if secondary and secondary.native_id then
		priority[secondary.native_id] = true
	end
	for _, t in pairs(computer.tracks) do
		if computer:supportable(t) then
			support_tracks[#support_tracks + 1] = t
		end
	end
	table.sort(support_tracks, function(a, b)
		if not not priority[a.native_id] ~= not not priority[b.native_id] then
			return not not priority[a.native_id]
		end
		return a.native_id < b.native_id
	end)
	for i = 1, 24 do
		local p = string.format("F22_SUPPORT_%02d_", i)
		local t = support_tracks[i]
		put(p .. "ID", t and t.native_id or 0)
		put(p .. "AGE", t and math.max(0, computer.clock - t.observed) or 999)
	end
	-- Support of an existing launched ID is independent of selecting a new
	-- TWS launch target. The electronic scheduler continues servicing other files.
	put("F22_RADAR_SUPPORT_ENABLED", requested_power and aesa.ready and 1 or 0)
	put("F22_TWS_ACTIVE", powered and ready and computer:multi_target() and native_mode ~= 3 and 1 or 0)
	put("F22_TWS_TARGET_ID", computer:supportable(selected) and selected.native_id or 0)
	publish_pilot_context(powered, ready, selected)
	put("F22_TWS_TARGET_AGE", selected and math.max(0, computer.clock - selected.observed) or 999)
	tactical.publish(computer, put, powered and ready, stt_observation,aesa.generation)
	local quality_track = selected
	if native_mode == 3 then
		quality_track = locked_track
	end
	publish_quality("F22_RADAR_SELECTED_", quality_track)
	put("F22_RADAR_SELECTED_MEASUREMENT_SOURCE", quality_track and quality_track.measurement_source or 0)
	put("F22_RADAR_SELECTED_SUPPORT_ELIGIBLE", powered and ready and computer:supportable(quality_track) and 1 or 0)
	put("F22_RADAR_SELECTED_VALID", powered and ready and (computer:quality(selected) > 0 or stt_valid) and 1 or 0)
	local friendly = native_mode == 3 and lock_iff == 1 or native_mode ~= 3 and selected and selected.iff == 1
	friendly = display.affiliation(friendly and 1 or -1, quality_track or stt_observation, computer.clock) == 1
	put("F22_RADAR_SELECTED_FRIENDLY", powered and ready and friendly and 1 or 0)
	put(
		"F22_RADAR_SELECTED_RANGE_NM",
		stt_valid and sr / 1852 or selected and (selected.current_range or selected.range) / 1852 or 0
	)
	-- Primary data block: shoot-list rank, STT, altitude, Mach and aspect.
	local data_track = quality_track or selected
	put("F22_RADAR_SELECTED_RANK", data_track and data_track.shoot_rank or 0)
	put("F22_RADAR_SELECTED_STT", stt_valid and 1 or 0)
	local data_altitude = data_track and data_track.altitude
	put("F22_RADAR_SELECTED_ALT_VALID", display.finite(data_altitude) and 1 or 0)
	put("F22_RADAR_SELECTED_ALT_FT", display.finite(data_altitude) and data_altitude * 3.280839895 or 0)
	local mach = target_mach(data_track)
	put("F22_RADAR_SELECTED_MACH_VALID", mach and 1 or 0)
	put("F22_RADAR_SELECTED_MACH", mach or 0)
	put("F22_RADAR_SELECTED_ASPECT", aspect_code(data_track, pose))
	-- A designated TWS/search track is a HUD cue, not an STT weapon solution.
	local designation_age = selected and math.max(0, computer.clock - selected.observed) or 999
	local dr, da, de = 0, 0, 0
	if selected and pose then
		dr, da, de = display.body_observation(selected, pose, designation_age)
	end
	local designation = powered
		and not velocity_scope
		and ready
		and native_mode ~= 3
		and selected
		and pose
		and designation_age <= computer:memory_time()
		and display.finite(dr)
		and dr >= 40
		and dr <= computer.ranges[#computer.ranges] * 1852
		and display.finite(da)
		and display.finite(de)
	put("F22_RADAR_DESIGNATION_VALID", designation and 1 or 0)
	put("F22_RADAR_DESIGNATION_RANGE", designation and dr or 0)
	put("F22_RADAR_DESIGNATION_AZ", designation and da or 0)
	put("F22_RADAR_DESIGNATION_EL", designation and de or 0)
	put("F22_RADAR_DESIGNATION_AGE", designation_age)
	local selected_closure = nil
	if stt_valid then
		selected_closure = closure_valid and closure or nil
	elseif velocity_scope and computer.velocity_view:eligible(computer, selected) then
		selected_closure = selected.vsr_closure
	elseif not velocity_scope and native_mode ~= 3 and powered and ready
		and selected and pose and measured_motion.valid
		and computer:age(selected) <= computer:fresh_time() then
		selected_closure = closure_math.relative(selected, pose, measured_motion, computer.clock)
	end
	put("F22_RADAR_SELECTED_CLOSURE_VALID", selected_closure ~= nil and 1 or 0)
	put("F22_RADAR_SELECTED_CLOSURE_KTS", selected_closure or 0)
	if telemetry then telemetry:sample(model_time, pose) end
end
need_to_be_closed = false
