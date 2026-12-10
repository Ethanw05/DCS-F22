-- GPL-3.0-or-later. Own warning policy; not a certified or recovered F-22 TAWS.
local M = { names = { "pull_up", "roll_left", "roll_right", "altitude", "flight_controls", "caution", "terrain" } }
local Faults = dofile(LockOn_Options.script_path .. 'Systems/Fault_Registry.lua')
local finite = Faults.finite
local Altitude = dofile(LockOn_Options.script_path .. "Systems/Altitude_Alerts.lua")
local Escape = dofile(LockOn_Options.script_path .. "Systems/Terrain_Escape.lua")
function M.new()
	return setmetatable({
        faults = Faults.new(),
        unavailable_terrain = {valid = false},
		terrain_pending = nil,
		terrain_since = 0,
		terrain_until = -1,
		terrain_call = nil,
		terrain_priority = 0,
		altitude = Altitude.new(),
		fault_since = nil,
		caution_since = nil,
		last = {},
	}, { __index = M })
end
function M:update(s, height, visible)
	local now = s.now
	if not finite(now) then
		return { text = "", priority = 0 }
	end
	-- The owner (Pilot_Warning_System) rebuilds this receiver on clock regression
	-- and does not call update while unpowered.
    self.faults:update(now, s.conditions)
    local fcs=self.faults.records[Faults.index.FCS]
    if self.fcs_occurrence ~= fcs.occurrence then self.fault_ack = false;self.fcs_occurrence = fcs.occurrence end
    local flight_valid = s.valid and not s.ground
    local terrain = self.unavailable_terrain
    if flight_valid then
        self.terrain_engine = self.terrain_engine or Escape.new()
        terrain = self.terrain_engine:update(s, height, visible)
    else
        self.altitude_visual_until = -1
    end
	local call = terrain.call
	local impact = terrain.impact and math.max(0, terrain.impact - math.max(0, now - (terrain.time or now))) or nil
	if not terrain.valid then
		self.terrain_call = nil
		self.terrain_priority = 0
		self.terrain_until = -1
		self.terrain_pending = nil
	else
		if call ~= self.terrain_pending then
			self.terrain_pending = call
			self.terrain_since = now
		end
		local urgent = terrain.priority == 3
		local change_urgent = urgent and self.terrain_priority == 3
		if call and (now - self.terrain_since >= 0.2 or change_urgent or (urgent and impact and impact <= 2)) then
			self.terrain_call = call
			self.terrain_priority = terrain.priority
			self.terrain_until = now + 0.6
		elseif not call then
			-- A viable recovery clears the call; do not substitute another
			-- PULL UP after the terrain-intersection condition is gone.
			self.terrain_call = nil
			self.terrain_priority = 0
			self.terrain_until = -1
		end
		if now > self.terrain_until then
			self.terrain_call = nil
			self.terrain_priority = 0
		end
	end
    local altitude_active = self.altitude:update(s, flight_valid)
    local altitude_ticket = self.altitude.selected
    if altitude_ticket ~= self.altitude_ticket then
        self.last.altitude = nil
        self.altitude_ticket = altitude_ticket
    end
	if fcs.valid and fcs.active and s.airborne==true then
		self.fault_since = self.fault_since or now
	else
		self.fault_since = nil
		-- Keep the acknowledgement across a validity gap; only a valid clear
		-- (or a new occurrence, above) ends it.
		if fcs.valid and not fcs.active then self.fault_ack = false end
	end
    -- ICAW cautions without a registry record (RADAR FAIL, RW DEGD, ...) use
    -- the same "caution" cue; s.icaw_* are the owner's previous-frame counts.
    local caution = self.faults.attention > 0 or (s.icaw_attention or 0) > 0
    local occurrence = self.faults.occurrence + (s.icaw_alerts or 0)
    if self.caution_occurrence ~= occurrence then
        self.caution_ack = false
        self.caution_since = nil
        self.last.caution = nil
        self.caution_occurrence = occurrence
    end
	if caution then
		self.caution_since = self.caution_since or now
	else
		self.caution_since = nil
		self.caution_ack = false
	end
	local selected, priority
    local ap = s.ap_event
    self.ap_current = ap
    local ap_pending = ap and (ap.epoch~=self.ap_played_epoch or ap.ticket~=self.ap_played_ticket)
    local function fire_visible(id)
        local record = self.faults.records[Faults.index[id]]
        return record.valid and record.active
    end
    local left, right = fire_visible('FIRE_L'), fire_visible('FIRE_R')
    local fire = left and right and 'L R ENGINE FIRE'
        or left and self.faults.records[Faults.index.FIRE_L].label
        or right and self.faults.records[Faults.index.FIRE_R].label
	if self.terrain_call then
		selected = self.terrain_call
		priority = self.terrain_priority
    elseif fire then
        selected, priority = fire, 1
	elseif ap_pending or self.fault_since and now - self.fault_since >= 0.5 then
		selected = "flight_controls"
		priority = 1
	elseif
        altitude_active or now < (self.altitude_visual_until or -1)
	then
		selected = "altitude"
		priority = 1
	elseif self.caution_since and now - self.caution_since >= 2 then
		selected = "caution"
		priority = 1
	end
	-- A caution is annunciated by the HUD "CAUT" legend (F22_HUD_CAUT) and the
	-- ICAW list; only named warnings own the HUD warning text.
	local text = selected and selected ~= "caution" and selected:upper():gsub("_", " ") or ""
    local function due(name, delay)
        return now - (self.last[name] or -100) > delay
    end
    local event, audio_priority
    if not s.audio_busy then
        if self.terrain_call and self.terrain_priority == 3 then
            if self.spoken ~= self.terrain_call or due(self.terrain_call, 2.5) then
                event, audio_priority = self.terrain_call, 3
            end
        elseif not s.missile_warning then
            if self.terrain_call and due(self.terrain_call, 5) then
                event = self.terrain_call
            elseif ap_pending or self.fault_since and now - self.fault_since >= 0.5
                and not self.fault_ack and due("flight_controls", 15) then
                event = "flight_controls"
            elseif altitude_active and due("altitude", 2) then
                event = "altitude"
            elseif self.caution_since and now - self.caution_since >= 2
                and not self.caution_ack and due("caution", 30) then
                event = "caution"
            end
            audio_priority = event and 1 or nil
        end
    end
	return { text = text, priority = priority or 0, event = event, audio_priority = audio_priority,
        impact = impact, terrain = terrain,
        altitude_ticket = altitude_ticket, altitude_label = self.altitude.label,
        ap_event = event=='flight_controls' and ap_pending and ap or nil }
