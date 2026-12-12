-- GPL-3.0-or-later. Cockpit ingress for native tactical processing.
-- DCS sensors and pilot controls stay here; fusion and display math live in C++.
local Identification = dofile(LockOn_Options.script_path .. 'Systems/Identification_State.lua')
local LinkStatus = dofile(LockOn_Options.script_path .. 'Systems/Datalink_Status.lua')
local Cue = dofile(LockOn_Options.script_path .. 'Systems/Radar_Donor_Link.lua')
local Geo = dofile(LockOn_Options.script_path .. 'Systems/EW_Geolocation.lua')
local Labels = dofile(LockOn_Options.script_path .. 'Systems/RWR_Computer.lua')
local M = {}
local prefix = 'F22_TACTICAL_INPUT_'
local fields = {
    'SOURCE', 'AGE', 'AZ', 'EL', 'SIGNAL', 'POWER_VALID', 'POWER', 'LABEL', 'GENERAL',
    'FRIENDLY', 'HOSTILE', 'IDENTITY_KNOWN', 'IDENTITY_TIME', 'HOSTILE_KNOWN', 'HOSTILE_TIME',
    'WORLD_VALID', 'WN', 'WU', 'WE', 'ORIGIN_VALID', 'ON', 'OU', 'OE', 'OT',
    'GEO_VALID', 'GEO_N', 'GEO_U', 'GEO_E', 'GEO_TIME', 'GEO_RADIUS', 'GEO_SAMPLES', 'GEO_EXPIRY', 'GEO_GROWTH',
    'GEO_STATUS',
}
local donor_fields = {
    'SOURCE', 'EPOCH', 'OBS_TIME', 'RECEIVE_TIME', 'N', 'U', 'E', 'VN', 'VU', 'VE', 'REPORTER', 'LINK',
}
local donor_keys = {'source', 'epoch', 'time', 'received', 'n', 'u', 'e', 'vn', 'vu', 've', 'reporter', 'link'}
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e12)
local function flag(value) return value and 1 or 0 end
local function numeric(value) return finite(value) and value or 0 end
local function dispatch(command, value)
    if type(dispatch_action) == 'function' then dispatch_action(nil, command, value) end
end
local function invalidate(put)
    put('F22_TACTICAL_SEQUENCE', 1)
    put('F22_TACTICAL_COUNT', 0)
    put('F22_TSD_VALID', 0)
    put('F22_DONOR_VALID', 0)
    put('F22_TACTICAL_DONOR_VALID', 0)
    put('F22_DEFENSIVE_VALID', 0)
    put('F22_DEF_OV_VALID', 0)
end
local function donor(get, now, generation)
    if get('F22_TACTICAL_NATIVE_READY') ~= 1 or get('F22_TACTICAL_NATIVE_GENERATION') ~= generation then return end
    local p = 'F22_TACTICAL_DONOR_'
    local sequence, stamp = get(p .. 'SEQUENCE'), get(p .. 'TIME')
    if not finite(sequence) or sequence < 2 or sequence % 2 ~= 0 or not finite(stamp)
        or now - stamp < -.05 or now - stamp > .25 or get(p .. 'VALID') ~= 1 then return end
    local result = {}
    for i = 1, #donor_fields do result[donor_keys[i]] = get(p .. donor_fields[i]) end
    result.observation_known = get(p .. 'OBSERVATION_KNOWN') == 1
    if sequence ~= get(p .. 'SEQUENCE') or stamp ~= get(p .. 'TIME') then return end
    return result
end
local function ownship(put, sensors)
    local ok, n, u, e = pcall(sensors.getSelfCoordinates)
    local valid = ok and finite(n) and finite(u) and finite(e)
    put(prefix .. 'POSITION_VALID', flag(valid))
    put(prefix .. 'N', valid and n or 0); put(prefix .. 'U', valid and u or 0); put(prefix .. 'E', valid and e or 0)
    local heading_ok, heading = pcall(sensors.getHeading)
    local pitch_ok, pitch = pcall(sensors.getPitch)
    local roll_ok, roll = pcall(sensors.getRoll)
    valid = heading_ok and pitch_ok and roll_ok and finite(heading) and finite(pitch) and finite(roll)
    put(prefix .. 'POSE_VALID', flag(valid))
    put(prefix .. 'HEADING', valid and -heading or 0)
    put(prefix .. 'PITCH', valid and pitch or 0); put(prefix .. 'ROLL', valid and roll or 0)
