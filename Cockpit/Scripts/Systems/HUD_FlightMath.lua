-- GPL-3.0-or-later. Pure HUD computations: SI inputs, angular outputs in radians.
-- Also the shared finite/clamp/wrap helpers for the guidance and terrain modules.
local M={}
local pi=math.pi
M.finite=dofile(LockOn_Options.script_path.."Systems/Physical_Snapshot.lua").finite
function M.clamp(x,a,b) return math.max(a,math.min(b,x)) end
function M.wrap(x) return (x+pi)%(2*pi)-pi end
-- Adopted Hornet E-bracket presentation: linear target-minus-measured AoA.
-- Its 10-degree radial limit includes the fixed 60-DI lateral spacing
-- (1 DI = 0.34 mrad); landing.lua owns the matching glyph geometry.
local bracket_lateral_rad = 60 * 0.00034
local bracket_vertical_limit_rad = math.sqrt(math.rad(10)^2 - bracket_lateral_rad^2)
function M.approach_offset(aoa_deg, reference_deg)
    if not M.finite(aoa_deg) or not M.finite(reference_deg) then return nil end
    local error_rad = math.rad(reference_deg - aoa_deg)
    return M.clamp(error_rad, -bracket_vertical_limit_rad, bracket_vertical_limit_rad)
end
function M.project(n,e,u,heading,pitch,roll)
    if not (M.finite(n) and M.finite(e) and M.finite(u)) then return nil end
    local forward=n*math.cos(heading)+e*math.sin(heading)
    local right=-n*math.sin(heading)+e*math.cos(heading)
    local up=-forward*math.sin(pitch)+u*math.cos(pitch)
    forward=forward*math.cos(pitch)+u*math.sin(pitch)
    local body_right=right*math.cos(roll)-up*math.sin(roll)
    local body_up=right*math.sin(roll)+up*math.cos(roll)
    if forward<1 or n*n+e*e+u*u<25 then return nil end
    return math.atan2(body_right,forward),math.atan2(body_up,forward)
end
return M