end
function M:played(name, now, ticket, ap)
	if not name or not finite(now) then return end
	if name == "altitude" then
        if not finite(ticket) or ticket<1 or ticket>16777215 or ticket%1~=0 then return end
        self.altitude:played(ticket)
        -- A late confirmation belongs to its original occurrence. It cannot
        -- consume or rate-limit a different event selected while speech started.
        if ticket~=self.altitude_ticket then return end
        self.altitude_visual_until = now + 3
    end
	self.last[name] = now
	self.spoken = name
    if name=='flight_controls' and ap then self.ap_played_epoch,self.ap_played_ticket=ap.epoch,ap.ticket end
end
-- An accepted clip whose playback status could not be read: rate-limit the
-- call like a delivered one, but withhold the altitude/AP delivery acknowledgement.
function M:inferred(name, now)
	if not name or not finite(now) then return end
	self.last[name] = now
	self.spoken = name
end
function M:acknowledge()
    if self.ap_current then
        self.ap_played_epoch,self.ap_played_ticket=self.ap_current.epoch,self.ap_current.ticket
    end
    self.faults:acknowledge()
	self.fault_ack = self.fault_since ~= nil
	self.caution_ack = self.caution_since ~= nil
	self.altitude:played(self.altitude_ticket)
	self.altitude_visual_until = -1
end
return M
