-- GPL-3.0-or-later. Store programs advance only on observed native releases.
local caps = dofile(LockOn_Options.script_path .. "Systems/Store_Capabilities.lua")
local target_snapshot = dofile(LockOn_Options.script_path .. "Systems/AG_Target_Snapshot.lua")
local coordinates = dofile(LockOn_Options.script_path .. "Systems/Stores_Coordinates.lua")
local M = {
    labels = caps.labels,
    short_labels = caps.short_labels,
    limits = { quantity = 8, interval_min_ms = 50, interval_max_ms = 2000, spacing_min_ft = 10, spacing_max_ft = 9999 },
}
function M.new()
    return setmetatable({
        groups = {},
        profiles = {},
        profile_indices = {},
        targets = {},
        missions = {},
        mission_slots = {},
        mission_modes = {},
        stations = {},
        inventory_expectations = {},
        history = {},
        target_sequence = 0,
        service_sequence = 0,
    }, { __index = M })
end

local function valid_count(value)
    return type(value) == "number" and value >= 0 and value <= 128 and value % 1 == 0
end

local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)

local function shot_matches(shot, request, now)
    if type(shot) ~= "table" then
        return false
    end
    for _, field in ipairs({ "sequence", "id", "station", "mode", "type4", "time" }) do
        if not finite(shot[field]) then
            return false
        end
    end
    return shot.sequence % 1 == 0
        and shot.id % 1 == 0
        and shot.sequence > request.sequence
        and shot.id > 0
        and shot.station == request.station
        and shot.mode == 7
        and shot.type4 == request.type4
        and shot.time >= request.time - 0.02
        and shot.time <= now + 0.02
        and shot.time <= request.time + 0.8
end

function M:observe_stations(infos)
    for station = 0, 10 do
        local info = infos[station]
        local valid = type(info) == "table" and valid_count(info.count)
        local old = self.stations[station]
        if valid then
            local key = caps.key(info)
            local replaced = old and (old.key ~= key and info.count > 0 and old.count > 0 or info.count > old.count)
            local generation = old and old.generation or self.service_sequence + 1
            if replaced then
                generation = generation + 1
                self:cancel(true)
                self.targets[station] = nil
                self.inventory_expectations[station] = nil
            end
            self.stations[station] = {
                key = info.count == 0 and old and old.key or key,
                count = info.count,
                generation = generation,
                valid = true,
            }
        elseif old then
            old.valid = false
        end
    end
end

function M:generation(station)
    local state = self.stations[station]
    return state and state.generation or 0
end

function M:service(complete)
    self:cancel(true)
    self.servicing = not complete
    if not complete then
        return
    end
    self.service_sequence = self.service_sequence + 1
    self.inventory_expectations = {}
    self.targets = {} -- Retain mission memory, require deliberate reassignment to new stores.
    -- Keep PP selected but unassigned after rearm; never fall back to TOO.
    for station = 0, 10 do
        local state = self.stations[station]
        if state then
            state.generation = state.generation + 1
        end
    end
end

function M:group()
    for _, group in ipairs(self.groups) do
        if group.key == self.selected then
            return group
        end
    end
end

function M:profile_index()
    return self.profile_indices[self.selected or ""] or 1
end

function M:profile()
    local key = (self.selected or "") .. ":" .. self:profile_index()
    local profile = self.profiles[key]
    if not profile then
        local group = self:group()
        profile = {
            mode = group and group.guided and 3 or 2,
            quantity = 1,
            interval = 0.2,
            interval_mode = group and group.guided and 0 or 1,
            spacing_ft = 200,
            pair = 1,
        }
        self.profiles[key] = profile
    end
    return profile
end

