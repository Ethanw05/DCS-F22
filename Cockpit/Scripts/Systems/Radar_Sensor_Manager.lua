-- GPL-3.0-or-later. AUTO radar mode: avionics sensor-manager tasking by globe.
-- Public basis: Brower (CRC Avionics Handbook ch.32, 2001) and Malas (IEEE
-- NAECON 1997). Track files are updated automatically and receive tighter
-- accuracy as they penetrate five globes around ownship, outermost first:
--   1 Situation Awareness initial track/ID   2 Engage/Avoid decision
--   3 BVR ID / initial AMRAAM launch          4 Initial threat missile launch
--   5 Threat missile lethal envelope
-- Every radius below is a documented GAME ESTIMATE; no F-22 values are public.
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)
local NM = 1852
local M = {
	-- Globe 1: about the radar's maximum useful detection of a fighter-size target.
	sa_m = 120 * NM,
	-- Globe 3 when no AMRAAM range is published (nominal AIM-120C Rmax, head-on, medium altitude).
	amraam_m = 40 * NM,
	-- Globes 4/5: generic threat BVR missile launch and no-escape ranges
	-- against a low-observable target. Clamped inside globe 3 / globe 4.
	threat_launch_m = 25 * NM,
	threat_lethal_m = 10 * NM,
	-- Native priority slots: F22_AESA_PRIORITY_11..13 revisit at the fire-control
	-- rate, 14..18 at the priority-file rate (AesaRadar.h globe_slot_*).
	inner_slots = 3, track_slots = 5,
	iff_interval_s = 3, -- Minimum spacing of automatic directed IFF interrogations.
	-- Ring presentation: page radius = step * ring_step, steps 1..ring_steps.
	ring_step = 0.04, ring_steps = 36,
}
-- Radii in metres, index 1 outermost. Globe 3 follows the AMRAAM: the native
-- nominal Rmax for the selected AIM-120 (MRM), else the target-specific DLZ
-- Rmax, else the fixed estimate.
function M.radii(get)
	local amraam = M.amraam_m
	if get('HUD_MODE') == 2 and get('F22_MISSILE_DATA_VALID') == 1 and finite(get('F22_MISSILE_NATIVE_MAX'))
		and get('F22_MISSILE_NATIVE_MAX') > 2 * NM then
		amraam = get('F22_MISSILE_NATIVE_MAX')
	elseif get('HUD_MODE') == 2 and get('F22_DLZ_NATIVE_VALID') == 1 and finite(get('F22_DLZ_RMAX'))
		and get('F22_DLZ_RMAX') > 2 * NM then
		amraam = get('F22_DLZ_RMAX')
	end
	amraam = math.min(amraam, 100 * NM)
	local sa = math.max(M.sa_m, 1.5 * amraam)
	local launch = math.min(M.threat_launch_m, 0.9 * amraam)
	local lethal = math.min(M.threat_lethal_m, 0.6 * launch)
	return { sa, (sa + amraam) / 2, amraam, launch, lethal }
end
-- Innermost globe containing the range: 1..5, or 0 beyond globe 1.
function M.globe(radii, range)
	if not finite(range) then return 0 end
	for i = 5, 1, -1 do
		if range <= radii[i] then return i end
	end
	return 0
end
function M.new()
	local s = { inner = {}, track = {}, next_iff = 0 }
	function s:reset()
		for i = #self.inner, 1, -1 do self.inner[i] = nil end
		for i = #self.track, 1, -1 do self.track[i] = nil end
		self.next_iff = 0
	end
	-- Classify every file, then fill the globe priority lists in shoot-list
	-- order (friendlies never enter the shoot list). Returns one file that has
	-- entered globe 2 or 3 and still needs a directed IFF interrogation.
	function s:update(computer, get)
		local radii = M.radii(get)
		computer.globes = radii
		self:reset_lists()
		for _, t in pairs(computer.tracks) do
			t.globe = M.globe(radii, t.current_range or t.range)
		end
		computer.globe_priority = self
		if not computer.power or computer.search_mode ~= 'AUTO' then return end
		local primary, secondary = computer.selected, computer.secondary
		local candidate = nil
		for _, t in ipairs(computer.shoot_list) do
			local g = t.globe or 0
			if t.id ~= primary and t.id ~= secondary and finite(t.native_id) and t.native_id > 0 then
				if g >= 4 and #self.inner < M.inner_slots then
					self.inner[#self.inner + 1] = t.native_id
				elseif g >= 3 and #self.track < M.track_slots then
					self.track[#self.track + 1] = t.native_id
				end
			end
			-- Globe 2 asks for a mid-level ID; globe 3 for high-confidence BVR ID.
			if not candidate and g >= 2 and t.iff ~= 1 and not t.globe_iff_requested then candidate = t end
		end
		if candidate and computer.clock >= self.next_iff then return candidate end
	end
	function s:reset_lists()
		for i = #self.inner, 1, -1 do self.inner[i] = nil end
		for i = #self.track, 1, -1 do self.track[i] = nil end
	end
	-- A refused request (IFF unavailable) is retried after the same spacing.
	function s:interrogated(track, now, accepted)
		track.globe_iff_requested = accepted == true
		self.next_iff = now + M.iff_interval_s
	end
	return s
end
return M
