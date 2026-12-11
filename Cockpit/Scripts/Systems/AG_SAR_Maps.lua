-- GPL-3.0-or-later. Stored map pictures: slot metadata, world <-> picture
-- transform and the picture viewer (zoom, pan, cursor). Game display logic only.
--
-- Slot metadata comes from native (SAR-CONTRACT.txt), s = 0..3:
--   F22_SAR_MAP_<s>_{VALID,N,E,SIZE_M,RES_M,LOOK_AZ,RADAR_N,RADAR_E,RADAR_ALT,TIME,SEQ}
-- Picture orientation "sensor at the bottom": +v (down the screen) points
-- toward the sensor, +u is to the right looking from the sensor to the patch.
-- The picture is a ground-plane square of side SIZE_M centred on N/E with its
-- up axis along LOOK_AZ: the same mapping as the native pixel query
-- (EFM/source/SarProtocol.h query()); tests/test_ag_map_page.py checks both.
local M = {
    slots = 4,
    zooms = { 1, 2, 4 },
    -- Plot frame shared with AG_Radar_Modes.lua (full width / height in plot units).
    plot_x_scale = 1.65,
    plot_y_scale = 1.52,
    plot_half_width = .825,
    plot_half_height = .76,
    -- Viewer cursor: fraction of the visible window per second at full slew,
    -- per key press, and the window fraction where panning takes over.
    slew_rate = 0.5,
    key_step = 0.04,
    edge = 0.45,
    -- Collection progress bar on the page, plot units.
    bar_left = -.30, bar_right = .30, bar_y = .05,
}
M.__index = M

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e9
end

local function clamp(v, a, b)
    return math.max(a, math.min(b, v))
end

-- Validated metadata of slot s (0..3), or nil.
function M.read(get, s)
    local p = "F22_SAR_MAP_" .. s .. "_"
    if get(p .. "VALID") ~= 1 then
        return
    end
    local meta = {
        slot = s,
        north = get(p .. "N"),
        east = get(p .. "E"),
        size = get(p .. "SIZE_M"),
        res = get(p .. "RES_M"),
        look_az = get(p .. "LOOK_AZ"),
        radar_north = get(p .. "RADAR_N"),
        radar_east = get(p .. "RADAR_E"),
        radar_altitude = get(p .. "RADAR_ALT"),
        time = get(p .. "TIME"),
        sequence = get(p .. "SEQ"),
    }
    if not finite(meta.north) or not finite(meta.east) or not finite(meta.look_az)
        or not finite(meta.size) or meta.size < 1 or not finite(meta.res) or meta.res <= 0 then
        return
    end
    if not finite(meta.time) then
        meta.time = nil
    end
    return meta
end

function M.world_to_uv(meta, north, east)
    local dn, de = north - meta.north, east - meta.east
    local c, s = math.cos(meta.look_az), math.sin(meta.look_az)
    local down_range = dn * c + de * s
    local cross = -dn * s + de * c
    return 0.5 + cross / meta.size, 0.5 - down_range / meta.size
end

function M.uv_to_world(meta, u, v)
    local cross, down_range = (u - 0.5) * meta.size, (0.5 - v) * meta.size
    local c, s = math.cos(meta.look_az), math.sin(meta.look_az)
    return meta.north + down_range * c - cross * s, meta.east + down_range * s + cross * c
end

function M.contains(meta, north, east)
    local u, v = M.world_to_uv(meta, north, east)
    return u >= 0 and u <= 1 and v >= 0 and v <= 1
end

