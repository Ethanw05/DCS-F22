-- GPL-3.0-or-later. Integrated Caution, Advisory and Warning (ICAW) list policy.
-- Game simulation only. Public sources:
--   AFMAN 11-2F-22A Vol 3: the system name, the message style ("A/P FAIL",
--   "RADAR FAIL", "RW DEGD", "IMU FAIL", "MLD FAIL") and the fuel states
--   (Joker/Bingo pilot-set, Minimum Fuel 2,100 lb or less, Emergency Fuel
--   1,200 lb or less).
--   Published 2010 Alaska accident report: cautions "C BLEED HOT", "OBOGS
--   FAIL", "CABIN PRESSURE", "AIR COOLING".
--   1990s programme description: up to 12 messages on an up-front display,
--   the remainder on sub-pages.
-- Message classes, order inside the list, the onset delays and every message
-- that is not quoted above are this mod's own choices.
local M = { lines = 12, ADVISORY = 1, CAUTION = 2, WARNING = 3,
    normal_recovery_lb = 2500, minimum_fuel_lb = 2100, emergency_fuel_lb = 1200 }
local W, C, A = M.WARNING, M.CAUTION, M.ADVISORY
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)

-- id: state key supplied by the owner. fault: Fault_Registry id with a FAULT
-- REFERENCE page. delay: seconds the cause must persist. latch: a momentary
-- event stays listed until acknowledged. ref: mod workflow reference line.
M.catalogue = {
    { id = 'FIRE_L', text = 'L ENG FIRE', class = W, fault = 'FIRE_L', ref = 'ENGINE INDICATIONS - CHECK' },
    { id = 'FIRE_R', text = 'R ENG FIRE', class = W, fault = 'FIRE_R', ref = 'ENGINE INDICATIONS - CHECK' },
    { id = 'FCS', text = 'FCS FAIL', class = W, fault = 'FCS', ref = 'FLIGHT CONTROLS - CHECK' },
    { id = 'GEN_L', text = 'L GEN FAIL', class = C, fault = 'GEN_L', ref = 'ELECTRICAL SUPPLY - CHECK' },
    { id = 'GEN_R', text = 'R GEN FAIL', class = C, fault = 'GEN_R', ref = 'ELECTRICAL SUPPLY - CHECK' },
    { id = 'HYD_L', text = 'L HYD PRESS', class = C, fault = 'HYD_L', ref = 'GEAR / BRAKES / CONTROLS - CHECK' },
    { id = 'HYD_R', text = 'R HYD PRESS', class = C, fault = 'HYD_R', ref = 'GEAR / BRAKES / CONTROLS - CHECK' },
    { id = 'OIL_L', text = 'L OIL PRESS', class = C, fault = 'OIL_L', ref = 'ENGINE INDICATIONS - CHECK' },
    { id = 'OIL_R', text = 'R OIL PRESS', class = C, fault = 'OIL_R', ref = 'ENGINE INDICATIONS - CHECK' },
    { id = 'CANOPY', text = 'CANOPY UNLK', class = C, fault = 'CANOPY', ref = 'CANOPY POSITION - CHECK' },
    { id = 'AP_FAIL', text = 'A/P FAIL', class = C, latch = true, ref = 'ALTITUDE HOLD A/P - RESET' },
    { id = 'RADAR_FAIL', text = 'RADAR FAIL', class = C, delay = 2, ref = 'RADAR POWER / COOLING - CHECK' },
    { id = 'RADAR_DEGD', text = 'RADAR DEGD', class = C, delay = 2, ref = 'RADAR ARRAY HEALTH - CHECK' },
    { id = 'RW_DEGD', text = 'RW DEGD', class = C, delay = 2, ref = 'RADAR WARNING - CHECK DEF PAGE' },
    { id = 'MLD_FAIL', text = 'MLD FAIL', class = C, delay = 2, ref = 'MISSILE LAUNCH DETECT - CHECK' },
    { id = 'IMU_FAIL', text = 'IMU FAIL', class = C, delay = 1, ref = 'GINS REFERENCES - SELECT OTHER' },
    { id = 'GPS_FAIL', text = 'GPS FAIL', class = C, delay = 1, ref = 'NAV ACCURACY - MONITOR' },
    { id = 'ADS_FAIL', text = 'ADS FAIL', class = C, delay = 1, ref = 'AIR DATA - CROSSCHECK SFG' },
    { id = 'EA_FAIL', text = 'EA FAIL', class = C, delay = 2, ref = 'DEFENSIVE SYSTEMS - CHECK' },
    { id = 'CM_FAIL', text = 'CM FAIL', class = C, delay = 2, ref = 'EXPENDABLES - CHECK DEF PAGE' },
    { id = 'IRST_FAIL', text = 'IRST FAIL', class = C, delay = 2, ref = 'IRST POWER - CHECK' },
    { id = 'TAWS_FAIL', text = 'TAWS FAIL', class = C, delay = 2, ref = 'TERRAIN WARNING NOT AVAILABLE' },
    -- Mod-specific name: backup oxygen bottle below the 900 PSI minimum (AFMAN 11-2F-22AV3 3.4).
    { id = 'ABOS_LOW', text = 'ABOS LOW', class = C, delay = 2, ref = 'BACKUP OXYGEN - CHECK BOTTLE PRESSURE' },
    { id = 'AVI_HOT', text = 'AVI HOT', class = C, delay = 1, ref = 'COOLING / ECS - CHECK' },
    { id = 'ECS_FAIL', text = 'ECS FAIL', class = C, delay = 1, ref = 'COOLING / ECS - CHECK' },
    { id = 'AIR_COOLING', text = 'AIR COOLING', class = C, delay = 1, ref = 'COOLING / ECS - CHECK' },
    { id = 'C_BLEED_HOT', text = 'C BLEED HOT', class = C, delay = 1, ref = 'BLEED AIR / ECS - CHECK' },
    { id = 'CABIN_PRESSURE', text = 'CABIN PRESSURE', class = C, delay = 1, ref = 'CABIN ALTITUDE - CHECK / DESCEND' },
    { id = 'OBOGS_FAIL', text = 'OBOGS FAIL', class = C, delay = 1, ref = 'OXYGEN BACKUP - CHECK' },
    { id = 'FEED_L', text = 'L FEED LOW', class = C, delay = 2, ref = 'FUEL PAGE - CHECK FEED' },
    { id = 'FEED_R', text = 'R FEED LOW', class = C, delay = 2, ref = 'FUEL PAGE - CHECK FEED' },
    { id = 'XFER_FAIL', text = 'XFER FAIL', class = C, delay = 1, ref = 'FUEL PAGE - CHECK TRANSFER' },
    { id = 'APU_FAIL', text = 'APU FAIL', class = C, delay = 1, ref = 'ELECTRICAL SUPPLY - CHECK' },
    { id = 'BATT_FAIL', text = 'BATT FAIL', class = C, delay = 1, ref = 'ELECTRICAL SUPPLY - CHECK' },
    { id = 'EMER_FUEL', text = 'EMER FUEL', class = A, ref = 'LAND AS SOON AS POSSIBLE' },
    { id = 'MIN_FUEL', text = 'MIN FUEL', class = A, ref = 'DECLARE MINIMUM FUEL' },
    { id = 'BINGO', text = 'BINGO', class = A, ref = 'RETURN TO BASE' },
    { id = 'JOKER', text = 'JOKER', class = A, ref = 'TERMINATE EVENT' },
    { id = 'CNI_BACKUP', text = 'CNI BACKUP', class = A, ref = 'BACKUP UHF / TACAN / ILS / IFF ONLY' },
    { id = 'APU_START', text = 'APU START', class = A },
    { id = 'APU_RUN', text = 'APU RUN', class = A },
    { id = 'EXT_PWR', text = 'EXT PWR', class = A },
    { id = 'AAR_RDY', text = 'AAR RDY', class = A },
    { id = 'SPD_BRK', text = 'SPD BRK', class = A },
    { id = 'FLAPS', text = 'FLAPS', class = A },
    { id = 'EA_XMIT', text = 'EA XMIT', class = A },
    { id = 'CHAFF_EMPTY', text = 'CHAFF EMPTY', class = A },
    { id = 'FLARE_EMPTY', text = 'FLARE EMPTY', class = A },
}
M.index = {}
for index, definition in ipairs(M.catalogue) do M.index[definition.id] = index end

