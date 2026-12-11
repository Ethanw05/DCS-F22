-- GPL-3.0-or-later. Contextual inputs, no sensor or weapon simulation here.
local M = {}
local display = dofile(LockOn_Options.script_path .. "Systems/Sensor_Control.lua")
local sensor_actions = {
	tdc = true,
	tms_up = true,
	tms_down = true,
	tms_left = true,
	tms_right = true,
	expand = true,
	coverage = true,
	range_up = true,
	range_down = true,
	zoom_in = true,
	zoom_out = true,
	zoom_normal = true,
}
local air_modes = {[2] = true, [3] = true, [5] = true}
local ground_modes = {ag_gun = true, ag_ccip = true, ag_auto = true, ag_cycle = true}
local hud_actions = {
	[1] = {tdc = true, tms_down = true},
	[7] = {tdc = true, tms_up = true, tms_down = true},
	-- HUD as SOI in A/A: TMS up bugs nearest boresight, TMS right steps the shoot list.
	[2] = {tms_up = true, tms_right = true},
	[3] = {tms_up = true, tms_right = true},
	[5] = {tms_up = true, tms_right = true},
}
local ground_inputs = {tdc = "ground_tdc", tms_up = "ground_acquire"}
local release_inputs = {trigger_first = true, trigger_second = true, pickle = true}
local task_modes = {nav = 1, gun = 5, srm = 3, mrm = 2, selector_ag = 7}
local display_focus = {dms_up = 1, dms_left = 3, dms_right = 4, display_lower = 5}
local radar_actions = {
	radar_range = "range_cycle", radar_azimuth = "azimuth", radar_search = "search_toggle",
}
-- CMS: left/right run fixed programs 1/2, forward/aft one flare/chaff,
-- depress dispenses flare+chaff continuously until released (see s:input).
local defense_programs = {cms_left = 1, cms_right = 2}
local defense_actions = {cms_up = "defense_flare", cms_down = "defense_chaff"}
local utility_actions = {
	expand = "expand", zoom_in = "zoom_in", zoom_out = "zoom_out", zoom_normal = "zoom_normal",
	mrm_visual = "mrm_visual", paddle = "autopilot_off", arm = "arm", radar_power = "power",
	range_up = "range_up", range_down = "range_down",
	ag_waypoint = "ag_waypoint", ag_mark = "ag_mark", ag_clear = "ag_clear",
}
function M.new(emit)
	local s =
		{ mode = 1, last_aa = 2, dogfight = false, saved = 1, soi = 2, held = {}, clock = 0 }
	function s:cancel_ground_preview()
		for _, h in pairs(self.held) do
			if h.ground_action and not h.done then
				emit("ground_preview_cancel")
				h.done = true
			end
		end
	end
	function s:cancel_inputs()
		self:cancel_ground_preview()
		for _, held in pairs(self.held) do held.done = true end
	end
	function s:observe_mode(mode)
		self:cancel_ground_preview()
		self.mode = mode
		-- A mode change made elsewhere (keyboard, other owner) ends the dogfight override.
		if mode ~= task_modes.gun then
			self.dogfight = false
		end
		if mode == 2 or mode == 3 or mode == 5 then
			self.last_aa = mode
		end
		-- A mode change must not erase the physical down latch. DCS can repeat
		-- down events; only the matching release permits another press.
		for _, h in pairs(self.held) do
			h.done = true
		end
	end
	function s:set_mode(mode)
		if self.mode == mode then return end
		self:observe_mode(mode)
		emit("weapon_mode", mode)
		-- Master-mode changes retain the pilot's display arrangement.
		-- Change the return search even during STT; the radar owner preserves lock.
		if mode == 2 then
			emit("bvr")
		end
	end
	function s:focus(soi)
		if self.soi ~= soi then
			self:cancel_ground_preview()
			-- A delayed press belongs to its original focus, never the new display.
			for name, h in pairs(self.held) do
				if sensor_actions[name] then
					h.done = true
				end
			end
		end
		self.soi = soi
	end
	function s:pinky(c)
		if c.ground then
			emit("nws")
		elseif self.mode == 7 then
			self:cancel_ground_preview()
			emit("ag_clear")
		elseif self.mode == 1 and c.selected == 0 and c.nav_target then
			emit("nav_undesignate")
		else
			emit("reject_selected")
		end
	end
	-- Master task is distinct from weapon family. Re-selecting the same task
	-- must not reset release programming, station selection or radar lock.
	function s:override()
		if self.dogfight then
			self.dogfight = false
			self:set_mode(self.saved)
		else
			self.saved = self.mode
			self.dogfight = true
			self:set_mode(5)
		end
	end
	function s:master_mode(long)
		self.dogfight = false
		if long or self.mode == 1 then self:set_mode(self.last_aa)
		else self:set_mode(air_modes[self.mode] and 7 or 1) end
	end
	-- User-selected directions are absolute. Depress owns station stepping.
	function s:select_weapon(name, mode)
		self.dogfight = false
		self:set_mode(mode)
		if name == "gun" then emit("wide") end
		if name == "srm" then emit("boresight") end
		if name == "selector_ag" then emit("restore_ground_weapon") end
	end
	function s:selector_depress(long)
		if self.mode == 7 then
			emit(long and "munition_cycle" or "same_munition_step")
		elseif not long and (self.mode == 2 or self.mode == 3) then
			emit("same_munition_step")
		end
	end
	function s:master_action(n)
		local requested = task_modes[n]
		if requested then
			self:select_weapon(n, requested)
		elseif n == "dogfight" then self:override()
		elseif n == "aa" then
			self.dogfight = false
			self:set_mode(air_modes[self.mode] and 1 or self.last_aa)
		elseif n == "ag" then
			self.dogfight = false
			self:set_mode(self.mode == 7 and 1 or 7)
		else return false end
		return true
	end
	function s:display_action(n)
		local focus = display_focus[n]
		if n == "dms_down" then focus = 2 end
		if not focus then return false end
		self:focus(focus)
		return true
	end
	function s:radar_action(n)
		local action = radar_actions[n]
		if action then emit(action)
		elseif n == "radar_height" then
			if self.mode ~= 7 then emit("vertical_span") end
		elseif n == "aa_ag" then
			self.dogfight = false
			self:set_mode(self.mode == 7 and self.last_aa or 7)
		else return false end
		return true
	end
	function s:utility_action(n, long, c)
		local action, program, defense = utility_actions[n], defense_programs[n], defense_actions[n]
		if action then emit(action)
		elseif program then emit("defense_program", program)
		elseif defense then emit(defense)
		elseif n == "cms_push" then emit("defense_continuous", 1)
		elseif n == "coverage" then emit(long and "vertical_span" or "azimuth")
		elseif n == "pinky" then self:pinky(c)
		elseif n == "master_mode" then self:master_mode(long)
		elseif n == "selector_depress" then self:selector_depress(long)
		elseif n == "cage" then emit(self.mode == 1 and "nav_cage" or "cage")
		elseif ground_modes[n] then
			if self.mode ~= 7 then self:set_mode(7) end
			emit(n)
		else return false end
		return true
	end
	local function acm_context(mode, c)
		return air_modes[mode] and c.acm
	end
	function s:target_up(long, c)
		if self.mode == 7 and self.soi == 1 then emit("ag_mark")
		elseif acm_context(self.mode, c) then emit("boresight")
		elseif long then
			if display.is_radar(c, self.soi) then emit("stt_selected") end
		elseif self.soi == 1 and air_modes[self.mode] then emit("bug_boresight")
		else emit("bug") end
	end
	function s:target_down(c)
		if acm_context(self.mode, c) then emit("vertical")
		elseif display.is_radar(c, self.soi) then
			self:cancel_ground_preview()
			emit("return_search")
		end
	end
	function s:target_right(long, c)
		if self.mode == 7 then return end
		if acm_context(self.mode, c) then emit("wide")
		elseif long then
			if display.is_radar(c, self.soi) then emit("toggle") end
		else emit("next_track") end
	end
	function s:target_action(n, long, c)
		if n == "tdc" then
			local hud_ground = (self.mode == 7 or self.mode == 1) and self.soi == 1
			emit(hud_ground and "ag_mark" or "designate")
		elseif n == "tms_up" then self:target_up(long, c)
		elseif n == "tms_down" then self:target_down(c)
		elseif n == "tms_right" then self:target_right(long, c)
		elseif n == "tms_left" then
			-- Dedicated scan intent bypasses the saved ground INTL command.
			emit(long and "interrogate_los" or "iff_scan")
		end
	end
	function s:sensor_allowed(n, c)
		if not sensor_actions[n] then return true end
		if display.is_radar(c, self.soi) then return true end
		if self.soi == 1 and acm_context(self.mode, c) then
			return n == "tms_up" or n == "tms_down" or n == "tms_right" or n == "tms_left"
		end
		local hud = self.soi == 1 and hud_actions[self.mode]
		return hud and hud[n] or false
	end
	function s:act(n, long, c)
		if self:radar_action(n) or self:master_action(n) or self:display_action(n) then return end
		if c.nav_focus==self.soi then
			if n=="tdc" then emit("nav_cursor_select");return end
			if n=="tms_right" and self.mode==1 then emit("nav_next");return end
		end
		local scale_action, direction = display.scale(c, self.soi, n)
		if scale_action then emit(scale_action, direction); return end
		if not self:sensor_allowed(n, c) then return end
		if self.mode == 2 and (n == "tms_up" or n == "tms_right") then emit("mrm_target") end
		if not self:utility_action(n, long, c) then self:target_action(n, long, c) end
	end
	-- Short/long inputs: a short press acts on release; a long press acts once,
	-- as soon as the hold threshold is reached, so the pilot gets immediate
	-- feedback. Release after a long action does nothing.
	local delayed = {
		tms_up = true, tms_right = true, tms_down = true, tms_left = true, selector_depress = true,
		coverage = true, master_mode = true,
	}
	local function threshold(name)
		return name == "tms_right" and 1 or .5
	end
	local function same_weapon(a, b)
		return a.weapon_station == b.weapon_station and a.weapon_type == b.weapon_type
			and a.weapon_group == b.weapon_group
	end
	local function same_context(n, held, c, focus)
		if n == "selector_depress" then return same_weapon(held.context, c) end
		if sensor_actions[n] and held.sensor_page ~= display.page(c, focus) then return false end
		if (n == "tms_up" or n == "tms_right") and held.context.acm ~= c.acm then return false end
		return n ~= "tms_up" or held.context.selected == c.selected
	end
	function s:ground_input(n, v, c)
		local action = ground_inputs[n]
		if not action then return false end
		local held = self.held[n]
		if held and held.ground_action then
			if v <= 0 then
				self.held[n] = nil
				if not held.done then
					if same_context(n, held, c, self.soi) then emit(action, 0)
					else emit("ground_preview_cancel") end
				end
			end
			return true
		end
		if v <= 0 or self.mode ~= 7 then return false end
		if not display.is_radar(c, self.soi) then return false end
		if not held then
			self.held[n] = {ground_action = action, done = false, context = c,
				sensor_page = display.page(c, self.soi)}
			emit(action, 1)
		end
		return true
	end
	function s:input(n, v, c)
		if self:ground_input(n, v, c) then return end
		if release_inputs[n] then
			emit(n, v > 0 and 1 or 0)
			return
		end
		if v > 0 then
			if self.held[n] then
				return
			end
			self.held[n] = { start = self.clock, done = false, context = c,
				sensor_page = display.page(c, self.soi) }
			self.held[n].delayed = delayed[n]
			if not self.held[n].delayed then
				self:act(n, false, c)
			end
		else
			local h = self.held[n]
			self.held[n] = nil
			-- Continuous dispense ends on every release, even one whose press was
			-- power-blocked or superseded; the EW owner ignores a redundant stop.
			if n == "cms_push" then emit("defense_continuous", 0) end
			if h and h.delayed and not h.done then
				if same_context(n, h, c, self.soi) then
					self:act(n, self.clock - h.start >= threshold(n), c)
				end
			end
		end
	end
	function s:update(dt, c)
		self.clock = self.clock + dt
		if self.mode ~= 7 or not display.is_radar(c, self.soi) then
			self:cancel_ground_preview()
		end

		for n, h in pairs(self.held) do
			if not same_context(n, h, c, self.soi) and not h.done then
				if h.ground_action then emit("ground_preview_cancel") end
				h.done = true
			end
			if h.delayed and not h.done and self.clock - h.start >= threshold(n) then
				h.done = true
				if same_context(n, h, c, self.soi) then
					self:act(n, true, c)
				end
			end
		end
	end
	return s
end
return M
