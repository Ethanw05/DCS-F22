-- GPL-3.0-or-later. One-press link between the map markers (F22_AG_TGT_<1..4>)
-- and the selected coordinate-guided stores. Game rule, invented for play:
-- racked small stores go two per marker on up to four markers, single large
-- stores one per marker on up to two markers, markers in number order, a marker
-- that follows a moving vehicle is skipped. It only writes the stored mission
-- points that AG_Stores already has (save_mission / select_mission): a station
-- with several stores gets one mission slot per marker and steps to the next
-- slot once the stores for the previous marker are gone.
local caps = dofile(LockOn_Options.script_path .. "Systems/Store_Capabilities.lua")
local coordinates = dofile(LockOn_Options.script_path .. "Systems/Stores_Coordinates.lua")
local M = { markers = 4, note_seconds = 3 }

function M.new()
    return setmetatable({ note = "", note_until = -1 }, { __index = M })
end

local function busy(stores)
    return stores.program ~= nil or stores.pending ~= nil or stores.servicing
end

local function usable(marker)
    return type(marker) == "table" and marker.valid and not marker.moving
        and type(marker.n) == "number" and type(marker.e) == "number" and type(marker.u) == "number"
end

local function count_of(stores, station)
    local info = stores.infos and stores.infos[station]
    return info and info.count or 0
end

-- Stores per marker and marker limit of the selected group; nil when the
-- selected stores cannot take a stored point.
function M.rule(group)
    if not group or not group.supported or not group.guided or not group.bomb then return end
    if (group.rack_capacity or 1) > 1 then return 2, 4 end
    return 1, 2
end

function M:say(text, now)
    self.note, self.note_until = text, (now or 0) + M.note_seconds
    return false
end

local function restore(stores, station, state)
    if stores.missions[station] then
        for _, chunk in ipairs(state.chunks) do
            stores.missions[station][chunk.slot] = state.saved[chunk.slot]
        end
    end
    if state.mode == 1 then
        stores:select_mode(station, 1)
    elseif not stores:select_mission(station, state.slot) then
        stores.targets[station] = nil
    end
end

-- Removes every link this module made and puts the earlier stored points and
-- station mode back. Refused while a release is running.
function M:clear(stores, now)
    if not self.plan then return true end
    if busy(stores) then return self:say("ASGN BUSY", now) end
    for station, state in pairs(self.plan.stations) do
        if state.generation == stores:generation(station) then restore(stores, station, state) end
    end
    self.plan = nil
    return true
end

function M:assign(stores, markers, now)
    if busy(stores) then return self:say("ASGN BUSY", now) end
    local group = stores:group()
    local each, limit = M.rule(group)
    if not each then return self:say("NO ASGN STORE", now) end
    local targets = {}
    for index = 1, M.markers do
        if usable(markers[index]) and #targets < limit then targets[#targets + 1] = index end
    end
    if #targets == 0 then return self:say("NO MARKER", now) end
    if not self:clear(stores, now) then return false end
    local plan, at, filled, linked = { stations = {}, key = group.key }, 1, 0, 0
    for _, station in ipairs(group.stations) do
        local left = count_of(stores, station)
        local state = { start = left, generation = stores:generation(station), chunks = {}, saved = {},
            mode = stores:mission_mode(station), slot = stores.mission_slots[station] or 1 }
        while left > 0 and at <= #targets and #state.chunks < coordinates.slots do
            local rounds = math.min(each - filled, left)
            local slot, index = #state.chunks + 1, targets[at]
            local marker = markers[index]
            state.saved[slot] = stores:mission(station, slot)
            if not stores:save_mission(station, slot, { n = marker.n, u = marker.u, e = marker.e }) then
                state.saved[slot] = nil
                break
            end
            state.chunks[slot] = { slot = slot, marker = index, rounds = rounds, n = marker.n, u = marker.u, e = marker.e }
            left, filled, linked = left - rounds, filled + rounds, linked + rounds
            if filled >= each then at, filled = at + 1, 0 end
        end
        if #state.chunks > 0 then
            stores:select_mission(station, 1)
            state.active = 1
            plan.stations[station] = state
        end
    end
    if linked == 0 then return self:say("NO ASGN STORE", now) end
    self.plan = plan
    self.note, self.note_until = "", -1
    return true