end
local function rf_values(v, c, now)
    local world, origin = c.bearing_world, c.bearing_origin
    local fix = Geo.current(c.geolocation, now)
    local valid = finite(c.source) and finite(c.age) and finite(c.az) and finite(c.el)
    v.SOURCE, v.AGE, v.AZ, v.EL = valid and c.source or 0, numeric(c.age), -numeric(c.az), numeric(c.el)
    v.SIGNAL, v.GENERAL, v.LABEL = numeric(c.signal), numeric(c.general), Labels.label_code(c.label)
    v.POWER_VALID, v.POWER = flag(finite(c.power)), numeric(c.power)
    v.FRIENDLY, v.HOSTILE = flag(c.affiliation == 1), flag(c.affiliation == 0 or c.hostile_act)
    v.IDENTITY_KNOWN, v.IDENTITY_TIME = flag(finite(c.identity_time)), numeric(c.identity_time)
    v.HOSTILE_KNOWN, v.HOSTILE_TIME = flag(finite(c.hostile_time)), numeric(c.hostile_time)
    if type(world) ~= 'table' then world = nil end
    v.WORLD_VALID = flag(world and finite(world[1]) and finite(world[2]) and finite(world[3]))
    v.WN, v.WU = world and numeric(world[1]) or 0, world and numeric(world[2]) or 0
    v.WE = world and numeric(world[3]) or 0
    if type(origin) ~= 'table' then origin = nil end
    v.ORIGIN_VALID = flag(origin and finite(origin.n) and finite(origin.u) and finite(origin.e) and finite(origin.time))
    v.ON, v.OU = origin and numeric(origin.n) or 0, origin and numeric(origin.u) or 0
    v.OE = origin and numeric(origin.e) or 0
    v.OT = origin and numeric(origin.time) or 0
    v.GEO_VALID = flag(fix ~= nil)
    v.GEO_N, v.GEO_U, v.GEO_E = fix and fix.n or 0, fix and fix.u or 0, fix and fix.e or 0
    v.GEO_TIME, v.GEO_RADIUS = fix and fix.time or 0, fix and fix.radius or 0
    v.GEO_SAMPLES = fix and fix.samples or 0
    v.GEO_EXPIRY, v.GEO_GROWTH = fix and fix.time + Geo.lifetime or 0, Geo.ground_motion_allowance
    v.GEO_STATUS = numeric(c.geolocation_status)
end
function M.new(get, put, sensors)
    local state = {sequence = 0, generation = 0, nav = false, passive = true, slots = {}}
    state.responder, state.cue = Identification.responder(get, put), Cue.new(get, put)
    for i = 1, 16 do
        local slot = {names = {}, previous = {}, values = {}}
        for j = 1, #fields do slot.names[j] = string.format('%sRF_%02d_%s', prefix, i, fields[j]) end
        state.slots[i] = slot
    end
    put('F22_DATALINK_ENABLE', 1)
    function state:reset()
        local prior = get(prefix .. 'GENERATION')
        self.generation = (finite(prior) and math.floor(math.max(0, prior)) or 0) % 15999998 + 1
        self.sequence, self.nav, self.passive = 0, false, true
        self.responder, self.cue = Identification.responder(get, put), Cue.new(get, put)
        for i = 1, 16 do for key in pairs(self.slots[i].previous) do self.slots[i].previous[key] = nil end end
        put('F22_TACTICAL_NATIVE_READY', 0)
        invalidate(put)
        self:update(0, {}, false)
    end
    function state:command(c)
        if c >= 11130 and c <= 11132 then
            -- Only the responder toggle has an owner; 11131/11132 are retired.
            if c == 11130 then self.responder:command(c) end
            return
        end
        if c >= 10906 and c <= 10908 then dispatch(10853, c); return end
        if c == 10915 then self.nav = not self.nav
        elseif c == 10916 then self.passive = not self.passive
        elseif c == 10917 then put('F22_DATALINK_ENABLE', get('F22_DATALINK_ENABLE') > .5 and 0 or 1)
        elseif c == 11143 then dispatch(10853, self.cue:command() and 11146 or 11145)
        elseif c >= 11140 and c <= 11144 then
            if c <= 11142 then self.cue:cancel(true) end
            dispatch(10853, c)
        end
    end
    function state:update(now, rf, power, critical)
        if not finite(now) or now < 0 then invalidate(put); self.cue:update(-100, nil, false); return end
        self.responder:update(now)
        put('F22_LINK16_DISPLAY_STATE', LinkStatus.read(get, now, power))
        local stamp = get('F22_TACTICAL_NATIVE_TIME')
        local current = get('F22_TACTICAL_NATIVE_READY') == 1
            and get('F22_TACTICAL_NATIVE_GENERATION') == self.generation
            and finite(stamp) and now - stamp >= -.05 and now - stamp <= .25
        if not power or not current then invalidate(put) end
        self.cue:update(now, current and donor(get, now, self.generation) or nil, power and current)
        self.sequence = self.sequence % 15999998 + 2
        put(prefix .. 'SEQUENCE', self.sequence - 1)
        put(prefix .. 'SCHEMA', 1); put(prefix .. 'GENERATION', self.generation)
        put(prefix .. 'TIME', now); put(prefix .. 'POWER', flag(power))
        put(prefix .. 'NAV', flag(self.nav)); put(prefix .. 'PASSIVE', flag(self.passive))
        put(prefix .. 'CRITICAL', flag(critical))
        ownship(put, sensors)
        local count = math.min(16, #rf)
        for i = 1, count do
            local slot = self.slots[i]
            rf_values(slot.values, rf[i], now)
            for j = 1, #fields do
                local value = slot.values[fields[j]]
                if slot.previous[j] ~= value then put(slot.names[j], value); slot.previous[j] = value end
            end
        end
        put(prefix .. 'RF_COUNT', count)
        put(prefix .. 'SEQUENCE', self.sequence)
        dispatch(10852, 0)
    end
    state:reset()
    return state
end
return M
