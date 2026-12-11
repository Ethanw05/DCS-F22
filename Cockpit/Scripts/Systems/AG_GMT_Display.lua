-- GPL-3.0-or-later. Moving-vehicle (GMT) symbols for the ground map page.
-- Game display logic: draws the detections and tracks native publishes and
-- sends the track request. Symbol sizes and the speed-line scale are display
-- choices, not sensor figures.
--
-- Native -> Lua (SAR-CONTRACT.txt): detections F22_AG_GMT_<1..64>_* (read by the
-- caller through the checked packet), tracks F22_AG_GMT_TRK_<1..8>_{VALID,ID,N,E,
-- U,VN,VE,AGE,QUALITY}, F22_AG_GMT_MDV (m/s), F22_AG_GMT_SCHEMA = 2.
-- Lua -> native: F22_AG_GMT_TRK_REQ_ID / _DROP_ID, then F22_AG_GMT_TRK_REQ_SEQ.
-- Native acts once per new sequence > 0: DROP_ID > 0 drops that track, REQ_ID
-- > 0 starts one (drop first = swap), both 0 = drop all.
-- Lua -> page: F22_AG_GMT_DISPLAY_<i>_{VALID,X,Y,ALPHA,VX,VY},
--   F22_AG_GMT_TRKSYM_<t>_{SHOW,X,Y,VX,VY}, F22_AG_GMT_HOVER_{SHOW,X,Y,TEXT}.
local M = {
    detections = 64,
    tracks = 8,
    display_seconds = 6,
    -- Cursor capture box around a symbol, plot units.
    capture_x = .055,
    capture_y = .045,
    kt = 1.943844492440605,
    -- Speed line: plot length at 0 kt and at vector_full_kt and above.
    vector_min = .03,
    vector_max = .09,
    vector_full_kt = 60,
}
M.__index = M

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e9
end

local function next_sequence(value)
    return value % 16777215 + 1
end

-- Valid native tracks: list and by-id table. Heading and speed are derived
-- from VN/VE so no unit convention is assumed for the published SPEED/HDG.
function M.read_tracks(get, now)
    local list, by_id = {}, {}
    if get("F22_AG_GMT_SCHEMA") ~= 2 then
        return list, by_id
    end
    for t = 1, M.tracks do
        local p = "F22_AG_GMT_TRK_" .. t .. "_"
        if get(p .. "VALID") == 1 then
            local id, n, e, u = get(p .. "ID"), get(p .. "N"), get(p .. "E"), get(p .. "U")
            local vn, ve, age = get(p .. "VN"), get(p .. "VE"), get(p .. "AGE")
            if finite(id) and id > 0 and finite(n) and finite(e) and finite(u) and not by_id[id] then
                vn, ve = finite(vn) and vn or 0, finite(ve) and ve or 0
                age = finite(age) and math.max(0, age) or 0
                local track = {
                    index = t, id = id, north = n, altitude = u, east = e, vn = vn, ve = ve,
                    speed = math.sqrt(vn * vn + ve * ve), heading = math.atan2(ve, vn),
                    age = age, time = finite(now) and now - age or 0, quality = get(p .. "QUALITY"),
                }
                list[#list + 1] = track
                by_id[id] = track
            end
        end
    end
    return list, by_id
end

-- Checked detections from the caller's raw records (id, north, altitude, east,
-- vn, ve, stamp, association_valid).
function M.detections_from(raw, now)
    local list = {}
    for _, p in ipairs(raw or {}) do
        if finite(p.id) and p.id > 0 and finite(p.north) and finite(p.altitude) and finite(p.east)
            and finite(p.stamp) and finite(now) and now - p.stamp >= -.05 and now - p.stamp <= M.display_seconds then
            local known = p.association_valid and finite(p.vn) and finite(p.ve)
            list[#list + 1] = {
                id = p.id, north = p.north, altitude = p.altitude, east = p.east,
                vn = known and p.vn or 0, ve = known and p.ve or 0, velocity_known = known and true or false,
                age = math.max(0, now - p.stamp),
            }
            if #list >= M.detections then break end
        end
    end
    return list
end

function M.mdv_text(get)
    local mdv = get("F22_AG_GMT_MDV")
    if finite(mdv) and mdv > 0 then
        return string.format("MDV %.0f KT", mdv * M.kt)
    end
    return ""
end

function M.new(get, put)
    local start = get("F22_AG_GMT_TRK_REQ_SEQ")
    local self = setmetatable({ get = get, put = put, shown = {}, shown_tracks = {},
        sequence = finite(start) and start >= 0 and math.floor(start) or 0 }, M)
    put("F22_AG_GMT_TRK_REQ_ID", 0)
    put("F22_AG_GMT_TRK_DROP_ID", 0)
    -- 0 on a fresh mission, so the first request is a new value > 0.
    put("F22_AG_GMT_TRK_REQ_SEQ", self.sequence)
    self:clear()
    return self
end

-- One request: ids are written before the sequence that makes native act.
local function send(self, request_id, drop_id)
    self.sequence = next_sequence(self.sequence)
    self.put("F22_AG_GMT_TRK_REQ_ID", request_id)
    self.put("F22_AG_GMT_TRK_DROP_ID", drop_id)
    self.put("F22_AG_GMT_TRK_REQ_SEQ", self.sequence)
end

