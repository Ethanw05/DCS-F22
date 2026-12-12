-- GPL-3.0-or-later. Pilot-selected CNI function states and the CNI summary
-- published for the up-front displays (F22_CNI_*). Game simulation only.
--
-- Public sources for the function list:
--   AFMAN 11-2F-22A Vol 3: IFF transponder Mode 3/C ("IFF SET M3 7700 C",
--   radio failure Mode 3C 7600, Mode C may be turned off), a separate
--   interrogator (IFFI), Mode 5, TACAN incl. air-to-air, ILS, GINS, a
--   true-north heading reference north of 70N / south of 60S.
--   Avionics Handbook ch.32 (CRC 2001) 32.3.3: after loss of main avionics the
--   CNI system reconfigures to backup UHF voice, TACAN, ILS and Mk XII IFF.
--
-- What the game can do with these states:
--   * The transponder on/off request (F22_IFF_RESPONDER_REQUESTED) is the only
--     reply control the host IFF service has. Mode 1/2/3A/C/4/5 enables and the
--     Mode 3 code are cockpit states for display; the host has no squawk code.
--   * The interrogator inhibit (F22_CNI_IFFI_INHIBIT) is read by Radar_IFF and
--     stops AUTO, scan and line-of-sight interrogation. The selected
--     interrogation modes do not change what a reply contains.
local M = {}
M.true_north_latitude = 70 -- degrees; true heading reference advised north of this
M.true_south_latitude = -60 -- and south of this
M.emergency_code, M.radio_failure_code, M.default_code = 7700, 7600, 1200
M.backup_delay = 1 -- seconds a supply change must persist before reconfiguring
M.modes = { "M1", "M2", "M3A", "M4", "M5" }
-- Interrogated-mode selection cycle: both, Mode 4, Mode 5, none (standby).
M.interrogator_text = { [0] = "INTG STBY", "INTG M4", "INTG M5", "INTG M4+M5" }

-- A Mode 3/A code is four octal digits, written here as a decimal number 0..7777.
function M.code_valid(value)
    if type(value) ~= "number" or value ~= value or value % 1 ~= 0 or value < 0 or value > 7777 then return false end
    for _ = 1, 4 do
        if value % 10 > 7 then return false end
        value = math.floor(value / 10)
    end
    return true
end

-- Loss of main avionics: a generator is offline with no APU generator covering
-- it, or the avionics cooling fault is set. Battery-only power is therefore
-- backup too. Unpowered or unknown supply is not "backup" (everything is off).
function M.supply_lost(get)
    if get("F22_ELECTRICAL_VALID") ~= 1 or get("MAIN_POWER") ~= 1 then return false end
    if get("EFM_THERMAL_FAULT") == 1 then return true end
    return (get("L_GEN_POWER") ~= 1 or get("R_GEN_POWER") ~= 1) and get("APU_POWER") ~= 1
end

function M.true_advised(latitude)
    return type(latitude) == "number" and latitude == latitude
        and (latitude > M.true_north_latitude or latitude < M.true_south_latitude)
end

