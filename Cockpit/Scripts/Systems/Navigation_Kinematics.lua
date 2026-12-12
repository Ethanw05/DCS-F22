-- GPL-3.0-or-later. One coherent velocity sample for INS, route and HUD guidance.
-- Bounds are computational guards, not aircraft performance specifications.
local Physical = dofile(LockOn_Options.script_path .. "Systems/Physical_Snapshot.lua")
local Currentness = dofile(LockOn_Options.script_path .. "Systems/Sensor_Freshness.lua")
local Nav = dofile(LockOn_Options.script_path .. "Systems/Nav_Computer.lua")
local M = {}
M.__index = M
local fields = {
    "EFM_HUD_KINEMATICS_VALID", "EFM_HUD_VN", "EFM_HUD_VE", "EFM_HUD_VU",
    "EFM_PHYSICAL_WORLD_STAMP", "EFM_PHYSICAL_WORLD_CLOCK_KIND",
}

local function velocity(value)
    return Physical.finite(value) and math.abs(value) <= 2000
end

function M.new(get)
    return setmetatable({ physical = Physical.new(get, fields), currentness = Currentness.new() }, M)
end

function M:update()
    self.valid, self.vn, self.ve, self.vu, self.gs, self.track = false, nil, nil, nil, nil, nil
    local physical = self.physical
    local ok = pcall(physical.update, physical)
    if not ok or not self.currentness:update(physical, Currentness.clock()) then return self end
    local v = physical.values
    if v.EFM_HUD_KINEMATICS_VALID ~= 1
        or not velocity(v.EFM_HUD_VN) or not velocity(v.EFM_HUD_VE) or not velocity(v.EFM_HUD_VU) then
        return self
    end
    self.vn, self.ve, self.vu = v.EFM_HUD_VN, v.EFM_HUD_VE, v.EFM_HUD_VU
    self.gs = math.sqrt(self.vn * self.vn + self.ve * self.ve)
    if self.gs > Nav.MIN_TRACK_GS_MPS then self.track = math.atan2(self.ve, self.vn) end
    self.valid, self.stamp, self.generation = true, physical.stamp, physical.generation
    return self
end

return M