-- Ground corners in drawing order (far-left, far-right, near-right, near-left).
function M.corners(meta)
    local list = {}
    for i, uv in ipairs({ { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }) do
        local n, e = M.uv_to_world(meta, uv[1], uv[2])
        list[i] = { north = n, east = e }
    end
    return list
end

-- "0:42" from seconds; "1 M" / "0.3 M" from metres.
function M.age_text(seconds)
    if not finite(seconds) or seconds < 0 then
        return "-:--"
    end
    seconds = math.floor(seconds)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

function M.res_text(res)
    if res >= 0.95 then
        return string.format("%.0f M", res)
    end
    return string.format("%.1f M", res)
end

-- Estimated position error of a marker taken from a picture of this detail
-- (invented for gameplay: one metre plus two pixels, rounded up).
-- Game estimate in metres: ceil(1 + 2 * achieved resolution).
-- For 4.3, 1.29 and 0.43 m achieved, this gives 10, 4 and 2 m.
function M.ce(res)
    return math.ceil(1 + 2 * res - 1e-9)
end

function M.new()
    return setmetatable({ slot = 0, zoom = 1, cu = 0.5, cv = 0.5, u = 0.5, v = 0.5 }, M)
end

-- Metadata of a slot the pilot may look at. `hidden` (AG_SAR_Collection.lua)
-- hides an entire slot for a new capture, or a specific sequence while a
-- same-slot refresh is pending or after a collection was cancelled.
function M.viewable(get, s, hidden)
    local meta = M.read(get, s)
    local hide = hidden and hidden[s]
    if meta and (hide == true or meta.sequence == hide
        or type(hide) == "table" and (meta.sequence == hide.prior or meta.sequence == hide.latest)) then
        return
    end
    return meta
end

-- Slot (0..3) for a new picture: the first empty one, else the oldest that is
-- not on screen.
function M:pick_slot(get, hidden)
    local oldest, oldest_time
    for s = 0, M.slots - 1 do
        local meta = M.viewable(get, s, hidden)
        if not meta then
            return s
        end
        if s + 1 ~= self.slot and (not oldest or (meta.time or 0) < oldest_time) then
            oldest, oldest_time = s, meta.time or 0
        end
    end
    return oldest or 0
end

-- Show slot number 1..4 (0 = overview) with the view reset.
function M:show(number)
    self.slot = number
    self.zoom, self.cu, self.cv, self.u, self.v = 1, 0.5, 0.5, 0.5, 0.5
end

-- Overview -> MAP 1 -> ... -> MAP 4 -> overview, skipping empty slots.
function M:step(get, hidden)
    for offset = 1, M.slots + 1 do
        local number = (self.slot + offset) % (M.slots + 1)
        if number == 0 or M.viewable(get, number - 1, hidden) then
            if number ~= self.slot then
                self:show(number)
            end
            return self.slot
        end
    end
    return self.slot
end

-- Metadata of the picture on screen; falls back to the overview when the slot
-- was overwritten or cleared.
function M:current(get, hidden, pending_slot)
    if self.slot == 0 then
        return
    end
    local meta = M.viewable(get, self.slot - 1, hidden)
    if not meta and self.slot - 1 ~= pending_slot then
        self:show(0)
    end
    return meta
end

local function clamp_view(self)
    local half = 0.5 / self.zoom
    self.cu = clamp(self.cu, half, 1 - half)
    self.cv = clamp(self.cv, half, 1 - half)
    self.u = clamp(self.u, math.max(0, self.cu - half), math.min(1, self.cu + half))
    self.v = clamp(self.v, math.max(0, self.cv - half), math.min(1, self.cv + half))
end

-- direction +1 / -1 steps x1, x2, x4; 0 returns to x1; "cycle" wraps.
function M:step_zoom(direction)
    local index = 1
    for i, z in ipairs(M.zooms) do
        if z == self.zoom then
            index = i
        end
    end
    if direction == "cycle" then
        index = index % #M.zooms + 1
    elseif direction == 0 then
        index = 1
    else
        index = clamp(index + direction, 1, #M.zooms)
    end
    self.zoom = M.zooms[index]
    -- Zoom about the cursor.
    self.cu, self.cv = self.u, self.v
    clamp_view(self)
    return self.zoom
end

-- Move the cursor by a fraction of the visible window (x right, y up). When
-- it reaches the edge zone the picture pans instead.
function M:move(dx, dy)
    local window = 1 / self.zoom
    local limit = M.edge * window
    local function axis(position, centre, delta)
        local half = 0.5 * window
        position = clamp(position + delta * window, 0, 1)
        if position - centre > limit then
            centre = position - limit
        elseif position - centre < -limit then
            centre = position + limit
        end
        return position, clamp(centre, half, 1 - half)
    end
    self.u, self.cu = axis(self.u, self.cu, dx)
    self.v, self.cv = axis(self.v, self.cv, -dy)
    clamp_view(self)
end

-- Picture (u, v) -> plot units, and whether it is inside the visible window.
function M:plot(u, v)
    local x = (u - self.cu) * self.zoom * M.plot_x_scale
    local y = -(v - self.cv) * self.zoom * M.plot_y_scale
    return x, y, math.abs(x) <= M.plot_half_width + 1e-9 and math.abs(y) <= M.plot_half_height + 1e-9
end

-- Plot position of the picture centre (the zoomed quad is drawn about it).
function M:image_offset()
    return self:plot(0.5, 0.5)
end

-- World point -> plot units on the picture on screen.
function M:project(meta, point)
    local u, v = M.world_to_uv(meta, point.north, point.east)
    local x, y, inside = self:plot(u, v)
    return x, y, inside and u >= 0 and u <= 1 and v >= 0 and v <= 1
end

-- Unit plot vector that points to true north on the picture.
function M.north_vector(meta)
    local x = -math.sin(meta.look_az) * M.plot_x_scale
    local y = math.cos(meta.look_az) * M.plot_y_scale
    local length = math.sqrt(x * x + y * y)
    return x / length, y / length
end

-- Metres represented by a bar one quarter of the plot wide.
function M:scale_bar(meta)
    return meta.size / self.zoom / 4
end

return M