function M.new(get, put, latitude)
    local s = { code = M.default_code, mode_c = true, emergency = false, saved = nil,
        enabled = { M1 = false, M2 = false, M3A = true, M4 = true, M5 = true },
        interrogate = 3, backup = false, clock = 0, changed_at = nil, published_at = nil }
    local written = {}
    local function out(key, value)
        if written[key] ~= value then
            written[key] = value
            put(key, value)
        end
    end
    function s:set_code(value)
        if not M.code_valid(value) then return false end
        self.code, self.emergency, self.saved = value, value == M.emergency_code, nil
        self.enabled.M3A = true
        return true
    end
    function s:toggle_mode_c() self.mode_c = not self.mode_c end
    function s:toggle(mode)
        if self.enabled[mode] == nil then return false end
        self.enabled[mode] = not self.enabled[mode]
        return true
    end
    -- EMERG: Mode 3/A 7700 with altitude reporting. Selecting it again restores
    -- the code and Mode 3/C selections it replaced.
    function s:toggle_emergency()
        if self.emergency then
            local saved = self.saved or { code = M.default_code, mode_c = self.mode_c, m3a = true }
            self.code, self.mode_c, self.enabled.M3A = saved.code, saved.mode_c, saved.m3a
            self.emergency, self.saved = false, nil
            return false
        end
        self.saved = { code = self.code, mode_c = self.mode_c, m3a = self.enabled.M3A }
        self.code, self.mode_c, self.enabled.M3A, self.emergency = M.emergency_code, true, true, true
        return true
    end
    -- Radio failure quick entry: Mode 3/C 7600.
    function s:radio_failure()
        self.code, self.mode_c, self.enabled.M3A = M.radio_failure_code, true, true
        self.emergency, self.saved = false, nil
    end
    function s:cycle_interrogator()
        self.interrogate = (self.interrogate - 1) % 4
    end
    -- Mk XII backup has no Mode 5; the selection is kept for recovery.
    function s:mode_active(mode)
        return self.enabled[mode] and not (mode == "M5" and self.backup)
    end
    function s:summary()
        if get("F22_IFF_RESPONDER_REQUESTED") ~= 1 then return "STBY" end
        local parts = {}
        if self:mode_active("M1") then parts[#parts + 1] = "1" end
        if self:mode_active("M2") then parts[#parts + 1] = "2" end
        if self.enabled.M3A then parts[#parts + 1] = self.mode_c and "3A/C" or "3A"
        elseif self.mode_c then parts[#parts + 1] = "C" end
        if self:mode_active("M4") then parts[#parts + 1] = "4" end
        if self:mode_active("M5") then parts[#parts + 1] = "5" end
        return #parts > 0 and table.concat(parts, " ") or "NO MODE"
    end
    local function reconfigure(self, now)
        local lost = M.supply_lost(get)
        if lost == self.backup then self.changed_at = nil; return end
        if now < (self.changed_at or now) then self.changed_at = now end -- clock restart
        self.changed_at = self.changed_at or now
        if now - self.changed_at >= M.backup_delay then self.backup, self.changed_at = lost, nil end
    end
    function s:publish()
        local on = get("F22_IFF_RESPONDER_REQUESTED") == 1
        out("F22_CNI_BACKUP", self.backup and 1 or 0)
        out("F22_CNI_LINK16_AVAILABLE", self.backup and 0 or 1)
        out("F22_CNI_IFFI_AVAILABLE", self.backup and 0 or 1)
        out("F22_CNI_IFFI_MODES", self.interrogate)
        out("F22_CNI_IFFI_INHIBIT", (self.backup or self.interrogate == 0) and 1 or 0)
        out("F22_CNI_IFFI_TEXT", self.backup and "INTG BACKUP N/A" or M.interrogator_text[self.interrogate])
        -- 0 standby, 1 normal, 2 emergency 7700, 3 radio failure 7600.
        out("F22_CNI_IFF_STATE", not on and 0 or self.code == M.emergency_code and self.enabled.M3A and 2
            or self.code == M.radio_failure_code and self.enabled.M3A and 3 or 1)
        out("F22_CNI_IFF_EMERG", self.emergency and 1 or 0)
        out("F22_CNI_IFF_TEXT", self:summary())
        out("F22_CNI_SQUAWK", self.code)
        -- Text parameters carry a letter prefix: an all-digit string may be
        -- stored as a number by the parameter host.
        out("F22_CNI_SQUAWK_TEXT", string.format("M3 %04d", self.code))
        out("F22_CNI_MODE_C", self.mode_c and 1 or 0)
        for index = 1, #M.modes do
            local mode = M.modes[index]
            out("F22_CNI_IFF_" .. mode, self:mode_active(mode) and 1 or 0)
        end
        local channel, band, mode = get("F22_TCN_CHANNEL"), get("F22_TCN_BAND"), get("F22_TCN_MODE")
        local air = mode == 3 or mode == 4
        out("F22_CNI_TCN_CHANNEL", channel)
        out("F22_CNI_TCN_BAND", band)
        out("F22_CNI_TCN_AA", air and 1 or 0)
        out("F22_CNI_TCN_TEXT", mode == 0 and "TCN OFF"
            or string.format("TCN %03d%s%s", channel, band == 1 and "Y" or "X", air and " A/A" or ""))
        local khz = get("F22_ILS_FREQ_KHZ")
        out("F22_CNI_ILS_KHZ", khz)
        out("F22_CNI_ILS_TEXT", string.format("ILS %.2f", khz / 1000))
        local source = get("F22_GINS_NAV_SOURCE")
        out("F22_CNI_GINS_SOURCE", source)
        out("F22_CNI_GINS_TEXT", (source == 1 or source == 2) and "GINS " .. source or "GINS --")
        local reference = get("F22_NAV_REFERENCE")
        local ok, value = false, nil
        if latitude then ok, value = pcall(latitude) end
        out("F22_CNI_HDG_REF", reference)
        out("F22_CNI_TRUE_ADVISED", ok and reference == 1 and M.true_advised(value) and 1 or 0)
    end
    -- now: a monotonic seconds clock. Publishing is limited to 10 Hz unless a
    -- pilot action asks for it (force).
    function s:update(now, force)
        if type(now) ~= "number" or now ~= now then return end
        if now < self.clock then self.published_at, self.changed_at = nil, nil end
        self.clock = now
        if not force and self.published_at and now - self.published_at < .1 then return end
        self.published_at = now
        reconfigure(self, now)
        self:publish()
    end
    return s
end
return M
