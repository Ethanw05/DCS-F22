-- GPL-3.0-or-later. ICAW adapter: existing health/status parameters in, the
-- up-front display list, fuel-state and HUD "CAUT" parameters out.
-- Every message is driven by a parameter another owner already publishes; a
-- parameter that is absent reads 0 and lists nothing.
local Model = dofile(LockOn_Options.script_path .. 'Systems/ICAW_Model.lua')
local Faults = dofile(LockOn_Options.script_path .. 'Systems/Fault_Registry.lua')
local M = { model = Model, LB_PER_KG = 2.20462262, joker_step_kg = 100, joker_limit_kg = 12000,
    blink_period = .5, checklist_command = 11222 }
local finite = Faults.finite

-- Message id -> parameters that list it when equal to 1.
local flags = {
    GPS_FAIL = { 'F22_GPS_FAILURE' },
    EA_FAIL = { 'F22_ECM_FAILED' },
    CM_FAIL = { 'F22_CM_FAILURE' },
    TAWS_FAIL = { 'F22_TAWS_FAILED' },
    ABOS_LOW = { 'F22_ABOS_LOW' },
    ECS_FAIL = { 'F22_ECS_FAILURE' },
    AIR_COOLING = { 'F22_ICAW_AIR_COOLING', 'F22_COOLING_FAILURE' },
    C_BLEED_HOT = { 'F22_ICAW_C_BLEED_HOT' },
    CABIN_PRESSURE = { 'F22_ICAW_CABIN_PRESSURE' },
    OBOGS_FAIL = { 'F22_ICAW_OBOGS_FAIL', 'F22_OXYGEN_FAILURE' },
    FEED_L = { 'EFM_L_FEED_LOW' },
    FEED_R = { 'EFM_R_FEED_LOW' },
    XFER_FAIL = { 'F22_TRANSFER_FAILURE' },
    APU_FAIL = { 'APU_FAILURE', 'EFM_APU_ABORT' },
    BATT_FAIL = { 'BATTERY_FAILURE' },
    CNI_BACKUP = { 'F22_CNI_BACKUP' },
    APU_RUN = { 'APU_READY' },
    EXT_PWR = { 'GROUND_POWER' },
    AAR_RDY = { 'AAR_READY' },
    FLAPS = { 'FLAPS_DOWN' },
    EA_XMIT = { 'ECM_ARG' },
    CHAFF_EMPTY = { 'CHAFF_LIGHT' },
    FLARE_EMPTY = { 'FLARE_LIGHT' },
}
-- Message id -> { selected-on parameter, ready parameter }: listed while the
-- equipment is selected and supplied but its receiver/sensor is not ready.
local equipment = {
    RW_DEGD = { 'F22_RWR_POWER', 'F22_RWR_READY' },
    MLD_FAIL = { 'F22_MWS_POWER', 'F22_MWS_READY' },
    IRST_FAIL = { 'F22_IRST_POWER', 'F22_IRST_READY' },
}
local gins_failures = { 'FAILURE', 'POWER_FAILURE', 'ATTITUDE_FAILURE', 'HEADING_FAILURE', 'POSITION_FAILURE' }

local function any(get, names)
    for index = 1, #names do if get(names[index]) == 1 then return true end end
    return false
end
local function gins_failed(get)
    for channel = 1, 2 do
        for index = 1, #gins_failures do
            if get('F22_GINS_' .. channel .. '_' .. gins_failures[index]) == 1 then return true end
        end
    end
    return false
end
-- The radar array reports a 0..1 health once known; thermal shutdown fails it.
local function radar_states(get, states)
    local health = get('F22_AESA_ARRAY_HEALTH')
    local known = get('F22_AESA_ARRAY_KNOWN') == 1 and finite(health) and health >= 0 and health <= 1
    local failed = known and health < .1
    states.RADAR_FAIL = failed
    states.RADAR_DEGD = known and not failed and health < .999
