-- GPL-3.0-or-later. Numbered ground marker points (game model).
-- Up to four markers. A marker comes from a pixel of a stored map picture
-- (position and height from the picture's own data), from a tracked moving
-- vehicle (it then follows the track), or - only when map pictures are
-- unavailable - from the overview cursor / an emitter marker. The fill order,
-- replace-active and step rules are mod policy; the stored position error
-- (CE) is an invented estimate that depends on the picture's detail level.
--
-- Published contract (world metres; NORTH = DCS x, ALTITUDE = y, EAST = z):
--   F22_AG_TGT_SCHEMA = 2
--   F22_AG_TGT_SEQUENCE   changes when a slot is stored/cleared, the active
--                         slot changes, or a moving marker stops following
--   F22_AG_TGT_COUNT      number of filled slots (0..4)
--   F22_AG_TGT_ACTIVE     slot that is also on F22_AG_DESIGNATION_* (0 = none)
--   F22_AG_TGT_<n>_VALID / _NORTH / _ALTITUDE / _EAST / _TIME / _SOURCE
--       SOURCE 1 = map picture (or overview cursor fallback), 2 = emitter
--       marker, 3 = tracked moving vehicle
--   F22_AG_TGT_<n>_CE_M       estimated position error, metres
--   F22_AG_TGT_<n>_MOVING     1 while the marker follows a live vehicle track;
--                             NORTH/ALTITUDE/EAST/TIME then update continuously
--                             without a SEQUENCE change
--   F22_AG_TGT_<n>_TRACK_ID   vehicle id of that track (0 = none)
--   F22_AG_TGT_<n>_VN / _VE   track velocity, m/s (0 when not moving)
--   F22_AG_TGT_<n>_X / _Y / _SHOW   marker position on the page (plot units)
--   F22_AG_EMITTER_<i>_X / _Y / _SHOW   emitter markers drawn on the page
local Evidence = dofile(LockOn_Options.script_path .. "Systems/AG_Target_Provenance.lua")
local M = { slots = 4, emitter_slots = 8, source_map = 1, source_emitter = 2, source_track = 3,
    fields = { "VALID", "NORTH", "ALTITUDE", "EAST", "TIME", "SOURCE", "CE_M", "MOVING", "TRACK_ID", "VN", "VE",
        "X", "Y", "SHOW" },
    -- Cursor capture box around an emitter marker, in plot units.
    emitter_capture_x = .055, emitter_capture_y = .045,
    -- A fix this far above the terrain is an airborne emitter, not a ground target.
    emitter_surface_m = 150 }
M.__index = M
local finite = Evidence.finite

local function next_sequence(value)
    return value % 16777215 + 1
end

function M.new()
    return setmetatable({ points = {}, active = 0, sequence = 0 }, M)
end

function M:count()
    local n = 0
    for i = 1, M.slots do
        if self.points[i] then n = n + 1 end
    end
    return n
end

function M:changed()
    self.sequence = next_sequence(self.sequence)
end

-- Fill the first empty slot; with all four filled a new marker replaces the
-- active one (step to another first to replace that instead).
-- extra = { ce = metres, track_id = id, vn = m/s, ve = m/s }.
function M:store(point, now, source, extra)
    if not Evidence.valid_geometry(point.north, point.altitude, point.east) then
        return
    end
    local slot
    for i = 1, M.slots do
        if not self.points[i] then
            slot = i
            break
        end
    end
    slot = slot or (self.active > 0 and self.active) or 1
    extra = extra or {}
    local track = finite(extra.track_id) and extra.track_id > 0 and extra.track_id or nil
    self.points[slot] = { north = point.north, altitude = point.altitude, east = point.east,
        time = now, source = source or M.source_map, ce = finite(extra.ce) and extra.ce or 0,
        track_id = track, moving = track ~= nil, vn = track and extra.vn or 0, ve = track and extra.ve or 0 }
    self.active = slot
    self:changed()
    return slot
end

-- Move every following marker to its vehicle track. tracks[id] = { north,
-- altitude, east, vn, ve, time }. A marker whose track is gone stays at the
-- last position as a fixed point. Returns the active marker when it moved.
function M:follow(tracks)
    local moved
    for i = 1, M.slots do
        local point = self.points[i]
        if point and point.moving then
            local track = tracks and tracks[point.track_id]
            if track and Evidence.valid_geometry(track.north, track.altitude, track.east) then
                point.north, point.altitude, point.east = track.north, track.altitude, track.east
                point.vn, point.ve, point.time = track.vn or 0, track.ve or 0, track.time or point.time
                if i == self.active then moved = point end
            else
                point.moving, point.vn, point.ve = false, 0, 0
                self:changed()
            end
        end
    end
    return moved
end

function M:current()
    return self.points[self.active]
end

-- Make the next filled slot active. Returns its point, or nil when nothing changes.
function M:step()
    for offset = 1, M.slots do
        local slot = (self.active + offset - 1) % M.slots + 1
        if self.points[slot] and slot ~= self.active then
            self.active = slot
            self:changed()
            return self.points[slot]
        end
    end
end

-- The designation was taken by something else (a moving-target track).
function M:release()
    if self.active ~= 0 then
        self.active = 0
        self:changed()
    end
end

function M:clear()
    if self.active ~= 0 or next(self.points) then
        self.points, self.active = {}, 0
        self:changed()
    end
end

function M:clear_inactive()
    for i = 1, M.slots do
        if i ~= self.active and self.points[i] then
            self.points[i] = nil
            self:changed()
        end
    end
end

-- Geolocated ground emitters from the tactical-input packet (read-only).
-- The packet's sequence is odd while its producer is writing.
function M.emitters(get, terrain)
    local list = {}
    local prefix = "F22_TACTICAL_INPUT_"
    local sequence, count = get(prefix .. "SEQUENCE"), get(prefix .. "RF_COUNT")
    if not finite(sequence) or sequence < 2 or sequence % 2 ~= 0 or not finite(count) then
        return list
    end
    for i = 1, math.min(16, count) do
        local p = string.format("%sRF_%02d_", prefix, i)
        if get(p .. "GEO_VALID") == 1 then
            local n, u, e = get(p .. "GEO_N"), get(p .. "GEO_U"), get(p .. "GEO_E")
            local ok, floor = false, nil
            if terrain and type(terrain.GetHeight) == "function" then
                ok, floor = pcall(terrain.GetHeight, n, e)
            end
            if finite(n) and finite(u) and finite(e) and ok and finite(floor)
                and u - floor <= M.emitter_surface_m then
                -- A ground target sits on the terrain; the passive fix height is coarse.
                list[#list + 1] = { north = n, altitude = floor, east = e }
                if #list >= M.emitter_slots then break end
            end
        end
    end
    if get(prefix .. "SEQUENCE") ~= sequence then
        return {}
    end
    return list
end

-- The point of `list` whose marker is under the cursor (x, y in plot units), if any.
function M.under(list, project, x, y)
    local best, chosen = math.huge, nil
    for _, emitter in pairs(list) do
        local ex, ey = project(emitter)
        if finite(ex) and finite(ey) then
            local dx, dy = (ex - x) / M.emitter_capture_x, (ey - y) / M.emitter_capture_y
            local d = dx * dx + dy * dy
            if math.abs(dx) <= 1 and math.abs(dy) <= 1 and d < best then
                best, chosen = d, emitter
            end
        end
    end
    return chosen
end

function M.initialize(put)
    put("F22_AG_TGT_SCHEMA", 2)
    for _, name in ipairs({ "SEQUENCE", "COUNT", "ACTIVE" }) do
        put("F22_AG_TGT_" .. name, 0)
    end
    for i = 1, M.slots do
        for _, name in ipairs(M.fields) do
            put("F22_AG_TGT_" .. i .. "_" .. name, 0)
        end
    end
    for i = 1, M.emitter_slots do
        for _, name in ipairs({ "X", "Y", "SHOW" }) do
            put("F22_AG_EMITTER_" .. i .. "_" .. name, 0)
        end
    end
end

-- project(point) returns plot x, y and whether that is on the page, or nil.
function M:publish(put, project, designated, emitters)
    put("F22_AG_TGT_SCHEMA", 2)
    put("F22_AG_TGT_COUNT", self:count())
    put("F22_AG_TGT_ACTIVE", designated and self.active or 0)
    local function place(p, point)
        local x, y, inside
        if point and project then x, y, inside = project(point) end
        local show = inside and finite(x) and finite(y)
        put(p .. "X", show and x or 0)
        put(p .. "Y", show and y or 0)
        put(p .. "SHOW", show and 1 or 0)
    end
    for i = 1, M.slots do
        local point, p = self.points[i], "F22_AG_TGT_" .. i .. "_"
        put(p .. "VALID", point and 1 or 0)
        put(p .. "NORTH", point and point.north or 0)
        put(p .. "ALTITUDE", point and point.altitude or 0)
        put(p .. "EAST", point and point.east or 0)
        put(p .. "TIME", point and point.time or 0)
        put(p .. "SOURCE", point and point.source or 0)
        put(p .. "CE_M", point and point.ce or 0)
        put(p .. "MOVING", point and point.moving and 1 or 0)
        put(p .. "TRACK_ID", point and point.moving and point.track_id or 0)
        put(p .. "VN", point and point.vn or 0)
        put(p .. "VE", point and point.ve or 0)
        place(p, point)
    end
    for i = 1, M.emitter_slots do
        place("F22_AG_EMITTER_" .. i .. "_", emitters and emitters[i])
    end
    -- Last, so a reader that sees a new sequence also sees the new slots.
    put("F22_AG_TGT_SEQUENCE", self.sequence)
end

return M
