-- GPL-3.0-or-later. Adopted velocity/azimuth scope over owned measurements.
-- Scales, one-second target age and cursor gates are mod policies, not APG-77 data.
local Closure = dofile(LockOn_Options.script_path .. "Systems/Radar_Closure.lua")
local M = { spans = {600, 1200, 2400, 4800}, maximum_age = 1 }
M.__index = M
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < 1e9 end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function M.new()
    return setmetatable({ index = 3, cursor = 0, ready = false }, M)
end
function M:limits()
    local span = M.spans[self.index] / (self.expanded and 2 or 1)
    return -span / 4, span * 3 / 4, span
end
function M:eligible(c, t)
    local low, high = self:limits()
    return self.ready and t and finite(t.vsr_closure) and t.vsr_closure >= low
        and t.vsr_closure <= high and c:age(t) <= M.maximum_age
        and finite(t.current_az) and math.abs(t.current_az) <= math.rad(c.azimuth)
end
function M:refresh(c, pose, own, now)
    local changed = own.valid == true and self.motion_generation ~= nil
        and self.motion_generation ~= own.generation
    if own.valid == true then self.motion_generation = own.generation end
    self.ready = own.valid == true and pose ~= nil and finite(pose.time)
        and finite(now) and now >= pose.time and now - pose.time <= .25
    for _, t in pairs(c.tracks) do
        t.vsr_closure = nil
        if self.ready and t.measurement_source == 2 and t.association_valid == true
            and t.filter_valid == true and c:age(t) <= M.maximum_age then
            t.vsr_closure = Closure.relative(t, pose, own, now)
        end
    end
    local selected = c.selected and c.tracks[c.selected]
    if c.mode == "VSR" and c.native_mode ~= 3 and selected and (changed or not self:eligible(c, selected)) then
        c.selected, c.acquire_id, c.acquire, c.cursor_follow = nil, nil, false, false
        return true -- The radar owner must also cancel any pending acquisition.
    end
    if c.mode == "VSR" and c.cursor_follow and self:eligible(c, selected) then
        self.cursor, c.cursor_az = selected.vsr_closure, selected.current_az
    end
    return false
end
function M:move(c, dx, dy)
    if not finite(dx) or not finite(dy) then return end
    local low, high, span = self:limits()
    c.cursor_az = clamp(c.cursor_az + dx * math.rad(c.azimuth * 2), -math.rad(c.azimuth), math.rad(c.azimuth))
    self.cursor = clamp(self.cursor + dy * span, low, high)
    if dx ~= 0 or dy ~= 0 then c.cursor_follow = false end
end
function M:command(c, name)
    if name == "zoom_in" or name == "zoom_out" or name == "zoom_normal" then
        self.expanded = name == "zoom_in"
        local low, high = self:limits()
        self.cursor = clamp(self.cursor, low, high)
        return true
    end
    if name == "range_up" or name == "range_down" or name == "range_cycle" or name == "expand" then
        if name == "expand" then
            self.expanded = not self.expanded
        elseif name == "range_cycle" then
            self.index = self.index % #M.spans + 1
        else
            local direction = name == "range_up" and 1 or -1
            self.index = clamp(self.index + direction, 1, #M.spans)
        end
        local low, high = self:limits()
        self.cursor = clamp(self.cursor, low, high)
        return true
    end
    if name == "recenter" then self.cursor, c.cursor_az, c.elevation = 0, 0, 0; return true end
    return name == "secondary" or name == "swap_targets"
end
function M:cost(c, t)
    if not self:eligible(c, t) then return math.huge end
    local _, _, span = self:limits()
    return ((t.current_az - c.cursor_az) / math.rad(5)) ^ 2
        + ((t.vsr_closure - self.cursor) / (span * .06)) ^ 2
end
function M:point(c, closure, azimuth)
    local low, _, span = self:limits()
    return .8 * azimuth / math.rad(c.azimuth), -.58 + 1.28 * (closure - low) / span
end
return M
