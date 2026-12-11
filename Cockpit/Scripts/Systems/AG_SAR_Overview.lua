-- GPL-3.0-or-later. Overview (no picture on screen) line work for the ground
-- map page: runway outlines from the airfield list, outlines of the stored map
-- pictures and the current waypoint. Game display logic only.
--
-- Lua -> page (plot units, already clipped to the plot):
--   F22_SAR_RWY_<1..8>_<1..4>_{SHOW,X1,Y1,X2,Y2}    runway rectangle edges
--   F22_SAR_FOOT_<1..4>_<1..4>_{SHOW,X1,Y1,X2,Y2}   stored-picture outline edges
--   F22_SAR_FOOT_<1..4>_{SHOW,X,Y}                  its slot number label
--   F22_SAR_WPT_{SHOW,X,Y}                          current waypoint
local Maps = dofile(LockOn_Options.script_path .. "Systems/AG_SAR_Maps.lua")
local M = {
    runways = 8,
    footprints = 4,
    -- The airfield list has no runway width; this is a typical value.
    runway_width_m = 46,
    -- Thinner than this (plot units) a runway is drawn this wide to stay visible.
    min_half_width = .006,
    refresh_seconds = 2,
    -- Native reads F22_SAR_RUNWAYS into a 512-byte buffer.
    runway_text_limit = 500,
    half_width = .825,
    half_height = .76,
}
M.__index = M

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e9
end

-- Liang-Barsky clip of a segment to the plot rectangle; nil when outside.
function M.clip(x1, y1, x2, y2)
    if not (finite(x1) and finite(y1) and finite(x2) and finite(y2)) then
        return
    end
    local t0, t1 = 0, 1
    local dx, dy = x2 - x1, y2 - y1
    for _, edge in ipairs({ { -dx, x1 + M.half_width }, { dx, M.half_width - x1 },
        { -dy, y1 + M.half_height }, { dy, M.half_height - y1 } }) do
        local p, q = edge[1], edge[2]
        if p == 0 then
            if q < 0 then return end
        else
            local r = q / p
            if p < 0 then t0 = math.max(t0, r) else t1 = math.min(t1, r) end
            if t0 > t1 then return end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

