-- GPL-3.0-or-later. Bounded evidence gates for the awareness picture.
-- Distances/cones below are simulator estimates, not authenticated F-22 values.
local M = {}
local RF = dofile(LockOn_Options.script_path .. 'Systems/Tactical_RF_Association.lua')
local Datalink = dofile(LockOn_Options.script_path .. 'Systems/Datalink_Tracks.lua')
local Stale = dofile(LockOn_Options.script_path .. 'Systems/Tactical_Stale_Donor.lua')
local position_axes, velocity_axes = {'n', 'u', 'e'}, {'vn', 'vu', 've'}
local leases = {radar = 6, rf = 12, mws = .5, datalink = 13, irst = 1}

local function finite(v)
    return type(v) == 'number' and v == v and math.abs(v) < 1e9
end

local function fields(o, axes)
    for _, axis in ipairs(axes) do
        if not finite(o[axis]) then return false end
    end
    return true
end

local function position(sensor, o, now, output)
    if not fields(o, position_axes) or not fields(o, velocity_axes) then return end
    if sensor == 'datalink' then
        if o.observation_known == false and not finite(o.received) then return end
        return Datalink.position(o, now, output)
    end
    if sensor ~= 'radar' then return end
    local dt = now - o.time
    if dt < 0 or dt > 6 or dt > .25 and o.velocity_valid ~= true then return end
    local p = output
    for i, axis in ipairs(position_axes) do p[axis] = o[axis] + o[velocity_axes[i]] * dt end
    return p
end

local function object_class(entry)
    if entry.sensor == 'mws' then return 'missile' end
    if entry.sensor == 'rf' then
        if entry.observation.general == 3 then return 'missile' end
        if entry.observation.general == 2 then return 'surface' end
    end
    return 'air'
end

-- Entries are prepared once per association pass. No age or geometry result
-- survives into the next pass, even when its observation timestamp is unchanged.
function M.prepare(entry, now)
    local o, sensor = entry.observation, entry.sensor
    local time = o.time
    -- A missing receive timestamp must not fall back to the unknown source clock.
    if sensor == 'datalink' and o.observation_known == false then time = o.received end
    local age = finite(time) and now - time or nil
    entry.current = age ~= nil and age >= 0 and age <= leases[sensor]
    entry.delayed = sensor == 'datalink' and age ~= nil and age > 13 and age <= 26
    entry.observation_age = math.max(0, now - o.time)
    entry.class = object_class(entry)
    entry.position = position(sensor, o, now, entry.position_buffer)
    entry.participant = nil
    if sensor == 'datalink' and (o.ppli == true or o.ppli == 1)
        and o.friendly and o.source == o.reporter then entry.participant = o.source end
    entry.rf_estimate.stamp = nil
    entry.rf_estimate.position_valid = fields(o, position_axes)
end

local function angular_score(x, y, cone)
    local az = (x.az - y.az + math.pi) % (2 * math.pi) - math.pi
    if math.abs(az) > cone or math.abs(x.el - y.el) > cone then return end
    return (az ^ 2 + (x.el - y.el) ^ 2) / cone ^ 2
end

local function ppli_rf(a, b, now)
    if a.sensor ~= 'datalink' or b.sensor ~= 'rf' then return end
    local x, y = a.observation, b.observation
    if x.ppli ~= true and x.ppli ~= 1 then return end
    if not x.friendly or x.source ~= x.reporter or x.source ~= y.source then return end
    -- Native cooperative PPLI sender and qualified RWR source are world IDs.
    -- Own radar / reporter-local surveillance IDs never enter this rule.
    local matched = RF.match(x, y, now, nil, true, math.rad(6), a.rf_estimate)
    if matched == true then return -1, true end
    if matched == nil and now - y.time <= 1 and angular_score(x, y, math.rad(6)) then return -1, true end
end

local function position_score(a, b)
    local x, y, p, q = a.observation, b.observation, a.position, b.position
    local dn, du, de = p.n - q.n, p.u - q.u, p.e - q.e
    local distance = dn * dn + du * du + de * de
    local age = a.observation_age + b.observation_age
    local margin = math.min(1150, 500 + 25 * age)
    if distance > margin * margin then return end
    local vn, vu, ve = x.vn - y.vn, x.vu - y.vu, x.ve - y.ve
    local velocity = vn * vn + vu * vu + ve * ve
    if velocity > 10000 then return end
    return distance / (margin * margin) + .1 * velocity / 10000, true
end

local function ranged_rf(a, b, now)
    if b.sensor ~= 'rf' or (a.sensor ~= 'radar' and a.sensor ~= 'datalink') then return end
    return RF.match(a.observation, b.observation, now, a.history, a.sensor == 'datalink', nil, a.rf_estimate)
end

local function bearing_score(a, b, now)
    -- Body-angle fallback is only meaningful for current local observations.
    if a.sensor ~= 'datalink' and now - a.observation.time > 1 then return end
    if b.sensor ~= 'datalink' and now - b.observation.time > 1 then return end
    if a.sensor == 'datalink' and not a.position then return end
    if b.sensor == 'datalink' and not b.position then return end
    if angular_score(a.observation, b.observation, math.rad(3)) then return 0, false end
end

local function unchanged_report(a, b)
    if a.sensor ~= 'datalink' or not a.unchanged then return false end
    -- Radar may carry an established pair through a turn between donor updates.
    -- A new unranged RF/IR bearing cannot carry an old range to another object.
    if b.sensor == 'radar' then return b.current end
    return b.unchanged
end

local function identity_conflict(a, b)
    local id = a.participant
    if not id then return false end
    local other = b.participant
    if b.sensor == 'rf' then other = b.observation.source end
    return other ~= nil and id ~= other
end

function M.continuity(a, b)
    -- A slow unchanged report must not create a second aircraft between
    -- updates. Keep its directly established association, not its freshness.
    -- Source keys include epoch; changed/reused reports cannot inherit this.
    if a.identity ~= b.identity or not a.previous or not b.previous then return end
    -- A shared fused ID is not pair evidence: a third sensor may have moved
    -- between components. Only a directly qualified pair can retain continuity.
    if not a.previous.links[b.key] or not b.previous.links[a.key] then return end
    if a.class ~= b.class then return end
    -- A fresh geometrically qualified competing report always outranks coast.
    if unchanged_report(a, b) or unchanged_report(b, a) then return 4, true end
end

function M.score(a, b, now)
    if a.class ~= b.class then return end
    if a.participant and identity_conflict(a, b) or b.participant and identity_conflict(b, a) then
        return nil, nil, true
    end
    -- An established unchanged donor already belongs to this object. Its old
    -- straight-line estimate must not split the object when radar sees a turn.
    local coast = a.identity == b.identity and M.continuity(a, b)
    if coast then return coast, true end
    if a.delayed or b.delayed then
        local delayed, delayed_ranked, veto, confirm = Stale.score(a, b, now)
        if confirm then return delayed, delayed_ranked, veto, true end
    end
    if not a.current or not b.current then return end
    local identity = a.participant and ppli_rf(a, b, now) or b.participant and ppli_rf(b, a, now)
    if identity then return identity, true end
    if a.position and b.position then
        local score, ranked = position_score(a, b)
        return score, ranked, score == nil
    end
    local matched = ranged_rf(a, b, now)
    if matched == nil then matched = ranged_rf(b, a, now) end
    if matched ~= nil then
        if matched then return 0, false end
        return
    end
    return bearing_score(a, b, now)
end
return M
