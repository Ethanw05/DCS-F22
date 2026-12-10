-- GPL-3.0-or-later. Deterministic radar presentation/track-file computer.
-- Input observations come from a sensor; this module never enumerates world objects.
-- Mode names follow the public APG-77 function list (Malas, "F-22 Radar
-- Development", IEEE NAECON 1997): Range Search (RS), Cued Search (CUED),
-- Velocity Range Search (VRS), Multiple Target Track (MTT), Raid Assessment
-- (RAID). AUTO is the avionics sensor manager (Brower, CRC Avionics Handbook
-- ch.32, 2001): the pilot does not task the radar; it searches its field of
-- regard and tightens track revisit as files penetrate the five globes
-- (Radar_Sensor_Manager.lua). Volumes, timings and the ACM patterns are game
-- workflows and estimates, not classified F-22 logic.
local config = dofile(LockOn_Options.script_path .. "Systems/Radar_Config.lua")
local M = { fresh_seconds = 6, support_seconds = 6, acm_memory_seconds = 10, maximum_tracks = 64, maximum_hits = 255 }
M.search_modes = { AUTO = true, RS = true, MTT = true, VRS = true, CUED = true, RAID = true }
M.manual_modes = { RS = true, MTT = true, VRS = true, CUED = true, RAID = true }
-- Soft-designation workflows: TDC designates a primary (old primary becomes
-- the secondary); a second press on the primary requests STT.
M.multi_target = { AUTO = true, MTT = true, CUED = true, RAID = true }
-- Published F22_RADAR_MODE_CODE. Codes 2/3/11 keep their former RWS/TWS/VSR
-- meaning (now RS/MTT/VRS); 10 (formerly SAM) is AUTO.
M.mode_codes = { OFF = 0, STBY = 1, RS = 2, MTT = 3, ACQ = 4, STT = 5, BORE = 6, VACQ = 7, WIDE = 8,
	["SENSOR N/A"] = 9, AUTO = 10, VRS = 11, CUED = 12, RAID = 13 }
-- Radar command name -> mode.
M.mode_commands = { auto = "AUTO", rs = "RS", mtt = "MTT", vrs = "VRS", cued = "CUED", raid = "RAID",
	vertical = "VACQ", boresight = "BORE", wide = "WIDE" }
-- Manual-mode cycle (radar mode control): RS -> MTT -> VRS -> RS.
local manual_cycle = { RS = "MTT", MTT = "VRS", VRS = "RS" }
function M.next_manual_mode(mode, manual_mode)
	if manual_cycle[mode] then return manual_cycle[mode] end
	-- From AUTO/CUED/RAID the first press re-enters the last cycled manual mode.
	return manual_cycle[manual_mode] and manual_mode or "RS"
end
-- TMS right long: AUTO <-> last manual mode.
function M.toggle_auto(mode, manual_mode)
	if mode ~= "AUTO" then return "AUTO" end
	return M.manual_modes[manual_mode] and manual_mode or "MTT"
end
-- Cued Search: small volume around the primary (or the cursor when none).
-- Raid Assessment: narrow, high-revisit volume centred on the primary.
-- AUTO: full electronic field of regard. Half-angles are game estimates.
M.cued_half_az, M.cued_half_el = math.rad(10), math.rad(6)
M.raid_half_az, M.raid_half_el = math.rad(3), math.rad(2)
M.raid_margin_m = 10 * 1852 -- Range gate beyond the primary.
M.raid_group_m = 5 * 1852 -- Tracks within this of the primary count as the raid.
M.auto_half_el = math.rad(20)
M.auto_range_m = 160 * 1852 -- AUTO search extent; at least the globe-1 estimate.
-- Shoot-list threat score: S2/USAF describe a shoot list prioritised by speed,
-- range and type of threat. Weights and scales are game estimates.
M.threat_weights = { closure = 0.5, range = 0.3, type = 0.2 }
M.closure_floor_kts, M.closure_span_kts = -500, 2000 -- -500 kts -> 0, +1500 kts -> 1.
M.unknown_factor = 0.8 -- An unidentified file ranks below an otherwise equal hostile.
M.rank_hysteresis = 0.10 -- Ranked files swap only when the lower one scores >10% higher.
M.default_reference_m = 120 * 1852 -- Range normaliser when no globe-1 radius is known.
-- Type weight from the DCS type name: fighters/attack 1.0, bombers 0.6,
-- helicopters/UAVs 0.4, tankers/AWACS/transports 0.3, type unknown 0.8.
local type_classes = {
	{ 0.3, { "^kc", "^kj%-", "^a%-50", "^e%-2", "^e%-3", "^c%-130", "^c%-17", "^c%-5", "^il%-76",
		"^il%-78", "^an%-", "^yak%-40", "^s%-3", "^p%-3", "^tu%-142", "^c%-101", "^c%-47" } },
	{ 0.6, { "^b%-1", "^b%-52", "^tu%-22", "^tu%-95", "^tu%-160", "^h%-6" } },
	{ 0.4, { "^mi%-", "^ka%-", "^ah%-", "^uh%-", "^ch%-", "^sh%-", "^oh%-", "^sa342", "^mq%-",
		"^rq%-", "wing loong" } },
}
function M.type_weight(type_name)
	if type(type_name) ~= "string" or type_name == "" then return 0.8 end
	local name = string.lower(type_name)
	for _, class in ipairs(type_classes) do
		for _, pattern in ipairs(class[2]) do
			if name:find(pattern) then return class[1] end
		end
	end
	return 1.0
end
-- Selectable search extent, not guaranteed detection or weapon range.
M.maximum_range_m = config.maximum_range_m
M.array_limit = config.array_limit
-- Keep this numerical owner independent of host globals/file loading.
local metadata_fields = {"coalition_known","coalition_affiliation",
    "association_valid","filter_valid","position_sigma_m","velocity_sigma_mps","range_sigma_m",
    "angle_sigma_rad","raw_north","raw_altitude","raw_east","measured_range","measured_azimuth",
    "measured_elevation","range_rate","rate_sigma_mps"}
local function copy_metadata(target, observation)
    target.type_name = observation.type_name
    for i = 1, #metadata_fields do target[metadata_fields[i]] = observation[metadata_fields[i]] end
    target.covariance = target.covariance or {}
    for i = 1, 21 do target.covariance[i] = observation.covariance and observation.covariance[i] or 0 end
end
local rad = math.rad
-- ACM sub-modes (BORE/VACQ/WIDE). No public F-22 ACM volumes exist; these are
-- Hornet-derived game estimates. Reference: installed Hornet guide p171. BST
-- is a 3.3-degree full cone; VACQ -13..+46 degrees. Our VACQ uses 10 NM for
-- the F-22 simulation (the Hornet guide specifies 5 NM). VACQ width and WIDE
-- dimensions remain declared F-22 simulation choices, not verified Hornet values.
M.profiles = {
	BORE = { code = 1, az = 1.65, lo = -1.65, hi = 1.65, nm = 10 },
	VACQ = { code = 2, az = 5, lo = -13, hi = 46, nm = 10 },
	WIDE = { code = 3, az = 15, lo = -10, hi = 10, nm = 10 },
}
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)
local function clamp(x, a, b)
	return math.max(a, math.min(b, x))