-- Pilot-set Joker and Bingo plus the two fixed AFMAN states. Only the most
-- severe of each pair is listed. Unknown quantity lists nothing.
function M.fuel_states(total_lb, joker_lb, bingo_lb, out)
    out = out or {}
    local known = finite(total_lb) and total_lb >= 0
    out.EMER_FUEL = known and total_lb <= M.emergency_fuel_lb
    out.MIN_FUEL = known and total_lb <= M.minimum_fuel_lb and not out.EMER_FUEL
    out.BINGO = known and finite(bingo_lb) and bingo_lb > 0 and total_lb <= bingo_lb
    out.JOKER = known and not out.BINGO and finite(joker_lb) and joker_lb > 0 and total_lb <= joker_lb
    return out
end
-- 0 none, 1 Joker, 2 Bingo, 3 Minimum Fuel, 4 Emergency Fuel.
function M.fuel_code(states)
    return states.EMER_FUEL and 4 or states.MIN_FUEL and 3 or states.BINGO and 2 or states.JOKER and 1 or 0
end

local Icaw = {}
Icaw.__index = Icaw
local function before(a, b)
    if a.class ~= b.class then return a.class > b.class end
    return a.sequence > b.sequence
end
function M.new()
    local self = setmetatable({ records = {}, order = {}, sequence = 0, alerts = 0, page = 1, pages = 1,
        attention = 0, counts = { 0, 0, 0 } }, Icaw)
    for index, definition in ipairs(M.catalogue) do
        self.records[index] = { id = definition.id, text = definition.text, class = definition.class,
            fault = definition.fault, ref = definition.ref, active = false, acknowledged = false, sequence = 0 }
    end
    return self