function M:refresh(infos)
    -- Normalize host records before any target, grouping or release consumer.
    local valid_stations = {}
    for station = 0, 10 do
        valid_stations[station] = caps.station(infos[station])
    end
    infos = valid_stations
    self:observe_stations(infos)
    local groups, groups_by_key = {}, {}
    self.infos = infos
    for station, target in pairs(self.targets) do
        local info = infos[station]
        if info and (caps.key(info) ~= target.key or (info.count or 0) <= 0) then
            self.targets[station] = nil
        end
    end
    for i = 0, 10 do
        local group = caps.describe(infos[i])
        if group and group.kind == 7 and valid_count(infos[i].count) then
            local existing = groups_by_key[group.key]
            if not existing then
                group.index = #groups + 1
                group.count = 0
                group.stations = {}
                groups[#groups + 1] = group
                groups_by_key[group.key] = group
                existing = group
            end
            existing.count = existing.count + infos[i].count
            existing.stations[#existing.stations + 1] = i
        end
    end
    self.groups = groups
    if not groups_by_key[self.selected] and not self.program then
        self.selected = groups[1] and groups[1].key or nil
    end
    return infos
end

function M:ready_count()
    local group = self:group()
    if not group or not group.supported then
        return 0
    end
    local count = 0
    for _, station in ipairs(group.stations) do
        local actual = (self.infos[station] or {}).count or 0
        if self:station_ready(station) then
            count = count + actual
        end
    end
    return count
end

function M:select(index)
    if self.groups[index] then
        self:cancel()
        self.selected = self.groups[index].key
        return true
    end
end

function M:step(direction)
    if #self.groups == 0 then
        return
    end
    local group = self:group()
    self:select(((group and group.index or 1) - 1 + direction) % #self.groups + 1)
end

function M:edit(action)
    self:cancel()
    local profile, group = self:profile(), self:group()
    if action == "less" then
        profile.quantity = math.max(profile.pair, profile.quantity - profile.pair)
    elseif action == "more" then
        -- Clamp to the largest pair multiple within the quantity limit and the group count.
        local cap = math.min(M.limits.quantity, group and group.count or 1)
        local cap_multiple = math.floor(cap / profile.pair) * profile.pair
        profile.quantity = math.max(profile.pair, math.min(cap_multiple, profile.quantity + profile.pair))
    elseif action == "interval" then
        profile.interval_mode = 0
        profile.interval = profile.interval == 0.1 and 0.2
            or profile.interval == 0.2 and 0.5
            or profile.interval == 0.5 and 1
            or 0.1
    elseif action == "profile" then
        self.profile_indices[self.selected or ""] = self:profile_index() == 1 and 2 or 1
    elseif action == "unit" then
        profile.interval_mode = 1 - profile.interval_mode
    elseif action == "pair" then
        profile.pair = profile.pair == 1 and 2 or 1
        profile.quantity = math.max(profile.pair, math.floor(profile.quantity / profile.pair) * profile.pair)
    end
end

function M:start(now, target, live_point)
    if not finite(now) then
        return false
    end
    if self.entry or self.pending or self.program or self.servicing then
        return false
    end
    local profile, group = self:profile(), self:group()
    if
        not group
        or not group.supported
        or profile.quantity > self:ready_count()
        or profile.quantity % profile.pair ~= 0
    then
        return false
    end
    self.failed = false
    self.pending = nil
    local targets = {}
    for _, station in ipairs(group.stations) do
        local assigned = self:target(station)
        if assigned then
            targets[station] = assigned
        end
    end
    self.program = {
        key = group.key,
        remaining = profile.quantity,
        quantity = profile.quantity,
        interval = profile.interval,
        interval_mode = profile.interval_mode,
        spacing = profile.spacing_ft * 0.3048,
        pair = profile.pair,
        pulse_remaining = profile.pair,
        next = now,
        target = target,
        last = now,
        targets = targets,
    }
    self.program.generations = {}
    for _, station in ipairs(group.stations) do
        self.program.generations[station] = self:generation(station)
    end
    if live_point then
        self.program.live_target = target_snapshot.copy(live_point)
    end
    return true
end

function M:target(station)
    local target = self.targets[station]
    local info = self.infos and self.infos[station]
    if target and info and caps.key(info) == target.key and target.generation == self:generation(station) and (info.count or 0) > 0 then
        return target
    end
end

function M:save_mission(station, slot, point)
    if not finite(station) or station % 1 ~= 0 or station < 0 or station > 10
        or not finite(slot) or slot % 1 ~= 0 or slot < 1 or slot > coordinates.slots
        or not point or not finite(point.n) or not finite(point.e)
        or math.abs(point.n) > 3e7 or math.abs(point.e) > 3e7
        or not finite(point.u) or point.u < -500 or point.u > 20000
        or self.target_sequence >= 16777215 then return false end
    self:cancel()
    self.target_sequence = self.target_sequence + 1
    local target = {
        n = point.n, u = point.u, e = point.e, sequence = self.target_sequence,
        latitude = point.latitude, longitude = point.longitude, datum = "MSL",
        source = 4, delivery_source = 2, slot = slot,
        time = -100, epoch = 0, request = 0, kind = 0, live = false,
        observation_known = false, observation_sequence = 0,
        acquisition = target_snapshot.copy(point),
    }
    self.missions[station] = self.missions[station] or {}
    self.missions[station][slot] = target
    return true
end

function M:mission(station, slot)
    return (self.missions[station] or {})[slot or self.mission_slots[station] or 1]
end

function M:capture_target(station, point)
    local cap = caps.describe(self.infos and self.infos[station])
    if not cap or not cap.guided or not cap.bomb then return false end
    local slot = self.mission_slots[station] or 1
    return self:save_mission(station, slot, point) and self:select_mission(station, slot)
end

function M:clear_target(station)
    self:cancel()
    self.targets[station] = nil
    local bank = self.missions[station]
    if bank then bank[self.mission_slots[station] or 1] = nil end
    self.mission_modes[station] = 2 -- An erased PP slot cannot silently use a designation.
end

function M:mission_mode(station)
    return self.mission_modes[station] or 1
end

function M:select_mode(station, mode)
    if mode == 2 then return self:select_mission(station, self.mission_slots[station] or 1) end
    if mode ~= 1 then return false end
    self:cancel()
    self.targets[station] = nil
    self.mission_modes[station] = 1
    return true
end

function M:select_mission(station, slot)
    if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > coordinates.slots then return false end
    local mission = self:mission(station, slot)
    local cap = caps.describe(self.infos and self.infos[station])
    self:cancel()
    self.mission_slots[station] = slot
    self.mission_modes[station] = 2
    self.targets[station] = nil
    if not mission or not cap or not cap.guided or not cap.bomb then return false end
    local assigned = {}
    for key, value in pairs(mission) do assigned[key] = value end
    assigned.key, assigned.generation = cap.key, self:generation(station)
    self.targets[station] = assigned
    return true
end

local function same_live_association(previous, current)
    if not previous or not current or previous.source ~= 2 or current.source ~= 2
        or not previous.live or not current.live
        or not previous.observation_known or not current.observation_known then
        return false
    end
    for _, field in ipairs({ "epoch", "request", "kind", "packet_epoch" }) do
        if previous[field] ~= current[field] then return false end
    end
    return finite(previous.time) and finite(current.time) and current.time >= previous.time
end

function M:consent_current(station, live_point)
    local program = self.program
    if not program or program.generations[station] ~= self:generation(station) then
        return false
    end
    if program.ccip_target then
        return true
    end -- frozen pipper, independent of PP/TOO edits
    local mission = program.targets[station]
    if mission then
        return self:target(station) == mission
    end
    if program.target == nil then return true end
    if same_live_association(program.live_target, live_point) then return true end
    local previous = program.live_target
    if not previous or not live_point or previous.live or live_point.live then return false end
    for _, field in ipairs({ "sequence", "source", "n", "u", "e", "epoch", "request", "kind", "packet_epoch" }) do
        if previous[field] ~= live_point[field] then return false end
    end
    return true
end

function M:refresh_live_target(station, live_point)
    local program = self.program
    if not program or program.targets[station]
        or not same_live_association(program.live_target, live_point) then return false end
    local previous = program.live_target
    if previous.sequence == live_point.sequence and previous.time == live_point.time then return false end
    -- A new observation of the consented association, never a new target or
    -- receipt-time renewal. Delivery/cache matching still uses its exact tuple.
    program.live_target = target_snapshot.copy(live_point)
    program.target = live_point.sequence
    return true
end

function M:due(now, impact)
    local program = self.program
    if not program or now < program.last then
        self:cancel()
        return false
    end
    program.last = now
    if self.pending or now + 1e-9 < program.next then
        return false
    end
    if program.interval_mode == 1 and program.last_impact and program.pulse_remaining == program.pair then
        if not impact or not impact.n or not impact.e then
            return false
        end
        local dn, de = impact.n - program.last_impact.n, impact.e - program.last_impact.e
        return dn * program.axis_n + de * program.axis_e >= program.spacing
            and math.abs(de * program.axis_n - dn * program.axis_e) <= math.max(15, program.spacing * 0.25)
    end
    return true
end

function M:released(now, impact)
    local program = self.program
    if not program then
        return true
    end
    program.remaining = program.remaining - 1
    program.pulse_remaining = program.pulse_remaining - 1
    if program.pulse_remaining <= 0 then
        program.pulse_remaining = program.pair
        program.next = now + (program.interval_mode == 0 and program.interval or 0.02)
        if impact then
            program.last_impact = { n = impact.n, e = impact.e }
            local speed = math.sqrt((impact.vn or 0) ^ 2 + (impact.ve or 0) ^ 2)
            if speed > 1 then
                program.axis_n = impact.vn / speed
                program.axis_e = impact.ve / speed
            else
                program.axis_n, program.axis_e = 1, 0
            end
        end
    else
        program.next = now
    end
    if program.remaining <= 0 then
        self.program = nil
        return true
    end
    return false
end

function M:request(station, info, now, impact, sequence)
    if
        not finite(now)
        or not finite(station)
        or station % 1 ~= 0
        or station < 0
        or station > 10
        or not caps.station(info)
        or info.count < 1
        or sequence ~= nil and (not finite(sequence) or sequence < 0 or sequence % 1 ~= 0)
    then
        return false
    end
    if not self.program or self.pending or not info or not self:station_ready(station) then
        return false
    end
    self.pending = {
        station = station,
        count = info.count,
        key = caps.key(info),
        generation = self:generation(station),
        type4 = (info.weapon or {}).level4 or 0,
        time = now,
        impact = impact,
        sequence = sequence or 0,
    }
    self.pending.outcome = "pending"
    self.history[station] = self.pending -- At most one most recent request per station.
    self.last_outcome = self.pending
    return true
end

function M:station_ready(station)
    local state = self.stations[station]
    if self.servicing or state and not state.valid then
        return false
    end
    local expectation = self.inventory_expectations[station]
    if not expectation then
        return true
    end
    local info = self.infos and self.infos[station]
    if info and (caps.key(info) ~= expectation.key or (info.count or 0) <= expectation.count) then
        self.inventory_expectations[station] = nil
        return true
    end
    return false
end

function M:acknowledge(infos, now, shot)
    local pending_request = self.pending
    if not pending_request then
        return nil
    end
    if not finite(now) or now < pending_request.time or now - pending_request.time > 0.8 then
        self:fail_request()
        return false, false, pending_request
    end
    local info = infos[pending_request.station]
    local same = info and caps.key(info) == pending_request.key
    local inventory = (same and (info.count or 0) < pending_request.count) or (info and (info.count or 0) == 0)
    local native = shot_matches(shot, pending_request, now)
    if pending_request.generation ~= self:generation(pending_request.station) or self.servicing then
        self:fail_request()
        return false, false, pending_request
    end
    if native then
        -- A shot may be published before the payload count changes. Quarantine
        -- that station so its delayed decrement cannot acknowledge a second shot.
        if native and not inventory then
            self.inventory_expectations[pending_request.station] =
                { key = pending_request.key, count = pending_request.count - 1 }
        end
        pending_request.evidence = 2
        pending_request.native_id = shot.id
        pending_request.native_sequence = shot.sequence
        pending_request.native_time = shot.time
        pending_request.outcome = "confirmed"
        self.pending = nil
        return true, self:released(now, pending_request.impact), pending_request
    end
    return nil
end

function M:unconfirmed()
    local group = self:group()
    for _, station in ipairs(group and group.stations or {}) do
        local q = self.inventory_expectations[station]
        if q and q.unconfirmed and not self:station_ready(station) then
            return true
        end
    end
    return false
end

function M:retain_unconfirmed()
    local q = self.pending
    if q then
        q.outcome = "unresolved"
        self.inventory_expectations[q.station] = { key = q.key, count = q.count - 1, unconfirmed = true }
    end
end

function M:reconcile(shot, now)
    if type(shot) ~= "table" or not finite(now) then
        return false
    end
    local request = self.history[shot.station]
    if not request or request.outcome ~= "unresolved" or not shot_matches(shot, request, now) then
        return false
    end
    request.outcome = "late_confirmed"
    request.evidence = 2
    request.native_id, request.native_sequence, request.native_time = shot.id, shot.sequence, shot.time
    self.last_outcome = request
    -- Reconcile history only. No release program, consent or new ACK is created.
    return true
end

function M:fail_request()
    self:retain_unconfirmed()
    self.pending = nil
    self.program = nil
    self.failed = true
end

function M:begin_entry(field)
    self:cancel()
    if not self:group() then
        return
    end
    self.entry = { field = field, key = self.selected, profile = self:profile_index(), buffer = "", error = 0 }
end

function M:digit(value)
    local e = self.entry
    if e and value >= 0 and value <= 9 and value == math.floor(value) then
        local maximum = (e.field == 1 or e.field == 4 or e.field == 5) and 2 or 5
        if #e.buffer < maximum then
            e.buffer = e.buffer .. value
            e.error = 0
        else
            e.error = 4
        end
    end
end

function M:backspace()
    if self.entry then
        self.entry.buffer = self.entry.buffer:sub(1, -2)
        self.entry.error = 0
    end
end

function M:commit()
    local e, g = self.entry, self:group()
    if not e or not g or e.key ~= self.selected or e.profile ~= self:profile_index() then
        self.entry = nil
        return false
    end
    if e.error == 4 then
        return false
    end
    local v = tonumber(e.buffer)
    if not v then
        e.error = 3
        return false
    end
    local profile = self:profile()
    if e.field == 1 or e.field == 4 then
        local quantity = e.field == 4 and v * profile.pair or v
        if quantity < 1 or quantity > M.limits.quantity or quantity > g.count or quantity % profile.pair ~= 0 then
            e.error = 1
            return false
        end
        profile.quantity = quantity
    elseif e.field == 2 then
        if v < M.limits.interval_min_ms or v > M.limits.interval_max_ms then
            e.error = 2
            return false
        end
        profile.interval = v / 1000
        profile.interval_mode = 0
    elseif e.field == 5 then
        if (v ~= 1 and v ~= 2) or profile.quantity % v ~= 0 or v > g.count then
            e.error = 6
            return false
        end
        profile.pair = v
    elseif e.field == 3 then
        if v < M.limits.spacing_min_ft or v > M.limits.spacing_max_ft then
            e.error = 5
            return false
        end
        profile.spacing_ft = v
        profile.interval_mode = 1
    else
        return false
    end
    self.entry = nil
    return true
end

function M:entry_error_text()
    local e = self.entry
    if not e or e.error == 0 then
        return ""
    end
    local group, profile = self:group(), self:profile()
    if e.error == 1 then
        local quantity = (tonumber(e.buffer) or 0) * (e.field == 4 and profile.pair or 1)
        local maximum = math.min(M.limits.quantity, group and group.count or 0)
        if quantity >= 1 and quantity <= maximum and quantity % profile.pair ~= 0 then
            return "QTY MULT OF " .. profile.pair
        end
        return "QTY 1-" .. maximum
    elseif e.error == 2 then
        return string.format("INT %d-%d MS", M.limits.interval_min_ms, M.limits.interval_max_ms)
    elseif e.error == 3 then
        return "ENTER VALUE"
    elseif e.error == 4 then
        return (e.field == 1 or e.field == 4 or e.field == 5) and "MAX 2 DIGITS" or "MAX 5 DIGITS"
    elseif e.error == 5 then
        return string.format("INT %d-%d FT", M.limits.spacing_min_ft, M.limits.spacing_max_ft)
    elseif e.error == 6 then
        return profile.quantity % 2 ~= 0 and "MULT 1 FOR ODD QTY" or "MULT 1 OR 2"
    end
    return "CHECK VALUE"
end

function M:cancel(keep_failure)
    self:retain_unconfirmed()
    self.program = nil
    self.pending = nil
    self.entry = nil
    if not keep_failure then
        self.failed = false
    end
end
return M