end
local function cursor_inside(x, y, maximum, tangent)
	local squared = x * x + y * y
	return y >= 0 and math.abs(x) <= y * tangent and squared >= 40 * 40 and squared <= maximum * maximum
end
local function cursor_scale(self)
	return self.cursor_display_range or self:range() / (self.zoom_factor or 1)
end
local function cursor_inner_fraction(x, y, dx, dy)
	local a = dx * dx + dy * dy
	local b = x * dx + y * dy
	local c = math.max(0, x * x + y * y - 40 * 40)
	local discriminant = b * b - a * c
	if a == 0 or b >= 0 or discriminant <= 0 then return 1 end
	return clamp((-b - math.sqrt(discriminant)) / a, 0, 1)
end
local function cursor_fraction(x, y, dx, dy, maximum, tangent)
	-- Do not jump across the minimum-range hole even when both ends are valid.
	local fraction = cursor_inner_fraction(x, y, dx, dy)
	if cursor_inside(x + dx * fraction, y + dy * fraction, maximum, tangent) then return fraction end
	-- Stop on the commanded segment; radial clamping would bend the path.
	local low, high = 0, fraction
	for _ = 1, 12 do
		local middle = (low + high) / 2
		if cursor_inside(x + dx * middle, y + dy * middle, maximum, tangent) then
			low = middle
		else
			high = middle
		end
	end
	return low
end
-- Threat score in [0, 1]: closure, nearness and type, scaled down when unidentified.
-- identity uses Tactical_Identity codes (0 hostile, -1/nil unknown).
function M.threat_score(closure, distance, type_name, identity, reference)
	local w = M.threat_weights
	local c = finite(closure) and clamp((closure - M.closure_floor_kts) / M.closure_span_kts, 0, 1) or 0
	local r = finite(distance) and clamp(1 - distance / reference, 0, 1) or 0
	local score = w.closure * c + w.range * r + w.type * M.type_weight(type_name)
	return identity == 0 and score or score * M.unknown_factor