-- Ask native to start tracking this vehicle id (the F22_AG_GMT_<i>_ID token).
-- drop_id: a held track to give up for it (needed when all 8 are in use).
function M:request(id, drop_id)
    if not finite(id) or id <= 0 then
        return false
    end
    send(self, id, finite(drop_id) and drop_id > 0 and drop_id ~= id and drop_id or 0)
    return true
end

-- With every track slot in use: the id of the weakest track that no marker
-- follows (lowest quality, then longest unseen). nil while a slot is free.
function M.spare(tracks, followed)
    if #tracks < M.tracks then
        return
    end
    local chosen
    for _, track in ipairs(tracks) do
        if not (followed and followed[track.id]) then
            local q, c = finite(track.quality) and track.quality or 0, chosen
            local cq = c and (finite(c.quality) and c.quality or 0)
            if not c or q < cq or (q == cq and track.age > c.age) then
                chosen = track
            end
        end
    end
    return chosen and chosen.id
end

function M:drop_all()
    send(self, 0, 0)
end

function M:clear()
    local put = self.put
    for i = 1, M.detections do
        put("F22_AG_GMT_DISPLAY_" .. i .. "_VALID", 0)
    end
    for t = 1, M.tracks do
        put("F22_AG_GMT_TRKSYM_" .. t .. "_SHOW", 0)
    end
    put("F22_AG_GMT_HOVER_SHOW", 0)
    put("F22_AG_GMT_HOVER_TEXT", "")
    self.shown, self.shown_tracks = {}, {}
end

-- End of the speed line for a symbol at (x, y); the same point when stopped.
local function vector_end(project, item, x, y)
    local speed = math.sqrt(item.vn * item.vn + item.ve * item.ve)
    if speed < 0.25 then
        return x, y
    end
    local ahead = { north = item.north + item.vn / speed * 20, east = item.east + item.ve / speed * 20 }
    local ax, ay = project(ahead)
    if not finite(ax) or not finite(ay) then
        return x, y
    end
    local dx, dy = ax - x, ay - y
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 1e-9 then
        return x, y
    end
    local shown = M.vector_min + (M.vector_max - M.vector_min) * math.min(1, speed * M.kt / M.vector_full_kt)
    return x + dx / length * shown, y + dy / length * shown
end

local function nearest(list, cx, cy)
    local best, chosen = math.huge, nil
    for _, item in ipairs(list) do
        local dx, dy = (item.x - cx) / M.capture_x, (item.y - cy) / M.capture_y
        local d = dx * dx + dy * dy
        if math.abs(dx) <= 1 and math.abs(dy) <= 1 and d < best then
            best, chosen = d, item
        end
    end
    return chosen, best
end

-- The symbol nearest the cursor inside the capture box, and whether it is a
-- track. In a convoy the cursor can cover several: the closest one wins.
function M:under(cx, cy)
    if not finite(cx) or not finite(cy) then
        return
    end
    local track, track_distance = nearest(self.shown_tracks, cx, cy)
    local detection, distance = nearest(self.shown, cx, cy)
    if track and (not detection or track_distance <= distance) then
        return track, true
    end
    return detection, false
end

-- project(point) -> plot x, y, inside. cursor = { x, y } in plot units or nil.
function M:publish(detections, tracks, by_id, project, cursor)
    local put = self.put
    self.shown, self.shown_tracks = {}, {}
    local index = 0
    for _, item in ipairs(detections or {}) do
        -- A tracked vehicle is drawn once, as its track.
        if not (by_id and by_id[item.id]) then
            local x, y, inside = project(item)
            if inside and finite(x) and finite(y) and index < M.detections then
                index = index + 1
                item.x, item.y = x, y
                local p = "F22_AG_GMT_DISPLAY_" .. index .. "_"
                local vx, vy = x, y
                if item.velocity_known then vx, vy = vector_end(project, item, x, y) end
                put(p .. "X", x)
                put(p .. "Y", y)
                put(p .. "VX", vx)
                put(p .. "VY", vy)
                put(p .. "ALPHA", 1 - 0.6 * math.min(1, item.age / M.display_seconds))
                put(p .. "VALID", 1)
                self.shown[index] = item
            end
        end
    end
    for i = index + 1, M.detections do
        put("F22_AG_GMT_DISPLAY_" .. i .. "_VALID", 0)
    end
    local used = {}
    for _, track in ipairs(tracks or {}) do
        local x, y, inside = project(track)
        if inside and finite(x) and finite(y) then
            track.x, track.y = x, y
            local p = "F22_AG_GMT_TRKSYM_" .. track.index .. "_"
            local vx, vy = vector_end(project, track, x, y)
            put(p .. "X", x)
            put(p .. "Y", y)
            put(p .. "VX", vx)
            put(p .. "VY", vy)
            put(p .. "SHOW", 1)
            used[track.index] = true
            self.shown_tracks[#self.shown_tracks + 1] = track
        end
    end
    for t = 1, M.tracks do
        if not used[t] then put("F22_AG_GMT_TRKSYM_" .. t .. "_SHOW", 0) end
    end
    local hover = cursor and (nearest(self.shown_tracks, cursor.x, cursor.y))
    put("F22_AG_GMT_HOVER_SHOW", hover and 1 or 0)
    if hover then
        put("F22_AG_GMT_HOVER_X", hover.x)
        put("F22_AG_GMT_HOVER_Y", hover.y)
        put("F22_AG_GMT_HOVER_TEXT", string.format("%.0f KT %03.0f",
            hover.speed * M.kt, math.floor(math.deg(hover.heading) % 360 + 0.5) % 360))
    end
    return hover
end

return M