end
-- states[id] == true lists the message; false or nil (unknown) does not.
function Icaw:update(now, states)
    if not finite(now) then return end
    local order, count = self.order, 0
    self.attention, self.counts[1], self.counts[2], self.counts[3] = 0, 0, 0, 0
    for index, definition in ipairs(M.catalogue) do
        local record, on = self.records[index], states[definition.id] == true
        if on then
            if not record.pending or now < record.pending then record.pending = now end
            if not record.active and now - record.pending >= (definition.delay or 0) then
                self.sequence = self.sequence + 1
                record.active, record.acknowledged, record.sequence = true, false, self.sequence
                if record.class >= C then
                    self.alerts, self.page = self.alerts + 1, 1 -- a new alert returns to the first page
                end
            end
        else
            record.pending = nil
            if record.active and not (definition.latch and not record.acknowledged) then record.active = false end
        end
        if record.active then
            count = count + 1; order[count] = record
            self.counts[record.class] = self.counts[record.class] + 1
            if record.class >= C and not record.acknowledged then self.attention = self.attention + 1 end
        end
    end
    for index = #order, count + 1, -1 do order[index] = nil end
    table.sort(order, before)
    self.pages = math.max(1, math.ceil(count / M.lines))
    if self.page > self.pages then self.page = self.pages end
end
function Icaw:acknowledge()
    for index = 1, #self.records do
        local record = self.records[index]
        if record.active then record.acknowledged = true end
    end
    self.attention = 0
end
function Icaw:next_page()
    self.page = self.page % self.pages + 1
    return self.page
end
-- Record shown on a line (1..12) of the current page, or nil.
function Icaw:line(line)
    return self.order[(self.page - 1) * M.lines + line]
end
-- First listed message: the highest class, newest first.
function Icaw:top()
    return self.order[1]
end
function Icaw:clear()
    for index = 1, #self.records do
        local record = self.records[index]
        record.active, record.acknowledged, record.pending = false, false, nil
    end
    for index = #self.order, 1, -1 do self.order[index] = nil end
    self.page, self.pages, self.attention = 1, 1, 0
    self.counts[1], self.counts[2], self.counts[3] = 0, 0, 0
end
return M