end

-- Chunk the next store of this station belongs to, or nil when all are gone.
local function current(state, count)
    local used = math.max(0, state.start - count)
    for _, chunk in ipairs(state.chunks) do
        if used < chunk.rounds then return chunk, chunk.rounds - used end
        used = used - chunk.rounds
    end
end

-- Call once per update after the station inventory was refreshed. Steps a
-- station to its next marker, follows moved markers and drops cleared ones.
-- Returns true when a stored point changed (the caller republishes).
function M:update(stores, markers)
    local plan = self.plan
    if not plan then return false end
    local changed, alive = false, false
    for station, state in pairs(plan.stations) do
        if state.generation ~= stores:generation(station) then
            plan.stations[station] = nil -- Rearmed or replaced: AG_Stores already dropped its target.
            changed = true
        else
            local chunk = current(state, count_of(stores, station))
            if chunk then alive = true end
            if chunk and not busy(stores) then
                local marker = markers[chunk.marker]
                if not usable(marker) then
                    if not chunk.dropped then
                        chunk.dropped = true
                        stores:select_mission(station, chunk.slot)
                        stores:clear_target(station)
                        changed = true
                    end
                elseif chunk.dropped or marker.n ~= chunk.n or marker.e ~= chunk.e or marker.u ~= chunk.u then
                    if stores:save_mission(station, chunk.slot, { n = marker.n, u = marker.u, e = marker.e }) then
                        chunk.n, chunk.u, chunk.e, chunk.dropped = marker.n, marker.u, marker.e, nil
                        stores:select_mission(station, chunk.slot)
                        changed = true
                    end
                elseif state.active ~= chunk.slot then
                    -- Step once per marker; a later manual mode or slot choice on the station is left alone.
                    state.active = chunk.slot
                    stores:select_mission(station, chunk.slot)
                    changed = true
                end
            end
        end
    end
    if not alive then self.plan = nil end
    return changed
end

-- Stores still linked to each marker, and the lowest marker that has one.
function M:remaining(stores)
    local counts, next_marker = { 0, 0, 0, 0 }, 0
    for station, state in pairs(self.plan and self.plan.stations or {}) do
        local used = math.max(0, state.start - count_of(stores, station))
        for _, chunk in ipairs(state.chunks) do
            local left = math.max(0, chunk.rounds - used)
            used = math.max(0, used - chunk.rounds)
            if not chunk.dropped then counts[chunk.marker] = counts[chunk.marker] + left end
        end
    end
    for index = 1, M.markers do
        if counts[index] > 0 then next_marker = index break end
    end
    return counts, next_marker
end

-- F22_AG_ASGN_AVAILABLE  1 = a press would link something
-- F22_AG_ASGN_ACTIVE     1 = links exist
-- F22_AG_ASGN_<1..4>     stores still linked to that marker
-- F22_AG_ASGN_NEXT       lowest marker with a store left (0 none)
-- F22_AG_ASGN_TEXT       one short line for the map page ("" = nothing)
function M:publish(put, stores, markers, now)
    local counts, next_marker = self:remaining(stores)
    local any = false
    for index = 1, M.markers do any = any or usable(markers[index]) end
    put("F22_AG_ASGN_AVAILABLE", any and M.rule(stores:group()) and 1 or 0)
    put("F22_AG_ASGN_ACTIVE", self.plan and 1 or 0)
    put("F22_AG_ASGN_NEXT", next_marker)
    local parts = {}
    for index = 1, M.markers do
        put("F22_AG_ASGN_" .. index, counts[index])
        if counts[index] > 0 then parts[#parts + 1] = string.format("T%d X%d", index, counts[index]) end
    end
    local text = table.concat(parts, "  ")
    if self.note ~= "" and (now or 0) < self.note_until then text = self.note end
    put("F22_AG_ASGN_TEXT", text)
end
return M