end
-- Seed order: last frame's ranks first, new files by score, then file ID.
local function by_previous(a, b)
	local pa, pb = a.shoot_previous, b.shoot_previous
	if (pa > 0) ~= (pb > 0) then return pa > 0 end
	if pa > 0 and pa ~= pb then return pa < pb end
	if a.shoot_score ~= b.shoot_score then return a.shoot_score > b.shoot_score end
	return a.id < b.id
end
-- A file climbs past a previously ranked neighbour only when it scores more
-- than the hysteresis margin higher, so close scores do not flicker numbers.
local function climbs(t, above)
	if t.shoot_previous > 0 and above.shoot_previous > 0 then
		return t.shoot_score > above.shoot_score * (1 + M.rank_hysteresis)
	end
	if t.shoot_score ~= above.shoot_score then return t.shoot_score > above.shoot_score end
	return above.shoot_previous == 0 and t.id < above.id
end
local function move_cursor(self, dx, dy, scale, half_azimuth)
	if self.mode == "VRS" and self.velocity_view then return self.velocity_view:move(self, dx, dy) end
	if not finite(dx) or not finite(dy) or (dx == 0 and dy == 0) then return end
	scale = scale or cursor_scale(self)
	if not finite(scale) or scale < 40 then return end
	local maximum = self.expand and self:range() or math.min(scale, self:range())
	local limit = rad(half_azimuth or self.azimuth)
	local bearing = clamp(self.cursor_az, -limit, limit)
	local distance = clamp(self.cursor_range, 40, maximum)
	local x, y = distance * math.sin(bearing), distance * math.cos(bearing)
	local step_x, step_y = dx * scale, dy * scale
	local tangent = math.tan(limit)
	local fraction = cursor_fraction(x, y, step_x, step_y, maximum, tangent)
	x, y = x + step_x * fraction, y + step_y * fraction
	self.cursor_az = math.atan2(x, y)
	self.cursor_range = math.sqrt(x * x + y * y)
	self.cursor_follow = false