-- One runway per physical strip (the list holds both directions).
function M.unique_runways(fields)
    local list, seen = {}, {}
    for _, field in ipairs(fields or {}) do
        for _, r in ipairs(field.runways or {}) do
            if finite(r.n) and finite(r.e) and finite(r.end_n) and finite(r.end_e) then
                local a = string.format("%.0f:%.0f", r.n, r.e)
                local b = string.format("%.0f:%.0f", r.end_n, r.end_e)
                if not seen[b .. "|" .. a] then
                    seen[a .. "|" .. b] = true
                    list[#list + 1] = { n1 = r.n, e1 = r.e, n2 = r.end_n, e2 = r.end_e }
                end
            end
        end
    end
    return list
end

-- World corners of a runway rectangle (start-left, start-right, end-right, end-left).
function M.rectangle(runway, half_width)
    local dn, de = runway.n2 - runway.n1, runway.e2 - runway.e1
    local length = math.sqrt(dn * dn + de * de)
    if length < 1 then
        return
    end
    -- Unit vector to the right of the runway direction.
    local rn, re = -de / length * half_width, dn / length * half_width
    return {
        { north = runway.n1 - rn, east = runway.e1 - re },
        { north = runway.n1 + rn, east = runway.e1 + re },
        { north = runway.n2 + rn, east = runway.e2 + re },
        { north = runway.n2 - rn, east = runway.e2 - re },
    }
end

function M.new(put, terrain)
    local self = setmetatable({ put = put, list = {}, near = {} }, M)
    -- The airfield module needs the game terrain; without it there are no runways.
    local ok, fields = pcall(function()
        local Airfields = dofile(LockOn_Options.script_path .. "Systems/Airfield_Navigation.lua")
        return Airfields.new(terrain).fields
    end)
    if ok and type(fields) == "table" then
        self.list = M.unique_runways(fields)
    end
    self:clear()
    return self
end

local function hide_edges(put, prefix)
    for edge = 1, 4 do
        put(prefix .. edge .. "_SHOW", 0)
    end
end

function M:clear()
    local put = self.put
    for i = 1, M.runways do
        hide_edges(put, "F22_SAR_RWY_" .. i .. "_")
    end
    for i = 1, M.footprints do
        hide_edges(put, "F22_SAR_FOOT_" .. i .. "_")
        put("F22_SAR_FOOT_" .. i .. "_SHOW", 0)
    end
    put("F22_SAR_WPT_SHOW", 0)
end

-- The runways nearest to `own`, refreshed every few seconds.
function M:nearest(own, now, range_m)
    if self.near_time and now >= self.near_time and now - self.near_time < M.refresh_seconds
        and self.near_range == range_m then
        return self.near
    end
    local scored = {}
    for _, r in ipairs(self.list) do
        local dn, de = (r.n1 + r.n2) / 2 - own.north, (r.e1 + r.e2) / 2 - own.east
        local d = math.sqrt(dn * dn + de * de)
        if d <= range_m * 1.5 then
            scored[#scored + 1] = { d = d, runway = r }
        end
    end
    table.sort(scored, function(a, b) return a.d < b.d end)
    self.near = {}
    for i = 1, math.min(M.runways, #scored) do
        self.near[i] = scored[i].runway
    end
    self.near_time, self.near_range = now, range_m
    return self.near
end

-- Publish a closed outline of four projected corners as four clipped edges.
local function outline(put, prefix, corners)
    local any = false
    for edge = 1, 4 do
        local a, b = corners[edge], corners[edge % 4 + 1]
        local x1, y1, x2, y2 = M.clip(a[1], a[2], b[1], b[2])
        local p = prefix .. edge .. "_"
        put(p .. "SHOW", x1 and 1 or 0)
        if x1 then
            any = true
            put(p .. "X1", x1)
            put(p .. "Y1", y1)
            put(p .. "X2", x2)
            put(p .. "Y2", y2)
        end
    end
    return any
end

local function projected(project, points)
    local corners = {}
    for i, point in ipairs(points) do
        local x, y = project(point)
        if not finite(x) or not finite(y) then
            return
        end
        corners[i] = { x, y }
    end
    return corners
end

local function publish_line(put, prefix, x1, y1, x2, y2)
    put(prefix .. "SHOW", x1 and 1 or 0)
    if x1 then
        put(prefix .. "X1", x1)
        put(prefix .. "Y1", y1)
        put(prefix .. "X2", x2)
        put(prefix .. "Y2", y2)
    end
end

function M:publish_corral(project, point, geometry, spec, allowed)
    local put, prefix = self.put, "F22_SAR_CORRAL_"
    local corners
    if project and point and geometry and spec then
        corners = projected(project, Maps.corners({
            north = point.north, east = point.east, size = spec.size_m, look_az = geometry.bearing,
        }))
    end
    put(prefix .. "SHOW", corners and 1 or 0)
    if corners then
        outline(put, prefix, corners)
    else
        hide_edges(put, prefix)
    end
    for i = 1, 2 do
        local p = prefix .. "X_" .. i .. "_"
        if corners and not allowed then
            local a, b = corners[i], corners[i + 2]
            publish_line(put, p, M.clip(a[1], a[2], b[1], b[2]))
        else publish_line(put, p) end
    end
end

-- project(point) -> plot x, y. metres_per_unit: ground metres per plot unit
-- (for the minimum drawn runway width). footprints[i] = list of 4 world corners.
function M:publish(project, own, now, range_m, metres_per_unit, footprints, waypoint)
    local put = self.put
    if not project or not own then
        self:clear()
        return
    end
    local half = math.max(M.runway_width_m / 2, M.min_half_width * metres_per_unit)
    local near = self:nearest(own, now, range_m)
    for i = 1, M.runways do
        local prefix = "F22_SAR_RWY_" .. i .. "_"
        local corners = near[i] and M.rectangle(near[i], half)
        corners = corners and projected(project, corners)
        if corners then
            outline(put, prefix, corners)
        else
            hide_edges(put, prefix)
        end
    end
    for i = 1, M.footprints do
        local prefix = "F22_SAR_FOOT_" .. i .. "_"
        local corners = footprints and footprints[i] and projected(project, footprints[i])
        local label = false
        if corners and outline(put, prefix, corners) then
            -- Label at the outline centre when that is on the plot.
            local x = (corners[1][1] + corners[3][1]) / 2
            local y = (corners[1][2] + corners[3][2]) / 2
            if math.abs(x) <= M.half_width and math.abs(y) <= M.half_height then
                label = true
                put(prefix .. "X", x)
                put(prefix .. "Y", y)
            end
        elseif not corners then
            hide_edges(put, prefix)
        end
        put(prefix .. "SHOW", label and 1 or 0)
    end
    local x, y
    if waypoint then
        x, y = project(waypoint)
    end
    local show = finite(x) and finite(y) and math.abs(x) <= M.half_width and math.abs(y) <= M.half_height
    put("F22_SAR_WPT_SHOW", show and 1 or 0)
    if show then
        put("F22_SAR_WPT_X", x)
        put("F22_SAR_WPT_Y", y)
    end
end

-- Runways near a requested map patch for the native picture builder, as the
-- text param F22_SAR_RUNWAYS (format in the CHANGES log of SAR-CONTRACT.txt):
-- "n,e,heading_deg,length_m,width_m;..." - centre in world metres, true
-- heading of the long axis, nearest first, at most 8 entries / 500 characters.
function M:runway_text(point, size_m)
    if not point or not finite(point.north) or not finite(point.east) or not finite(size_m) then
        return ""
    end
    local scored = {}
    for _, r in ipairs(self.list) do
        local dn, de = r.n2 - r.n1, r.e2 - r.e1
        local length = math.sqrt(dn * dn + de * de)
        local cn, ce = (r.n1 + r.n2) / 2, (r.e1 + r.e2) / 2
        local d = math.sqrt((cn - point.north) ^ 2 + (ce - point.east) ^ 2)
        -- Any part of the strip can reach into the patch (half diagonal + half length).
        if length >= 50 and length <= 10000 and d <= size_m * 0.7072 + length / 2 then
            scored[#scored + 1] = { d = d, text = string.format("%.0f,%.0f,%.1f,%.0f,%.0f", cn, ce,
                math.deg(math.atan2(de, dn)) % 360, length, M.runway_width_m) }
        end
    end
    table.sort(scored, function(a, b) return a.d < b.d end)
    local text = ""
    for i = 1, math.min(M.runways, #scored) do
        local longer = text .. (i > 1 and ";" or "") .. scored[i].text
        if #longer > M.runway_text_limit then
            break
        end
        text = longer
    end
    return text
end

return M