end

-- get/put: parameter access. send(device_name, command, value): cockpit action.
function M.new(get, put, send)
    local self = { icaw = Model.new(), states = {}, fuel = {}, joker_kg = 0, texts = {}, classes = {},
        powered = false, detail = false }
    for line = 1, Model.lines do
        put('F22_ICAW_LINE_' .. line, ''); put('F22_ICAW_CLASS_' .. line, 0)
    end
    put('F22_ICAW_PAGE_TEXT', ''); put('F22_FUEL_STATE_TEXT', ''); put('F22_ICAW_SELECTED_TEXT', '')
    put('F22_CNI_DETAIL', 0)
    put('F22_JOKER_KG_REQUEST', 0); put('F22_HUD_CAUT', 0); put('F22_ICAW_CHECKLIST_VIEW', 5)

    local function collect(now, input)
        local states = self.states
        for index = 1, #Model.catalogue do states[Model.catalogue[index].id] = false end
        local records = input.faults and input.faults.records
        for id, index in pairs(Faults.index) do
            local record = records and records[index]
            if states[id] ~= nil then states[id] = record ~= nil and record.valid and record.active end
        end
        for id, names in pairs(flags) do states[id] = any(get, names) end
        for id, pair in pairs(equipment) do states[id] = get(pair[1]) == 1 and get(pair[2]) == 0 end
        radar_states(get, states)
        states.AP_FAIL = input.ap_event == true or get('F22_AP_FAIL') == 1
        states.IMU_FAIL = gins_failed(get)
        states.ADS_FAIL = get('EFM_AIRDATA_VALID') == 1 and get('EFM_AIRDATA_HEALTH') == 1
        states.AVI_HOT = get('EFM_ENVIRONMENT_VALID') == 1 and get('EFM_THERMAL_FAULT') == 1
        states.APU_START = get('APU_SPOOL') == 1
        states.SPD_BRK = get('SPD_BRK_LIGHT') > .05
        local fuel = Model.fuel_states(input.fuel_lb, self.joker_kg * M.LB_PER_KG,
            get('F22_BINGO_KG_REQUEST') * M.LB_PER_KG, self.fuel)
        states.EMER_FUEL, states.MIN_FUEL, states.BINGO, states.JOKER =
            fuel.EMER_FUEL, fuel.MIN_FUEL, fuel.BINGO, fuel.JOKER
        return states
    end
    local function publish_fuel(input)
        local known = finite(input.fuel_lb) and input.fuel_lb >= 0
        local code = Model.fuel_code(self.fuel)
        put('F22_FUEL_TOTAL_VALID', known and 1 or 0)
        put('F22_FUEL_TOTAL_LB', known and input.fuel_lb or 0)
        put('F22_JOKER_KG_REQUEST', self.joker_kg)
        put('F22_JOKER_LB', self.joker_kg * M.LB_PER_KG)
        put('F22_BINGO_LB', math.max(0, get('F22_BINGO_KG_REQUEST')) * M.LB_PER_KG)
        put('F22_FUEL_STATE', code)
        if code ~= self.fuel_code then
            self.fuel_code = code
            put('F22_FUEL_STATE_TEXT', ({ [0] = '', 'JOKER', 'BINGO', 'MIN FUEL', 'EMER FUEL' })[code])
        end
    end
    local function publish_list(now)
        local icaw = self.icaw
        local blink_on = now % M.blink_period < M.blink_period * .6
        for line = 1, Model.lines do
            local record = self.powered and icaw:line(line) or nil
            local text = record and record.text or ''
            -- An unacknowledged caution or warning flashes until acknowledged.
            local class = record and (record.acknowledged or record.class < Model.CAUTION or blink_on)
                and record.class or 0
            if self.texts[line] ~= text then self.texts[line] = text; put('F22_ICAW_LINE_' .. line, text) end
            if self.classes[line] ~= class then self.classes[line] = class; put('F22_ICAW_CLASS_' .. line, class) end
        end
        local count = self.powered and #icaw.order or 0
        local pages = icaw.pages + 1 -- The final page carries the extra CNI and flight readouts.
        local page_text = self.powered and string.format('PAGE %d/%d', self.detail and pages or icaw.page, pages) or ''
        if page_text ~= self.page_text then self.page_text = page_text; put('F22_ICAW_PAGE_TEXT', page_text) end
        put('F22_CNI_DETAIL', self.detail and 1 or 0)
        put('F22_ICAW_POWERED', self.powered and 1 or 0)
        put('F22_ICAW_COUNT', count)
        put('F22_ICAW_PAGE', icaw.page); put('F22_ICAW_PAGES', icaw.pages)
        put('F22_ICAW_WARNINGS', self.powered and icaw.counts[Model.WARNING] or 0)
        put('F22_ICAW_CAUTIONS', self.powered and icaw.counts[Model.CAUTION] or 0)
        put('F22_ICAW_ADVISORIES', self.powered and icaw.counts[Model.ADVISORY] or 0)
        put('F22_ICAW_ATTENTION', self.powered and icaw.attention or 0)
        -- "CAUT" in the HUD while a caution (or warning) is unacknowledged.
        put('F22_HUD_CAUT', self.powered and icaw.attention > 0 and 1 or 0)
    end

    -- input: { powered, faults = Fault_Registry instance, fuel_lb, ap_event }.
    function self:update(now, input)
        if not finite(now) then return end
        if not input.powered then
            if self.powered then self.icaw:clear() end
            self.powered, self.detail = false, false
            self.fuel.EMER_FUEL, self.fuel.MIN_FUEL, self.fuel.BINGO, self.fuel.JOKER = false, false, false, false
        else
            self.powered = true
            local previous_alerts = self.icaw.alerts
            self.icaw:update(now, collect(now, input))
            if self.icaw.alerts ~= previous_alerts then self.detail = false end
        end
        publish_fuel(input); publish_list(now)
    end
    function self:attention() return self.powered and self.icaw.attention or 0 end
    -- Count of caution/warning onsets; a change re-arms the "caution" voice cue.
    function self:alerts() return self.icaw.alerts end
    function self:acknowledge() self.icaw:acknowledge() end
    function self:next_page()
        if not self.powered then return end
        if self.detail then
            self.detail = false
        else
            self.detail = self.icaw.page == self.icaw.pages
            self.icaw:next_page()
        end
    end
    function self:adjust_joker(delta_kg)
        if not finite(delta_kg) then return end
        self.joker_kg = math.max(0, math.min(M.joker_limit_kg, self.joker_kg + delta_kg))
        put('F22_JOKER_KG_REQUEST', self.joker_kg)
    end
    function self:set_joker(kg)
        if not finite(kg) or kg < 0 or kg > M.joker_limit_kg then return false end
        self.joker_kg = kg; put('F22_JOKER_KG_REQUEST', kg); return true
    end
    -- Checklist link: the first listed message's reference on a head-down
    -- display. Returns the selected record (nil: the FAULTS list is opened).
    function self:open_checklist()
        if not self.powered then return end
        local record = self.icaw:top()
        self.selected = record and record.ref and record or nil
        put('F22_ICAW_CHECKLIST_VIEW', self.selected and 6 or 5)
        if self.selected and self.selected.fault then put('F22_FAULT_SELECTED', Faults.index[self.selected.fault]) end
        put('F22_ICAW_SELECTED_TEXT', self.selected and self.selected.text or '')
        send('MFD_SYSTEM', M.checklist_command, 1); send('MFD_SYSTEM', M.checklist_command, 0)
        return self.selected
    end
    function self:clear_selection() self.selected = nil; put('F22_ICAW_SELECTED_TEXT', '') end
    return self
end
return M