end
function M.new()
	local r = {
		-- AUTO (sensor manager) is the power-up mode; manual_mode is the
		-- last manual search the AUTO toggle returns to.
		mode = "AUTO",
		search_mode = "AUTO",
		manual_mode = "MTT",
		range_index = 5,
		ranges = { 5, 10, 20, 40, 80, 160, 210, 260 },
		azimuth = 60,
		elevation = 0,
		cursor_az = 0,
		cursor_range = 20 * 1852,
		tracks = {},
		next_id = 1,
		selected = nil,
		clock = 0,
		power = false,
		native_mode = -1,
		acquire = false,
		acquire_time = 0,
		locked = false,
		vertical_span = 20,
		expand = false,
        zoom_factor = 1,
		return_mode = "AUTO",
		-- Hostile/unknown files in threat order (track records, rebuilt in place).
		shoot_list = {},
		-- Native IDs with an AMRAAM currently on them (missile slot index).
		shot = {},
		-- Globe radii (m, index 1 outermost) from Radar_Sensor_Manager; nil until known.
		globes = nil,
		raid_count = 0,
	}
	r.move_cursor = move_cursor
	function r:multi_target() return M.multi_target[self.mode] == true end
	-- Rank hostile/unknown files; classify(t) returns friendly, closure_kts, identity.
	function r:rank_threats(classify)
		local list = self.shoot_list
		for i = #list, 1, -1 do list[i] = nil end
		local reference = self.globes and finite(self.globes[1]) and self.globes[1] > 0 and self.globes[1]
			or M.default_reference_m
		for _, t in pairs(self.tracks) do
			t.shoot_previous = t.shoot_rank or 0
			t.shoot_rank = 0
			if t.hits >= 1 and self:quality(t) > 0 then
				local friendly, closure, identity = classify(t)
				if not friendly then
					local distance = t.current_range or t.range
					t.shoot_closure = finite(closure) and closure or -math.huge
					t.shoot_distance = finite(distance) and distance or math.huge
					t.shoot_score = M.threat_score(closure, distance, t.type_name, identity, reference)
					list[#list + 1] = t
				end
			end
		end
		table.sort(list, by_previous)
		for i = 2, #list do
			local j = i
			while j > 1 and climbs(list[j], list[j - 1]) do
				list[j], list[j - 1] = list[j - 1], list[j]
				j = j - 1
			end
		end
		for i = 1, #list do list[i].shoot_rank = i end
	end
	-- Primary file usable as the Cued Search / Raid Assessment centre.
	function r:primary_track()
		local t = self.selected and self.tracks[self.selected]
		if t and self:age(t) <= self:memory_time() and finite(t.current_az or t.az)
			and finite(t.current_el or t.el) and finite(t.current_range or t.range) then return t end
	end
	-- Commanded search volume: centre az/el, half-angles (rad) and range (m).
	function r:search_volume()
		local limit = M.array_limit
		local function centred(az, el, half_az, half_el, range)
			return clamp(az, -limit + half_az, limit - half_az), clamp(el, -limit + half_el, limit - half_el),
				half_az, half_el, clamp(range, 40, M.maximum_range_m)
		end
		if self.mode == "AUTO" then
			return 0, 0, limit, M.auto_half_el, math.max(M.auto_range_m, self.globes and self.globes[1] or 0)
		end
		local primary = self:primary_track()
		if self.mode == "RAID" and primary then
			return centred(primary.current_az or primary.az, primary.current_el or primary.el,
				M.raid_half_az, M.raid_half_el, (primary.current_range or primary.range) + M.raid_margin_m)
		end
		if self.mode == "CUED" then
			if primary then
				return centred(primary.current_az or primary.az, primary.current_el or primary.el,
					M.cued_half_az, M.cued_half_el, math.max(self:range(),
					(primary.current_range or primary.range) + M.raid_margin_m))
			end
			return centred(self.cursor_az, self.elevation, M.cued_half_az, M.cued_half_el, self:range())
		end
		return 0, self.elevation, rad(self.azimuth), rad(self.vertical_span / 2), self:range()
	end
	-- Raid Assessment: files resolved within the group gate around the primary.
	function r:update_raid()
		self.raid_count = 0
		local primary = self.mode == "RAID" and self:primary_track()
		if not primary or not finite(primary.north) then return end
		for _, t in pairs(self.tracks) do
			if self:quality(t) > 0 and finite(t.north) and finite(t.east) and finite(t.altitude) then
				local dn, de, du = t.north - primary.north, t.east - primary.east, t.altitude - primary.altitude
				if dn * dn + de * de + du * du <= M.raid_group_m ^ 2 then self.raid_count = self.raid_count + 1 end
			end
		end
	end
	function r:enter_mode(mode)
		self.mode = mode
		if M.search_modes[mode] then self.search_mode = mode end
		if M.manual_modes[mode] then self.manual_mode = mode end
		if mode == "VRS" then
			self.selected, self.secondary, self.acquire_id, self.cursor_follow = nil, nil, nil, false
			for _, track in pairs(self.tracks) do track.designated = false end
		elseif mode == "RAID" or mode == "CUED" then
			-- The volume is centred on the primary; the secondary stays designated.
			self.cursor_follow = self.selected ~= nil
		end
		if mode == "VRS" or self:profile() then
			self.expand, self.zoom_factor, self.cursor_display_range = false, 1, nil
		end
		self.return_mode = mode
		self.acquire = false
		self.locked = false
	end
	-- Mode requested by a radar command name, or nil when not a mode command.
	function r:requested_mode(c)
		local mode
		if c == "toggle" then mode = M.toggle_auto(self.search_mode, self.manual_mode)
		elseif c == "manual_cycle" then mode = M.next_manual_mode(self.search_mode, self.manual_mode)
		else mode = M.mode_commands[c] end
		-- Raid Assessment is entered on a primary; without one the toggle falls back to MTT.
		if mode == "RAID" and not self:primary_track() then
			return c == "toggle" and "MTT" or nil, true
		end
		return mode, mode ~= nil
	end
	-- Highest-ranked live file other than a and b; optionally without a missile.
	function r:ranked(a, b, unshot)
		for _, t in ipairs(self.shoot_list) do
			if self.tracks[t.id] == t and t.id ~= a and t.id ~= b
				and not (unshot and t.native_id and self.shot[t.native_id]) then
				return t.id
			end
		end
	end
	-- Normalized cursor hit cost; < 1 is inside the designation gate.
	function r:cursor_cost(t)
		if self.mode == "VRS" then return self.velocity_view:cost(self, t) end
		local bearing = t.scope_az or t.current_az or t.az
		local distance = t.scope_range or t.current_range or t.range
		if not finite(bearing) or not finite(distance) then return math.huge end
		local dx = distance * math.sin(bearing) - self.cursor_range * math.sin(self.cursor_az)
		local dy = distance * math.cos(bearing) - self.cursor_range * math.cos(self.cursor_az)
		return (dx * dx + dy * dy) / (cursor_scale(self) * .06) ^ 2
	end
	function r:profile()
		return M.profiles[self.mode]
	end
	-- Search files live only as long as the native owner keeps them
	-- (AesaTrackFilter::maximum_memory_s = 6 s), so search modes have no
	-- separate Lua coast/memory state: memory ends where freshness ends.
	-- ACM profiles keep a 1 s freshness, so their coast state is reachable.
	function r:memory_time()
		return self:profile() and M.acm_memory_seconds or M.fresh_seconds
	end
	-- Freshness is an explicit simulation policy, not an accuracy percentage.
	function r:fresh_time()
		return self:profile() and 1 or M.fresh_seconds
	end
	function r:age(t)
		return t and finite(t.observed) and math.max(0, self.clock - t.observed) or math.huge
	end
	function r:quality(t)
		if not t or self:age(t) > self:memory_time() then
			return 0
		end
		if self:age(t) > self:fresh_time() then
			return 3
		end
		return t.hits >= 2 and 2 or 1
	end
	function r:supportable(t)
		return t and finite(t.native_id) and t.native_id > 0 and t.hits >= 2 and self:age(t) <= M.support_seconds
			and t.measurement_source == 2 and t.velocity_valid == true and t.association_valid == true
			or false
	end
	function r:source(id)
		for _, t in pairs(self.tracks) do
			if t.native_id == id then
				return t
			end
		end
	end
	function r:forget(id)
		self.tracks[id] = nil
		if self.secondary == id then self.secondary = nil end
		if self.acquire_id == id then self.acquire, self.acquire_id = false, nil end
		if self.selected == id then self.selected, self.secondary = self.secondary, nil end
	end
	function r:retire_owned(observations)
		local active = {}
		for i = 1, math.min(M.maximum_tracks, #observations) do
			local o = observations[i]
			if o.measurement_source == 2 and o.native_id then active[o.native_id] = true end
		end
		for id, t in pairs(self.tracks) do
			if t.measurement_source == 2 and not active[t.native_id] then self:forget(id) end
		end
	end
	-- The native owner interleaves priority revisits within the pilot search.
	-- This describes requests and measured support age, never a second sensor.
	function r:search_plan(required)
		if not self.power or not M.search_modes[self.mode] then return end
		local az, el, half_az, half_el, range = self:search_volume()
		local plan = {
			az = az, el = el, half_az = half_az, half_el = half_el,
			range = range, obligations = 0, support_count = 0,
			support_overdue = 0, revisit_remaining = M.support_seconds,
		}
		local seen = {}
		for i = 1, math.min(8, #(required or {})) do
			local id = required[i]
			if finite(id) and id > 0 and not seen[id] then
				seen[id] = true
				local track = self:source(id)
				plan.support_count = plan.support_count + 1
				plan.revisit_remaining = math.min(plan.revisit_remaining,
					math.max(0, M.support_seconds - self:age(track)))
				if not self:supportable(track) then
					plan.support_overdue = plan.support_overdue + 1
				end
			end
		end
		plan.obligations = plan.support_count
		return plan
	end
	function r:geometry(display, pose)
		for _, t in pairs(self.tracks) do
			t.current_range, t.current_az, t.current_el =
				display.body_observation(t, pose, math.max(0, self.clock - t.observed))
			t.scope_range, t.scope_az = display.scope_observation(t, pose, math.max(0, self.clock - t.observed))
		end
		local t = self.selected and self.tracks[self.selected]
		if self.cursor_follow and t then
			self.cursor_range = t.scope_range
			self.cursor_az = t.scope_az
		end
	end
	function r:range()
		if self.mode == "VRS" then return M.maximum_range_m end
		local profile = self:profile()
		if profile then
			return profile.nm * 1852
		end
		return self.ranges[self.range_index] * 1852
	end
	-- Display scale is independent of the sensing volume. A close gun target
	-- must not remain buried against ownship on an 80-NM search display.
	function r:scope_range(locked_range, envelope_range)
		if finite(locked_range) and locked_range >= 40 then
			if finite(envelope_range) and envelope_range > locked_range then
				locked_range = envelope_range
			end
			local scales = { 1, 2, 5, 10, 20, 40, 80, 160, 320 }
			local current = self.lock_scope_nm
			if not current or locked_range > current * 1852 * 0.85 or locked_range < current * 1852 * 0.28 then
				current = scales[#scales]
				for _, nm in ipairs(scales) do
					if locked_range <= nm * 1852 * 0.75 then
						current = nm
						break
					end
				end
				self.lock_scope_nm = current
			end
			return current * 1852 / (self.zoom_factor or 1)
		end
		self.lock_scope_nm = nil
		return self:range() / (self.zoom_factor or 1)
	end
	function r:reset()
        self.expand, self.zoom_factor = false, 1
        self.expand_n, self.expand_e = nil, nil
		self.tracks = {}
		for i = #self.shoot_list, 1, -1 do self.shoot_list[i] = nil end
		self.selected = nil
		self.secondary = nil
		self.acquire = false
		self.locked = false
		self.cursor_follow = false
		self.acquire_id = nil
	end
	function r:command(c)
		if self.mode == "VRS" and self.velocity_view:command(self, c) then return end
		if c:find("cursor_", 1, true) == 1 or c == "recenter" then
			self.cursor_follow = false
		end
		if c == "power" then
			self.power = not self.power
			self:reset()
			return
		end
		if c == "range_cycle" then
			self.range_index = self.range_index % #self.ranges + 1
			self.cursor_display_range = nil
		elseif c == "range_up" then
			self.range_index = math.min(#self.ranges, self.range_index + 1)
			self.cursor_display_range = nil
		elseif c == "range_down" then
			self.range_index = math.max(1, self.range_index - 1)
			self.cursor_display_range = nil
		elseif c == "azimuth" then
			self.azimuth = self.azimuth == 60 and 30 or self.azimuth == 30 and 15 or 60
		elseif c == "vertical_span" then
			self.vertical_span = self.vertical_span == 10 and 20 or self.vertical_span == 20 and 40 or 10
		elseif c == "expand" then
            self.zoom_factor = self.zoom_factor < 32 and self.zoom_factor*2 or 1
            self.expand = self.zoom_factor > 1
			self.cursor_display_range = nil
		elseif c == "zoom_in" or c == "zoom_out" or c == "zoom_normal" then
			self.zoom_factor = c == "zoom_normal" and 1
				or clamp(self.zoom_factor * (c == "zoom_in" and 2 or 0.5), 1, 32)
			self.expand = self.zoom_factor > 1
			self.cursor_display_range = nil
		elseif c == "elevation_up" then
			self.elevation = clamp(self.elevation + rad(2), rad(-40), rad(40))
		elseif c == "elevation_down" then
			self.elevation = clamp(self.elevation - rad(2), rad(-40), rad(40))
		elseif c == "cursor_left" then
			self:move_cursor(-0.025, 0)
		elseif c == "cursor_right" then
			self:move_cursor(0.025, 0)
		elseif c == "cursor_up" then
			self:move_cursor(0, 0.025)
		elseif c == "cursor_down" then
			self:move_cursor(0, -0.025)
		elseif c == "recenter" then
            self.expand, self.zoom_factor, self.cursor_display_range = false, 1, nil
			self.cursor_az = 0
			self.cursor_range = self:range() / 2
			self.elevation = 0
		elseif M.mode_commands[c] or c == "toggle" or c == "manual_cycle" then
			local mode = self:requested_mode(c)
			if not mode then return end
			self:enter_mode(mode)
		elseif c == "undesignate" then
			local rejected = self.selected or self.acquire_id
			for id, t in pairs(self.tracks) do
				t.designated = false
				if id == rejected then t.acm_rejected_at = self.clock end
			end
			self.selected = nil
			self.secondary = nil
			self.acquire = false
			self.acquire_id = nil
			self.cursor_follow = false
			self.locked = false
			self.mode = self.return_mode
		elseif c == "next_track" or c == "previous_track" then
			local previous = self.selected
			-- Step in shoot-list (threat) order; friendlies are never stepped to.
			local ids = {}
			for _, t in ipairs(self.shoot_list) do
				-- A pilot may designate a retained sensor return between
				-- revisits. Native acquisition must still confirm any lock.
				if self.tracks[t.id] == t and t.hits >= 1 and self.clock - t.observed <= self:memory_time()
					and (self.mode ~= "VRS" or self.velocity_view:eligible(self, t)) then
					ids[#ids + 1] = t.id
				end
			end
			if #ids == 0 then return end
			local direction = c == "previous_track" and -1 or 1
			local index = direction == -1 and 1 or 0
			for i, id in ipairs(ids) do
				if id == self.selected then
					index = i
				end
			end
			self.selected = ids[(index + direction - 1) % #ids + 1]
			if self.selected ~= previous then
				for id, track in pairs(self.tracks) do
					track.designated = id == self.selected
				end
				-- The stepped-from primary becomes the secondary (one shot target each).
				if self.mode == "VRS" then
					self.secondary = nil
				elseif previous and self.tracks[previous] then
					self.secondary = previous
				elseif self.secondary == self.selected then
					self.secondary = nil
				end
			end
			self.cursor_follow = self.selected ~= nil
			local t = self.selected and self.tracks[self.selected]
			if t then
				self.cursor_az = t.scope_az or t.az
				self.cursor_range = t.scope_range or t.range
				if self.mode == "VRS" then
					self.cursor_az, self.velocity_view.cursor = t.current_az, t.vsr_closure
				end
			end
		elseif c == "swap_targets" then
			if self.secondary and self.tracks[self.secondary] and not self.locked then
				self.selected, self.secondary = self.secondary, self.selected
			end
		elseif c == "clear_secondary" then
			local t = self.secondary and self.tracks[self.secondary]
			if t then
				t.designated = false
			end
			self.secondary = nil
		elseif c == "designate" or c == "secondary" or c == "stt" then
			if c ~= "secondary" and (self.acquire or self.locked) then
				return
			end
			local best, score = nil, math.huge
			for id, t in pairs(self.tracks) do
				local cost = self:cursor_cost(t)
				if self.clock - t.observed <= self:memory_time() and cost < 1 and cost < score then
					best = id
					score = cost
				end
			end
			if c == "stt" or c == "designate" and self.cursor_follow then
				local held = self.selected and self.tracks[self.selected]
				if held and self:age(held) <= self:memory_time()
					and (self.mode ~= "VRS" or self.velocity_view:eligible(self, held)) then
					best = self.selected
				end
			end
			if best then
				if c == "secondary" then
					if best ~= self.selected then
						self.secondary = best
						self.tracks[best].designated = true
					end
				else
					local soft_search = self:multi_target()
					local repeat_selected = self.selected == best
					if c == "stt" or not soft_search or repeat_selected then
						self.acquire = true
						self.acquire_time = self.clock
						self.acquire_id = best
					end
					-- Only the primary and one secondary are marked; earlier bugs
					-- do not accumulate a retained designation.
					if soft_search and self.selected ~= best then
						self.secondary = self.selected
					elseif self.secondary == best then
						self.secondary = self.selected
					end
					if soft_search then
						for id, track in pairs(self.tracks) do track.designated = id == best end
					end
					self.selected = best
					self.cursor_follow = true
				end
			end
		end
		self.cursor_az = clamp(self.cursor_az, -rad(self.azimuth), rad(self.azimuth))
		self.cursor_range = clamp(self.cursor_range, 40, self:range())
	end
	function r:inside(o)
		if o.measurement_source ~= 2 or not finite(o.native_id)
			or o.native_id <= 0 or o.native_id % 1 ~= 0 then return false end
		if not (finite(o.range) and finite(o.az) and finite(o.el) and finite(o.age)) then
			return false
		end
		if o.age < 0 or o.age > self:memory_time() or o.range < 40 then
			return false
		end
		if not (finite(o.north) and finite(o.altitude) and finite(o.east)) then
			return false
		end
		-- A retained source was already sensed. Mode/ownship geometry changes
		-- must not reject a genuine newer observation of that same source.
		if self:source(o.native_id) then
			return true
		end
		-- A current owned report has already passed native sensing. Its
		-- original observation remains authoritative after later search changes;
		-- only the array field of regard and the selectable extent still apply.
		return o.range <= M.maximum_range_m
			and math.abs(o.az) <= M.array_limit + 1e-9
			and math.abs(o.el) <= M.array_limit + 1e-9
	end
	function r:update(dt, observations, native_mode, owned_snapshot)
		self.clock = self.clock + dt
		self.native_mode = native_mode
		if not self.power then
			self:reset()
			return
		end
		-- A coherent owned snapshot already includes native coasted files.
		-- Its missing IDs are retired, not a second independent Lua memory.
		if owned_snapshot then self:retire_owned(observations) end
		if self.locked and native_mode ~= 3 then
			self.acquire = false
			self.locked = false
			self.mode = self.return_mode
		end
		self.locked = native_mode == 3
		if self.locked then
			self.acquire = false
			self.acquire_id = nil
		end
		if self.acquire and self.clock - self.acquire_time > config.acquisition_timeout_s then
			self.acquire = false
			self.acquire_id = nil
		end
		-- Observation time is now minus native AGE, not the changing slot number.
		-- Deduplicate echoes; one observation may update only one track per frame.
		local obs = {}
		local by_native_id = {}
		for observation_index = 1, math.min(M.maximum_tracks, #observations) do
			local o = observations[observation_index]
			if self:inside(o) then
				local duplicate = false
				if o.native_id and by_native_id[o.native_id] then
					local index = by_native_id[o.native_id]
					if o.age < obs[index].age then
						obs[index] = o
					end
					duplicate = true
				end
				if not duplicate then
					obs[#obs + 1] = o
					if o.native_id then
						by_native_id[o.native_id] = #obs
					end
				end
			end
		end
		-- NativeAesaRadar alone associates measurements and filters velocity.
		-- Lua retains only pilot file IDs, selections and presentation history.
		local candidates, by_source = {}, {}
		for id, t in pairs(self.tracks) do by_source[t.native_id] = id end
		for i, o in ipairs(obs) do
			local id = by_source[o.native_id]
			if id then candidates[#candidates + 1] = { i = i, id = id } end
		end
		local used, matched = {}, {}
		for _, c in ipairs(candidates) do
			if not used[c.i] and not matched[c.id] then
				local o, t = obs[c.i], self.tracks[c.id]
				used[c.i] = true
				matched[c.id] = true
				o.id = t.id
				t.current_range = o.range
				t.current_az = o.az
				t.current_el = o.el
                t.association_valid = o.association_valid
                if not o.association_valid or not o.velocity_valid or not o.filter_valid then t.velocity_valid=false end
				local stamp = o.observed or self.clock - o.age
				if stamp > t.observed + 0.01 and stamp <= self.clock + 0.001 then
					-- Reject the retained return, not every later measurement of this target.
					if t.acm_rejected_at and stamp > t.acm_rejected_at then t.acm_rejected_at = nil end
					local delta = stamp - t.observed
					t.revisit_s = delta
					if o.north and t.north and t.velocity_valid then
						local dn = o.north - t.north - t.vn * delta
						local de = o.east - t.east - t.ve * delta
						local du = o.altitude - t.altitude - t.vu * delta
						t.prediction_error_m = math.sqrt(dn * dn + de * de + du * du)
					end
					-- A new return after a freshness gap is reacquisition, not
					-- continuation of an indefinitely cumulative two-hit track.
					t.hits = delta <= self:fresh_time() and math.min(M.maximum_hits, t.hits + 1) or 1
					t.range = o.range
					t.az = o.az
					t.el = o.el
					t.observed = stamp
					t.north = o.north
					t.east = o.east
					t.altitude = o.altitude
					t.vn = o.vn
					t.ve = o.ve
					t.vu = o.vu
					t.velocity_valid = o.velocity_valid
					t.native_id = o.native_id
					t.measurement_source = o.measurement_source
					copy_metadata(t,o)
				end
			end
		end
		local track_count = 0
		for _ in pairs(self.tracks) do track_count = track_count + 1 end
		for i, o in ipairs(obs) do
			if not used[i] and track_count < M.maximum_tracks then
				track_count = track_count + 1
				local id = self.next_id
				self.next_id = id + 1
				o.id = id
				self.tracks[id] = {
					id = id,
					range = o.range,
					az = o.az,
					el = o.el,
					-- Identity comes only from matched IFF replies (Radar_IFF).
					iff = -1,
					current_range = o.range,
					current_az = o.az,
					current_el = o.el,
					observed = o.observed or self.clock - o.age,
					hits = 1,
					native_id = o.native_id,
					measurement_source = o.measurement_source,
					north = o.north,
					east = o.east,
					altitude = o.altitude,
					vn = o.vn,
					ve = o.ve,
					vu = o.vu,
					velocity_valid = o.velocity_valid,
				}
				copy_metadata(self.tracks[id],o)
			end
		end
		for id, t in pairs(self.tracks) do
			if self.clock - t.observed > self:memory_time() then
				self:forget(id)
			end
		end
		-- Raid Assessment ends with its primary; the files stay in Multiple Target Track.
		if self.mode == "RAID" and not self:primary_track() then self:enter_mode("MTT") end
		self:update_raid()
		if
			(self.mode == "VACQ" or self.mode == "BORE" or self.mode == "WIDE")
			and #obs > 0
			and not self.locked
			and not self.acquire
		then
			local candidate = nil
			local profile = self:profile()
			for _, o in ipairs(obs) do
				local t = o.id and self.tracks[o.id]
				if
					o.age <= 1
					and o.range <= profile.nm * 1852
					and math.abs(o.az) <= rad(profile.az)
					and o.el >= rad(profile.lo)
					and o.el <= rad(profile.hi)
					and (not t or t.iff ~= 1)
					and (not t or not t.acm_rejected_at)
					and (not candidate or o.range < candidate.range)
				then
					candidate = o
				end
			end
			if candidate then
				-- An ACM observation is already selected in the body search gate;
				-- it must not pass through the heading-up map cursor hit test.
				self.selected = candidate.id
				self.acquire = true
				self.acquire_time = self.clock
				self.acquire_id = candidate.id
				self.cursor_follow = true
			end
		end
	end
	return r
end
return M
